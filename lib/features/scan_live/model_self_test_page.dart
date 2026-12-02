// Uji Model (Akun → Model AI): gambar golden dari Colab -> pra-proses Dart -> TFLite di HP ->
// dibandingkan dengan output TFLite di Colab (assets/golden/golden.json, dibuat notebook 04).
// Membuktikan model yang dibundel (model_info.json) berjalan sama persis di HP seperti di Colab.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../l10n.dart';
import '../../ml/detection.dart';
import '../../ml/frame_preprocess.dart';
import '../../ml/golden_compare.dart';
import '../../ml/model_info.dart';
import '../../ml/scan_worker.dart';
import '../../screens/common.dart';

class ModelSelfTestPage extends StatefulWidget {
  const ModelSelfTestPage({super.key});

  @override
  State<ModelSelfTestPage> createState() => _ModelSelfTestPageState();
}

class _ModelSelfTestPageState extends State<ModelSelfTestPage> {
  final List<GoldenCheck> _checks = [];
  final List<double> _latency = [];
  final List<double> _pre = [], _yolo = [], _cnn = [];
  String _status = tr('Menyiapkan…', 'Preparing…');
  bool _done = false;
  bool _leaving = false;

  @override
  void initState() {
    super.initState();
    _run();
  }

  @override
  void dispose() {
    _leaving = true;
    super.dispose();
  }

  void _set(VoidCallback f) {
    if (mounted) setState(f);
  }

  Future<void> _run() async {
    ScanWorker? worker;
    try {
      final info = ModelInfo.parse(await rootBundle.loadString(ModelInfo.assetPath));
      final golden = jsonDecode(await rootBundle.loadString('assets/golden/golden.json')) as Map<String, dynamic>;
      final y = await rootBundle.load(info.yolo.asset);
      final c = await rootBundle.load(info.cnn.asset);
      worker = await ScanWorker.start(
        info: info,
        yoloModel: y.buffer.asUint8List(y.offsetInBytes, y.lengthInBytes),
        cnnModel: c.buffer.asUint8List(c.offsetInBytes, c.lengthInBytes),
      );
      final samples = (golden['samples'] as List).cast<Map<String, dynamic>>();
      for (var i = 0; i < samples.length; i++) {
        if (_leaving) return; // halaman ditutup: hentikan pengujian
        final s = samples[i];
        _set(() => _status = tr('Menguji ${i + 1}/${samples.length}: ${s['name']}', 'Testing ${i + 1}/${samples.length}: ${s['name']}'));
        final raw = await rootBundle.load(s['asset'] as String);
        final img = RgbImage(s['width'] as int, s['height'] as int,
            raw.buffer.asUint8List(raw.offsetInBytes, raw.lengthInBytes));
        final out = await worker.process(FrameInput.fromRgb(img), debugChecksum: true);
        _latency.add(out.totalMs);
        _pre.add(out.preprocessMs);
        _yolo.add(out.yoloMs);
        _cnn.add(out.cnnMs);
        final dets = parseYoloEnd2End(out.yoloRaw, info.yolo.labels,
            confThreshold: info.yolo.confThreshold, inputSize: info.yolo.inputSize, normalized: info.yolo.normalizedBoxes);
        _checks.add(compareGolden(
          name: s['name'] as String,
          expected: s,
          yoloChecksum: out.yoloChecksum!,
          cnnChecksum: out.cnnChecksum!,
          detections: dets,
          cnnProbs: out.cnnProbs!,
        ));
      }
      final lulus = _checks.where((c) => c.pass).length;
      String avg(List<double> v) => v.isEmpty ? '-' : (v.reduce((a, b) => a + b) / v.length).toStringAsFixed(0);
      _set(() {
        _status = tr(
            '$lulus/${_checks.length} sampel LULUS · rata-rata ${avg(_latency)} ms/frame '
                '(pra-proses ${avg(_pre)} · YOLO ${avg(_yolo)} · CNN ${avg(_cnn)} ms) · ${info.yolo.version}, ${info.cnn.version}',
            '$lulus/${_checks.length} samples PASSED · average ${avg(_latency)} ms/frame '
                '(preprocessing ${avg(_pre)} · YOLO ${avg(_yolo)} · CNN ${avg(_cnn)} ms) · ${info.yolo.version}, ${info.cnn.version}');
        _done = true;
      });
    } catch (e) {
      _set(() {
        _status = tr('Uji gagal dijalankan: $e', 'The test could not run: $e');
        _done = true;
      });
    } finally {
      worker?.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final allPass = _done && _checks.isNotEmpty && _checks.every((c) => c.pass);
    return SubPage(
      title: tr('Uji Model AI', 'AI Model Test'),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Text(
            tr('10 gambar contoh diproses model di HP ini, lalu hasilnya dibandingkan dengan hasil model yang sama di Colab. '
                    'Lulus berarti model berjalan benar di HP.',
                'Ten sample images are processed by the models on this phone and compared with the same models in Colab. '
                    'Passing means the models run correctly on the phone.'),
            style: const TextStyle(fontSize: 13, color: Colors.black54),
          ),
        ),
        Card(
          margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          color: !_done ? null : (allPass ? Colors.green.shade50 : Colors.red.shade50),
          child: ListTile(
            leading: !_done
                ? const SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 3, color: kGreen))
                : Icon(allPass ? Icons.check_circle : Icons.error, color: allPass ? Colors.green : Colors.red),
            title: Text(_status),
          ),
        ),
        for (final c in _checks)
          Card(
            margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: ListTile(
              leading: Icon(c.pass ? Icons.check : Icons.close, color: c.pass ? Colors.green : Colors.red),
              title: Text(c.name),
              subtitle: Text(c.messages.join('\n')),
            ),
          ),
      ],
    );
  }
}
