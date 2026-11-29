// Jembatan antara modul ML (lib/ml, lib/features/scan_live) dan aplikasi AgroLens (data.dart, state.dart).
import 'dart:typed_data';

import '../../l10n.dart';
import '../../data.dart' show envLog, sensorNotifier, sensorTime;
import '../../ml/detection.dart';
import '../../ml/plant_health_model.dart';
import '../../ml/sensor_reading.dart';
import '../../ml/sensor_validation.dart';
import '../../state.dart' show app;

/// Data sensor saat ini + riwayat 24 jam untuk validasi sensor. null bila belum ada data sensor aktif.
EnvSnapshot? currentEnv({DateTime? now}) {
  final t = sensorTime.value;
  final av = app.availableSensors;
  if (t == null || av.isEmpty) return null;
  final d = sensorNotifier.value;
  final temp = av.contains('temp'), hum = av.contains('hum');
  return EnvSnapshot(
    temp: temp ? d.temp : null,
    hum: hum ? d.hum : null,
    ph: av.contains('ph') ? d.ph : null,
    soil: av.contains('soil') ? d.soil : null,
    time: t,
    stale: (now ?? DateTime.now()).difference(t) > const PlantHealthConfig().sensorMaxAge,
    history: [for (final (x, at) in envLog) EnvReading(at, temp ? x.temp : null, hum ? x.hum : null)],
  );
}

/// Validasi sensor untuk hasil Plant Health Model. [yellowPct] = % piksel kuning dari analisis warna.
/// Penyakit lain yang juga terdeteksi kamera (bukti per kelas h.fused) ikut divalidasi.
SensorValidation sensorCheckFor(PlantHealthResult h, int yellowPct) => validateWithAlternatives(
      label: h.label,
      status: h.status,
      yellowPct: yellowPct,
      env: currentEnv(),
      evidence: h.fused,
      dap: app.land?.daysSincePlanting(DateTime.now()),
    );

/// Data sensor IoT milik aplikasi (Firebase) -> format input Plant Health Model.
/// Hanya sensor yang aktif & pernah mengirim data yang ikut dinilai (app.availableSensors).
class AppSensorSource implements SensorSource {
  const AppSensorSource();

  @override
  SensorReading? latest() {
    final t = sensorTime.value;
    final av = app.availableSensors;
    if (t == null || av.isEmpty) return null;
    final d = sensorNotifier.value;
    return SensorReading(
      temperatureC: av.contains('temp') ? d.temp : null,
      soilPh: av.contains('ph') ? d.ph : null,
      soilMoisturePct: av.contains('soil') ? d.soil : null,
      timestamp: t,
    );
  }
}

/// Gambar frame saat hasil Scan tervalidasi (orientasi tampilan).
class ScanThumb {
  final Uint8List png;
  final int width, height;
  const ScanThumb(this.png, this.width, this.height);
}

/// Gambar riwayat per waktu rekaman (ms). Disimpan di memori selama aplikasi berjalan;
/// teks hasil & kotak deteksi tetap tersimpan permanen di ScanRecord.
final Map<int, ScanThumb> scanThumbs = {};

/// Skor kesehatan untuk tampilan (0..100) = 100 − keyakinan penyakit tertinggi (fusi YOLO+CNN).
int healthScoreOf(PlantHealthResult h) {
  var m = 0.0;
  for (final n in kDiseases) {
    final v = h.fused[n] ?? 0;
    if (v > m) m = v;
  }
  return (100 * (1 - m)).round().clamp(0, 100);
}

/// Perkiraan kasar % area bebas bercak = 100 − luas total kotak penyakit (relatif terhadap frame).
int spotFreeOf(List<Detection> dets) {
  var a = 0.0;
  for (final d in dets) {
    if (d.label != 'Healthy') a += d.width * d.height;
  }
  return (100 - 100 * a).round().clamp(0, 100);
}

/// Nama pendek untuk panel statistik Scan (mengikuti bahasa aktif).
Map<String, String> get kNamaPendek => isEn
    ? const {'Blast': 'BLAST', 'Blight': 'BLIGHT', 'Brown Spot': 'BROWN\nSPOT', 'Tungro': 'TUNGRO'}
    : const {'Blast': 'BLAS', 'Blight': 'HAWAR', 'Brown Spot': 'BERCAK', 'Tungro': 'TUNGRO'};
