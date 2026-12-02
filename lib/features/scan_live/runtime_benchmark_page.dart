// Benchmark runtime TFLite di HP (Akun → Model AI; v4): membandingkan kecepatan & ketepatan beberapa konfigurasi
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
//  3. Tidak berjalan otomatis: pengguna menekan "Mulai Benchmark". XNNPACK, GPU & NNAPI (bisa crash native;
//     XNNPACK crash `__next_prime overflow` di Infinix X6833B) hanya diuji bila sakelar "Uji juga XNNPACK,
//     GPU & NNAPI" diaktifkan; pilihan ini disimpan agar
//     benchmark yang terputus dilanjutkan dengan pilihan yang sama.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../l10n.dart';
import '../../ml/detection.dart';
import '../../ml/frame_preprocess.dart';
import '../../ml/golden_compare.dart';
import '../../ml/model_info.dart';
import '../../ml/scan_worker.dart';
import '../../screens/common.dart';

class _Config {
  final String delegate;
  final int threads;
  const _Config(this.delegate, this.threads);
  String get name => delegate == 'gpu' || delegate == 'gpu_fp16' ? delegate : '$delegate · $threads thread';
  bool get risky => delegate != 'cpu'; // XNNPACK, NNAPI, GPU: bisa crash native di HP tertentu
  String get label => delegate == 'gpu' || delegate == 'gpu_fp16' ? delegate : '$delegate · $threads ${tr('thread', 'threads')}';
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
const _kRisky = 'agrolens_bench_risky'; // true = XNNPACK, GPU & NNAPI ikut diuji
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
  String _status = tr('Menyiapkan…', 'Preparing…');
  bool _done = false;
  bool _leaving = false;
  bool _started = false; // false = layar awal (tombol Mulai)
  bool _risky = false; // uji juga XNNPACK, GPU & NNAPI
  SharedPreferences? _prefs;
  final Map<String, Map<String, dynamic>> _saved = {};

  @override
  void initState() {
    super.initState();
    _resumeIfInterrupted();
  }

  /// Benchmark yang terputus (aplikasi tertutup / halaman ditutup) dilanjutkan otomatis dengan pilihan yang sama.
  Future<void> _resumeIfInterrupted() async {
    final p = _prefs = await SharedPreferences.getInstance();
    if (p.getString(_kResults) == null && p.getString(_kRunning) == null) return;
    _set(() {
      _risky = p.getBool(_kRisky) ?? false;
      _started = true;
    });
    await _run();
  }

  Future<void> _start() async {
    final p = _prefs ?? await SharedPreferences.getInstance();
    await p.setBool(_kRisky, _risky);
    _set(() => _started = true);
    await _run();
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
    await p.remove(_kRisky);
    _saved.clear();
    _set(() {
      _rows.clear();
      _done = false;
      _started = false;
      _status = tr('Menyiapkan…', 'Preparing…');
    });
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
        _status = tr('Gagal memuat model/golden: $e', 'Failed to load the models/golden data: $e');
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

    // ---- uji konfigurasi yang belum punya hasil (XNNPACK, GPU & NNAPI hanya bila dipilih)
    final todo = [for (final c in _configs) if (_risky || !c.risky) c];
    for (var k = 0; k < todo.length; k++) {
      if (_leaving) return;
      if (_saved.containsKey(todo[k].name)) continue;
      final row = _Row(todo[k]);
      _set(() {
        _rows.add(row);
        _status = tr('Menguji ${k + 1}/${todo.length}: ${row.cfg.label}…', 'Testing ${k + 1}/${todo.length}: ${row.cfg.label}…');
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
        row.error = tr('terlalu lama (> ${_kPerFrameTimeout.inSeconds} dtk per frame)', 'too slow (> ${_kPerFrameTimeout.inSeconds} s per frame)');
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
          ? tr('Tidak ada konfigurasi yang lulus semua sampel golden.', 'No configuration passed all golden samples.')
          : '${tr('Tercepat & tetap akurat', 'Fastest while still accurate')}: ${ok.first.cfg.label} '
              '(${tr('pra', 'pre')} ${ok.first.pre!.toStringAsFixed(0)} + YOLO ${ok.first.yolo!.toStringAsFixed(0)} + '
              'CNN ${ok.first.cnn!.toStringAsFixed(0)} ms).\n'
              '${tr('Tulis di', 'Write in')} model_info.json → "runtime": {"delegate": "${ok.first.cfg.delegate}", '
              '"threads": ${ok.first.cfg.threads}, "cnn_every": 2}';
      if (!_risky) _status += tr('\nXNNPACK, GPU & NNAPI tidak diuji.', '\nXNNPACK, GPU & NNAPI were not tested.');
    });
  }

  String _subtitle(_Row r) {
    if (r.crashed) {
      return tr('Membuat aplikasi tertutup pada percobaan sebelumnya (crash di driver/runtime HP) — dilewati. Jangan pakai konfigurasi ini.',
          'Closed the app on the previous attempt (crash in the phone driver/runtime) — skipped. Do not use this configuration.');
    }
    if (r.error != null) return '${tr('Tidak didukung', 'Not supported')}: ${r.error}';
    if (r.yolo == null) return tr('Berjalan…', 'Running…');
    return '${tr('pra', 'pre')} ${r.pre!.toStringAsFixed(0)} · YOLO ${r.yolo!.toStringAsFixed(0)} · '
        'CNN ${r.cnn!.toStringAsFixed(0)} ms · ${tr('cocok', 'match')} ${r.pass}/${r.total}';
  }

  @override
  Widget build(BuildContext context) {
    if (!_started) return _intro();
    return SubPage(
        title: tr('Benchmark Model AI', 'AI Model Benchmark'),
        children: [
          Card(
            margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: ListTile(
              leading: _done
                  ? const Icon(Icons.speed, color: Colors.green)
                  : const SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 3, color: kGreen)),
              title: SelectableText(_status),
              subtitle: Text(tr(
                  'Waktu = rata-rata per frame pada 10 sampel golden (setelah pemanasan). '
                      '"Cocok" = hasil sama dengan Colab. Bila aplikasi tertutup, buka lagi halaman ini: '
                      'konfigurasi penyebabnya otomatis dilewati dan pengujian dilanjutkan.',
                  'Time = average per frame over 10 golden samples (after warm-up). '
                      '"Match" = same result as Colab. If the app closes, open this page again: '
                      'the configuration that caused it is skipped automatically and testing continues.')),
            ),
          ),
          for (final r in _rows)
            Card(
              margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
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
                title: Text(r.cfg.label),
                subtitle: Text(_subtitle(r)),
              ),
            ),
          if (_done)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: OutlinedButton.icon(
                icon: const Icon(Icons.refresh),
                label: Text(tr('Ulangi benchmark dari awal', 'Restart the benchmark from scratch')),
                onPressed: _reset,
              ),
            ),
        ]);
  }

  /// Layar awal: penjelasan, pilihan XNNPACK/GPU/NNAPI, dan tombol Mulai.
  Widget _intro() => SubPage(title: tr('Benchmark Model AI', 'AI Model Benchmark'), children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Text(
            tr('Mengukur kecepatan model AI di HP ini untuk beberapa pengaturan prosesor, sekaligus memastikan hasilnya tetap sama dengan Colab. '
                    'Pengujian ±2–4 menit; biarkan layar tetap menyala.',
                'Measures the AI model speed on this phone for several processor settings, while checking that results stay the same as Colab. '
                    'Testing takes ±2–4 minutes; keep the screen on.'),
            style: const TextStyle(fontSize: 13, color: Colors.black54),
          ),
        ),
        Card(
          margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: SwitchListTile(
            value: _risky,
            activeThumbColor: kGreen,
            onChanged: (v) => setState(() => _risky = v),
            title: Text(tr('Uji juga XNNPACK, GPU & NNAPI', 'Also test XNNPACK, GPU & NNAPI')),
            subtitle: Text(tr(
                'Di sebagian HP (termasuk HP uji untuk XNNPACK), pengaturan ini bisa membuat aplikasi tertutup. Bila itu terjadi, buka lagi halaman ini: '
                    'pengaturan penyebabnya ditandai, dilewati, dan pengujian dilanjutkan.',
                'On some phones (including the test phone for XNNPACK) these settings can close the app. If that happens, open this page again: '
                    'the setting that caused it is marked, skipped, and testing continues.')),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: kGreen, minimumSize: const Size.fromHeight(48)),
            icon: const Icon(Icons.play_arrow),
            label: Text(tr('Mulai Benchmark', 'Start Benchmark')),
            onPressed: _start,
          ),
        ),
      ]);
}
