// Membaca assets/models/model_info.json (NFR-17: model dapat diganti & versinya tercatat).
// Ganti model = ganti file .tflite + perbarui JSON ini, tanpa mengubah UI.
import 'dart:convert';

class YoloInfo {
  final String asset;
  final String version;
  final int inputSize;
  final double confThreshold;
  final List<String> labels;

  /// 'NCHW' [1,3,S,S] (ekspor litert, v1) atau 'NHWC' [1,S,S,3] (ekspor tflite, v2 — tanpa transpose, lebih cepat).
  final String layout;

  /// true bila koordinat output sudah 0..1 (ekspor tflite); false = piksel input (ekspor litert).
  final bool normalizedBoxes;

  const YoloInfo({
    required this.asset,
    required this.version,
    required this.inputSize,
    required this.confThreshold,
    required this.labels,
    this.layout = 'NCHW',
    this.normalizedBoxes = false,
  });

  bool get nhwc => layout == 'NHWC';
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

/// Konfigurasi runtime TFLite (v3). Pilih nilai terbaik dari halaman Benchmark.
class RuntimeInfo {
  static const supportedDelegates = ['cpu', 'xnnpack', 'gpu', 'gpu_fp16', 'nnapi'];
  final String delegate;
  final int threads;
  final int cnnEvery; // CNN dijalankan tiap N frame (1 = setiap frame)

  const RuntimeInfo({this.delegate = 'cpu', this.threads = 4, this.cnnEvery = 1});
}

class ModelInfo {
  final YoloInfo yolo;
  final CnnInfo cnn;
  final RuntimeInfo runtime;

  const ModelInfo(this.yolo, this.cnn, [this.runtime = const RuntimeInfo()]);

  static const String assetPath = 'assets/models/model_info.json';

  /// Parse isi JSON. Melempar [FormatException] bila format model tidak didukung kode ini.
  factory ModelInfo.parse(String jsonText) {
    final m = jsonDecode(jsonText) as Map<String, dynamic>;
    final y = m['yolo'] as Map<String, dynamic>;
    final c = m['cnn'] as Map<String, dynamic>;
    _expect(y['layout'] == 'NCHW' || y['layout'] == 'NHWC', 'yolo.layout harus NCHW atau NHWC (sesuai io_spec.json)');
    _expect(y['normalize'] == 'div255', 'yolo.normalize harus div255');
    _expect(y['output'] == 'end2end_xyxy_pixel' || y['output'] == 'end2end_xyxy_norm',
        'yolo.output harus end2end_xyxy_pixel atau end2end_xyxy_norm');
    _expect(c['layout'] == 'NHWC', 'cnn.layout harus NHWC');
    _expect(c['normalize'] == 'none_0_255', 'cnn.normalize harus none_0_255');
    final cnnLabels = List<String>.from(c['labels'] as List);
    final toYolo = Map<String, String>.from(c['to_yolo'] as Map);
    for (final l in cnnLabels) {
      _expect(toYolo.containsKey(l), 'cnn.to_yolo tidak punya padanan untuk "$l"');
    }
    final r = (m['runtime'] as Map<String, dynamic>?) ?? const <String, dynamic>{};
    final runtime = RuntimeInfo(
      delegate: (r['delegate'] as String?) ?? 'cpu',
      threads: (r['threads'] as num?)?.toInt() ?? 4,
      cnnEvery: (r['cnn_every'] as num?)?.toInt() ?? 1,
    );
    _expect(RuntimeInfo.supportedDelegates.contains(runtime.delegate),
        'runtime.delegate harus salah satu dari ${RuntimeInfo.supportedDelegates}');
    _expect(runtime.threads >= 1 && runtime.threads <= 8, 'runtime.threads harus 1..8');
    _expect(runtime.cnnEvery >= 1, 'runtime.cnn_every minimal 1');
    return ModelInfo(
      YoloInfo(
        asset: y['asset'] as String,
        version: y['version'] as String,
        inputSize: y['input_size'] as int,
        confThreshold: (y['conf_threshold'] as num).toDouble(),
        labels: List<String>.from(y['labels'] as List),
        layout: y['layout'] as String,
        normalizedBoxes: y['output'] == 'end2end_xyxy_norm',
      ),
      CnnInfo(
        asset: c['asset'] as String,
        version: c['version'] as String,
        inputSize: c['input_size'] as int,
        labels: cnnLabels,
        toYolo: toYolo,
      ),
      runtime,
    );
  }

  static void _expect(bool ok, String msg) {
    if (!ok) throw FormatException('model_info.json: $msg');
  }
}
