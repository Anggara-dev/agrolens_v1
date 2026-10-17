// Sumber data dipisah lewat interface agar mudah diganti dari MOCK ke backend/IoT/ML asli.
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';

int cl(num v, int lo, int hi) => v < lo ? lo : (v > hi ? hi : v.toInt());

/// temp (°C), hum (% udara), ph, soil (% kelembapan tanah)
class SensorData {
  final double temp, hum, ph, soil;
  const SensorData(this.temp, this.hum, this.ph, this.soil);
  double of(String key) => switch (key) { 'temp' => temp, 'hum' => hum, 'ph' => ph, _ => soil };
}

/// Batas ideal tiap sensor (dipakai gauge Monitor, ringkasan Utama, dan notifikasi).
class Spec {
  final String key, label, ideal;
  final double lo, hi, min, max;
  const Spec(this.key, this.label, this.ideal, this.lo, this.hi, this.min, this.max);
  bool ok(double v) => v >= lo && v <= hi;
  double frac(double v) => ((v - min) / (max - min)).clamp(0.0, 1.0).toDouble();
}

const sensorSpecs = [
  Spec('temp', 'Suhu udara', '24–32 °C', 24, 32, 15, 40),
  Spec('ph', 'pH tanah', '5,5–7,0', 5.5, 7.0, 4, 9),
  Spec('soil', 'Kelembapan tanah', '50–80 %', 50, 80, 0, 100),
  Spec('hum', 'Kelembapan udara', '60–90 %', 60, 90, 0, 100),
];

class ScanResult {
  final int health, maturity, spot; // spot = % area bebas bercak
  final bool pest;
  final String note;
  const ScanResult(this.health, this.maturity, this.pest, this.note, {this.spot = 90});
  String get phase => maturity >= 85 ? 'Pemasakan' : (maturity >= 50 ? 'Pengisian bulir' : 'Vegetatif');
  String get harvest => maturity >= 85 ? 'Panen ±7-10 hari' : (maturity >= 50 ? 'Panen ±3-4 minggu' : 'Panen >1 bulan');
  String get headline => maturity >= 85 ? 'Menjelang panen' : (maturity >= 50 ? 'Pengisian bulir' : 'Masa pertumbuhan');
}

abstract class SensorService {
  Stream<SensorData> watch(); // TODO: ganti dengan MQTT / REST / Firebase dari perangkat IoT
}

abstract class ScanService {
  Future<ScanResult> analyze(Uint8List? photo); // TODO: ganti dengan model TFLite / API CV
}

abstract class ChatService {
  Future<String> ask(String q, ScanResult ctx); // TODO: ganti dengan API LLM (via backend)
}

class MockSensorService implements SensorService {
  @override
  Stream<SensorData> watch() async* {
    final r = math.Random();
    var d = const SensorData(28, 74, 6.4, 62);
    yield d;
    while (true) {
      await Future.delayed(const Duration(seconds: 3));
      double j(double v, double lo, double hi, double step) => (v + (r.nextDouble() - .5) * step).clamp(lo, hi).toDouble();
      d = SensorData(j(d.temp, 25, 31, 1), j(d.hum, 66, 82, 3), j(d.ph, 5.4, 7.1, .12), j(d.soil, 48, 70, 2.5));
      yield d;
    }
  }
}

/// Analisis warna on-device (bukan ML): rasio piksel kuning vs hijau => kematangan,
/// piksel gelap => indikasi bercak/hama. Tanpa foto -> hasil simulasi.
class HeuristicScanService implements ScanService {
  @override
  Future<ScanResult> analyze(Uint8List? photo) async {
    await Future.delayed(const Duration(seconds: 3));
    if (photo != null) {
      try {
        return await _fromPhoto(photo);
      } catch (_) {}
    }
    return const ScanResult(87, 90, false, 'Bulir menguning merata (±90%), malai merunduk.', spot: 88);
  }

  Future<ScanResult> _fromPhoto(Uint8List photo) async {
    final codec = await ui.instantiateImageCodec(photo, targetWidth: 96);
    final frame = await codec.getNextFrame();
    final bd = await frame.image.toByteData(format: ui.ImageByteFormat.rawRgba);
    final px = bd!.buffer.asUint8List();
    var yellow = 0, green = 0, dark = 0, n = 0;
    for (var i = 0; i + 3 < px.length; i += 4) {
      final r = px[i], g = px[i + 1], b = px[i + 2];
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
        ? 'Bulir menguning merata (±$mat%), malai merunduk. Ujung daun mengering wajar.'
        : mat >= 50
            ? 'Sebagian bulir mulai menguning (±$mat%).'
            : 'Dominan hijau (±${100 - mat}%): tanaman masih fase pertumbuhan.';
    note += pest ? ' Terdeteksi area gelap/bercak, periksa daun dan malai.' : ' Tidak ada bercak penyakit.';
    return ScanResult(cl(98 - dk * 250, 40, 99), mat, pest, note, spot: cl(100 - dk * 400, 0, 100));
  }
}

class MockChatService implements ChatService {
  @override
  Future<String> ask(String q, ScanResult ctx) async {
    await Future.delayed(const Duration(milliseconds: 900));
    final s = q.toLowerCase();
    if (s.contains('panen')) {
      return ctx.maturity >= 85
          ? 'Perkiraan panen ±7–10 hari lagi. Bisa bergeser sesuai varietas dan cuaca.'
          : ctx.maturity >= 50
              ? 'Perkiraan panen ±3–4 minggu lagi, setelah pengisian bulir selesai.'
              : 'Tanaman belum memasuki fase pemasakan; panen masih lebih dari 1 bulan.';
    }
    if (s.contains('air') || s.contains('pengairan')) {
      return ctx.maturity >= 85
          ? 'Hentikan pengairan menjelang panen agar gabah kering merata.'
          : 'Jaga genangan dangkal (±3–5 cm) selama pengisian bulir, jangan sampai kekeringan.';
    }
    if (s.contains('hama') || s.contains('risiko')) {
      return ctx.pest
          ? 'Ada indikasi bercak/hama pada scan ini. Periksa batang dan daun, lalu scan ulang 2–3 hari lagi.'
          : 'Tidak ada hama terdeteksi pada scan terbaru. Tetap pantau berkala.';
    }
    final head = ctx.pest ? 'Padi Anda perlu diperiksa lebih lanjut:' : 'Padi Anda dalam kondisi baik, dan fasenya wajar karena:';
    return '$head\n• Tanaman berada di fase ${ctx.phase.toLowerCase()} (kematangan ±${ctx.maturity}%).\n• ${ctx.note}\n• ${ctx.pest ? "Ada area gelap/bercak yang perlu dicek." : "Tidak ada bercak penyakit atau hama yang terdeteksi."}\n${ctx.harvest}. Perkiraan ini bisa bergeser sesuai varietas dan cuaca.';
  }
}

final SensorService sensorService = MockSensorService();
final ScanService scanService = HeuristicScanService();
final ChatService chatService = MockChatService();

final ValueNotifier<SensorData> sensorNotifier = ValueNotifier(const SensorData(28, 74, 6.4, 62));
