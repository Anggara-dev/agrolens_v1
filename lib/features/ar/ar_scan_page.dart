// Scan AR (ARCore) — SRS FR-33..FR-36.
// Kamera dipegang ARCore (Kotlin). Gambar kamera dianalisis model yang sama dengan Scan AR Unity
// (YOLO + CNN + Plant Health Model). Setelah hasil stabil ±1,5 detik, label ditempel ke Anchor ARCore
// di tanaman, sehingga tetap berada di tanaman walau HP digeser (FR-35).
// AR hanya media visualisasi; diagnosis tetap dari Computer Vision (FR-36).
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../l10n.dart';
import '../../data.dart' show scanService;
import '../../ml/detection.dart';
import '../../ml/frame_input.dart';
import '../../ml/frame_preprocess.dart';
import '../../ml/plant_health_model.dart';
import '../../ml/scan_validator.dart';

import '../../state.dart' show app;
import '../scan_live/app_bridge.dart';
import '../scan_live/detection_painter.dart';
import '../scan_live/scan_session.dart';
import 'ar_channel.dart';
import 'phm_diagnosis_card.dart';

enum _Phase { checking, needsInstall, unsupported, noPermission, running }

/// Label hasil yang menempel pada satu Anchor.
class _ArLabel {
  final String title, status;
  final double score;
  final Color color;
  final String method; // cara Anchor dipasang: depth | plane | point | instant
  final PlantHealthResult? diag; // diagnosis PHM milik label ini (dibuka lewat "Tekan untuk detailnya")
  const _ArLabel(this.title, this.status, this.score, this.color, this.method, {this.diag});
}

class ArScanPage extends StatefulWidget {
  const ArScanPage({super.key});
  @override
  State<ArScanPage> createState() => _ArScanPageState();
}

class _ArScanPageState extends State<ArScanPage> with WidgetsBindingObserver {
  // CNN dijalankan tiap 3 frame (hasilnya dipakai ulang maks. 2 detik), agar frame lebih cepat di mode AR.
  // Mode AR memakai CPU biasa (TFLite bawaan), BUKAN GPU maupun delegate XNNPack. Uji HP Infinix X6833B:
  // - GPU: saat ARCore memakai GPU untuk kamera, delegate GPU TFLite macet sampai batas 15 detik
  //   ("gpu_fp16 tidak siap dalam 15 detik");
  // - XNNPack eksplisit: aplikasi tertutup (SIGSEGV di TfLiteXNNPackDelegateCreateWithThreadpool, logcat 10/11).
  // CPU biasa terbukti stabil (YOLO ±520 ms). Halaman pengembang (benchmark) tetap bisa menguji GPU.
  final ScanSession _ml = ScanSession(
      sensors: const AppSensorSource(), crops: const AppCropSource(), delegateOverride: 'cpu', threadsOverride: 4, cnnEveryOverride: 3);

  /// Diagnosis PHM terakhir yang TERVALIDASI (dipakai Info teknis). Detail diagnosis TIDAK dibuka otomatis:
  /// pengguna mengetuk label AR -> tombol "Tekan untuk detailnya" -> panel detail.
  PlantHealthResult? _diag;
  String? _selectedId; // label AR yang sedang dipilih (null = tidak ada)
  bool _detailOpen = false; // panel detail diagnosis terbuka
  PlantHealthResult? _detailDiag; // diagnosis yang sedang ditampilkan di panel detail
  bool _techOpen = false; // info teknis ditampilkan
  StreamSubscription<Map<Object?, Object?>>? _sub;
  _Phase _phase = _Phase.checking;
  String? _error;

  // status ARCore
  String _tracking = '', _trackReason = 'NONE';
  bool? _depth;

  // label & anchor
  final ValueNotifier<ArAnchorFrame?> _anchors = ValueNotifier(null);
  final Map<String, _ArLabel> _labels = {};
  int _nextId = 1;
  bool _placing = false;
  bool _glass = false; // gaya kartu label: false = putih, true = transparan
  bool _leaving = false; // sedang melepas kamera ARCore sebelum pindah halaman
  String? _placeInfo;

  // Simpan ke Riwayat. Validasi di Mode AR berulang terus selama HP diarahkan ke tanaman yang sama, jadi
  // satu label (tanaman) hanya disimpan lagi bila hasilnya berubah atau sudah lewat [_resaveMs].
  static const _resaveMs = 60000;
  final Map<String, (String?, int)> _saved = {}; // id label (atau '-') -> (kelas, waktu simpan ms)
  int _savedCount = 0;

  // Pemilihan mesin model. Di mode AR, GPU dan CPU dipakai bersama ARCore, sehingga mesin tercepat tanpa ARCore
  // belum tentu tercepat di sini. Bila mesin pertama lambat, beberapa mesin diukur bergantian (YOLO, median
  // [_tuneFrames] frame), lalu yang tercepat dipakai dan disimpan untuk pembukaan berikutnya.
  static const _prefKey = 'ar_engine_cpu'; // mis. 'cpu:4' (kunci baru: nilai lama berisi gpu/xnnpack diabaikan)
  static const _tuneFrames = 4;
  static const _goodYoloMs = 250.0; // mesin pertama di bawah ini langsung dipakai
  static const List<(String, int?)> _candidates = [('cpu', 4), ('cpu', 2), ('cpu', 1)]; // hanya CPU biasa (lihat _ml)
  final List<double> _yoloSamples = [];
  final Map<String, double> _measured = {}; // kunci mesin -> median YOLO (ms)
  final List<(String, int?)> _queue = [];
  InferenceOutput? _seenOut;
  bool _tuned = false;
  int _skip = 2; // frame pemanasan yang tidak dihitung
  String? _engineNote;

  // kotak deteksi langsung (piksel tampilan native)
  List<(Rect, Detection)> _boxes = const [];
  bool _mapping = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    _ml.onValidated = _onValidated;
    _ml.addListener(_onMl);
    unawaited(_startModel());
    _check();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _sub?.cancel();
    _ml.removeListener(_onMl);
    _ml.dispose();
    _anchors.dispose();
    SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    // Kembali dari Play Store / pengaturan izin: periksa ulang.
    if (s == AppLifecycleState.resumed && (_phase == _Phase.needsInstall || _phase == _Phase.noPermission)) _check();
  }

  // ------------------------------------------------------------------ persiapan ARCore

  Future<void> _check() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      setState(() => _phase = _Phase.unsupported);
      return;
    }
    var a = await ArChannel.availability();
    for (var i = 0; a == 'checking' && i < 15; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 200));
      a = await ArChannel.availability();
    }
    if (!mounted) return;
    switch (a) {
      case 'installed':
        await _ensurePermission();
      case 'needs_install':
        setState(() => _phase = _Phase.needsInstall);
      default:
        setState(() => _phase = _Phase.unsupported);
    }
  }

  Future<void> _install() async {
    final ok = await ArChannel.requestInstall();
    if (ok) await _check(); // bila belum, _check dipanggil lagi saat aplikasi aktif kembali
  }

  Future<void> _ensurePermission() async {
    final ok = await ArChannel.cameraPermission();
    if (!mounted) return;
    if (!ok) {
      setState(() => _phase = _Phase.noPermission);
      return;
    }
    _sub ??= ArChannel.events().listen(_onEvent);
    setState(() => _phase = _Phase.running);
  }

  // ------------------------------------------------------------------ event dari ARCore

  void _onEvent(Map<Object?, Object?> e) {
    switch (e['type']) {
      case 'frame':
        _onFrame(e);
      case 'anchors':
        _anchors.value = ArAnchorFrame.parse(e);
      case 'tracking':
        setState(() {
          _tracking = e['state'] as String? ?? '';
          _trackReason = e['reason'] as String? ?? 'NONE';
        });
      case 'session':
        setState(() => _depth = e['depth'] == true);
      case 'error':
        setState(() {
          _error = e['message'] as String?;
          if (e['code'] == 'permission') _phase = _Phase.noPermission;
        });
    }
  }

  /// Gambar kamera ARCore (YUV_420_888) -> model yang sama dengan Scan AR Unity.
  Future<void> _onFrame(Map<Object?, Object?> e) async {
    if (!_ml.ready || _ml.busy) {
      unawaited(ArChannel.ackFrame());
      return;
    }
    final f = YuvFrame(
      width: e['w'] as int,
      height: e['h'] as int,
      y: e['y'] as Uint8List,
      u: e['u'] as Uint8List,
      v: e['v'] as Uint8List,
      yRowStride: e['yRow'] as int,
      uvRowStride: e['uvRow'] as int,
      uvPixelStride: e['uvPix'] as int,
    );
    try {
      await _ml.submit(FrameInput.fromYuv(f, rotation: e['rot'] as int));
    } finally {
      unawaited(ArChannel.ackFrame());
    }
  }

  /// Setelah tiap inferensi: petakan kotak deteksi ke layar (oleh ARCore, karena rasio gambar CPU ≠ layar).
  Future<void> _onMl() async {
    if (!mounted) return;
    final out = _ml.lastOutput;
    if (out != null && !identical(out, _seenOut)) {
      _seenOut = out;
      _autoTune(out);
    }
    setState(() {}); // progres validasi & teks deteksi
    if (_mapping || _phase != _Phase.running) return;
    final dets = _ml.detections.where((d) => !isSceneBox(d)).toList();
    if (dets.isEmpty) {
      if (_boxes.isNotEmpty) setState(() => _boxes = const []);
      return;
    }
    _mapping = true;
    try {
      final rects = await ArChannel.mapBoxes([
        for (final d in dets) [d.x1, d.y1, d.x2, d.y2],
      ]);
      if (!mounted) return;
      setState(
        () => _boxes = [
          for (var i = 0; i < rects.length && i < dets.length; i++)
            if (rects[i] != null) (rects[i]!, dets[i]),
        ],
      );
    } catch (_) {
    } finally {
      _mapping = false;
    }
  }

  /// Memuat model dengan mesin yang tersimpan dari uji sebelumnya (bila ada).
  Future<void> _startModel() async {
    String? saved;
    try {
      saved = (await SharedPreferences.getInstance()).getString(_prefKey);
    } catch (_) {}
    if (saved != null && !saved.startsWith('cpu:')) saved = null;
    final (_, th) = _parseKey(saved);
    await _ml.init(delegate: 'cpu', threads: saved == null ? null : th);
    _ml.recordModelVersion();
    if (!mounted || saved == null) return;
    if (_key(_ml.backend, _ml.backendThreads) == saved) {
      _tuned = true;
      _engineNote = '${tr('Mesin tersimpan', 'Saved engine')}: ${_engineLabel(_ml.backend, _ml.backendThreads)}';
    }
  }

  static String _key(String? backend, int? threads) {
    final b = (backend ?? 'cpu').startsWith('cpu') ? 'cpu' : backend!;
    return '$b:${threads ?? '-'}';
  }

  static (String, int?) _parseKey(String? k) {
    if (k == null) return ('cpu', 4);
    final i = k.lastIndexOf(':');
    if (i < 0) return (k, null);
    return (k.substring(0, i), int.tryParse(k.substring(i + 1)));
  }

  static String _engineLabel(String? backend, int? threads) {
    final b = backend ?? '';
    if (b.startsWith('gpu')) return 'GPU';
    if (b.startsWith('nnapi')) return 'NNAPI';
    final th = threads == null ? '' : ' $threads thread';
    if (b.startsWith('xnnpack')) return 'CPU XNNPack$th';
    return b.contains('cadangan') ? 'CPU (${tr('cadangan', 'fallback')}$th)' : 'CPU$th';
  }

  void _autoTune(InferenceOutput out) {
    if (_tuned) return;
    if (_skip > 0) {
      _skip--;
      return;
    }
    _yoloSamples.add(out.yoloMs);
    if (_yoloSamples.length < _tuneFrames) return;
    final s = [..._yoloSamples]..sort();
    final median = s[s.length ~/ 2];
    _yoloSamples.clear();
    final cur = _key(_ml.backend, _ml.backendThreads);
    _measured[cur] = median;
    if (_measured.length == 1) {
      if (median <= _goodYoloMs) {
        _finishTune();
        return;
      }
      _queue
        ..clear()
        ..addAll(_candidates.where((c) => _key(c.$1, c.$2) != cur));
    }
    _tryNext();
  }

  void _tryNext() {
    while (_queue.isNotEmpty) {
      final (d, th) = _queue.removeAt(0);
      final k = _key(d, th);
      if (_measured.containsKey(k)) continue;
      // Mesin yang sudah pernah gagal dimuat tidak dicoba lagi (memuat ulang yang macet berisiko).
      if (_ml.delegateError?.startsWith('$d:') ?? false) {
        _measured[k] = double.infinity;
        continue;
      }
      setState(() => _engineNote = '${tr('Mengukur mesin', 'Measuring engine')}: ${_engineLabel(d, th)}… (${_measured.length + 1}/${_candidates.length})');
      unawaited(
        _ml.switchDelegate(d, threads: th).then((ok) {
          _skip = 1;
          if (!ok && mounted) {
            _measured[k] = double.infinity; // gagal dipakai di HP ini
            _tryNext();
          }
        }),
      );
      return;
    }
    _finishTune();
  }

  void _finishTune() {
    _tuned = true;
    final ok = _measured.entries.where((e) => e.value.isFinite).toList()..sort((a, b) => a.value.compareTo(b.value));
    if (ok.isEmpty) return;
    final best = ok.first;
    final (d, th) = _parseKey(best.key);
    if (best.key != _key(_ml.backend, _ml.backendThreads)) unawaited(_ml.switchDelegate(d, threads: th));
    final all = [
      for (final e in _measured.entries)
        '${_engineLabel(_parseKey(e.key).$1, _parseKey(e.key).$2)} ${e.value.isFinite ? '${e.value.round()} ms' : tr('gagal', 'failed')}',
    ];
    _engineNote = '${tr('Tercepat', 'Fastest')}: ${_engineLabel(d, th)}${all.length > 1 ? ' (YOLO: ${all.join(', ')})' : ' (YOLO ±${best.value.round()} ms)'}';
    unawaited(SharedPreferences.getInstance().then((p) => p.setString(_prefKey, best.key)).catchError((_) => false));
  }

  /// Hapus mesin tersimpan dan ukur ulang (mis. setelah HP dingin atau tidak dicas).
  Future<void> _retune() async {
    try {
      await (await SharedPreferences.getInstance()).remove(_prefKey);
    } catch (_) {}
    setState(() {
      _measured.clear();
      _queue.clear();
      _yoloSamples.clear();
      _tuned = false;
      _skip = 1;
      _engineNote = tr('Mengukur ulang mesin…', 'Re-measuring engine…');
    });
  }

  /// Hasil stabil ±1,5 detik -> tempel label ke tanaman (Anchor). Bila sudah ada label di dekat titik itu,
  /// labelnya diperbarui tanpa memasang Anchor baru.
  Future<void> _onValidated(PlantHealthResult h, ValidationEvent ev, List<Detection> dets, FrameInput frame) async {
    // Hasil tanpa kotak YOLO (K4 tampak sehat, K5 dugaan dari CNN) tetap sah; label ditempel di tengah layar.
    if (_placing || !mounted) {
      _ml.resetValidation();
      return;
    }
    _placing = true;
    setState(() => _diag = h);
    try {
      final objs = dets.where((d) => !isSceneBox(d)).toList()..sort((a, b) => b.conf.compareTo(a.conf));
      final u = objs.isEmpty ? 0.5 : (objs.first.x1 + objs.first.x2) / 2;
      final v = objs.isEmpty ? 0.5 : (objs.first.y1 + objs.first.y2) / 2;
      final label = _ArLabel(
        h.label == 'Healthy'
            ? tr('Tampak Sehat', 'Looks Healthy')
            : (h.term == 'dugaan'
                ? tr('Dugaan ${kNamaPenyakit[h.label] ?? ''}', 'Suspected ${kNamaPenyakit[h.label] ?? ''}')
                : (kNamaPenyakit[h.label] ?? healthTitle(h))),
        h.status,
        h.score,
        kWarnaKelas[h.label] ?? Colors.white,
        '',
        diag: h,
      );

      // Label yang sudah ada di dekat titik target (di layar)?
      final target = (await ArChannel.mapBoxes([
        [u, v, u, v],
      ])).firstOrNull;
      final af = _anchors.value;
      String? near;
      if (target != null && af != null) {
        final c = target.center, lim = af.viewW * 0.25;
        for (final a in af.items) {
          if (a.onScreen && _labels.containsKey(a.id) && (Offset(a.x, a.y) - c).distance < lim) near = a.id;
        }
      }
      if (near != null) {
        final old = _labels[near]!;
        setState(() {
          _labels[near!] = _ArLabel(label.title, label.status, label.score, label.color, old.method, diag: h);
          _placeInfo = tr('Label diperbarui', 'Label updated');
        });
        await _saveToHistory(near, h, ev, dets, frame);
        return;
      }

      final id = 'a${_nextId++}';
      final r = await ArChannel.place(id, u, v);
      if (!mounted) return;
      final key = !r.ok ? '-' : (r.merged ?? id);
      setState(() {
        final m = r.merged;
        if (r.ok && m != null) {
          // Titik 3D sama dengan label yang sudah ada (tanaman yang sama): perbarui label itu saja.
          final old = _labels[m];
          _labels[m] = _ArLabel(label.title, label.status, label.score, label.color, old?.method ?? r.method ?? '', diag: h);
          _placeInfo = tr('Label diperbarui', 'Label updated');
        } else if (r.ok) {
          _labels[id] = _ArLabel(label.title, label.status, label.score, label.color, r.method ?? '', diag: h);
          if (_labels.length > 6) _labels.remove(_labels.keys.first);
          _placeInfo = tr('Label ditempel (${_methodText(r.method)}, ±${decStr(r.distance ?? 0, 2)} m)', 'Label placed (${_methodText(r.method)}, ±${decStr(r.distance ?? 0, 2)} m)');
        } else {
          _placeInfo = switch (r.reason) {
            'tracking' => tr('Belum bisa menempel label: gerakkan HP perlahan agar AR mengenali sekitar', 'Cannot place the label yet: move the phone slowly so AR can recognize the surroundings'),
            _ => tr('Belum menemukan titik pada tanaman, coba dekatkan HP', 'No point found on the plant yet, try moving the phone closer'),
          };
        }
      });
      // Diagnosis tetap sah walau label gagal menempel (AR hanya visualisasi), jadi tetap disimpan.
      await _saveToHistory(key, h, ev, dets, frame);
    } catch (e) {
      if (mounted) setState(() => _placeInfo = tr('Gagal menempel label: $e', 'Failed to place the label: $e'));
    } finally {
      _placing = false;
      _ml.resetValidation(); // siap memvalidasi tanaman berikutnya
    }
  }

  /// Simpan hasil tervalidasi ke Riwayat, (gambar frame + kotak deteksi + data sensor),
  /// ditandai sumber 'ar'. Mengembalikan true bila tersimpan.
  Future<bool> _saveToHistory(String key, PlantHealthResult h, ValidationEvent ev, List<Detection> dets, FrameInput frame) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final prev = _saved[key];
    if (prev != null && prev.$1 == h.label && now - prev.$2 < _resaveMs) return false;
    _saved[key] = (h.label, now);

    ({Uint8List rgba, int width, int height})? p;
    try {
      p = frame.previewRgba(width: 240);
    } catch (_) {}
    var maturity = 50; // kematangan dari analisis warna (model ML tidak menilai kematangan)
    if (p != null) {
      try {
        maturity = scanService.analyzeFrame(p.rgba).maturity;
      } catch (_) {}
    }
    final r = scanResultOf(h, dets, maturity: maturity);
    final rec = app.addScan(r, DateTime.fromMillisecondsSinceEpoch(ev.startMs), source: 'ar');
    if (p != null) {
      try {
        scanThumbs[rec.time.millisecondsSinceEpoch] = ScanThumb(await ScanSession.encodePng(p.rgba, p.width, p.height), p.width, p.height);
        app.refresh();
      } catch (_) {}
    }
    if (mounted) {
      setState(() {
        _savedCount++;
        _placeInfo = '${_placeInfo ?? tr('Hasil tervalidasi', 'Result validated')} · ${tr('tersimpan ke Riwayat', 'saved to History')}';
      });
    }
    return true;
  }

  Future<void> _clear() async {
    await ArChannel.clear();
    setState(() {
      _saved.clear();
      _labels.clear();
      _placeInfo = null;
      _selectedId = null;
      _detailOpen = false;
      _detailDiag = null;
    });
  }

  /// Keluar dari Scan AR: kamera ARCore dilepas DULU, baru menutup halaman, agar kamera tidak masih
  /// dipegang ARCore saat halaman lain (mis. Scan AR Unity) membukanya (lihat ArScanView.release).
  Future<void> _leave() async {
    if (_leaving) return;
    setState(() => _leaving = true);
    await ArChannel.release();
    await Future<void>.delayed(const Duration(milliseconds: 300)); // beri waktu kamera benar-benar tertutup
    if (mounted) Navigator.pop(context);
  }

  // ------------------------------------------------------------------ tampilan

  @override
  Widget build(BuildContext context) => PopScope(
    // Tombol kembali (sistem & panah) lewat _leave agar kamera ARCore dilepas lebih dulu.
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _leave();
    },
    child: _scaffold(),
  );

  Widget _scaffold() => Scaffold(
    backgroundColor: Colors.black,
    body: Stack(
      fit: StackFit.expand,
      children: [
        if (_phase == _Phase.running) ...[
          const _ArView(),
          LayoutBuilder(builder: (context, c) => _overlay(Size(c.maxWidth, c.maxHeight))),
        ] else
          Center(child: _setupCard()),
        SafeArea(child: Column(children: [_topBar(), const Spacer(), if (_phase == _Phase.running) _panel()])),
      ],
    ),
  );

  /// Kotak deteksi langsung + label yang menempel pada Anchor.
  Widget _overlay(Size size) => ValueListenableBuilder<ArAnchorFrame?>(
    valueListenable: _anchors,
    builder: (context, af, _) {
      final vw = af?.viewW ?? size.width, vh = af?.viewH ?? size.height;
      final sx = vw > 0 ? size.width / vw : 1.0, sy = vh > 0 ? size.height / vh : 1.0;
      return Stack(
        children: [
          Positioned.fill(
            child: IgnorePointer(child: CustomPaint(painter: _BoxPainter(_boxes, sx, sy))),
          ),
          // Digambar dari yang terjauh, agar label terdekat berada paling atas.
          for (final (a, compact) in _layout(af, sx, sy).reversed)
            Positioned(
              left: a.x * sx,
              top: a.y * sy,
              child: FractionalTranslation(
                translation: const Offset(-0.5, -1),
                // Titik Anchor = pusat cincin di dasar label (setengah tinggi cincin di bawah dasar widget).
                child: Transform.translate(
                  offset: const Offset(0, _AnchorLabel.ringH / 2),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _selectLabel(a.id),
                    child: _AnchorLabel(_labels[a.id]!, a,
                        scale: _scaleFor(a), glass: _glass, compact: compact, selected: a.id == _selectedId),
                  ),
                ),
              ),
            ),
        ],
      );
    },
  );

  /// Ketuk label: pilih (ketuk lagi = batal pilih). Panel detail belum dibuka.
  void _selectLabel(String id) {
    if (_labels[id]?.diag == null) return;
    setState(() => _selectedId = _selectedId == id ? null : id);
  }

  /// Tombol "Tekan untuk detailnya": buka panel detail untuk label terpilih.
  void _openDetail() {
    final d = _labels[_selectedId]?.diag;
    if (d == null) return;
    setState(() {
      _detailDiag = d;
      _detailOpen = true;
    });
  }

  /// Tutup panel detail; label tetap di tempatnya dan dapat diketuk lagi.
  void _closeDetail() => setState(() {
        _detailOpen = false;
        _detailDiag = null;
        _selectedId = null;
      });

  /// Label terpilih masih ada dan terlihat (tracking valid). Bila tidak, pilihan dianggap batal.
  bool get _selectionVisible {
    final id = _selectedId;
    if (id == null || !_labels.containsKey(id)) return false;
    final af = _anchors.value;
    if (af == null) return false;
    return af.items.any((a) => a.id == id && a.onScreen);
  }

  static double _scaleFor(ArAnchorPos a) => (0.7 / math.max(a.distance, 0.1)).clamp(0.7, 1.15);

  /// Tata letak label: yang terdekat ke HP mendapat kartu penuh; label yang kartunya akan menutupi kartu lain
  /// ditampilkan sebagai penanda ringkas (nama + persen di atas cincin). Hasil urut dari yang terdekat.
  List<(ArAnchorPos, bool)> _layout(ArAnchorFrame? af, double sx, double sy) {
    if (af == null) return const [];
    final cand = af.items.where((a) => a.onScreen && _labels[a.id] != null).toList()..sort((a, b) => a.distance.compareTo(b.distance));
    final full = <Rect>[];
    final out = <(ArAnchorPos, bool)>[];
    for (final a in cand) {
      final s = _scaleFor(a), p = Offset(a.x * sx, a.y * sy);
      // perkiraan area kartu penuh di atas titik Anchor (lebar ±224, tinggi ±90)
      final r = Rect.fromLTRB(p.dx - 112 * s, p.dy - 125 * s, p.dx + 112 * s, p.dy - 35 * s);
      final clash = full.any((f) => f.overlaps(r));
      if (!clash) full.add(r);
      out.add((a, clash));
    }
    return out;
  }

  Widget _topBar() => Padding(
    padding: const EdgeInsets.fromLTRB(8, 4, 12, 0),
    child: Row(
      children: [
        IconButton(
          onPressed: () => Navigator.maybePop(context),
          icon: const Icon(Icons.arrow_back, color: Colors.white),
        ),
        const Text(
          'Scan AR',
          style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold),
        ),
      ],
    ),
  );

  Widget _setupCard() {
    final (IconData icon, String title, String body, Widget? action) = switch (_phase) {
      _Phase.checking => (Icons.hourglass_top, tr('Memeriksa dukungan AR…', 'Checking AR support…'), tr('Sebentar, memeriksa ARCore di HP ini.', 'One moment, checking ARCore on this phone.'), null),
      _Phase.needsInstall => (
        Icons.download,
        tr('Perlu Google Play Services for AR', 'Google Play Services for AR required'),
        tr('Mode AR memakai ARCore dari Google. Pasang atau perbarui dari Play Store, lalu kembali ke aplikasi.',
            'AR mode uses ARCore from Google. Install or update it from the Play Store, then return to the app.'),
        FilledButton(onPressed: _install, child: Text(tr('Pasang sekarang', 'Install now'))),
      ),
      _Phase.noPermission => (
        Icons.no_photography,
        tr('Izin kamera diperlukan', 'Camera permission required'),
        tr('Mode AR membutuhkan kamera untuk menampilkan label pada tanaman.', 'AR mode needs the camera to show labels on plants.'),
        FilledButton(onPressed: _ensurePermission, child: Text(tr('Izinkan kamera', 'Allow camera'))),
      ),
      _ => (
        Icons.view_in_ar,
        tr('HP ini belum mendukung AR', 'This phone does not support AR yet'),
        tr('Scan AgroLens memakai ARCore dari Google, dan ARCore tidak tersedia di perangkat ini. Gunakan HP yang mendukung ARCore.',
            'AgroLens Scan uses Google ARCore, which is not available on this device. Use a phone that supports ARCore.'),
        FilledButton(onPressed: _leave, child: Text(tr('Kembali', 'Back'))),
      ),
    };
    return Container(
      margin: const EdgeInsets.all(24),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 40),
          const SizedBox(height: 10),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 6),
          Text(body, textAlign: TextAlign.center),
          if (action != null) ...[const SizedBox(height: 14), action],
        ],
      ),
    );
  }

  Widget _panel() {
    final h = _ml.health;
    final String det;
    if (!_ml.ready) {
      det = tr('Memuat model AI…', 'Loading the AI model…');
    } else if (h == null) {
      det = tr('Menganalisis…', 'Analyzing…');
    } else if (!_ml.riceInView) {
      det = tr('Arahkan kamera ke tanaman padi', 'Point the camera at rice plants');
    } else if (h.term == 'belum dapat dipastikan') {
      det = tr('Mendekatkan… kondisi belum dapat dipastikan', 'Moving closer… condition not yet conclusive');
    } else {
      final src = h.caseId == 'K5'
          ? tr(' · tanpa kotak (hanya klasifikasi CNN)', ' · no box (CNN classification only)')
          : '';
      det = '${tr('Membaca', 'Reading')}: ${healthTitle(h)} ${(h.score * 100).round()}%$src';
    }
    if (_detailOpen && _detailDiag != null) return _detailPanel(_detailDiag!);
    final maxH = MediaQuery.of(context).size.height * 0.55;
    final selected = _selectionVisible ? _labels[_selectedId] : null;
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      constraints: BoxConstraints(maxHeight: maxH),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18)),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Icon(
                  _tracking == 'TRACKING' ? Icons.check_circle : Icons.info_outline,
                  size: 18,
                  color: _tracking == 'TRACKING' ? const Color(0xFF2E7D32) : Colors.orange,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(_trackingText(), style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(det, style: const TextStyle(fontSize: 14)),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(value: _ml.validationProgress(), minHeight: 6, backgroundColor: Colors.black12),
            ),
            const SizedBox(height: 6),
            Text(_placeInfo ?? 'Tahan HP ±1,5 detik pada tanaman sampai label menempel.', style: const TextStyle(fontSize: 12.5, color: Colors.black87)),
            if (_error != null) Text('ARCore: $_error', style: const TextStyle(fontSize: 12, color: Colors.red)),
            const SizedBox(height: 8),
            // ---------------- label terpilih -> tombol detail; selain itu hanya petunjuk singkat
            if (selected != null)
              _selectedBar(selected)
            else if (_labels.isNotEmpty)
              Text(tr('Ketuk label AR pada tanaman untuk melihat detail diagnosis.', 'Tap an AR label on the plant to see the diagnosis details.'),
                  style: const TextStyle(fontSize: 12.5, color: Color(0xFF2E7D32), fontWeight: FontWeight.w600)),
            if (_techOpen) ...[
              const SizedBox(height: 6),
              Text(
                '${_labels.length} label · Depth ${_depth == null ? '…' : (_depth! ? 'ya' : 'tidak')} · '
                '${_ml.fps.toStringAsFixed(1)} fps · ${(_ml.lastOutput?.totalMs ?? 0).toStringAsFixed(0)} ms/frame',
                style: const TextStyle(fontSize: 11, color: Colors.black54),
              ),
              if (_ml.lastOutput != null)
                Text(
                  'Mesin ${_engineLabel(_ml.backend, _ml.backendThreads)} · pra-proses ${_ml.lastOutput!.preprocessMs.round()} · '
                  'YOLO ${_ml.lastOutput!.yoloMs.round()} · CNN ${_ml.lastOutput!.cnnMs.round()} ms'
                  '${_engineNote == null ? '' : '\n$_engineNote'}'
                  '${_ml.delegateError == null ? '' : '\nGagal: ${_shorten(_ml.delegateError!)}'}',
                  style: const TextStyle(fontSize: 11, color: Colors.black54),
                ),
              if (_diag != null)
                Text(
                  'PHM v5 · kasus ${_diag!.caseId} · skor risiko ${_diag!.riskScore} · sensor ${_diag!.freshness}'
                  '${_diag!.historyUsed ? ' · riwayat 24 jam dipakai' : ''}'
                  '${_diag!.plantCoverage == null ? '' : ' · porsi tanaman ${(_diag!.plantCoverage! * 100).round()}%'}',
                  style: const TextStyle(fontSize: 11, color: Colors.black54),
                ),
            ],
            Text(
              tr('AR hanya visualisasi; diagnosis dari Computer Vision + data sensor (PHM). Hasil tervalidasi tersimpan ke Riwayat${_savedCount == 0 ? '' : ' ($_savedCount di sesi ini)'}.',
                  'AR is visualization only; the diagnosis comes from Computer Vision + sensor data (PHM). Validated results are saved to History${_savedCount == 0 ? '' : ' ($_savedCount this session)'}.'),
              style: const TextStyle(fontSize: 11, color: Colors.black54),
            ),
            Wrap(
              alignment: WrapAlignment.end,
              children: [
                TextButton(
                    onPressed: () => setState(() => _techOpen = !_techOpen),
                    child: Text(_techOpen ? tr('Tutup info', 'Hide info') : tr('Info teknis', 'Technical info'))),
                TextButton.icon(
                  onPressed: () => setState(() => _glass = !_glass),
                  icon: Icon(_glass ? Icons.blur_on : Icons.crop_square, size: 18),
                  label: Text(_glass ? tr('Transparan', 'Transparent') : tr('Putih', 'White')),
                ),
                TextButton(onPressed: _tuned ? _retune : null, child: Text(tr('Ukur ulang', 'Re-measure'))),
                TextButton(onPressed: _labels.isEmpty ? null : _clear, child: Text(tr('Hapus label', 'Clear labels'))),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// Bar label terpilih: nama ringkas + tombol "Tekan untuk detailnya".
  Widget _selectedBar(_ArLabel l) => Container(
        padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
        decoration: BoxDecoration(
          color: l.color.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: l.color, width: 1.5),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(tr('Label dipilih', 'Selected label'), style: const TextStyle(fontSize: 11, color: Colors.black54)),
                  Text('${l.title} · ${(l.score * 100).round()}%',
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            FilledButton.icon(
              onPressed: _openDetail,
              icon: const Icon(Icons.article_outlined, size: 18),
              label: Text(tr('Tekan untuk detailnya', 'Tap for details')),
            ),
            IconButton(
              tooltip: tr('Batal pilih', 'Deselect'),
              onPressed: () => setState(() => _selectedId = null),
              icon: const Icon(Icons.close, size: 20),
            ),
          ],
        ),
      );

  /// Panel detail diagnosis PHM ringkas (maks. ±50 % tinggi layar, kamera tetap terlihat di atasnya).
  Widget _detailPanel(PlantHealthResult d) {
    final maxH = MediaQuery.of(context).size.height * 0.5;
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      constraints: BoxConstraints(maxHeight: maxH),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 4, 0),
            child: Row(
              children: [
                Expanded(
                  child: Text(tr('Detail diagnosis', 'Diagnosis details'),
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                ),
                TextButton.icon(
                  onPressed: _closeDetail,
                  icon: const Icon(Icons.close, size: 18),
                  label: Text(tr('Tutup', 'Close')),
                ),
              ],
            ),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: PhmDiagnosisSummary(d),
            ),
          ),
        ],
      ),
    );
  }

  static String _shorten(String s) => s.length <= 110 ? s : '${s.substring(0, 110)}…';

  String _trackingText() {
    if (_tracking == 'TRACKING') return tr('AR aktif: label akan tetap di tanaman saat HP digeser', 'AR active: labels stay on the plant when the phone moves');
    return switch (_trackReason) {
      'INSUFFICIENT_LIGHT' => tr('Cahaya kurang terang', 'Not enough light'),
      'EXCESSIVE_MOTION' => tr('Gerakkan HP lebih pelan', 'Move the phone more slowly'),
      'INSUFFICIENT_FEATURES' => tr('Arahkan ke area yang lebih bertekstur', 'Point at a more textured area'),
      'CAMERA_UNAVAILABLE' || 'BAD_STATE' => tr('Kamera AR bermasalah, coba buka ulang', 'AR camera problem, try reopening'),
      _ => tr('Gerakkan HP perlahan ke kiri-kanan untuk memulai AR', 'Move the phone slowly left and right to start AR'),
    };
  }

  static String _methodText(String? m) => switch (m) {
    'depth' => tr('kedalaman', 'depth'),
    'plane' => tr('bidang', 'plane'),
    'point' => tr('titik fitur', 'feature point'),
    'instant' => tr('perkiraan jarak', 'estimated distance'),
    _ => '-',
  };
}

/// Tampilan kamera ARCore (Android PlatformView, hybrid composition karena memakai GLSurfaceView).
class _ArView extends StatelessWidget {
  const _ArView();

  @override
  Widget build(BuildContext context) => PlatformViewLink(
    viewType: ArChannel.viewType,
    surfaceFactory: (context, controller) => AndroidViewSurface(
      controller: controller as AndroidViewController,
      gestureRecognizers: const <Factory<OneSequenceGestureRecognizer>>{},
      hitTestBehavior: PlatformViewHitTestBehavior.transparent,
    ),
    onCreatePlatformView: (params) =>
        PlatformViewsService.initExpensiveAndroidView(
            id: params.id,
            viewType: ArChannel.viewType,
            layoutDirection: TextDirection.ltr,
            creationParamsCodec: const StandardMessageCodec(),
            onFocus: () => params.onFocusChanged(true),
          )
          ..addOnPlatformViewCreatedListener(params.onPlatformViewCreated)
          ..create(),
  );
}

/// Label 3D yang menempel pada Anchor: kartu tebal (seperti lempengan) yang condong ke belakang dan
/// berputar mengikuti sudut pandang ([ArAnchorPos.yaw]), tiang penghubung, dan cincin berdenyut di titik
/// tanaman. Dua gaya: putih (solid) atau transparan (bingkai kaca).
/// Catatan: efek blur kaca tidak dipakai karena tampilan kamera native (platform view) tidak bisa di-blur Flutter.
class _AnchorLabel extends StatelessWidget {
  static const double ringW = 64, ringH = 22;
  final _ArLabel label;
  final ArAnchorPos pos;
  final double scale;
  final bool glass;
  final bool compact; // true = penanda ringkas (kartu lain ada di depannya)
  final bool selected; // label sedang dipilih pengguna
  const _AnchorLabel(this.label, this.pos, {required this.scale, required this.glass, this.compact = false, this.selected = false});

  @override
  Widget build(BuildContext context) {
    final pulse = (DateTime.now().millisecondsSinceEpoch % 1600) / 1600; // 0..1, digambar ulang ±30x/detik
    final yaw = pos.yaw.clamp(-1.1, 1.1); // batasi ±63° agar teks tetap terbaca
    final tilt = Matrix4.identity()
      ..setEntry(3, 2, 0.0016) // perspektif
      ..rotateY(yaw)
      ..rotateX(-0.14); // condong sedikit ke belakang
    return Transform.scale(
      scale: scale,
      alignment: Alignment.bottomCenter,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (compact) _pill() else Transform(transform: tilt, alignment: Alignment.bottomCenter, child: _slab()),
          Container(
            width: 2.5,
            height: compact ? 12 : 26,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [glass ? Colors.white : label.color, label.color.withValues(alpha: 0.4)],
              ),
            ),
          ),
          SizedBox(
            width: ringW,
            height: ringH,
            child: CustomPaint(painter: _RingPainter(label.color, pulse)),
          ),
        ],
      ),
    );
  }

  /// Penanda ringkas: persen + nama, untuk label yang tertutup kartu lain.
  Widget _pill() {
    final onChip = label.color.computeLuminance() > 0.5 ? Colors.black : Colors.white;
    return Container(
      constraints: const BoxConstraints(maxWidth: 150),
      padding: const EdgeInsets.fromLTRB(4, 3, 9, 3),
      decoration: BoxDecoration(
        color: glass ? Colors.white.withValues(alpha: 0.25) : Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: selected ? label.color : (glass ? Colors.white.withValues(alpha: 0.85) : label.color), width: selected ? 3 : 1.5),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.25), blurRadius: 8, offset: const Offset(0, 3))],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
            decoration: BoxDecoration(color: label.color, borderRadius: BorderRadius.circular(10)),
            child: Text(
              '${(label.score * 100).round()}%',
              style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: onChip),
            ),
          ),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: glass ? Colors.white : const Color(0xFF1B1F1A),
                shadows: glass ? const [Shadow(color: Colors.black54, blurRadius: 6)] : null,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Kartu dengan "ketebalan": lapisan sisi di bawah wajah kartu memberi kesan 3D.
  Widget _slab() {
    const r = 18.0, depth = 5.0;
    final edge = glass ? Colors.white.withValues(alpha: 0.28) : Color.lerp(label.color, Colors.black, 0.25)!;
    return Stack(
      children: [
        Positioned.fill(
          top: depth,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: edge,
              borderRadius: BorderRadius.circular(r),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: glass ? 0.18 : 0.35),
                  blurRadius: 16,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: depth),
          child: _face(r),
        ),
      ],
    );
  }

  Widget _face(double r) {
    final status = switch (label.status) {
      'terindikasi' => (tr('Indikasi', 'Indication'), Icons.warning_amber_rounded),
      'sehat' => (tr('Tampak sehat', 'Looks healthy'), Icons.check_circle_rounded),
      'waspada' => (tr('Dugaan', 'Suspected'), Icons.error_outline_rounded),
      _ => (tr('Tidak pasti', 'Uncertain'), Icons.help_outline_rounded),
    };
    final fg = glass ? Colors.white : const Color(0xFF1B1F1A);
    final sub = glass ? Colors.white.withValues(alpha: 0.85) : Colors.black54;
    final shadow = glass ? const [Shadow(color: Colors.black54, blurRadius: 6)] : null;
    final onChip = label.color.computeLuminance() > 0.5 ? Colors.black : Colors.white;
    final pct = (label.score * 100).round();
    return Container(
      width: 212,
      padding: const EdgeInsets.fromLTRB(12, 10, 14, 10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(r),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: glass ? [Colors.white.withValues(alpha: 0.30), Colors.white.withValues(alpha: 0.10)] : [Colors.white, const Color(0xFFF1F5EE)],
        ),
        border: selected
            ? Border.all(color: label.color, width: 3)
            : Border.all(color: glass ? Colors.white.withValues(alpha: 0.85) : Colors.white, width: glass ? 1.6 : 1.2),
      ),
      child: Row(
        children: [
          // Cincin keyakinan model (skor Plant Health Model)
          SizedBox(
            width: 44,
            height: 44,
            child: Stack(
              fit: StackFit.expand,
              children: [
                CircularProgressIndicator(
                  value: label.score.clamp(0, 1),
                  strokeWidth: 4.5,
                  color: label.color,
                  backgroundColor: (glass ? Colors.white : label.color).withValues(alpha: 0.22),
                  strokeCap: StrokeCap.round,
                ),
                Center(
                  child: Text(
                    '$pct%',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: fg, shadows: shadow),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5, color: fg, shadows: shadow),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Flexible(
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(5, 2, 7, 2),
                        decoration: BoxDecoration(color: label.color, borderRadius: BorderRadius.circular(8)),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(status.$2, size: 12, color: onChip),
                            const SizedBox(width: 3),
                            Flexible(
                              child: Text(
                                status.$1,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: onChip),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '${pos.distance.toStringAsFixed(1)} m',
                      style: TextStyle(fontSize: 11, color: sub, shadows: shadow),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Cincin elips di titik tanaman (seperti tergeletak di permukaan) dengan gelombang yang berdenyut.
class _RingPainter extends CustomPainter {
  final Color color;
  final double pulse; // 0..1
  _RingPainter(this.color, this.pulse);

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    // gelombang yang membesar dan memudar
    final w = size.width * (0.35 + 0.65 * pulse), h = size.height * (0.35 + 0.65 * pulse);
    canvas.drawOval(
      Rect.fromCenter(center: c, width: w, height: h),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = color.withValues(alpha: (1 - pulse) * 0.9),
    );
    // cincin tetap + titik pusat
    canvas.drawOval(
      Rect.fromCenter(center: c, width: size.width * 0.45, height: size.height * 0.45),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..color = Colors.white.withValues(alpha: 0.9),
    );
    canvas.drawOval(Rect.fromCenter(center: c, width: 10, height: 6), Paint()..color = color);
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.pulse != pulse || old.color != color;
}

class _BoxPainter extends CustomPainter {
  final List<(Rect, Detection)> boxes;
  final double sx, sy;
  _BoxPainter(this.boxes, this.sx, this.sy);

  @override
  void paint(Canvas canvas, Size size) {
    for (final (r, d) in boxes) {
      final rect = Rect.fromLTRB(r.left * sx, r.top * sy, r.right * sx, r.bottom * sy);
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(6)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = (kWarnaKelas[d.label] ?? Colors.white).withValues(alpha: 0.85),
      );
    }
  }

  @override
  bool shouldRepaint(_BoxPainter old) => !identical(old.boxes, boxes) || old.sx != sx || old.sy != sy;
}

/// Kartu label AR tanpa ARCore, untuk uji widget (tidak overflow) dan pratinjau desain.
@visibleForTesting
Widget arLabelPreview({
  required String title,
  required String status,
  required double score,
  required Color color,
  double distance = 0.4,
  double yaw = 0,
  bool glass = false,
  bool compact = false,
}) => _AnchorLabel(
  _ArLabel(title, status, score, color, 'depth'),
  ArAnchorPos('p', 0, 0, true, distance, 'TRACKING', yaw: yaw),
  scale: 1,
  glass: glass,
  compact: compact,
);
