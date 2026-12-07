import 'package:flutter_test/flutter_test.dart';

import 'package:agrolens_v1/features/scan_live/scan_session.dart' show validationScore;
import 'package:agrolens_v1/ml/detection.dart';
import 'package:agrolens_v1/ml/plant_health_model.dart';
import 'package:agrolens_v1/ml/scan_validator.dart';
import '_vectors.dart';

void main() {
  final cases = (loadVectors()['validator'] as List).cast<Map<String, dynamic>>();
  for (final c in cases) {
    test('ScanValidator: ${c['name']}', () {
      final v = ScanValidator();
      final got = <ValidationEvent>[];
      for (final step in (c['seq'] as List).cast<List>()) {
        final ev = v.add((step[0] as num).toInt(), step[1] as String, step[2] as String?, (step[3] as num).toDouble());
        if (ev != null) got.add(ev);
      }
      final exp = (c['expected'] as List).cast<Map<String, dynamic>>();
      expect(got.length, exp.length);
      for (var i = 0; i < exp.length; i++) {
        expect(got[i].key, exp[i]['key']);
        expect(got[i].startMs, exp[i]['start_ms']);
        expect(got[i].validatedMs, exp[i]['validated_ms']);
        expect(got[i].frames, exp[i]['frames']);
        expect(got[i].meanScore, closeTo((exp[i]['mean_score'] as num).toDouble(), 1e-6));
      }
    });
  }

  test('indikasi <-> dugaan penyakit yang sama tetap dianggap stabil', () {
    final v = ScanValidator();
    ValidationEvent? ev;
    for (var i = 0; i < 10 && ev == null; i++) {
      ev = v.add(i * 333, i.isEven ? 'terindikasi' : 'waspada', 'Blast', 0.7);
    }
    expect(ev?.key, endsWith(':Blast'));
  });

  test('event hanya dipicu frame yang sesuai hasil stabil', () {
    final v = ScanValidator(stableMs: 1500);
    final fired = <String>[];
    for (var i = 0; i < 9; i++) {
      final label = i == 5 || i == 6 ? 'Tungro' : 'Blast'; // gangguan sesaat
      final ev = v.add(i * 300, 'waspada', label, 0.7);
      if (ev != null) fired.add('${ev.key}/$label');
    }
    for (final f in fired) {
      expect(f, 'waspada:Blast/Blast');
    }
  });

  test('setiap penyakit tervalidasi pada kombinasi skor yang didukung kedua model', () {
    for (final d in kDiseases) {
      // (skor YOLO atau 0 = tanpa kotak, skor CNN kelas yang sama)
      // CNN saja (tanpa kotak / kotak < 0,35): Blas, Bercak Cokelat, dan HDB perlu CNN >= 0,95; Tungro >= 0,85.
      final cnnOnly = d == 'Tungro' ? 0.92 : 0.99;
      for (final (y, c) in [(0.0, cnnOnly), (0.28, cnnOnly), (0.32, 0.99), (0.38, 0.75), (0.42, 0.92), (0.48, 0.95), (0.65, 0.95), (0.70, 0.75), (0.85, 0.6)]) {
        final v = ScanValidator();
        PlantHealthResult? got;
        for (var i = 0; i < 24 && got == null; i++) {
          final n = [0.0, 0.04, -0.04, 0.02, -0.02][i % 5]; // derau antar-frame
          final yy = y == 0 ? 0.0 : y + n, cc = (c - n).clamp(0.0, 0.999).toDouble();
          final cnn = {for (final k in kYoloLabels) k: k == d ? cc : (1 - cc) / 4};
          final h = evaluatePlantHealth([if (yy >= 0.25) Detection(d, yy, 0.2, 0.2, 0.4, 0.4)], cnn, null, DateTime(2026), plantCoverage: 0.8);
          if (v.add(i * 333, h.status, h.label, validationScore(h, cnn)) != null) got = h;
        }
        expect(got?.label, d, reason: 'YOLO $y, CNN $c');
      }
    }
  });
}
