// Sumber data dipisah lewat interface agar mudah diganti dari MOCK ke backend/IoT/ML asli.
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'l10n.dart';
import 'ml/detection.dart';
import 'ml/sensor_reading.dart' show EnvSummary;

int cl(num v, int lo, int hi) => v < lo ? lo : (v > hi ? hi : v.toInt());

/// Versi model yang dicatat di setiap pemeriksaan (NFR-17). Nilai bawaan; versi sebenarnya dibaca
/// dari assets/models/model_info.json saat model dimuat (lihat [activeModelVersion]).
const modelVersion = 'YOLO26n v3 + MobileNetV3 v3.1 · PHM v5';

/// Versi Plant Health Model (lib/ml/plant_health_model.dart).
const kPhmVersion = 'PHM v5';

/// Versi model yang benar-benar dimuat (diisi Scan dari model_info.json); dicatat di Riwayat.
String activeModelVersion = modelVersion;

/// Dicatat bila hasil berasal dari mode cadangan analisis warna (model AI gagal dimuat).
String get kFallbackModel => tr('Analisis warna (cadangan, tanpa model AI)', 'Color analysis (fallback, no AI model)');

/// temp (°C), hum (% udara), ph, soil (% kelembapan tanah)
/// [missing] = field yang tidak dikirim perangkat (nilainya 0 hanya agar UI lama tetap jalan;
/// PHM v5 memperlakukannya sebagai `tidak_tersedia`, kontrak data bagian 3.2).
class SensorData {
  final double temp, hum, ph, soil;
  final Set<String> missing;
  const SensorData(this.temp, this.hum, this.ph, this.soil, [this.missing = const {}]);
  bool has(String key) => !missing.contains(key);
  double of(String key) => switch (key) { 'temp' => temp, 'hum' => hum, 'ph' => ph, _ => soil };
}

/// Batas ideal tiap sensor (dipakai gauge Monitor, ringkasan Utama, dan notifikasi).
class Spec {
  final String key;
  final String labelId, labelEn, idealId, idealEn; // teks Indonesia / English
  final double lo, hi, min, max;
  const Spec(this.key, this.labelId, this.labelEn, this.idealId, this.idealEn, this.lo, this.hi, this.min, this.max);
  String get label => tr(labelId, labelEn);
  String get ideal => tr(idealId, idealEn);
  bool ok(double v) => v >= lo && v <= hi;
  double frac(double v) => ((v - min) / (max - min)).clamp(0.0, 1.0).toDouble();

  /// 100 di rentang ideal, turun linear sampai 0 di batas min/max.
  int score(double v) {
    if (ok(v)) return 100;
    return v < lo ? cl(100 * (v - min) / (lo - min), 0, 100) : cl(100 * (max - v) / (max - hi), 0, 100);
  }
}

/// Tiga parameter utama SRS (suhu udara, pH tanah, kelembapan tanah) + kelembapan udara dari DHT22.
const sensorSpecs = [
  Spec('temp', 'Suhu udara', 'Air temperature', '24–32 °C', '24–32 °C', 24, 32, 15, 40),
  Spec('ph', 'pH tanah', 'Soil pH', '5,5–7,0', '5.5–7.0', 5.5, 7.0, 4, 9),
  // Sama dengan PlantHealthConfig: < 70 % mengering (soilDry), >= 95 % jenuh (soilSaturated).
  Spec('soil', 'Kelembapan tanah', 'Soil moisture', '70–95 %', '70–95 %', 70, 95, 0, 100),
  Spec('hum', 'Kelembapan udara', 'Air humidity', '60–90 %', '60–90 %', 60, 90, 0, 100),
];
Spec specOf(String key) => sensorSpecs.firstWhere((s) => s.key == key);

/// Notifikasi "di luar batas ideal": apakah sensor dianggap di luar batas setelah nilai [v].
/// Masuk ke "di luar batas" begitu keluar dari rentang ideal, tetapi baru dianggap kembali normal setelah masuk
/// [lo + m, hi − m] dengan m = 5 % lebar rentang (mis. kelembapan udara 61,5–88,5 %). Tanpa margin ini, nilai
/// yang naik-turun tepat di batas (89,9 ↔ 90,1 %) memicu notifikasi "di atas batas" dan "kembali" berulang kali.
bool sensorOutOfRange(Spec s, double v, {required bool wasOut}) {
  if (!wasOut) return !s.ok(v);
  final m = (s.hi - s.lo) * 0.05;
  return v < s.lo + m || v > s.hi - m;
}

/// Selisih jam alat IoT yang masih diterima (sama dengan PlantHealthConfig.clockSkew).
const Duration kSensorClockSkew = Duration(minutes: 5);

/// false bila waktu data sensor lebih maju dari [now] lebih dari [kSensorClockSkew] (jam alat salah). Data seperti
/// itu tidak dipakai: bila diterima, data asli berikutnya dianggap "bukan data baru" sampai waktu itu terlewati.
bool sensorTimeValid(DateTime t, DateTime now) => !t.isAfter(now.add(kSensorClockSkew));

/// Indikator olahan Monitoring (FR-12).
int waterIndex(SensorData d) => specOf('soil').score(d.soil);
int soilQualityIndex(SensorData d) => ((specOf('ph').score(d.ph) * 2 + specOf('soil').score(d.soil)) / 3).round();

class ScanResult {
  final int health, maturity, spot; // spot = % area bebas bercak
  final bool pest; // true = terindikasi penyakit (hasil ML) / bercak (mode simulasi)
  final String note;
  // ---- hasil model ML (null/kosong = mode simulasi tanpa model) ----
  final String? title; // mis. "Terindikasi Blas"
  final String? label; // kelas YOLO: Blast, Blight, Brown Spot, Healthy, Tungro
  final String? level; // keyakinan: tinggi | sedang | rendah
  final String? advice; // rekomendasi Plant Health Model
  final String? phmStatus; // terindikasi | sehat | waspada | tidak_pasti
  final int? conf; // skor keyakinan Plant Health Model 0..100 (ERD Skor_Keyakinan)
  final List<Detection> detections; // kotak deteksi YOLO (koordinat 0..1)
  // ---- PHM v5 (kontrak data bagian 6) ----
  final String? term; // indikasi | dugaan | tampak sehat | belum dapat dipastikan
  final String? risk; // rendah | sedang | tinggi | tidak_dapat_dinilai
  final String? cropPhase; // vegetatif | reproduktif | pemasakan | lewat_umur | tidak_diketahui
  final int? hst;
  final String? variety;
  final String? sensorFreshness; // terkini | terlambat | usang | tidak_valid | tidak_tersedia
  final Map<String, String>? sensorQuality; // temp/hum/ph/soil -> ok | tidak_tersedia | di_luar_rentang | macet
  final Map<String, double>? sensorValues; // hanya nilai yang dipakai/terbaca (tanpa angka bawaan)
  const ScanResult(this.health, this.maturity, this.pest, this.note,
      {this.spot = 90, this.title, this.label, this.level, this.advice, this.phmStatus, this.conf, this.detections = const [],
      this.term, this.risk, this.cropPhase, this.hst, this.variety, this.sensorFreshness, this.sensorQuality, this.sensorValues});
  String get phase => maturity >= 85 ? tr('Pemasakan', 'Ripening') : (maturity >= 50 ? tr('Pengisian bulir', 'Grain filling') : tr('Vegetatif', 'Vegetative'));
  String get harvest => maturity >= 85
      ? tr('Panen ±7-10 hari', 'Harvest in ±7-10 days')
      : (maturity >= 50 ? tr('Panen ±3-4 minggu', 'Harvest in ±3-4 weeks') : tr('Panen >1 bulan', 'Harvest in >1 month'));
  String get headline =>
      title ?? (maturity >= 85 ? tr('Menjelang panen', 'Nearing harvest') : (maturity >= 50 ? tr('Pengisian bulir', 'Grain filling') : tr('Masa pertumbuhan', 'Growth stage')));
}

/// Pembacaan sensor beserta waktu pembacaannya (FR-10, NFR-19).
typedef SensorReading = (SensorData data, DateTime time);

abstract class SensorService {
  Stream<SensorReading> watch();

  /// Status koneksi perangkat IoT (FR-42).
  Stream<bool> online();

  /// Riwayat pembacaan terakhir untuk grafik Monitoring (FR-11).
  Future<List<SensorReading>> history() async => [];

  /// Riwayat 24 jam terakhir untuk ringkasan PHM v5 (kosong = tidak tersedia).
  Future<List<SensorReading>> history24() async => [];
}

abstract class ScanService {
  /// [rgba] = sampel piksel frame kamera (4 byte/piksel). null = tanpa kamera (simulasi).
  /// Hanya dipakai untuk nilai kematangan; diagnosis penyakit berasal dari model YOLO/CNN (lib/ml/).
  ScanResult analyzeFrame(Uint8List? rgba);
}

abstract class ChatService {
  /// [history] = pesan sebelumnya di thread (true = pengguna), untuk konteks pertanyaan lanjutan.
  Future<String> ask(String q, ScanResult ctx, SensorData env, {List<(bool, String)> history = const []});
}

/// Data simulasi untuk versi web/pratinjau. Android memakai FirebaseSensorService (cloud.dart).
class MockSensorService extends SensorService {
  @override
  Stream<SensorReading> watch() async* {
    final r = math.Random();
    var d = const SensorData(28, 74, 6.4, 62);
    yield (d, DateTime.now());
    while (true) {
      await Future.delayed(const Duration(seconds: 3));
      double j(double v, double lo, double hi, double step) => (v + (r.nextDouble() - .5) * step).clamp(lo, hi).toDouble();
      d = SensorData(j(d.temp, 25, 31, 1), j(d.hum, 66, 82, 3), j(d.ph, 5.4, 7.1, .12), j(d.soil, 48, 70, 2.5));
      yield (d, DateTime.now());
    }
  }

  @override
  Stream<bool> online() => Stream.value(true);
}

/// Analisis warna per-frame on-device (bukan ML): rasio piksel kuning vs hijau => kematangan,
/// piksel gelap => indikasi bercak. Tanpa kamera -> hasil simulasi. Scan AR hanya memakai nilai kematangannya;
/// diagnosis penyakit dari model (lib/ml/).
class HeuristicScanService implements ScanService {
  final _r = math.Random();

  @override
  ScanResult analyzeFrame(Uint8List? rgba) {
    if (rgba == null) {
      final m = 88 + _r.nextInt(4);
      return ScanResult(87, m, false,
          tr('Bulir menguning merata (±$m%), malai merunduk. Tidak ada bercak penyakit.', 'Grains evenly yellowing (±$m%), panicles drooping. No disease spots.'),
          spot: 88);
    }
    var yellow = 0, green = 0, dark = 0, n = 0;
    for (var i = 0; i + 3 < rgba.length; i += 4) {
      final r = rgba[i], g = rgba[i + 1], b = rgba[i + 2];
      final mx = math.max(r, math.max(g, b)), mn = math.min(r, math.min(g, b));
      final v = mx / 255, d = mx - mn;
      if (v < .18) continue;
      n++;
      final s = d / mx;
      double h = 0;
      if (d > 0) {
        if (mx == r) {
          h = 60 * (((g - b) / d) % 6);
        } else if (mx == g) {
          h = 60 * ((b - r) / d + 2);
        } else {
          h = 60 * ((r - g) / d + 4);
        }
      }
      if (s > .25) {
        if (h >= 28 && h <= 65) {
          yellow++;
        } else if (h > 65 && h <= 170) {
          green++;
        } else if ((h < 28 || h >= 340) && v < .4) {
          dark++;
        }
      }
    }
    final mat = (yellow + green) == 0 ? 50 : cl(100 * yellow / (yellow + green), 0, 100);
    final dk = n == 0 ? 0.0 : dark / n;
    final pest = dk > .12;
    var note = mat >= 85
        ? tr('Bulir menguning merata (±$mat%), malai merunduk. Ujung daun mengering wajar.',
            'Grains evenly yellowing (±$mat%), panicles drooping. Leaf tips drying normally.')
        : mat >= 50
            ? tr('Sebagian bulir mulai menguning (±$mat%).', 'Some grains are starting to yellow (±$mat%).')
            : tr('Dominan hijau (±${100 - mat}%): tanaman masih fase pertumbuhan.', 'Mostly green (±${100 - mat}%): the plant is still in the growth phase.');
    note += pest
        ? tr(' Terdeteksi area gelap/bercak, periksa daun dan malai.', ' Dark areas/spots detected, check leaves and panicles.')
        : tr(' Tidak ada bercak penyakit.', ' No disease spots.');
    return ScanResult(cl(98 - dk * 250, 40, 99), mat, pest, note, spot: cl(100 - dk * 400, 0, 100));
  }
}

/// Plant Health Model (FR-22, FR-23): menggabungkan hasil visual CV dengan data lingkungan
/// yang tersedia. Sensor yang tidak terhubung tidak ikut dihitung.
class PlantHealthModel {
  static const _w = {'temp': 4, 'ph': 6, 'soil': 5};

  ScanResult assess(ScanResult visual, SensorData env, Set<String> available) {
    var health = visual.health;
    final issues = <String>[];
    for (final e in _w.entries) {
      if (!available.contains(e.key)) continue;
      final sp = specOf(e.key), v = env.of(e.key);
      if (!sp.ok(v)) {
        health -= e.value;
        issues.add(tr('${sp.label.toLowerCase()} ${v < sp.lo ? "di bawah" : "di atas"} ideal', '${sp.label.toLowerCase()} ${v < sp.lo ? "below" : "above"} ideal'));
      }
    }
    final envNote = available.isEmpty
        ? tr(' Data sensor tidak tersedia, penilaian hanya dari visual.', ' Sensor data unavailable, assessment is visual only.')
        : (issues.isEmpty
            ? tr(' Lingkungan (sensor) dalam batas ideal.', ' Environment (sensors) within ideal limits.')
            : tr(' Lingkungan: ${issues.join(", ")}.', ' Environment: ${issues.join(", ")}.'));
    return ScanResult(cl(health, 0, 100), visual.maturity, visual.pest, visual.note + envNote, spot: visual.spot);
  }
}

/// Versi lama (pencocokan kata kunci). Tidak dipakai lagi: Android & web memakai NlpChatService (lib/nlp/).
class MockChatService implements ChatService {
  @override
  Future<String> ask(String q, ScanResult ctx, SensorData env, {List<(bool, String)> history = const []}) async {
    await Future.delayed(const Duration(milliseconds: 900));
    final s = q.toLowerCase();
    String sensorLine(String key) {
      final sp = specOf(key), v = env.of(key);
      final val = key == 'ph' ? v.toStringAsFixed(1) : (key == 'temp' ? '${v.round()} °C' : '${v.round()}%');
      return '${sp.label} $val (${sp.ok(v) ? "ideal" : "di luar batas ideal ${sp.ideal}"})';
    }

    if (s.contains('panen')) {
      return ctx.maturity >= 85
          ? 'Perkiraan panen ±7–10 hari lagi. Bisa bergeser sesuai varietas dan cuaca.'
          : ctx.maturity >= 50
              ? 'Perkiraan panen ±3–4 minggu lagi, setelah pengisian bulir selesai.'
              : 'Tanaman belum memasuki fase pemasakan; panen masih lebih dari 1 bulan.';
    }
    if (s.contains('air') || s.contains('pengairan') || s.contains('lembap')) {
      final dry = env.soil < specOf('soil').lo;
      return '${sensorLine('soil')}. ${ctx.maturity >= 85 ? "Hentikan pengairan menjelang panen agar gabah kering merata." : (dry ? "Tanah mulai kering, tambah pengairan hingga genangan dangkal (±3–5 cm)." : "Jaga genangan dangkal (±3–5 cm) selama pengisian bulir.")}';
    }
    if (s.contains('ph') || s.contains('tanah') || s.contains('suhu') || s.contains('lingkungan') || s.contains('sensor')) {
      final low = env.ph < specOf('ph').lo;
      return 'Kondisi lingkungan saat ini:\n• ${sensorLine('temp')}\n• ${sensorLine('ph')}\n• ${sensorLine('soil')}\n${low ? "pH tanah asam: pertimbangkan pengapuran (dolomit) sesuai anjuran penyuluh." : "Pertahankan pemantauan rutin."}';
    }
    if (s.contains('hama') || s.contains('risiko')) {
      return ctx.pest
          ? 'Ada indikasi penyakit pada scan ini. Periksa daun dan batang, lalu scan ulang 2–3 hari lagi. Model mendeteksi gejala penyakit, bukan serangga hama.'
          : 'Tidak ada gejala penyakit pada scan terbaru. Model mendeteksi gejala penyakit, bukan serangga hama; tetap pantau lahan berkala.';
    }
    final head = ctx.pest ? 'Padi Anda perlu diperiksa lebih lanjut:' : 'Padi Anda dalam kondisi baik, dan fasenya wajar karena:';
    return '$head\n• Tanaman berada di fase ${ctx.phase.toLowerCase()} (kematangan ±${ctx.maturity}%).\n• ${ctx.note}\n• ${ctx.pest ? "Ada area gelap/bercak yang perlu dicek." : "Tidak ada gejala penyakit yang terdeteksi."}\n${ctx.harvest}. Perkiraan ini bisa bergeser sesuai varietas dan cuaca.\n\nCatatan: ini informasi pendukung, bukan pengganti pemeriksaan penyuluh/ahli pertanian.';
  }
}

SensorService sensorService = MockSensorService(); // diganti FirebaseSensorService di main.dart
final ScanService scanService = HeuristicScanService();
final PlantHealthModel plantHealthModel = PlantHealthModel();
ChatService chatService = MockChatService(); // diganti NlpChatService di main.dart

final ValueNotifier<SensorData> sensorNotifier = ValueNotifier(const SensorData(28, 74, 6.4, 62));

/// Ringkasan riwayat sensor 24 jam untuk PHM v5 (diperbarui berkala oleh startSensors di state.dart).
final ValueNotifier<EnvSummary?> envSummaryNotifier = ValueNotifier(null);

/// Waktu pembacaan sensor terakhir (FR-10). null = belum ada data.
final ValueNotifier<DateTime?> sensorTime = ValueNotifier(null);

/// Riwayat pembacaan sensor sesi ini untuk grafik Monitoring (FR-11).
final List<SensorReading> sensorLog = [];
