// Satu percobaan Scan dengan batas waktu deteksi (default 60 detik). Dart murni, dapat diuji.
//
// - Waktu dihitung sejak kamera mulai mengirim frame untuk dideteksi (waktu memuat model/kamera tidak ikut).
// - Berhasil hanya bila objek padi benar-benar terdeteksi DAN tervalidasi sebelum batas waktu.
// - Bila batas waktu tercapai lebih dulu: gagal, dengan alasan yang dihitung dari frame yang benar-benar diproses.
import 'dart:math' as math;
import 'dart:typed_data';
import '../../l10n.dart';

/// Porsi minimal piksel berwarna tanaman agar frame dianggap memuat tanaman (mode cadangan tanpa model AI).
const double kMinPlantRatio = 0.30;

class ScanAttempt {
  static const Duration defaultLimit = Duration(seconds: 60);

  final Duration limit;
  final DateTime startedAt;
  int frames = 0; // frame kamera yang selesai dianalisis
  int objectFrames = 0; // frame yang memuat objek padi (kotak YOLO / tanaman pada mode cadangan)
  DateTime? succeededAt;
  bool timedOut = false;

  ScanAttempt({DateTime? start, this.limit = defaultLimit}) : startedAt = start ?? DateTime.now();

  bool get finished => succeededAt != null || timedOut;

  Duration elapsed(DateTime now) => now.difference(startedAt);

  Duration remaining(DateTime now) {
    final r = limit - elapsed(now);
    return r.isNegative ? Duration.zero : r;
  }

  /// Lama deteksi sampai berhasil (null bila belum/tidak berhasil).
  Duration? get detectionTime => succeededAt?.difference(startedAt);

  /// Catat satu frame yang selesai dianalisis.
  void frame({required bool object}) {
    if (finished) return;
    frames++;
    if (object) objectFrames++;
  }

  /// Terima keberhasilan bila ada objek padi dan masih dalam batas waktu. Mengembalikan true bila diterima.
  bool succeed(DateTime now, {required bool hasObject}) {
    if (finished || !hasObject || elapsed(now) > limit) return false;
    succeededAt = now;
    return true;
  }

  /// Tandai gagal bila batas waktu sudah tercapai. Mengembalikan true tepat sekali saat berubah menjadi gagal.
  bool checkTimeout(DateTime now) {
    if (finished || elapsed(now) < limit) return false;
    timedOut = true;
    return true;
  }

  /// Dipanggil oleh timer batas waktu (timer Dart tidak berbunyi sebelum durasinya).
  bool expire() {
    if (finished) return false;
    timedOut = true;
    return true;
  }

  /// Alasan kegagalan berdasarkan frame yang benar-benar diproses.
  String get failureReason {
    if (frames == 0) return tr('Kamera belum mengirim gambar yang dapat dianalisis.', 'The camera has not sent any image that can be analyzed.');
    if (objectFrames == 0) return tr('Tanaman padi tidak terdeteksi pada $frames frame yang dianalisis.', 'No rice plant was detected in the $frames frames analyzed.');
    return tr(
        'Daun padi terdeteksi pada $objectFrames dari $frames frame, tetapi hasilnya belum stabil '
            'atau belum cukup yakin untuk divalidasi.',
        'Rice leaves were detected in $objectFrames of $frames frames, but the result is not yet stable '
            'or confident enough to validate.');
  }
}

/// Porsi piksel berwarna tanaman (hijau hingga kuning, cukup jenuh dan terang) pada sampel RGBA frame kamera.
/// Dipakai mode cadangan (model AI tidak tersedia) agar hanya frame yang memuat tanaman yang dianalisis.
double plantPixelRatio(Uint8List rgba) {
  var plant = 0, n = 0;
  for (var i = 0; i + 3 < rgba.length; i += 4) {
    final r = rgba[i], g = rgba[i + 1], b = rgba[i + 2];
    n++;
    final mx = math.max(r, math.max(g, b)), mn = math.min(r, math.min(g, b));
    final d = mx - mn;
    if (mx < 46 || d == 0 || d / mx <= .25) continue; // terlalu gelap atau tidak berwarna
    double h;
    if (mx == r) {
      h = 60 * (((g - b) / d) % 6);
    } else if (mx == g) {
      h = 60 * ((b - r) / d + 2);
    } else {
      h = 60 * ((r - g) / d + 4);
    }
    if (h >= 28 && h <= 170) plant++;
  }
  return n == 0 ? 0 : plant / n;
}
