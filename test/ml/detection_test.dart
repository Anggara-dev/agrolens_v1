import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:agrolens_v1/ml/detection.dart';
import '_vectors.dart';

void main() {
  final v = loadVectors()['yolo_parse'] as Map<String, dynamic>;
  const labels = ['Blast', 'Blight', 'Brown Spot', 'Healthy', 'Tungro'];

  test('parseYoloEnd2End sama dengan referensi Python', () {
    final raw = Float32List.fromList(doubles(v['raw']));
    final got = parseYoloEnd2End(raw, labels, confThreshold: (v['conf_thr'] as num).toDouble());
    final exp = (v['expected'] as List).cast<Map<String, dynamic>>();
    expect(got.length, exp.length);
    for (var i = 0; i < exp.length; i++) {
      expect(got[i].label, exp[i]['label']);
      expect(got[i].conf, closeTo((exp[i]['conf'] as num).toDouble(), 1e-12));
      final b = doubles(exp[i]['box']);
      expect([got[i].x1, got[i].y1, got[i].x2, got[i].y2],
          [closeTo(b[0], 1e-12), closeTo(b[1], 1e-12), closeTo(b[2], 1e-12), closeTo(b[3], 1e-12)]);
    }
  });

  test('parseYoloEnd2End koordinat ternormalisasi (ekspor tflite v2) sama dengan referensi Python', () {
    final vn = loadVectors()['yolo_parse_norm'] as Map<String, dynamic>;
    final raw = Float32List.fromList(doubles(vn['raw']));
    final got = parseYoloEnd2End(raw, labels, confThreshold: (vn['conf_thr'] as num).toDouble(), normalized: true);
    final exp = (vn['expected'] as List).cast<Map<String, dynamic>>();
    expect(got.length, exp.length);
    for (var i = 0; i < exp.length; i++) {
      expect(got[i].label, exp[i]['label']);
      expect(got[i].conf, closeTo((exp[i]['conf'] as num).toDouble(), 1e-12));
      final b = doubles(exp[i]['box']);
      expect([got[i].x1, got[i].y1, got[i].x2, got[i].y2],
          [closeTo(b[0], 1e-12), closeTo(b[1], 1e-12), closeTo(b[2], 1e-12), closeTo(b[3], 1e-12)]);
    }
  });

  test('cnnProbsToYoloNames memetakan label CNN ke nama YOLO', () {
    final m = cnnProbsToYoloNames(
      Float32List.fromList([0.1, 0.2, 0.3, 0.15, 0.25]),
      const ['bacterial_leaf_blight', 'blast', 'brown_spot', 'normal', 'tungro'],
      const {
        'bacterial_leaf_blight': 'Blight',
        'blast': 'Blast',
        'brown_spot': 'Brown Spot',
        'normal': 'Healthy',
        'tungro': 'Tungro',
      },
    );
    expect(m['Brown Spot'], closeTo(0.3, 1e-6));
    expect(m['Healthy'], closeTo(0.15, 1e-6));
  });
}
