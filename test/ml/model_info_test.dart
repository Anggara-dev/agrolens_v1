import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../lib/ml/model_info.dart';

void main() {
  test('assets/models/model_info.json valid & sesuai io_spec', () {
    final info = ModelInfo.parse(File('assets/models/model_info.json').readAsStringSync());
    expect(info.yolo.inputSize, 416);
    expect(info.yolo.labels, ['Blast', 'Blight', 'Brown Spot', 'Healthy', 'Tungro']);
    expect(info.cnn.inputSize, 224);
    expect(info.cnn.labels.length, 5);
    expect(info.cnn.toYolo['normal'], 'Healthy');
    expect(RuntimeInfo.supportedDelegates, contains(info.runtime.delegate));
    expect(info.runtime.cnnEvery, greaterThanOrEqualTo(1));
  });

  test('runtime.delegate yang tidak dikenal ditolak', () {
    final bad = File('assets/models/model_info.json').readAsStringSync().replaceFirst('"delegate": "cpu"', '"delegate": "tpu"');
    expect(() => ModelInfo.parse(bad), throwsFormatException);
  });

  test('format model yang tidak didukung ditolak dengan pesan jelas', () {
    final bad = File('assets/models/model_info.json').readAsStringSync().replaceFirst('"NCHW"', '"NHWC"');
    expect(() => ModelInfo.parse(bad), throwsFormatException);
  });
}
