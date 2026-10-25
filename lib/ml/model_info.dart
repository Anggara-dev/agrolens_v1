// Membaca assets/models/model_info.json (NFR-17: model dapat diganti & versinya tercatat).
// Ganti model = ganti file .tflite + perbarui JSON ini, tanpa mengubah UI.
import 'dart:convert';

class YoloInfo {
  final String asset;
  final String version;
  final int inputSize;
  final double confThreshold;
  final List<String> labels;

  const YoloInfo({
    required this.asset,
    required this.version,
    required this.inputSize,
    required this.confThreshold,
    required this.labels,
  });
}

class CnnInfo {
  final String asset;
  final String version;
  final int inputSize;
  final List<String> labels;
  final Map<String, String> toYolo;

  const CnnInfo({
    required this.asset,
    required this.version,
    required this.inputSize,
    required this.labels,
    required this.toYolo,
  });
}

class ModelInfo {
  final YoloInfo yolo;
  final CnnInfo cnn;

  const ModelInfo(this.yolo, this.cnn);

  static const String assetPath = 'assets/models/model_info.json';

  /// Parse isi JSON. Melempar [FormatException] bila format model tidak didukung kode ini.
  factory ModelInfo.parse(String jsonText) {
    final m = jsonDecode(jsonText) as Map<String, dynamic>;
    final y = m['yolo'] as Map<String, dynamic>;
    final c = m['cnn'] as Map<String, dynamic>;
    _expect(y['layout'] == 'NCHW', 'yolo.layout harus NCHW (sesuai io_spec.json)');
    _expect(y['normalize'] == 'div255', 'yolo.normalize harus div255');
    _expect(y['output'] == 'end2end_xyxy_pixel', 'yolo.output harus end2end_xyxy_pixel');
    _expect(c['layout'] == 'NHWC', 'cnn.layout harus NHWC');
    _expect(c['normalize'] == 'none_0_255', 'cnn.normalize harus none_0_255');
    final cnnLabels = List<String>.from(c['labels'] as List);
    final toYolo = Map<String, String>.from(c['to_yolo'] as Map);
    for (final l in cnnLabels) {
      _expect(toYolo.containsKey(l), 'cnn.to_yolo tidak punya padanan untuk "$l"');
    }
    return ModelInfo(
      YoloInfo(
        asset: y['asset'] as String,
        version: y['version'] as String,
        inputSize: y['input_size'] as int,
        confThreshold: (y['conf_threshold'] as num).toDouble(),
        labels: List<String>.from(y['labels'] as List),
      ),
      CnnInfo(
        asset: c['asset'] as String,
        version: c['version'] as String,
        inputSize: c['input_size'] as int,
        labels: cnnLabels,
        toYolo: toYolo,
      ),
    );
  }

  static void _expect(bool ok, String msg) {
    if (!ok) throw FormatException('model_info.json: $msg');
  }
}
