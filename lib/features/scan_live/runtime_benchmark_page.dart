// Benchmark runtime TFLite di HP (v3): membandingkan kecepatan & ketepatan beberapa konfigurasi
// (thread CPU, XNNPack, GPU, NNAPI) memakai 10 sampel golden dari Colab.
// Hasil terbaik ditulis manual ke assets/models/model_info.json -> "runtime".
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../ml/detection.dart';
import '../../ml/frame_preprocess.dart';
import '../../ml/golden_compare.dart';
import '../../ml/model_info.dart';
import '../../ml/scan_worker.dart';

class _Config {
  final String delegate;
  final int threads;
  const _Config(this.delegate, this.threads);
  String get name => delegate == 'gpu' || delegate == 'gpu_fp16' ? delegate : '$delegate · $threads thread';
}

// GPU diuji paling akhir: bila driver GPU HP bermasalah, aplikasi bisa tertutup di tahap itu.
const _configs = [
  _Config('cpu', 1),
  _Config('cpu', 2),
  _Config('cpu', 4),
  _Config('xnnpack', 2),
  _Config('xnnpack', 4),
  _Config('nnapi', 4),
  _Config('gpu', 4),
  _Config('gpu_fp16', 4),
];

class _Row {
  final _Config cfg;
  double? pre, yolo, cnn;
  int pass = 0, total = 0;
  String? error;
  _Row(this.cfg);
  double? get infer => (yolo == null || cnn == null) ? null : yolo! + cnn!;
}

class RuntimeBenchmarkPage extends StatefulWidget {
  const RuntimeBenchmarkPage({super.key});

  @override
  State<RuntimeBenchmarkPage> createState() => _RuntimeBenchmarkPageState();
}

class _RuntimeBenchmarkPageState extends State<RuntimeBenchmarkPage> {
  final List<_Row> _rows = [];
  String _status = 'Menyiapkan…';
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _run();
  }

  Future<void> _run() async {
    late final ModelInfo info;
    late final Uint8List yBytes, cBytes;
    final samples = <(Map<String, dynamic>, RgbImage)>[];
    try {
      info = ModelInfo.parse(await rootBundle.loadString(ModelInfo.assetPath));
      final y = await rootBundle.load(info.yolo.asset);
      final c = await rootBundle.load(info.cnn.asset);
      yBytes = y.buffer.asUint8List(y.offsetInBytes, y.lengthInBytes);
      cBytes = c.buffer.asUint8List(c.offsetInBytes, c.lengthInBytes);
      final golden = jsonDecode(await rootBundle.loadString('assets/golden/golden.json')) as Map<String, dynamic>;
      for (final s in (golden['samples'] as List).cast<Map<String, dynamic>>()) {
        final raw = await rootBundle.load(s['asset'] as String);
        samples.add((s, RgbImage(s['width'] as int, s['height'] as int,
            raw.buffer.asUint8List(raw.offsetInBytes, raw.lengthInBytes))));
      }
    } catch (e) {
      setState(() {
        _status = 'Gagal memuat model/golden: $e';
        _done = true;
      });
      return;
    }

    for (var k = 0; k < _configs.length; k++) {
      final row = _Row(_configs[k]);
      setState(() {
        _rows.add(row);
        _status = 'Menguji ${k + 1}/${_configs.length}: ${row.cfg.name}…';
      });
      ScanWorker? w;
      try {
        w = await ScanWorker.start(
            info: info, yoloModel: yBytes, cnnModel: cBytes, delegate: row.cfg.delegate, threads: row.cfg.threads);
        // pemanasan (delegate GPU/NNAPI butuh kompilasi di panggilan pertama)
        for (var i = 0; i < 2 && i < samples.length; i++) {
          await w.process(FrameInput.fromRgb(samples[i].$2));
        }
        final pre = <double>[], yo = <double>[], cn = <double>[];
        for (final (exp, img) in samples) {
          final out = await w.process(FrameInput.fromRgb(img), debugChecksum: true);
          pre.add(out.preprocessMs);
          yo.add(out.yoloMs);
          cn.add(out.cnnMs);
          final dets = parseYoloEnd2End(out.yoloRaw, info.yolo.labels,
              confThreshold: info.yolo.confThreshold, inputSize: info.yolo.inputSize, normalized: info.yolo.normalizedBoxes);
          final chk = compareGolden(
            name: exp['name'] as String,
            expected: exp,
            yoloChecksum: out.yoloChecksum!,
            cnnChecksum: out.cnnChecksum!,
            detections: dets,
            cnnProbs: out.cnnProbs!,
          );
          row.total++;
          if (chk.pass) row.pass++;
        }
        double mean(List<double> v) => v.reduce((a, b) => a + b) / v.length;
        row.pre = mean(pre);
        row.yolo = mean(yo);
        row.cnn = mean(cn);
      } catch (e) {
        row.error = e.toString();
      } finally {
        w?.dispose();
      }
      if (!mounted) return;
      setState(() {});
    }

    final ok = _rows.where((r) => r.error == null && r.infer != null && r.pass == r.total).toList()
      ..sort((a, b) => a.infer!.compareTo(b.infer!));
    setState(() {
      _done = true;
      _status = ok.isEmpty
          ? 'Tidak ada konfigurasi yang lulus semua sampel golden.'
          : 'Tercepat & tetap akurat: ${ok.first.cfg.name} '
              '(YOLO ${ok.first.yolo!.toStringAsFixed(0)} + CNN ${ok.first.cnn!.toStringAsFixed(0)} ms).\n'
              'Tulis di model_info.json → "runtime": {"delegate": "${ok.first.cfg.delegate}", '
              '"threads": ${ok.first.cfg.threads}, "cnn_every": 2}';
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Benchmark runtime')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: ListTile(
              leading: _done ? const Icon(Icons.speed, color: Colors.green) : const CircularProgressIndicator(),
              title: SelectableText(_status),
              subtitle: const Text('Waktu = rata-rata per frame pada 10 sampel golden (setelah pemanasan). '
                  '"Cocok" = hasil sama dengan Colab.'),
            ),
          ),
          for (final r in _rows)
            Card(
              child: ListTile(
                dense: true,
                leading: Icon(
                  r.error != null
                      ? Icons.block
                      : (r.total > 0 && r.pass == r.total ? Icons.check_circle : Icons.warning_amber),
                  color: r.error != null ? Colors.grey : (r.pass == r.total ? Colors.green : Colors.orange),
                ),
                title: Text(r.cfg.name),
                subtitle: Text(r.error != null
                    ? 'Tidak didukung: ${r.error}'
                    : r.yolo == null
                        ? 'Berjalan…'
                        : 'pra ${r.pre!.toStringAsFixed(0)} · YOLO ${r.yolo!.toStringAsFixed(0)} · '
                            'CNN ${r.cnn!.toStringAsFixed(0)} ms · cocok ${r.pass}/${r.total}'),
              ),
            ),
        ],
      ),
    );
  }
}
