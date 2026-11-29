import 'package:flutter_test/flutter_test.dart';

import 'package:agrolens_v1/ml/detection.dart';
import 'package:agrolens_v1/ml/plant_health_model.dart';
import 'package:agrolens_v1/ml/sensor_reading.dart';
import '_vectors.dart';

DateTime _t(num s) => DateTime.fromMillisecondsSinceEpoch((s * 1000).round());

void main() {
  final cases = (loadVectors()['plant_health'] as List).cast<Map<String, dynamic>>();
  for (final c in cases) {
    test('Plant Health Model: ${c['name']}', () {
      final dets = (c['dets'] as List).cast<Map<String, dynamic>>().map((d) {
        final b = doubles(d['box']);
        return Detection(d['label'] as String, (d['conf'] as num).toDouble(), b[0], b[1], b[2], b[3]);
      }).toList();
      final cnn = c['cnn'] == null
          ? null
          : (c['cnn'] as Map<String, dynamic>).map((k, v) => MapEntry(k, (v as num).toDouble()));
      final s = c['sensor'] as Map<String, dynamic>?;
      final sensor = s == null
          ? null
          : SensorReading(
              temperatureC: (s['temperature_c'] as num?)?.toDouble(),
              soilPh: (s['soil_ph'] as num?)?.toDouble(),
              soilMoisturePct: (s['soil_moisture_pct'] as num?)?.toDouble(),
              timestamp: _t(s['timestamp_s'] as num),
            );
      final r = evaluatePlantHealth(dets, cnn, sensor, _t(c['now_s'] as num));
      final e = c['expected'] as Map<String, dynamic>;
      expect(r.status, e['status']);
      expect(r.label, e['label']);
      expect(r.score, closeTo((e['score'] as num).toDouble(), 1e-6));
      expect(r.level, e['level']);
      expect(r.modelsAgree, e['models_agree']);
      expect(r.cnnTop, e['cnn_top']);
      expect(r.lesionCount, e['lesion_count']);
      expect(r.lesionLevel, e['lesion_level']);
      expect(r.envState, e['env_state']);
      expect(r.envRisk, e['env_risk']);
      expect(r.envNotes, (e['env_notes'] as List).cast<String>());
      expect(r.visualNotes, (e['visual_notes'] as List).cast<String>());
      expect(r.scene, e['scene']);
      // teks untuk pengguna tidak boleh kosong
      final d = describeHealth(r);
      expect(d.title, isNotEmpty);
      expect(d.recommendations, isNotEmpty);
    });
  }

  test('FR-32: data sensor lama tetap dinilai dan diberi keterangan waktu', () {
    final dets = [Detection('Brown Spot', 0.9, 0.2, 0.2, 0.3, 0.3)];
    final read = DateTime(2026, 11, 2, 8, 5);
    final sensor = SensorReading(soilPh: 5.0, soilMoisturePct: 60, timestamp: read);
    final r = evaluatePlantHealth(dets, null, sensor, read.add(const Duration(hours: 2)));
    expect(r.envState, 'kedaluwarsa');
    expect(r.envRisk, 'perhatian');
    expect(r.envNotes, containsAll(['sensor_kedaluwarsa', 'ph_rendah']));
    expect(describeHealth(r).notes.join(' '), contains('dibaca 08.05, 2/11'));
  });
}
