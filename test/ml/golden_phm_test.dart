// Keputusan penyakit pada 10 sampel golden (keluaran model referensi Colab) lewat alur Scan yang sebenarnya:
// perapian kotak -> gerbang objek padi -> PHM.
import 'dart:convert';
import 'dart:io';

import 'package:agrolens_v1/ml/detection.dart';
import 'package:agrolens_v1/ml/frame_preprocess.dart';
import 'package:agrolens_v1/ml/plant_health_model.dart';
import 'package:agrolens_v1/ml/rice_gate.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const expected = {
    '00_yolo_Blast': ('K1', 'Blast'),
    '01_yolo_Blight': ('K1', 'Blight'),
    '02_yolo_Brown_Spot': ('K1', 'Brown Spot'),
    '03_yolo_Tungro': ('K6', null), // kelemahan model: tanpa kotak, CNN Blast 0,62 (salah) -> tidak dipaksakan
    '04_yolo_Healthy': ('K4', 'Healthy'),
    '05_cnn_bacterial_leaf_blight': ('K5', 'Blight'),
    '06_cnn_blast': ('K5', 'Blast'),
    '07_cnn_brown_spot': ('K5', 'Brown Spot'),
    '08_cnn_normal': ('K7', null), // kotak Tungro palsu ditahan CNN sehat
    '09_cnn_tungro': ('K5', 'Tungro'),
  };
  final samples = (jsonDecode(File('assets/golden/golden.json').readAsStringSync()) as Map)['samples'] as List;
  const cnnLabels = ['Blight', 'Blast', 'Brown Spot', 'Healthy', 'Tungro']; // urutan model_info.json -> to_yolo

  test('jumlah sampel', () => expect(samples.length, expected.length));

  for (final s in samples) {
    test('${s['name']}', () {
      final img = RgbImage(s['width'] as int, s['height'] as int, File(s['asset'] as String).readAsBytesSync());
      final grid = plantGrid(areaResizeRgb(img, 416, 416, rotation: 0), 416);
      final raw = [
        for (final d in s['yolo_dets'] as List)
          Detection(d['label'] as String, (d['conf'] as num).toDouble(), (d['box'][0] as num).toDouble(), (d['box'][1] as num).toDouble(),
              (d['box'][2] as num).toDouble(), (d['box'][3] as num).toDouble()),
      ];
      final dets = riceDetections(refineDetections(raw), grid);
      expect(dets.length, refineDetections(raw).length, reason: 'gerbang padi tidak boleh membuang gejala');
      final cnn = {for (var i = 0; i < 5; i++) cnnLabels[i]: ((s['cnn_probs'] as List)[i] as num).toDouble()};
      final h = evaluatePlantHealth(dets, cnn, null, DateTime(2026, 12), plantCoverage: plantCoverageOf(grid));
      expect((h.caseId, h.label), expected[s['name']]);
    });
  }
}
