// Gerbang kualitas frame Scan AR. Dart murni, dapat diuji.
//
// Frame yang diambil saat HP berputar cepat (gambar buram karena gerak) atau terlalu gelap tidak dianalisis.
// Pada frame seperti itu bercak kecil (blas, bercak cokelat) hilang dan model mudah salah. Melewatinya
// juga menghemat CPU (HP cepat panas saat ARCore dan model berjalan bersamaan).
//
// Ketajaman gambar (variansi Laplacian) sengaja TIDAK dipakai. Nilainya sangat bergantung pada isi gambar:
// pada 10 sampel golden, daun close-up yang tajam bernilai 73, sedangkan foto sawah yang sudah diburamkan
// masih 285, sehingga tidak ada satu ambang yang bisa memisahkan gambar tajam dari gambar buram. Kecepatan
// putar kamera dari pelacakan AR tidak bergantung pada isi gambar.
import 'dart:typed_data';

/// Kecepatan gerak gambar maksimal (derajat/detik) saat frame diambil: putar kamera + geser kamera dilihat
/// dari tanaman sejauh ±0,5 m (Unity `FrameStreamer.ImageMotion`). Pada 40°/s dan waktu pencahayaan ±20 ms,
/// gambar bergeser ±0,8° (±6 piksel pada frame 480 px, sudut pandang ±60°).
const double kMaxMotionDegPerSec = 40;

/// Kecerahan rata-rata minimal (luma 0..255). Sampel golden: 91–153.
const double kMinMeanLuma = 40;

/// Kecerahan rata-rata (luma BT.601) dari gambar RGB padat, disampel tiap [step] piksel.
double meanLuma(Uint8List rgb, int width, int height, {int step = 8}) {
  if (width <= 0 || height <= 0 || rgb.length < width * height * 3) return 0;
  var sum = 0.0;
  var n = 0;
  for (var y = step ~/ 2; y < height; y += step) {
    var i = (y * width + step ~/ 2) * 3;
    for (var x = step ~/ 2; x < width; x += step, i += step * 3) {
      sum += 0.299 * rgb[i] + 0.587 * rgb[i + 1] + 0.114 * rgb[i + 2];
      n++;
    }
  }
  return n == 0 ? 0 : sum / n;
}

/// Kebijakan suhu Scan AR dari thermal status Android (PowerManager.THERMAL_STATUS_*).
enum HeatMode {
  normal, // frame tiap 0,3 detik, 30 fps
  eco, // status 2 (sedang), memori menipis, atau RAM < 3 GB: frame tiap 0,75 detik, 24 fps
  slow, // status 3 (berat): mode hemat + analisis paling cepat tiap [kSlowAnalysisGapMs]
  paused, // status 4 (kritis) ke atas: analisis dijeda sampai HP dingin
}

/// Jeda minimal antar-analisis pada [HeatMode.slow].
const int kSlowAnalysisGapMs = 1500;

/// Hasil CNN hanya dipakai bila umurnya di bawah ini (ScanSession).
const int kCnnFreshMs = 2000;

/// true bila CNN harus dijalankan pada frame ini: belum ada hasil, sudah gilirannya ([frameNo] kelipatan
/// [every]), atau hasil lama akan kedaluwarsa saat frame ini selesai. Tanpa syarat terakhir, analisis yang
/// diperlambat ([HeatMode.slow]) membuat hasil CNN hilang-timbul sehingga hasil Scan tidak pernah tervalidasi.
bool cnnDue({required int? cnnAgeMs, required int frameNo, required int every, required int inferenceMs}) =>
    cnnAgeMs == null || frameNo % every == 0 || cnnAgeMs + inferenceMs >= kCnnFreshMs - 200;

/// Status 3 tidak lagi menjeda analisis. Uji di Infinix X6833B: HP ini menyatakan status 3 saat CPU baru
/// 55 °C (kulit ±47 °C), yang tercapai ±2 menit setelah Scan AR dibuka di ruangan sejuk, sehingga analisis
/// hampir selalu terjeda. Di status 3 analisis diperlambat (beban model turun ±50 % dari mode hemat);
/// jeda penuh baru di status 4.
HeatMode heatModeOf(int thermal, {bool lowMemory = false, bool lowRam = false}) {
  if (thermal >= 4) return HeatMode.paused;
  if (thermal == 3) return HeatMode.slow;
  if (thermal == 2 || lowMemory || lowRam) return HeatMode.eco;
  return HeatMode.normal;
}

/// Alasan frame tidak dianalisis: 'bergerak', 'gelap', atau null bila frame layak.
/// Nilai yang tidak tersedia (Unity versi lama tanpa data gerak) tidak menolak frame.
String? frameIssue({double? motionDegPerSec, double? luma}) {
  if (motionDegPerSec != null && motionDegPerSec > kMaxMotionDegPerSec) return 'bergerak';
  if (luma != null && luma < kMinMeanLuma) return 'gelap';
  return null;
}
