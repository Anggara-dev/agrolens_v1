import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:agrolens_v1/ml/model_info.dart';

void main() {
  test('assets/models/model_info.json valid & sesuai io_spec', () {
    final info = ModelInfo.parse(File('assets/models/model_info.json').readAsStringSync());
    expect(info.yolo.inputSize, greaterThan(0));
    expect(['NCHW', 'NHWC'], contains(info.yolo.layout));
    expect(info.yolo.labels, ['Blast', 'Blight', 'Brown Spot', 'Healthy', 'Tungro']);
    expect(info.cnn.inputSize, 224);
    expect(info.cnn.labels.length, 5);
    expect(info.cnn.toYolo['normal'], 'Healthy');
    expect(RuntimeInfo.supportedDelegates, contains(info.runtime.delegate));
    expect(info.runtime.cnnEvery, greaterThanOrEqualTo(1));
  });

  test('berkas model di model_info.json ada dan ikut dibundel pubspec.yaml', () {
    final info = ModelInfo.parse(File('assets/models/model_info.json').readAsStringSync());
    final assets = File('pubspec.yaml').readAsLinesSync().map((l) => l.split('#').first.trim()).where((l) => l.startsWith('- assets/')).map((l) => l.substring(2).trim());
    for (final path in [info.yolo.asset, info.cnn.asset]) {
      expect(File(path).existsSync(), isTrue, reason: '$path tidak ditemukan');
      expect(assets.any((a) => a == path || (a.endsWith('/') && path.startsWith(a))), isTrue, reason: '$path belum didaftarkan di pubspec.yaml');
    }
  });

  test('runtime.delegate yang tidak dikenal ditolak', () {
    // Ganti nilai delegate APA PUN yang sedang dipakai (cpu, gpu_fp16, ...) dengan nilai tak dikenal.
    final src = File('assets/models/model_info.json').readAsStringSync();
    final delegate = RegExp(r'"delegate":\s*"[^"]*"');
    expect(delegate.hasMatch(src), isTrue);
    final bad = src.replaceFirst(delegate, '"delegate": "tpu"');
    expect(() => ModelInfo.parse(bad), throwsFormatException);
  });

  test('format model yang tidak didukung ditolak dengan pesan jelas', () {
    final src = File('assets/models/model_info.json').readAsStringSync();
    final yoloLayout = RegExp(r'"layout":\s*"(NCHW|NHWC)"').firstMatch(src)!.group(0)!;
    expect(() => ModelInfo.parse(src.replaceFirst(yoloLayout, '"layout": "CHWN"')), throwsFormatException);
    expect(() => ModelInfo.parse(src.replaceFirst('"end2end_xyxy_', '"anchors_')), throwsFormatException);
  });

  test('model v2 (ekspor tflite: NHWC + koordinat 0..1) didukung', () {
    final src = File('assets/models/model_info.json').readAsStringSync();
    final yoloLayout = RegExp(r'"layout":\s*"(NCHW|NHWC)"').firstMatch(src)!.group(0)!;
    final v2 = src
        .replaceFirst(yoloLayout, '"layout": "NHWC"')
        .replaceFirst(RegExp(r'"end2end_xyxy_(pixel|norm)"'), '"end2end_xyxy_norm"');
    final info = ModelInfo.parse(v2);
    expect(info.yolo.nhwc, isTrue);
    expect(info.yolo.normalizedBoxes, isTrue);
  });
}
