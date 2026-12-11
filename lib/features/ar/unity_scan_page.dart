// Scan AR versi Unity (unity/Agrolens_AR_PTC) — SRS FR-33..FR-36.
// Unity (AR Foundation + ARCore) menampilkan kamera AR, HUD pindai, label 3D, dan lembar detail.
// Diagnosis tetap dibuat di sini: gambar kamera dari Unity dianalisis model on-device
// (YOLO26n + MobileNetV3 + Plant Health Model), divalidasi sensor IoT, disimpan ke Riwayat, lalu
// hasilnya dikirim ke Unity untuk ditempel sebagai label (FR-36: AR hanya media visualisasi).
// Format pesan: lib/features/ar/unity_protocol.dart dan docs/UNITY_SCAN_AR.md.
import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_embed_unity/flutter_embed_unity.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../l10n.dart';
import '../../data.dart' show ScanResult, scanService, sensorNotifier, sensorTime;
import '../../ml/detection.dart';
import '../../ml/frame_input.dart';
import '../../ml/frame_preprocess.dart';
import '../../ml/frame_quality.dart';
import '../../ml/plant_health_model.dart';
import '../../ml/scan_validator.dart';
import '../../screens/chat.dart';
import '../../state.dart' show app;
import '../scan_live/app_bridge.dart';
import '../scan_live/detection_painter.dart';
import '../scan_live/scan_session.dart';
import 'ar_channel.dart';
import 'scan_debug_log.dart';
import 'unity_protocol.dart';

enum _Phase { checking, needsInstall, unsupported, noPermission, running }

/// Log diagnostik per frame ke logcat (tag flutter, awalan "AgroScan"), untuk uji di HP:
/// `flutter build apk --dart-define=AGRO_SCAN_LOG=true`. Mati pada build biasa. Build uji tidak menyimpan
/// hasil ke Riwayat, agar pindaian uji (mis. gambar di layar laptop) tidak tercampur dengan data lahan.
const bool kScanLog = bool.fromEnvironment('AGRO_SCAN_LOG');

String _pct(double v) => '${(v * 100).round()}';

/// Ringkasan satu frame yang dianalisis: kotak YOLO (setelah gerbang padi), CNN, keputusan PHM, validator.
String scanLogLine(int seq, ScanSession ml, double progress) {
  final h = ml.health;
  final dets = ml.detections.take(4).map((d) => '${d.label} ${_pct(d.conf)}').join(', ');
  final cnn = ml.cnnProbs;
  final cnnTop = cnn == null
      ? '-'
      : ((cnn.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).take(2).map((e) => '${e.key} ${_pct(e.value)}').join(' / '));
  final out = ml.lastOutput;
  var raw = 0; // kotak mentah >= 0,25 sebelum perapian, gerbang padi, dan bagian layar
  if (out != null) {
    for (var i = 4; i < out.yoloRaw.length; i += 6) {
      if (out.yoloRaw[i] >= 0.25) raw++;
    }
  }
  final crop = out?.cnnCrop;
  final ms = out == null
      ? ''
      : ' ${out.preprocessMs.round()}+${out.yoloMs.round()}+${out.cnnMs.round()}ms${out.cnnProbs == null ? ' cnn-lama' : ''}'
          '${crop == null ? '' : ' potong ${crop.map((v) => v.toStringAsFixed(2)).join(',')}'}';
  return 'AgroScan f$seq$ms raw $raw '
      'yolo[${ml.detections.length}] $dets | cnn $cnnTop | cov ${ml.plantCoverage == null ? '-' : _pct(ml.plantCoverage!)} '
      '| ${h?.caseId ?? '-'} ${h?.term ?? '-'} ${h?.label ?? '-'} ${h == null ? '' : _pct(h.score)} '
      '| val ${_pct(progress)}';
}

class UnityScanPage extends StatefulWidget {
  const UnityScanPage({super.key});
  @override
  State<UnityScanPage> createState() => _UnityScanPageState();
}

class _UnityScanPageState extends State<UnityScanPage> with WidgetsBindingObserver {
  // CPU biasa (GPU dipakai Unity/ARCore untuk kamera dan tampilan), CNN tiap 3 frame, paling banyak
  // [_maxThreads] thread: inti CPU lain dibiarkan untuk Unity dan ARCore agar tampilan tidak tersendat.
  static const _maxThreads = 2;
  final ScanSession _ml = ScanSession(sensors: const AppSensorSource(), crops: const AppCropSource(), delegateOverride: 'cpu', threadsOverride: _maxThreads, cnnEveryOverride: 3);
  _Phase _phase = _Phase.checking;
  bool _unityReady = false;
  bool _slow = false; // Unity belum mengirim 'ready' setelah beberapa detik
  bool _leaving = false;
  bool _placing = false; // hasil tervalidasi sedang diproses (validasi sensor, simpan, kirim ke Unity)
  Timer? _readyTimer;

  // Pengaman HP: mode hemat saat HP panas / memori menipis, analisis dijeda saat HP sangat panas.
  Timer? _deviceTimer;
  bool _eco = false, _hot = false, _lowRam = false;
  HeatMode _heat = HeatMode.normal;
  int _lastAnalyzedMs = 0; // waktu frame terakhir dikirim ke model (untuk HeatMode.slow)
  int _submitSeq = 0; // nomor frame Unity yang sedang dianalisis (untuk posisi kamera saat label ditempel)

  // Simpan ke Riwayat: hasil yang sama tidak disimpan lagi dalam [_resaveMs]. Statis agar tetap berlaku saat
  // Scan AR ditutup lalu dibuka lagi (dulu hilang bersama halaman, sehingga hasil yang sama bisa tersimpan dua kali).
  static const _resaveMs = 60000;
  static final Map<String, int> _saved = {}; // kelas -> waktu simpan (ms)
  int _nextId = 1;
  final Map<String, ScanResult> _results = {}; // id label -> hasil (untuk Tanya AgroLens)
  ScanResult? _lastResult;
  ScanDebugLog? _dbg; // hanya bila kScanLog

  /// Catat ke logcat dan, bila tersedia, ke log.txt sesi uji.
  void _log(String s) {
    debugPrint(s);
    _dbg?.line(s);
  }

  @override
  void initState() {
    super.initState();
    if (kScanLog) {
      unawaited(ArChannel.debugDir().then(ScanDebugLog.open).then((l) {
        if (!mounted) return l.close();
        _dbg = l;
        debugPrint('AgroScan log: ${l.path ?? 'hanya logcat'}');
      }));
    }
    SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    WidgetsBinding.instance.addObserver(this);
    _ml.onValidated = _onValidated;
    sensorNotifier.addListener(_sendSensor);
    sensorTime.addListener(_sendSensor);
    appLang.addListener(_sendLang);
    unawaited(_startModel());
    _check();
    unawaited(_checkDevice());
    _deviceTimer = Timer.periodic(const Duration(seconds: 5), (_) => _checkDevice());
  }

  /// Suhu HP (thermal status Android, lihat [heatModeOf]): 2 = sedang -> mode hemat (frame lebih jarang,
  /// 24 fps); 3 = berat -> mode hemat dan analisis diperlambat; 4 = kritis ke atas -> analisis dijeda sampai
  /// HP dingin. Memori menipis dan HP ber-RAM kecil (< 3 GB) juga memakai mode hemat.
  Future<void> _checkDevice() async {
    final s = await ArChannel.deviceState();
    if (!mounted) return;
    _lowRam = s.lowRam;
    _heat = heatModeOf(s.thermal, lowMemory: s.lowMemory, lowRam: _lowRam);
    final eco = _heat != HeatMode.normal;
    _hot = _heat == HeatMode.paused;
    if (eco != _eco) {
      _eco = eco;
      _send(commandMsg(eco ? 'eco' : 'normal'));
    }
  }

  /// Kembali dari Play Store (memasang ARCore) atau dari Pengaturan (izin kamera): periksa ulang tanpa
  /// pengguna harus menekan tombol lagi. Pemeriksaan izin tidak memunculkan dialog.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || !mounted || _leaving) return;
    if (_phase == _Phase.needsInstall) {
      unawaited(_check());
    } else if (_phase == _Phase.noPermission) {
      unawaited(ArChannel.cameraGranted().then((ok) {
        if (ok && mounted && _phase == _Phase.noPermission) unawaited(_ensurePermission());
      }));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _readyTimer?.cancel();
    _deviceTimer?.cancel();
    sensorNotifier.removeListener(_sendSensor);
    sensorTime.removeListener(_sendSensor);
    appLang.removeListener(_sendLang);
    _dbg?.close();
    _ml.dispose();
    SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    super.dispose();
  }

  // ------------------------------------------------------------------ persiapan ARCore & model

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
    if (await ArChannel.requestInstall()) await _check();
  }

  Future<void> _ensurePermission() async {
    final ok = await ArChannel.cameraPermission();
    if (!mounted) return;
    if (!ok) {
      setState(() => _phase = _Phase.noPermission);
      return;
    }
    setState(() => _phase = _Phase.running);
    _readyTimer?.cancel(); // bisa dipanggil dua kali (tombol izin + kembali dari dialog/Pengaturan)
    _readyTimer = Timer(const Duration(seconds: 12), () {
      if (mounted && !_unityReady) setState(() => _slow = true);
    });
  }

  Future<void> _startModel() async {
    int? threads;
    try {
      // Pilihan lama dari Scan AR native (versi sebelumnya) bila masih tersimpan.
      final saved = (await SharedPreferences.getInstance()).getString('ar_engine_cpu');
      if (saved != null && saved.startsWith('cpu:')) threads = int.tryParse(saved.substring(4));
    } catch (_) {}
    // Bawaan 1 thread: tercepat untuk model v3 di Benchmark Model AI, sisa inti CPU untuk Unity dan ARCore.
    threads ??= 1;
    if (threads > _maxThreads) threads = _maxThreads;
    await _ml.init(delegate: 'cpu', threads: threads);
    _ml.recordModelVersion();
    if (mounted) setState(() {});
  }

  // ------------------------------------------------------------------ pesan Unity <-> Flutter

  void _markReady() {
    _readyTimer?.cancel();
    setState(() {
      _unityReady = true;
      _slow = false;
    });
    _sendLang(); // bahasa lebih dulu agar teks HUD langsung sesuai
    _send(commandMsg('resume'));
    if (_eco) _send(commandMsg('eco'));
    _sendSensor();
  }

  void _sendLang() => _send(langMsg(langCode));

  void _send(Map<String, dynamic> msg) {
    if (!_unityReady) return;
    try {
      sendToUnity(kUnityBridgeObject, kUnityBridgeMethod, jsonEncode(msg));
    } catch (_) {}
  }

  void _sendSensor() {
    final t = sensorTime.value;
    final av = app.availableSensors;
    if (t == null || av.isEmpty) return;
    _send(sensorMsg(sensorNotifier.value, available: av, live: app.sensorFresh, time: t));
  }

  void _onUnity(String raw) {
    final e = UnityEvent.parse(raw);
    if (e == null || !mounted) return;
    // 'ready' hanya dikirim sekali (Start). Saat halaman dibuka lagi, Unity sekadar dilanjutkan dari jeda,
    // jadi pesan pertama apa pun (biasanya 'frame') juga menandakan Unity sudah siap.
    if (!_unityReady) _markReady();
    switch (e.type) {
      case 'frame':
        final f = UnityFrame.fromEvent(e);
        if (f != null) unawaited(_onFrame(f));
      case 'ask':
        final r = (e.id == null ? null : _results[e.id]) ?? _lastResult;
        if (r != null) unawaited(_openOver(ChatPage(ctx: r)));
      case 'clear':
        _saved.clear();
      case 'close':
        _leave();
    }
  }

  /// Gambar kamera dari Unity (JPEG tegak) -> model on-device -> balasan frame_result.
  Future<void> _onFrame(UnityFrame f) async {
    if (!_ml.ready) {
      _send(frameResultMsg(seq: f.seq, hint: _ml.error ?? tr('Menyiapkan model AI…', 'Preparing the AI model…')));
      return;
    }
    if (_hot) {
      // tahap 'detect' agar panel analisis tetap tampil dan pesannya terbaca
      _send(frameResultMsg(seq: f.seq, stage: UnityStage.detect, hint: tr('HP panas · analisis dijeda sampai dingin', 'Phone is hot · analysis paused until it cools down')));
      return;
    }
    // Gerbang kualitas: frame saat HP berputar cepat (buram) atau terlalu gelap tidak dianalisis.
    String? issue;
    // HP panas (status 3): analisis diperlambat; frame di antaranya dibalas dengan hasil terakhir.
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final throttled = _heat == HeatMode.slow && nowMs - _lastAnalyzedMs < kSlowAnalysisGapMs;
    if (!_ml.busy && !throttled) {
      issue = frameIssue(motionDegPerSec: f.motion);
      if (issue == null) {
        try {
          final rgb = await decodeJpegRgb(f.jpg);
          issue = frameIssue(luma: meanLuma(rgb.data, rgb.width, rgb.height));
          if (issue == null) {
            _submitSeq = f.seq;
            _ml.view = f.view; // hanya objek yang tampak di layar
            _lastAnalyzedMs = nowMs;
            await _ml.submit(FrameInput.fromRgb(rgb));
          }
        } catch (_) {}
      }
    }
    if (!mounted) return;
    final progress = _ml.validator.progress(DateTime.now().millisecondsSinceEpoch);
    if (kScanLog) {
      if (issue != null) {
        _log('AgroScan f${f.seq} dilewati: $issue (gerak ${f.motion?.toStringAsFixed(0) ?? '-'}°/s)');
      } else if (_submitSeq == f.seq) {
        final v = f.view;
        _log('${scanLogLine(f.seq, _ml, progress)} | view ${v == null ? '-' : '${v.left.toStringAsFixed(2)},${v.top.toStringAsFixed(2)},${v.right.toStringAsFixed(2)},${v.bottom.toStringAsFixed(2)}'}');
        _dbg?.frame(f.seq, f.jpg);
      }
    }
    if (issue != null) {
      // kotak lama tidak dikirim: posisinya sudah tidak sesuai dengan gambar saat HP bergerak
      _send(frameResultMsg(
        seq: f.seq,
        progress: progress,
        stage: UnityStage.detect,
        hint: issue == 'bergerak'
            ? tr('Tahan HP tetap diam', 'Hold the phone still')
            : tr('Cahaya kurang · cari tempat lebih terang', 'Too dark · find more light'),
      ));
      return;
    }
    final boxes = arDisplayBoxes(_ml.detections, grid: _ml.lastOutput?.plantGrid);
    _send(frameResultMsg(
      seq: f.seq,
      boxes: boxes,
      progress: progress,
      stage: stageFor(riceInView: _ml.riceInView, progress: progress),
      hint: _ml.riceInView ? null : tr('Arahkan kamera ke daun padi', 'Point the camera at rice leaves'),
    ));
  }

  /// Hasil stabil ±1,5 detik: diagnosis PHM v5 (kamera + sensor + fase tanaman), simpan ke Riwayat,
  /// lalu kirim ke Unity sebagai label.
  void _onValidated(PlantHealthResult h, ValidationEvent ev, List<Detection> dets, FrameInput frame) {
    if (kScanLog) {
      _log('AgroScan VALID ${h.caseId} ${h.term} ${h.label ?? '-'} ${_pct(h.score)}% risk ${h.risk} '
          'cnn ${h.cnnTop ?? '-'} ${_pct(h.cnnConf)} yolo ${_pct(h.yoloTop)} kotak ${dets.length} lain ${h.alsoDetected}'
          '${_placing ? ' (diabaikan: label sebelumnya masih diproses)' : ''}');
    }
    if (_placing) return;
    // PHM v5: "tampak sehat" (K4) dan "dugaan" dari klasifikasi seluruh gambar (K5) sah tanpa kotak YOLO;
    // labelnya ditempel di tengah layar. Uji sampel golden: YOLO v3 tidak membuat kotak pada 4 dari 5 foto
    // sawah berpenyakit yang dikenali benar oleh CNN, jadi K5 tidak boleh dibuang.
    if (dets.isEmpty && h.status != 'sehat' && h.caseId != 'K5') {
      _ml.resetValidation();
      return;
    }
    _placing = true;
    final seq = _submitSeq;
    unawaited(_place(h, ev, dets, frame, seq).whenComplete(() {
      _placing = false;
      _ml.resetValidation(); // siap memvalidasi tanaman berikutnya
    }));
  }

  Future<void> _place(PlantHealthResult h, ValidationEvent ev, List<Detection> dets, FrameInput frame, int seq) async {
    // Label ditempel pada gejala penyakit yang dilaporkan, bukan pada kotak kelas lain yang skornya lebih tinggi.
    final own = [for (final d in dets) if (d.label == h.label) d];
    final (u, v) = anchorPoint(own);
    ({Uint8List rgba, int width, int height})? p;
    try {
      p = frame.previewRgba(width: 240);
    } catch (_) {}
    var maturity = 50;
    if (p != null) {
      try {
        maturity = scanService.analyzeFrame(p.rgba).maturity;
      } catch (_) {}
    }
    // PHM v5: label dari kamera; data IoT dan fase tanaman menilai apakah lingkungan mendukung penyakit itu.
    final d = describeHealth(h, cfg: _ml.config);
    final advice = d.recommendations;
    final r = scanResultOf(h, [for (final d in dets) if (d.label == h.label || d.conf >= _ml.config.uncertainBelow) d], maturity: maturity);
    final saved = await _saveToHistory(r, h, ev, p);
    final id = 'u${_nextId++}';
    _results[id] = r;
    _lastResult = r;
    unawaited(HapticFeedback.mediumImpact()); // getar singkat: hasil sudah stabil dan label ditempel
    _send(validatedMsg(
      id: id,
      u: u,
      v: v,
      seq: seq,
      box: anchorBox(own),
      label: h.label,
      title: h.label == 'Healthy'
          ? tr('Tampak Sehat', 'Looks Healthy')
          : (h.term == 'dugaan'
              ? tr('Dugaan ${kNamaPenyakit[h.label] ?? ''}', 'Suspected ${kNamaPenyakit[h.label] ?? ''}')
              : (kNamaPenyakit[h.label] ?? d.title)),
      status: h.status,
      term: h.term,
      risk: h.risk,
      riskWhy: riskWhyText(h),
      level: h.level,
      color: kWarnaKelas[h.label] ?? Colors.white,
      score: h.score,
      advice: advice,
      check: phmCheckJson(h),
      saved: saved,
    ));
  }

  /// Simpan hasil tervalidasi ke Riwayat (sumber 'ar').
  Future<bool> _saveToHistory(ScanResult r, PlantHealthResult h, ValidationEvent ev, ({Uint8List rgba, int width, int height})? p) async {
    if (kScanLog) {
      _log('AgroScan tidak disimpan ke Riwayat (build uji AGRO_SCAN_LOG)');
      return false;
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    final key = h.label ?? '-';
    final prev = _saved[key];
    if (prev != null && now - prev < _resaveMs) return false;
    _saved[key] = now;
    final rec = app.addScan(r, DateTime.fromMillisecondsSinceEpoch(ev.startMs), source: 'ar');
    if (p != null) {
      try {
        scanThumbs[rec.time.millisecondsSinceEpoch] = ScanThumb(await ScanSession.encodePng(p.rgba, p.width, p.height), p.width, p.height);
        app.refresh();
      } catch (_) {}
    }
    return true;
  }

  /// Halaman lain di atas Scan AR (mis. Tanya AgroLens): Unity dijeda selama halaman itu terbuka agar
  /// kamera, ARCore, dan analisis tidak terus berjalan di belakang (panas dan boros baterai).
  Future<void> _openOver(Widget page) async {
    _send(commandMsg('pause'));
    try {
      pauseUnity();
    } catch (_) {}
    await Navigator.push(context, MaterialPageRoute(builder: (_) => page));
    if (!mounted || _leaving) return;
    try {
      resumeUnity();
    } catch (_) {}
    _send(commandMsg('resume'));
  }

  /// Keluar: Unity dijeda dulu agar kamera ARCore dilepas sebelum halaman lain membuka kamera.
  Future<void> _leave() async {
    if (_leaving) return;
    setState(() => _leaving = true);
    _send(commandMsg('pause'));
    try {
      pauseUnity();
    } catch (_) {}
    await Future<void>.delayed(const Duration(milliseconds: 300));
    if (!mounted) return;
    Navigator.pop(context);
  }

  // ------------------------------------------------------------------ tampilan

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _leave();
        },
        child: Scaffold(
          backgroundColor: Colors.black,
          body: Stack(
            fit: StackFit.expand,
            children: [
              if (_phase == _Phase.running && !_leaving) EmbedUnity(onMessageFromUnity: _onUnity),
              if (_phase != _Phase.running)
                Center(child: _setupCard())
              else if (!_unityReady)
                Center(child: _loadingCard()),
            ],
          ),
        ),
      );

  Widget _loadingCard() => _card(
        _slow ? Icons.warning_amber_rounded : Icons.view_in_ar,
        _slow ? tr('Tampilan AR belum siap', 'AR view not ready') : tr('Memuat tampilan AR…', 'Loading the AR view…'),
        _slow
            ? tr('Tampilan AR belum merespons. Tunggu sebentar lagi, atau kembali lalu buka Scan AR lagi.',
                'The AR view is not responding yet. Wait a little longer, or go back and open AR Scan again.')
            : tr('Menyiapkan kamera AR dan model AI.', 'Preparing the AR camera and AI model.'),
        _slow
            ? OutlinedButton(onPressed: _leave, child: Text(tr('Kembali', 'Back')))
            : const SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 3)),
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
          tr('Mode AR membutuhkan kamera untuk menampilkan label pada tanaman. Bila izin pernah ditolak dengan "Jangan tanya lagi", '
                  'aktifkan kamera lewat Pengaturan aplikasi.',
              'AR mode needs the camera to show labels on plants. If the permission was denied with "Don\'t ask again", '
                  'enable the camera in the app settings.'),
          Column(mainAxisSize: MainAxisSize.min, children: [
            FilledButton(onPressed: _ensurePermission, child: Text(tr('Izinkan kamera', 'Allow camera'))),
            TextButton(onPressed: ArChannel.openAppSettings, child: Text(tr('Buka Pengaturan', 'Open Settings'))),
          ]),
        ),
      _ => (
          Icons.view_in_ar,
          tr('HP ini belum mendukung AR', 'This phone does not support AR yet'),
          tr('Scan AgroLens memakai ARCore dari Google, dan ARCore tidak tersedia di perangkat ini. Gunakan HP yang mendukung ARCore.',
              'AgroLens Scan uses Google ARCore, which is not available on this device. Use a phone that supports ARCore.'),
          FilledButton(onPressed: _leave, child: Text(tr('Kembali', 'Back'))),
        ),
    };
    return _card(icon, title, body, action);
  }

  Widget _card(IconData icon, String title, String body, Widget? action) => Container(
        margin: const EdgeInsets.all(24),
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 40),
            const SizedBox(height: 10),
            Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            Text(body, textAlign: TextAlign.center),
            if (action != null) ...[const SizedBox(height: 14), action],
          ],
        ),
      );
}

/// JPEG -> RGB 8-bit (memakai dart:ui, tanpa package tambahan).
Future<RgbImage> decodeJpegRgb(Uint8List jpg) async {
  final codec = await ui.instantiateImageCodec(jpg);
  final frame = await codec.getNextFrame();
  final img = frame.image;
  try {
    final bd = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (bd == null) throw StateError('dekode JPEG gagal');
    final rgba = bd.buffer.asUint8List(bd.offsetInBytes, bd.lengthInBytes);
    return RgbImage(img.width, img.height, rgbaToRgb(rgba, img.width, img.height));
  } finally {
    img.dispose();
    codec.dispose();
  }
}
