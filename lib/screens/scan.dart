import 'dart:async';
import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../l10n.dart';
import '../data.dart';
import '../features/ar/ar_channel.dart';
import '../features/ar/ar_scan_page.dart';
import '../features/ar/unity_scan_page.dart';
import '../features/scan_live/app_bridge.dart';
import '../features/scan_live/camera_frame.dart';
import '../features/scan_live/detection_painter.dart';
import '../features/scan_live/scan_detail_sheet.dart';
import '../features/scan_live/scan_attempt.dart';
import '../features/scan_live/scan_session.dart';
import '../ml/detection.dart';
import '../ml/plant_health_model.dart';
import '../ml/scan_validator.dart';
import '../ml/sensor_validation.dart';
import '../ml/frame_input.dart';
import '../state.dart';
import 'chat.dart';
import 'common.dart';
import 'done.dart';

enum _Stage { scanning, result, failed }

/// Alur (SRS FR-14..FR-28): kamera langsung aktif -> frame dianalisis real-time (tanpa ambil/upload foto)
/// -> hasil divalidasi bila stabil ±1,5 detik -> Plant Health Model + data sensor -> overlay AR -> Ask AgroLens.
/// v3 (ML): analisis memakai YOLO26n + CNN MobileNetV3 on-device (ScanSession). Hasil tervalidasi
/// otomatis disimpan ke Riwayat (app.addScan) beserta gambar frame & kotak deteksi.
/// Model gagal dimuat -> mode cadangan analisis warna, hanya untuk frame kamera yang memuat tanaman.
/// Batas deteksi 60 detik (ScanAttempt): berhasil begitu objek padi tervalidasi; bila batas tercapai
/// -> status "Deteksi belum berhasil" + Pindai ulang. Tanpa kamera tidak ada hasil (tidak ada keluaran statis).
class ScanPage extends StatefulWidget {
  const ScanPage({super.key});
  @override
  State<ScanPage> createState() => _ScanPageState();
}

class _ScanPageState extends State<ScanPage> {
  static const _interval = Duration(milliseconds: 500);
  static const _minValid = Duration(milliseconds: 1500);

  _Stage stage = _Stage.scanning;
  CameraController? cam;
  CameraDescription? _desc;
  String? camError;
  // ---- ML on-device ----
  final ScanSession _ml = ScanSession(sensors: const AppSensorSource());
  int _maturity = 50; // kematangan dari analisis warna (model ML tidak menilai kematangan)
  bool camChecked = false, streaming = false;
  ScanResult? live, result;
  final List<ScanResult> window = [];
  DateTime started = DateTime.now(), _lastFrame = DateTime(0);
  int frames = 0;
  Timer? sim;
  ChatThread? thread;
  // ---- batas waktu deteksi (60 detik) ----
  ScanAttempt? _attempt;
  Timer? _deadline, _tick;
  String? _failReason;
  Object? _lastOut; // keluaran inferensi terakhir yang sudah dihitung sebagai frame
  Future<void>? _mlLoad; // pemuatan model berjalan bersamaan dengan kamera (FR-20)
  // ---- hanya objek padi: peringatan bila kamera tidak mengarah ke padi ----
  static const _riceWarnAfter = Duration(milliseconds: 1500); // tanpa objek padi selama ini -> pop-up
  DateTime? _noRiceSince;
  bool _riceWarn = false;
  double? _frameAspect; // lebar/tinggi frame analisis (orientasi tampilan), untuk memetakan kotak ke pratinjau

  @override
  void initState() {
    super.initState();
    _ml.onValidated = _onMlValidated;
    _ml.addListener(_onMlUpdate);
    _boot();
  }

  Future<void> _boot() async {
    // FR-20: kamera langsung aktif. Model .tflite dimuat BERSAMAAN dengan kamera, bukan sebelum kamera;
    // aliran frame untuk deteksi baru dimulai setelah model siap. Web (pratinjau) memakai mode simulasi.
    _mlLoad = kIsWeb ? Future<void>.value() : _ml.init();
    await _initCam();
  }

  /// Menunggu model selesai dimuat (sekali), lalu mencatat versi model yang benar-benar dipakai (NFR-17).
  Future<void> _awaitModel() async {
    await _mlLoad;
    if (!mounted) return;
    final i = _ml.info;
    if (_ml.ready && i != null) activeModelVersion = '${i.yolo.version} + ${i.cnn.version} · $kPhmVersion';
    if (!_ml.ready && camError == null) {
      camError = kIsWeb
          ? tr('Model AI hanya tersedia di Android.', 'The AI model is only available on Android.')
          : tr('Model AI gagal dimuat, memakai analisis warna (cadangan).', 'The AI model failed to load; using color analysis (fallback).');
    }
  }

  Future<void> _initCam() async {
    try {
      final cams = await availableCameras();
      if (cams.isEmpty) throw 'tidak ada kamera';
      final desc = _desc = cams.firstWhere((x) => x.lensDirection == CameraLensDirection.back, orElse: () => cams.first);
      final c = CameraController(
        desc,
        ResolutionPreset.medium,
        enableAudio: false,
        imageFormatGroup: defaultTargetPlatform == TargetPlatform.iOS ? ImageFormatGroup.bgra8888 : ImageFormatGroup.yuv420,
      );
      await c.initialize();
      if (!mounted) {
        c.dispose();
        return;
      }
      setState(() => cam = c); // pratinjau kamera tampil, sementara model mungkin masih dimuat
    } catch (_) {
      if (mounted) setState(() => camError = tr('Kamera tidak tersedia, memakai mode simulasi.', 'Camera unavailable; using simulation mode.'));
    }
    if (!mounted) return;
    await _awaitModel();
    if (!mounted) return;
    setState(() => camChecked = true);
    _start();
  }

  Future<void> _start() async {
    _ml.resetValidation();
    _advice = const [];
    _cancelTimers();
    setState(() {
      stage = _Stage.scanning;
      started = DateTime.now();
      window.clear();
      frames = 0;
      live = result = null;
      thread = null;
      _attempt = null;
      _failReason = null;
      _noRiceSince = null;
      _riceWarn = false;
    });
    final c = cam;
    if (c != null && !kIsWeb) {
      try {
        if (c.value.isPreviewPaused) await c.resumePreview(); // dibekukan saat hasil ditampilkan
        await c.startImageStream(_onFrame);
        streaming = true;
        if (!mounted) return;
        // Batas 60 detik dihitung sejak kamera mulai mengirim frame untuk dideteksi.
        final a = _attempt = ScanAttempt();
        started = a.startedAt;
        _deadline = Timer(a.limit, _onTimeout);
        _tick = Timer.periodic(const Duration(seconds: 1), (_) {
          if (!mounted || stage != _Stage.scanning) return;
          if (a.checkTimeout(DateTime.now())) {
            _onTimeout();
          } else {
            setState(() {}); // hitung mundur
          }
        });
        setState(() {});
        return;
      } catch (_) {}
    }
    // Tanpa aliran frame kamera tidak ada objek yang bisa dideteksi: tidak membuat hasil simulasi/statis.
    if (mounted) _fail(tr('Kamera tidak tersedia atau tidak dapat mengirim gambar, sehingga deteksi tidak dapat dilakukan.', 'The camera is unavailable or cannot send images, so detection cannot run.'));
  }

  void _cancelTimers() {
    _deadline?.cancel();
    _tick?.cancel();
    _deadline = _tick = null;
  }

  /// Batas waktu tercapai tanpa objek padi yang tervalidasi: hentikan kamera, tidak menyimpan apa pun.
  Future<void> _onTimeout() async {
    final a = _attempt;
    if (!mounted || stage != _Stage.scanning || a == null) return;
    a.expire();
    if (!a.timedOut) return; // sudah berhasil lebih dulu
    _fail(a.failureReason); // stage langsung berubah: frame & validasi yang terlambat diabaikan
    await _stop();
    _ml.resetValidation();
  }

  void _fail(String reason) {
    _cancelTimers();
    setState(() {
      stage = _Stage.failed;
      _failReason = reason;
      live = null;
      window.clear();
    });
  }

  /// Pindai ulang: kamera belum siap -> inisialisasi ulang kamera, selain itu mulai percobaan baru.
  void _retry() {
    if (cam == null && !kIsWeb) {
      setState(() {
        camChecked = false;
        camError = null;
        stage = _Stage.scanning;
      });
      _initCam();
    } else {
      _start();
    }
  }

  /// Bekukan pratinjau saat hasil tampil, agar kotak deteksi tetap tepat pada objek yang dianalisis
  /// (sebelumnya pratinjau tetap bergerak sementara kotak diam di posisi frame tervalidasi).
  Future<void> _freezePreview() async {
    try {
      final c = cam;
      if (c != null && c.value.isInitialized && !c.value.isPreviewPaused) await c.pausePreview();
    } catch (_) {}
  }

  Future<void> _stop() async {
    _cancelTimers();
    sim?.cancel();
    sim = null;
    if (streaming) {
      streaming = false;
      try {
        await cam?.stopImageStream();
      } catch (_) {}
    }
  }

  /// Pindah ke Scan AR (ARCore). Kamera harus dilepas dulu karena ARCore memegang kamera sendiri.
  Future<void> _openAr() async {
    await _stop();
    final c = cam;
    if (mounted) setState(() => cam = null);
    try {
      await c?.dispose();
    } catch (_) {}
    if (!mounted) return;
    // Tampilan Unity bila ikut APK; bila tidak (mis. build tanpa android/unityLibrary), Scan AR native.
    final unity = await ArChannel.hasUnity();
    if (!mounted) return;
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (_) => unity ? const UnityScanPage() : const ArScanPage()),
    );
  }

  void _onFrame(CameraImage img) {
    if (stage != _Stage.scanning) return;
    final rot = _desc?.sensorOrientation ?? 90;
    _frameAspect = rot % 180 == 90 ? img.height / img.width : img.width / img.height;
    // ML on-device: kirim frame bila worker sedang tidak sibuk (frame lain dilewati).
    if (_ml.ready) {
      if (_ml.busy) return;
      final f = yuvFromCameraImage(img);
      if (f != null) {
        try {
          final px = _sample(img);
          if (px != null) _maturity = scanService.analyzeFrame(px).maturity;
        } catch (_) {}
        _ml.submit(FrameInput.fromYuv(f, rotation: _desc?.sensorOrientation ?? 90));
        return;
      }
    }
    // Mode cadangan analisis warna (model tidak tersedia / format frame tidak didukung).
    final now = DateTime.now();
    if (now.difference(_lastFrame) < _interval) return;
    _lastFrame = now;
    Uint8List? px;
    try {
      px = _sample(img);
    } catch (_) {}
    // Hanya frame yang benar-benar memuat tanaman yang dianalisis; selain itu jendela validasi diulang.
    if (px == null || plantPixelRatio(px) < kMinPlantRatio) {
      if (!mounted) return;
      _attempt?.frame(object: false);
      _trackRice(false);
      setState(() {
        frames++;
        live = null;
        window.clear();
      });
      return;
    }
    _feed(scanService.analyzeFrame(px));
  }

  /// Ambil 48x64 sampel piksel RGBA dari frame kamera (YUV420/NV21 Android, BGRA iOS).
  static Uint8List? _sample(CameraImage img) {
    const gw = 48, gh = 64;
    final w = img.width, h = img.height, p = img.planes;
    final out = Uint8List(gw * gh * 4);
    final bgra = img.format.group == ImageFormatGroup.bgra8888;
    var o = 0;
    for (var gy = 0; gy < gh; gy++) {
      final y = ((gy * 2 + 1) * h) ~/ (gh * 2);
      for (var gx = 0; gx < gw; gx++) {
        final x = ((gx * 2 + 1) * w) ~/ (gw * 2);
        int r, g, b;
        if (bgra) {
          final i = y * p[0].bytesPerRow + x * 4;
          b = p[0].bytes[i];
          g = p[0].bytes[i + 1];
          r = p[0].bytes[i + 2];
        } else {
          final yy = p[0].bytes[y * p[0].bytesPerRow + x];
          int u, v;
          if (p.length >= 3) {
            final i = (y >> 1) * p[1].bytesPerRow + (x >> 1) * (p[1].bytesPerPixel ?? 1);
            u = p[1].bytes[i] - 128;
            v = p[2].bytes[i] - 128;
          } else {
            // NV21: V,U berselang-seling setelah bidang Y
            final vu = p.length == 2 ? p[1].bytes : p[0].bytes;
            final i = (p.length == 2 ? 0 : w * h) + (y >> 1) * (p.length == 2 ? p[1].bytesPerRow : w) + (x & ~1);
            v = vu[i] - 128;
            u = vu[i + 1] - 128;
          }
          r = cl(yy + 1.402 * v, 0, 255);
          g = cl(yy - .344 * u - .714 * v, 0, 255);
          b = cl(yy + 1.772 * u, 0, 255);
        }
        out[o++] = r;
        out[o++] = g;
        out[o++] = b;
        out[o++] = 255;
      }
    }
    return out;
  }

  /// Saran tindakan hasil tervalidasi: dari Plant Health Model lalu dari validasi sensor.
  List<String> _advice = const [];

  /// Hasil ML per frame -> ScanResult untuk tampilan (judul, skor, catatan, kotak deteksi).
  /// [check] = validasi sensor IoT (hanya untuk hasil tervalidasi).
  ScanResult? _fromHealth(PlantHealthResult? h, List<Detection> dets, {SensorValidation? check}) {
    if (h == null) return null;
    final d = describeHealth(h, cfg: _ml.config);
    if (check != null) _advice = combinedAdvice(d.recommendations, check);
    final note = [d.subtitle, ...d.notes].join('. ');
    return ScanResult(healthScoreOf(h), _maturity, h.status == 'terindikasi', note,
        conf: (h.score * 100).round().clamp(0, 100),
        spot: spotFreeOf(dets),
        title: d.title,
        label: h.label,
        level: h.level,
        advice: (check == null ? d.recommendations : _advice).join(' '),
        phmStatus: h.status,
        detections: dets,
        check: check);
  }

  void _onMlUpdate() {
    if (!mounted || stage != _Stage.scanning || _ml.health == null) return;
    final out = _ml.lastOutput;
    if (!identical(out, _lastOut)) {
      _lastOut = out;
      _attempt?.frame(object: _ml.detections.isNotEmpty); // objek = kotak YOLO pada objek padi
      _trackRice(_ml.riceInView);
    }
    setState(() {
      frames++;
      live = _fromHealth(_ml.health, _ml.detections);
    });
  }

  /// Validasi ML (stabil ±1,5 detik) -> simpan otomatis ke Riwayat beserta gambar frame.
  Future<void> _onMlValidated(PlantHealthResult h, ValidationEvent ev, List<Detection> dets, FrameInput frame) async {
    if (!mounted || stage != _Stage.scanning) return;
    // Berhasil hanya bila frame memuat objek padi (kotak YOLO) dan masih dalam batas 60 detik.
    final a = _attempt;
    if (a == null || !a.succeed(DateTime.now(), hasObject: dets.isNotEmpty)) {
      if (a != null && !a.finished) _ml.resetValidation();
      return;
    }
    _cancelTimers();
    // Kamera (Plant Health Model) mendiagnosis, sensor IoT memvalidasi dan mencari penyebab daun menguning.
    final r = _fromHealth(h, dets, check: sensorCheckFor(h, _maturity))!;
    setState(() {
      result = r;
      stage = _Stage.result;
    });
    await _stop();
    await _freezePreview();
    ScanThumb? thumb;
    try {
      final p = frame.previewRgba(width: 240);
      thumb = ScanThumb(await ScanSession.encodePng(p.rgba, p.width, p.height), p.width, p.height);
    } catch (_) {}
    final rec = app.addScan(r, DateTime.fromMillisecondsSinceEpoch(ev.startMs));
    if (thumb != null) {
      scanThumbs[rec.time.millisecondsSinceEpoch] = thumb;
      app.refresh();
    }
  }

  /// Pop-up "Arahkan kamera ke arah padi": muncul bila tidak ada objek padi selama [_riceWarnAfter],
  /// hilang begitu objek padi terdeteksi lagi. Tidak menghentikan kamera maupun deteksi.
  void _trackRice(bool rice) {
    if (rice) {
      _noRiceSince = null;
      _riceWarn = false;
      return;
    }
    final now = DateTime.now();
    _noRiceSince ??= now;
    if (now.difference(_noRiceSince!) >= _riceWarnAfter) _riceWarn = true;
  }

  void _feed(ScanResult r) {
    if (!mounted || stage != _Stage.scanning) return;
    _attempt?.frame(object: true);
    _trackRice(true);
    setState(() {
      frames++;
      live = r;
      window.add(r);
      if (window.length > 3) window.removeAt(0);
    });
    final mats = window.map((e) => e.maturity);
    final stable = window.length == 3 && mats.reduce((a, b) => a > b ? a : b) - mats.reduce((a, b) => a < b ? a : b) <= 8 && window.every((e) => e.pest == r.pest);
    if (stable && DateTime.now().difference(started) >= _minValid) _validate();
  }

  /// Hasil stabil -> frame median jendela -> Plant Health Model (visual + sensor) -> simpan ke Riwayat.
  Future<void> _validate() async {
    final a = _attempt;
    if (a == null || !a.succeed(DateTime.now(), hasObject: true)) return;
    _cancelTimers();
    final visual = ([...window]..sort((a, b) => a.maturity.compareTo(b.maturity)))[window.length ~/ 2];
    final r = plantHealthModel.assess(visual, sensorNotifier.value, app.availableSensors);
    setState(() {
      result = r;
      stage = _Stage.result;
    });
    await _stop();
    await _freezePreview();
    app.addScan(r, started, model: kFallbackModel); // bukan hasil model AI (NFR-17)
  }

  /// Ask AgroLens: halaman percakapan penuh dengan konteks hasil scan (SRS 4.6 no. 6); satu percakapan per sesi scan.
  void _ask(ScanResult r) => Navigator.push(context, MaterialPageRoute(builder: (_) => ChatPage(ctx: r, thread: thread, onThread: (t) => thread = t)));

  void _detail(ScanResult r) => showScanDetail(
        context,
        title: r.label == 'Healthy' ? tr('Padi Sehat', 'Healthy Rice') : (kNamaPenyakit[r.label] ?? r.headline),
        status: r.phmStatus ?? 'tidak_pasti',
        conf: r.conf,
        level: r.level,
        advice: _advice.isNotEmpty ? _advice : [if (r.advice != null) r.advice!],
        check: r.check,
        color: kWarnaKelas[r.label] ?? kGreen,
      );

  void _rescan() {
    if (stage == _Stage.result && camChecked) _start();
    if (stage == _Stage.failed) _retry();
  }

  @override
  void dispose() {
    _cancelTimers();
    sim?.cancel();
    cam?.dispose();
    _ml.removeListener(_onMlUpdate);
    _ml.dispose();
    super.dispose();
  }

  Widget _bg() {
    final c = cam;
    if (c != null && c.value.isInitialized) {
      final size = MediaQuery.of(context).size;
      var scale = size.aspectRatio * c.value.aspectRatio;
      if (scale < 1) scale = 1 / scale;
      final dets = stage == _Stage.scanning ? _ml.detections : (result?.detections ?? const <Detection>[]);
      // Pratinjau diperbesar sampai menutupi layar (tepinya terpotong). Kotak deteksi digambar di lapisan
      // seukuran layar, bukan di dalam pratinjau, agar kotak dan label tidak ikut terpotong di luar layar.
      final portrait = MediaQuery.orientationOf(context) == Orientation.portrait;
      final previewAspect = portrait ? 1 / c.value.aspectRatio : c.value.aspectRatio;
      return Stack(fit: StackFit.expand, children: [
        ClipRect(child: Transform.scale(scale: scale, child: Center(child: CameraPreview(c)))),
        CustomPaint(
          painter: DetectionPainter(dets, frameAspect: _frameAspect, previewAspect: previewAspect, insets: MediaQuery.paddingOf(context)),
        ),
      ]);
    }
    return AppImage('rice_close', fallback: gradientBox(const [Color(0xFFB8C93A), Color(0xFFD9A441), Color(0xFF8A6A2A)]));
  }

  @override
  Widget build(BuildContext context) => NavScaffold(
        onScan: _rescan,
        body: Stack(fit: StackFit.expand, children: [
          _bg(),
          Container(color: Colors.black.withOpacity(.1)),
          SafeArea(child: switch (stage) { _Stage.scanning => scanning(), _Stage.result => resultView(), _Stage.failed => failedView() }),
        ]),
      );

  Widget topBar() => Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          // Judul mengecil bila ruang sempit (tombol AR + Realtime CV), agar tidak overflow.
          Expanded(
              child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(tr('Scan Tanaman', 'Plant Scan'), style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.bold)))),
          const SizedBox(width: 8),
          if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) ...[
            GestureDetector(
              onTap: _openAr,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(color: Colors.amber, borderRadius: BorderRadius.circular(24)),
                child: const Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.view_in_ar, size: 18), SizedBox(width: 6), Text('AR', style: TextStyle(fontWeight: FontWeight.w800))]),
              ),
            ),
            const SizedBox(width: 8),
          ],
          Container(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10), decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(24)), child: const Row(mainAxisSize: MainAxisSize.min, children: [CircleAvatar(radius: 6, backgroundColor: Color(0xFFE5393A)), SizedBox(width: 8), Text('Realtime CV', style: TextStyle(fontWeight: FontWeight.w800))])),
        ]),
      );

  Widget scanning() {
    final step = !camChecked ? 0 : (frames == 0 ? 1 : 2);
    Widget s(int i, String t) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 14),
          child: Row(children: [
            SizedBox(width: 22, child: step > i ? const Icon(Icons.check, color: Color(0xFF2E7D32), size: 20) : (step == i ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black87)) : const Icon(Icons.circle_outlined, color: Colors.black45, size: 18))),
            const SizedBox(width: 14),
            Flexible(child: Text(t, style: TextStyle(fontWeight: step == i ? FontWeight.w800 : FontWeight.w400, color: step > i ? const Color(0xFF2E7D32) : (step == i ? Colors.black : Colors.black54), fontSize: 16))),
          ]),
        );
    final l = live;
    return Column(children: [
      topBar(),
      Padding(
          padding: const EdgeInsets.fromLTRB(40, 20, 40, 0),
          child: Text(tr('Arahkan kamera ke bagian tanaman padi yang ingin diperiksa.', 'Point the camera at the part of the rice plant you want to check.'),
              textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 16, shadows: [Shadow(blurRadius: 6, color: Colors.black54)]))),
      if (camError != null) Padding(padding: const EdgeInsets.only(top: 10), child: pill(camError!, bg: Colors.black54, fg: Colors.white)),
      if (!camChecked && camError == null && !kIsWeb) Padding(padding: const EdgeInsets.only(top: 10), child: pill(tr('Menyiapkan model AI dan kamera…', 'Preparing the AI model and camera…'), bg: Colors.black54, fg: Colors.white)),
      if (_attempt != null)
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: pill(tr('Batas deteksi ${_mmss(_attempt!.remaining(DateTime.now()))}', 'Detection limit ${_mmss(_attempt!.remaining(DateTime.now()))}'), bg: Colors.black54, fg: Colors.white),
        ),
      Expanded(
        child: Center(
          child: SizedBox(
            width: 260, height: 290,
            child: Stack(alignment: Alignment.center, children: [
              const Positioned.fill(child: CornerFrame()),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 200),
                child: _riceWarn ? _riceWarning() : (frames > 0 ? _analyzingBadge(l) : const SizedBox.shrink()),
              ),
            ]),
          ),
        ),
      ),
      if (frames == 0) const SizedBox(height: 104) else Container(
        margin: const EdgeInsets.fromLTRB(10, 0, 10, 104), padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(30)),
        child: Column(children: [
          s(0, tr('Kamera smartphone aktif', 'Smartphone camera active')),
          s(1, tr('Deteksi tanaman padi', 'Detecting rice plants')),
          s(2, tr('Analisis malai & daun', 'Analyzing panicles & leaves')),
          s(3, tr('Membuat AR overlay', 'Building the AR overlay')),
        ]),
      ),
    ]);
  }

  /// Pop-up peringatan: kamera tidak mengarah ke objek padi.
  Widget _riceWarning() => Semantics(
        key: const ValueKey('rice-warning'),
        liveRegion: true,
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 8),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
            boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 12, offset: Offset(0, 4))],
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.warning_amber_rounded, color: Color(0xFFF2A100), size: 28),
            const SizedBox(width: 10),
            Flexible(child: Text(tr('Arahkan kamera ke arah padi', 'Point the camera at rice'), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: Color(0xFF1F2E1F)))),
          ]),
        ),
      );

  /// Penanda tengah layar (SRS 4.6 no. 5): lingkaran "MENGANALISIS" saat tanaman terdeteksi.
  Widget _analyzingBadge(ScanResult? l) => Column(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: 108, height: 108, alignment: Alignment.center,
          decoration: BoxDecoration(color: kLime.withOpacity(.92), shape: BoxShape.circle),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('🌾', style: TextStyle(fontSize: 28)),
            const SizedBox(height: 4),
            Text(tr('MENGANALISIS', 'ANALYZING'), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900)),
          ]),
        ),
        if (_hint(l) != null) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
            child: Text(_hint(l)!, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
          ),
        ],
      ]);

  /// Arahan singkat dari hasil frame terakhir agar objek lebih cepat tervalidasi.
  String? _hint(ScanResult? l) {
    if (l == null) return tr('Tanaman padi belum terlihat', 'No rice plant visible yet');
    if (l.phmStatus == 'tidak_pasti') return tr('Dekatkan kamera ke daun', 'Move the camera closer to the leaves');
    if (l.detections.isNotEmpty) return tr('Daun padi terdeteksi · tahan kamera', 'Rice leaves detected · hold the camera');
    return null;
  }

  static String _mmss(Duration d) {
    final s = (d.inMilliseconds / 1000).ceil();
    return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  }

  /// Batas waktu tercapai / kamera tidak tersedia: status gagal + kesempatan memindai ulang.
  Widget failedView() {
    final a = _attempt;
    return Column(children: [
      topBar(),
      const Spacer(),
      cardBox(
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const CircleAvatar(backgroundColor: Color(0xFFFBDADA), child: Icon(Icons.search_off, color: Color(0xFFB02A2A))),
            const SizedBox(width: 12),
            Expanded(child: Text(tr('Deteksi belum berhasil', 'Detection not successful yet'), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800))),
          ]),
          const SizedBox(height: 10),
          Text(_failReason ?? '', style: const TextStyle(fontSize: 14)),
          if (a != null && a.timedOut) ...[
            const SizedBox(height: 6),
            Text(
                tr('Batas waktu ${a.limit.inSeconds} detik tercapai · ${a.frames} frame dianalisis. Hasil tidak disimpan ke Riwayat.',
                    'Time limit of ${a.limit.inSeconds} seconds reached · ${a.frames} frames analyzed. The result was not saved to History.'),
                style: const TextStyle(fontSize: 12, color: Colors.black54)),
          ],
          const SizedBox(height: 10),
          Text(tr('Dekatkan kamera ke daun padi, pastikan cahaya cukup, dan tahan kamera tetap stabil.', 'Bring the camera close to the rice leaves, make sure there is enough light, and hold the camera steady.'),
              style: const TextStyle(fontSize: 13)),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _retry,
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFF16210F), padding: const EdgeInsets.symmetric(vertical: 16)),
              icon: const Icon(Icons.refresh),
              label: Text(tr('Pindai ulang', 'Rescan'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            ),
          ),
        ]),
        margin: const EdgeInsets.fromLTRB(12, 8, 12, 100),
      ),
    ]);
  }

  Widget label(String t) => Container(padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12), decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(24)), child: Text(t, style: const TextStyle(fontWeight: FontWeight.w800)));

  Widget resultView() {
    final r = result!;
    final ripe = r.maturity >= 85;
    final sh = MediaQuery.of(context).size.height;
    Widget stat(Widget icon, String t, Widget value) => Column(children: [icon, Text(t, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800)), value]);
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
        child: Row(children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr('Padi · Oryza sativa', 'Rice · Oryza sativa'), style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold)),
            Text(
                tr('Fase ${r.phase.toLowerCase()} · ±${app.daysSincePlanting} HST · ${app.land == null ? 'sawah 2 ha' : 'sawah ${app.land!.areaText}'}',
                    '${r.phase} phase · ±${app.daysSincePlanting} DAP · ${app.land == null ? '2 ha field' : '${app.land!.areaText} field'}'), maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 12)),
          ])),
          const SizedBox(width: 10),
          GestureDetector(
            onTap: () => Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const DonePage())),
            child: Container(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9), decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(24)), child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const CircleAvatar(radius: 6, backgroundColor: Color(0xFF2E7D32)),
                  const SizedBox(width: 8),
                  Text(tr('Selesai', 'Done'), style: const TextStyle(fontWeight: FontWeight.w800)),
                ])),
          ),
        ]),
      ),
      const SizedBox(height: 10),
      label(tr('Malai ${ripe ? "masak" : "belum masak"} · ${r.maturity}%', 'Panicle ${ripe ? "ripe" : "not ripe"} · ${r.maturity}%')),
      Container(width: 2, height: 10, color: Colors.white),
      Expanded(
        child: LayoutBuilder(builder: (_, c) {
          final w = c.maxWidth, h = c.maxHeight;
          return Stack(clipBehavior: Clip.none, children: [
            // Mode simulasi: kotak AR dekoratif. Mode ML: kotak deteksi asli digambar di atas kamera (_bg).
            if (r.phmStatus == null) ...[
              Positioned(left: w * .27, right: w * .02, top: 0, bottom: h * .16, child: Container(decoration: BoxDecoration(border: Border.all(color: kLime, width: 3), borderRadius: BorderRadius.circular(18)))),
              Positioned(left: w * .33, width: w * .17, top: h * .28, bottom: 4, child: const DashBox(radius: 14)),
              Positioned(left: w * .4, right: w * .02, top: h * .6, height: h * .18, child: const DashBox(color: Color(0xFFF2A33A), radius: 24)),
            ],
            Positioned(
              left: w * .03, top: 4, bottom: 4,
              child: FittedBox(
                fit: BoxFit.scaleDown, alignment: Alignment.topLeft,
                child: Container(
                  width: 110, padding: const EdgeInsets.symmetric(vertical: 16),
                  decoration: BoxDecoration(color: kLime, borderRadius: BorderRadius.circular(30)),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    stat(const Icon(Icons.favorite_border), tr('KESEHATAN', 'HEALTH'), Text('${r.health}%', style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900))),
                    const SizedBox(height: 12),
                    stat(const Text('🌾', style: TextStyle(fontSize: 22)), tr('KEMATANGAN', 'MATURITY'), Text('${r.maturity}%', style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900))),
                    const SizedBox(height: 12),
                    if (r.phmStatus == null)
                      stat(const Text('🐛', style: TextStyle(fontSize: 22)), tr('HAMA', 'PESTS'), Text(r.pest ? tr('ADA', 'YES') : tr('TIDAK\nADA', 'NONE'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900, height: 1.05)))
                    else
                      stat(const Text('🦠', style: TextStyle(fontSize: 22)), tr('PENYAKIT', 'DISEASE'), Text(kNamaPendek[r.label] ?? tr('TIDAK\nADA', 'NONE'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, height: 1.05))),
                  ]),
                ),
              ),
            ),
            Positioned(
                right: w * .02,
                bottom: 0,
                child: label(r.phmStatus == null
                    ? (ripe ? tr('Daun bendera mulai mengering', 'Flag leaf starting to dry') : tr('Daun masih hijau', 'Leaves still green'))
                    : tr('${r.detections.length} area terdeteksi · ${kNamaPenyakit[r.label] ?? '-'}', '${r.detections.length} areas detected · ${kNamaPenyakit[r.label] ?? '-'}'))),
          ]);
        }),
      ),
      ConstrainedBox(
        constraints: BoxConstraints(maxHeight: sh * .42),
        child: cardBox(
          SingleChildScrollView(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, runSpacing: 6, children: [
                Text(r.headline, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800)),
                pill(r.level == null ? r.harvest : tr('Keyakinan ${levelName(r.level)}', '${levelName(r.level)} confidence'), bg: kLime, fg: Colors.black, size: 13),
              ]),
              const SizedBox(height: 6),
              Text(r.note, maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.black54, fontSize: 14)),
              if (_attempt?.detectionTime != null) ...[
                const SizedBox(height: 4),
                Text(
                    tr('Objek padi tervalidasi dalam ${decStr(_attempt!.detectionTime!.inMilliseconds / 1000)} detik (batas ${_attempt!.limit.inSeconds} detik)',
                        'Rice object validated in ${decStr(_attempt!.detectionTime!.inMilliseconds / 1000)} s (limit ${_attempt!.limit.inSeconds} s)'),
                    style: const TextStyle(color: kGreen, fontSize: 12, fontWeight: FontWeight.w700)),
              ],
              if (r.check case final c?) ...[
                const SizedBox(height: 8),
                VerdictPill(c),
                const SizedBox(height: 4),
                Text(c.summary, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5)),
                if (c.others.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text('${tr('Kemungkinan lain', 'Other possibilities')}: ${othersText(c)}',
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.black54)),
                  ),
              ],
              if (r.advice != null && r.advice!.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text('${tr('Saran', 'Advice')}: ${_advice.isNotEmpty ? _advice.first : r.advice}', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
                if (r.phmStatus != null)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () => _detail(r),
                      style: TextButton.styleFrom(padding: EdgeInsets.zero, foregroundColor: kGreen),
                      icon: const Icon(Icons.fact_check_outlined, size: 18),
                      label: Text(tr('Lihat validasi sensor & semua saran', 'View sensor validation & all advice'), style: const TextStyle(fontWeight: FontWeight.w800)),
                    ),
                  ),
                Text(tr('Tersimpan otomatis ke Riwayat', 'Automatically saved to History'), style: const TextStyle(color: kGreen, fontSize: 12, fontWeight: FontWeight.w700)),
              ],
              const SizedBox(height: 12),
              Center(child: FilledButton(onPressed: () => _ask(r), style: FilledButton.styleFrom(backgroundColor: const Color(0xFF16210F), padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 16)), child: const Text('✨ Ask AgroLens', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)))),
              const SizedBox(height: 8),
              Text(tr('Informasi pendukung, bukan pengganti pemeriksaan ahli · AR hanya visualisasi · $modelVersion', 'Supporting information, not a substitute for expert examination · AR is visualization only · $modelVersion'), textAlign: TextAlign.center, style: const TextStyle(color: Colors.black38, fontSize: 10.5)),
            ]),
          ),
          margin: const EdgeInsets.fromLTRB(12, 8, 12, 100),
        ),
      ),
    ]);
  }
}
