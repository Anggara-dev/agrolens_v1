// Jembatan antara modul ML (lib/ml, lib/features/scan_live) dan aplikasi AgroLens (data.dart, state.dart).
import 'dart:typed_data';

import '../../data.dart' show sensorNotifier, sensorTime, envSummaryNotifier, ScanResult;
import '../../ml/crop_context.dart';
import '../../ml/detection.dart';
import '../../ml/plant_health_model.dart';
import '../../ml/sensor_reading.dart';
import '../../state.dart' show app;

/// Data sensor IoT milik aplikasi (Firebase) -> format input Plant Health Model v5.
/// Hanya sensor yang aktif & benar-benar dikirim perangkat yang ikut dinilai; ringkasan riwayat 24 jam
/// diambil dari [envSummaryNotifier].
class AppSensorSource implements SensorSource {
  const AppSensorSource();

  @override
  SensorReading? latest() {
    final t = sensorTime.value;
    final av = app.availableSensors;
    if (t == null || av.isEmpty) return null;
    final d = sensorNotifier.value;
    bool on(String k) => av.contains(k) && d.has(k);
    return SensorReading(
      temperatureC: on('temp') ? d.temp : null,
      airHumidityPct: on('hum') ? d.hum : null,
      soilPh: on('ph') ? d.ph : null,
      soilMoisturePct: on('soil') ? d.soil : null,
      timestamp: t,
      history: envSummaryNotifier.value,
    );
  }
}

/// Konteks tanaman dari lahan aktif (varietas, tanggal tanam, cara tanam).
class AppCropSource implements CropSource {
  const AppCropSource();

  @override
  CropContext current(DateTime now) => app.cropContext(now);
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

/// Hasil PHM v5 -> ScanResult aplikasi (Scan AR native & Unity), termasuk field v5 untuk Riwayat.
ScanResult scanResultOf(PlantHealthResult h, List<Detection> dets, {required int maturity}) {
  final d = describeHealth(h);
  return ScanResult(
    healthScoreOf(h),
    maturity,
    h.term == 'indikasi' || h.term == 'dugaan',
    [if (d.subtitle.isNotEmpty) '${d.subtitle}.', ...d.notes].join(' '),
    conf: (h.score * 100).round().clamp(0, 100),
    spot: spotFreeOf(dets),
    title: d.title,
    label: h.label,
    level: h.level,
    advice: d.recommendations.join(' '),
    phmStatus: h.status,
    detections: dets,
    term: h.term,
    risk: h.risk,
    cropPhase: h.crop.phase,
    hst: h.crop.hst,
    variety: h.crop.variety,
    sensorFreshness: h.freshness,
    sensorQuality: {for (final e in h.fields.entries) e.key: e.value.quality},
    sensorValues: {
      for (final e in h.fields.entries)
        if (e.value.value != null) e.key: e.value.value!,
    },
  );
}
