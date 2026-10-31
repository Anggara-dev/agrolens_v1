// Benchmark runtime TFLite di HP (v4): membandingkan kecepatan & ketepatan beberapa konfigurasi
// (thread CPU, XNNPack, NNAPI, GPU) memakai 10 sampel golden dari Colab.
// Hasil terbaik ditulis manual ke assets/models/model_info.json -> "runtime".
//
// Perbaikan v4 (aplikasi tertutup saat benchmark):
//  1. Worker ditutup dengan `await close()`: interpreter & delegate (memori native) dilepas dulu
//     sebelum isolate dimatikan dan sebelum konfigurasi berikutnya dibuat. Dulu memori native
//     dari setiap konfigurasi bocor dan menumpuk.
//  2. Penanda crash: sebelum tiap konfigurasi diuji, namanya disimpan di SharedPreferences.
//     Bila driver GPU/NNAPI HP membuat aplikasi tertutup (crash native, tidak bisa ditangkap
//     try/catch), saat halaman dibuka lagi konfigurasi itu ditandai "membuat aplikasi tertutup",
//     dilewati, dan benchmark melanjutkan konfigurasi sisanya. Hasil yang sudah selesai tidak hilang.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

// Urutan dari yang paling aman. NNAPI & GPU paling akhir: driver HP tertentu bisa crash native.
const _configs = [
  _Config('cpu', 1),
  _Config('cpu', 2),
  _Config('cpu', 4),
  _Config('cpu', 6),
  _Config('xnnpack', 2),
  _Config('xnnpack', 4),
  _Config('nnapi', 4),
  _Config('gpu', 4),
  _Config('gpu_fp16', 4),
];

const _kRunning = 'agrolens_bench_running'; // konfigurasi yang sedang diuji (penanda crash)
const _kResults = 'agrolens_bench_results'; // hasil konfigurasi yang sudah selesai (JSON)
const _kModel = 'agrolens_bench_model'; // versi model saat hasil dibuat
const _kPerFrameTimeout = Duration(seconds: 30);

class _Row {
  final _Config cfg;
  double? pre, yolo, cnn;
  int pass = 0, total = 0;
  String? error;
  bool crashed = false;
  _Row(this.cfg);
  double? get infer => (yolo == null || cnn == null) ? null : yolo! + cnn!;

  Map<String, dynamic> toJson() =>
      {'pre': pre, 'yolo': yolo, 'cnn': cnn, 'pass': pass, 'total': total, 'error': error, 'crashed': crashed};

  static _Row fromJson(_Config cfg, Map<String, dynamic> j) => _Row(cfg)
    ..pre = (j['pre'] as num?)?.toDouble()
    ..yolo = (j['yolo'] as num?)?.toDouble()
    ..cnn = (j['cnn'] as num?)?.toDouble()
    ..pass = (j['pass'] as num?)?.toInt() ?? 0
    ..total = (j['total'] as num?)?.toInt() ?? 0
    ..error = j['error'] as String?
    ..crashed = j['crashed'] == true;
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
  bool _leaving = false;
  SharedPreferences? _prefs;
  final Map<String, Map<String, dynamic>> _saved = {};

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

  Future<void> _save(_Row r) async {
    _saved[r.cfg.name] = r.toJson();
    await _prefs?.setString(_kResults, jsonEncode(_saved));
  }

  Future<void> _reset() async {
    final p = _prefs ?? await SharedPreferences.getInstance();
    await p.remove(_kResults);
    await p.remove(_kRunning);
    await p.remove(_kModel);
    _saved.clear();
    _set(() {
      _rows.clear();
      _done = false;
      _status = 'Menyiapkan…';
    });
    await _run();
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
      _set(() {
        _status = 'Gagal memuat model/golden: $e';
        _done = true;
      });
      return;
    }

    // ---- pulihkan hasil sebelumnya & deteksi crash pada pembukaan sebelumnya
    final p = _prefs = await SharedPreferences.getInstance();
    final modelKey = '${info.yolo.version}|${info.cnn.version}';
    if (p.getString(_kModel) != modelKey) {
      await p.remove(_kResults);
      await p.remove(_kRunning);
      await p.setString(_kModel, modelKey);
    }
    _saved.clear();
    try {
      final raw = p.getString(_kResults);
      if (raw != null) {
        (jsonDecode(raw) as Map<String, dynamic>).forEach((k, v) => _saved[k] = (v as Map).cast<String, dynamic>());
      }
    } catch (_) {
      _saved.clear();
    }
    final crashedName = p.getString(_kRunning);
    if (crashedName != null) {
      for (final cfg in _configs) {
        if (cfg.name == crashedName) {
          await _save(_Row(cfg)..crashed = true);
        }
      }
      await p.remove(_kRunning);
    }
    for (final cfg in _configs) {
      final j = _saved[cfg.name];
      if (j != null) _rows.add(_Row.fromJson(cfg, j));
    }
    _set(() {});

    // ---- uji konfigurasi yang belum punya hasil
    for (var k = 0; k < _configs.length; k++) {
      if (_leaving) return;
      if (_saved.containsKey(_configs[k].name)) continue;
      final row = _Row(_configs[k]);
      _set(() {
        _rows.add(row);
        _status = 'Menguji ${k + 1}/${_configs.length}: ${row.cfg.name}…';
      });
      // Penanda ditulis & diberi jeda agar sudah tersimpan di disk sebelum delegate dibuat.
      await p.setString(_kRunning, row.cfg.name);
      await Future<void>.delayed(const Duration(milliseconds: 400));
      ScanWorker? w;
      try {
        w = await ScanWorker.start(
            info: info, yoloModel: yBytes, cnnModel: cBytes, delegate: row.cfg.delegate, threads: row.cfg.threads);
        // pemanasan (delegate GPU/NNAPI butuh kompilasi di panggilan pertama)
        for (var i = 0; i < 2 && i < samples.length; i++) {
          await w.process(FrameInput.fromRgb(samples[i].$2)).timeout(_kPerFrameTimeout * 2);
        }
        final pre = <double>[], yo = <double>[], cn = <double>[];
        for (final (exp, img) in samples) {
          if (_leaving) break;
          final out = await w.process(FrameInput.fromRgb(img), debugChecksum: true).timeout(_kPerFrameTimeout);
          pre.add(out.preprocessMs);
          yo.add(out.yoloMs);
          cn.add(out.cnnMs);
          final dets = parseYoloEnd2End(out.yoloRaw, info.yolo.labels,
              confThreshold: info.yolo.confThreshold,
              inputSize: info.yolo.inputSize,
              normalized: info.yolo.normalizedBoxes);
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
        if (pre.isNotEmpty) {
          double mean(List<double> v) => v.reduce((a, b) => a + b) / v.length;
          row.pre = mean(pre);
          row.yolo = mean(yo);
          row.cnn = mean(cn);
        }
      } on TimeoutException {
        row.error = 'terlalu lama (> ${_kPerFrameTimeout.inSeconds} dtk per frame)';
      } catch (e) {
        row.error = e.toString();
      } finally {
        // Tunggu interpreter & delegate benar-benar dilepas sebelum konfigurasi berikutnya.
        await w?.close();
      }
      if (_leaving) {
        await p.remove(_kRunning); // dibatalkan karena halaman ditutup (bukan crash): hasil parsial dibuang
        return;
      }
      await _save(row);
      await p.remove(_kRunning);
      _set(() {});
    }

    final ok = _rows.where((r) => r.error == null && !r.crashed && r.infer != null && r.pass == r.total).toList()
      ..sort((a, b) => (a.pre! + a.infer!).compareTo(b.pre! + b.infer!));
    _set(() {
      _done = true;
      _status = ok.isEmpty
          ? 'Tidak ada konfigurasi yang lulus semua sampel golden.'
          : 'Tercepat & tetap akurat: ${ok.first.cfg.name} '
              '(pra ${ok.first.pre!.toStringAsFixed(0)} + YOLO ${ok.first.yolo!.toStringAsFixed(0)} + '
              'CNN ${ok.first.cnn!.toStringAsFixed(0)} ms).\n'
              'Tulis di model_info.json → "runtime": {"delegate": "${ok.first.cfg.delegate}", '
              '"threads": ${ok.first.cfg.threads}, "cnn_every": 2}';
    });
  }

  String _subtitle(_Row r) {
    if (r.crashed) {
      return 'Membuat aplikasi tertutup pada percobaan sebelumnya (crash di driver/runtime HP) — dilewati. '
          'Jangan pakai konfigurasi ini.';
    }
    if (r.error != null) return 'Tidak didukung: ${r.error}';
    if (r.yolo == null) return 'Berjalan…';
    return 'pra ${r.pre!.toStringAsFixed(0)} · YOLO ${r.yolo!.toStringAsFixed(0)} · '
        'CNN ${r.cnn!.toStringAsFixed(0)} ms · cocok ${r.pass}/${r.total}';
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
                  '"Cocok" = hasil sama dengan Colab. Bila aplikasi tertutup, buka lagi halaman ini: '
                  'konfigurasi penyebabnya otomatis dilewati dan pengujian dilanjutkan.'),
            ),
          ),
          for (final r in _rows)
            Card(
              child: ListTile(
                dense: true,
                leading: Icon(
                  r.crashed
                      ? Icons.dangerous
                      : r.error != null
                          ? Icons.block
                          : (r.total > 0 && r.pass == r.total ? Icons.check_circle : Icons.warning_amber),
                  color: r.crashed
                      ? Colors.red
                      : r.error != null
                          ? Colors.grey
                          : (r.pass == r.total ? Colors.green : Colors.orange),
                ),
                title: Text(r.cfg.name),
                subtitle: Text(_subtitle(r)),
              ),
            ),
          if (_done)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: OutlinedButton.icon(
                icon: const Icon(Icons.refresh),
                label: const Text('Ulangi benchmark dari awal'),
                onPressed: _reset,
              ),
            ),
        ],
      ),
    );
  }
}
