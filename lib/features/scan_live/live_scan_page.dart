// Halaman Scan real-time (SRS FR-14..FR-28): kamera langsung aktif, analisis tanpa ambil/unggah
// foto, kotak deteksi di atas kamera, hasil Plant Health Model, validasi stabil 1,5 detik.
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../ml/plant_health_model.dart';
import '../../ml/scan_worker.dart';
import '../../ml/sensor_reading.dart';
import 'camera_frame.dart';
import 'detection_painter.dart';
import 'scan_repository.dart';
import 'scan_session.dart';

const _hijau = Color(0xFF2E7D32);
const _krem = Color(0xFFFAF7F0);

class LiveScanPage extends StatefulWidget {
  final ScanRepository repository;
  final SensorSource sensors;
  final bool showDebugInfo;

  const LiveScanPage({
    super.key,
    required this.repository,
    this.sensors = const NoSensorSource(),
    this.showDebugInfo = true,
  });

  @override
  State<LiveScanPage> createState() => _LiveScanPageState();
}

class _LiveScanPageState extends State<LiveScanPage> with WidgetsBindingObserver {
  CameraController? _cam;
  CameraDescription? _desc;
  late final ScanSession _session;
  String? _camError;
  bool _unsupportedFormat = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    WidgetsBinding.instance.addObserver(this);
    _session = ScanSession(sensors: widget.sensors);
    _start();
  }

  Future<void> _start() async {
    await _session.init();
    if (_session.ready) await _initCamera();
  }

  Future<void> _initCamera() async {
    try {
      final cams = await availableCameras();
      if (cams.isEmpty) {
        setState(() => _camError = 'Kamera tidak ditemukan pada perangkat ini.');
        return;
      }
      _desc = cams.firstWhere((c) => c.lensDirection == CameraLensDirection.back, orElse: () => cams.first);
      final c = CameraController(
        _desc!,
        ResolutionPreset.medium,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.yuv420,
      );
      await c.initialize();
      if (!mounted) {
        await c.dispose();
        return;
      }
      await c.startImageStream(_onFrame);
      setState(() {
        _cam = c;
        _camError = null;
      });
    } on CameraException catch (e) {
      setState(() => _camError = _pesanKamera(e));
    }
  }

  String _pesanKamera(CameraException e) {
    switch (e.code) {
      case 'CameraAccessDenied':
      case 'CameraAccessDeniedWithoutPrompt':
        return 'Izin kamera ditolak. Aktifkan izin kamera untuk AgroLens di Pengaturan HP.';
      case 'CameraAccessRestricted':
        return 'Akses kamera dibatasi oleh perangkat.';
      default:
        return 'Kamera gagal dibuka (${e.code}): ${e.description ?? ''}';
    }
  }

  void _onFrame(CameraImage img) {
    if (_session.busy || !_session.ready) return;
    final f = yuvFromCameraImage(img);
    if (f == null) {
      if (!_unsupportedFormat) setState(() => _unsupportedFormat = true);
      return;
    }
    _session.submit(FrameInput.fromYuv(f, rotation: _desc!.sensorOrientation));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final c = _cam;
    if (state == AppLifecycleState.inactive || state == AppLifecycleState.paused) {
      if (c != null) {
        setState(() => _cam = null);
        c.dispose();
      }
    } else if (state == AppLifecycleState.resumed && _cam == null && _session.ready) {
      _initCamera();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cam?.dispose();
    _session.dispose();
    SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    super.dispose();
  }

  Future<void> _simpan() async {
    final h = _session.validatedHealth, ev = _session.validatedEvent, i = _session.info;
    if (h == null || ev == null || i == null) return;
    setState(() => _saving = true);
    await widget.repository.save(ScanRecord.fromValidated(
      health: h,
      event: ev,
      modelYolo: i.yolo.version,
      modelCnn: i.cnn.version,
    ));
    if (!mounted) return;
    setState(() => _saving = false);
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Hasil pemeriksaan disimpan ke Riwayat')));
    _session.restart();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: ListenableBuilder(
          listenable: _session,
          builder: (context, _) {
            final cam = _cam;
            final err = _session.error ?? _camError;
            return Stack(
              children: [
                if (cam != null && cam.value.isInitialized)
                  Center(
                    child: CameraPreview(
                      cam,
                      child: CustomPaint(painter: DetectionPainter(_session.detections)),
                    ),
                  )
                else
                  Center(
                    child: err == null
                        ? const CircularProgressIndicator(color: Colors.white)
                        : Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(err, style: const TextStyle(color: Colors.white), textAlign: TextAlign.center),
                          ),
                  ),
                Positioned(top: 8, left: 8, child: _tombolKembali(context)),
                Positioned(top: 12, left: 64, right: 12, child: _statusPill()),
                if (_unsupportedFormat)
                  const Positioned(
                    top: 60,
                    left: 12,
                    right: 12,
                    child: Text('Format frame kamera tidak didukung pada perangkat ini.',
                        style: TextStyle(color: Colors.orangeAccent)),
                  ),
                Positioned(left: 12, right: 12, bottom: 12, child: _kartuHasil()),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _tombolKembali(BuildContext context) => Material(
        color: Colors.black45,
        shape: const CircleBorder(),
        child: IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.white),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
      );

  Widget _statusPill() {
    final out = _session.lastOutput;
    final validated = _session.validator.isValidated;
    final txt = !_session.ready
        ? 'Memuat model…'
        : validated
            ? 'Hasil tervalidasi'
            : 'Memindai… arahkan kamera ke daun padi';
    final perf = (widget.showDebugInfo && out != null)
        ? '  ·  ${_session.fps.toStringAsFixed(1)} fps · ${out.totalMs.toStringAsFixed(0)} ms '
            '(pra ${out.preprocessMs.toStringAsFixed(0)} · yolo ${out.yoloMs.toStringAsFixed(0)} · '
            'cnn ${out.cnnMs.toStringAsFixed(0)})'
        : '';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(20)),
      child: Row(
        children: [
          Icon(validated ? Icons.verified : Icons.center_focus_strong,
              color: validated ? Colors.lightGreenAccent : Colors.white, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text('$txt$perf', style: const TextStyle(color: Colors.white, fontSize: 12), maxLines: 2),
          ),
        ],
      ),
    );
  }

  Widget _kartuHasil() {
    final validated = _session.validatedHealth;
    final h = validated ?? _session.health;
    if (h == null) return const SizedBox.shrink();
    final d = describeHealth(h, cfg: _session.config);
    final progress = _session.validationProgress();
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: _krem, borderRadius: BorderRadius.circular(20)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(d.title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: _hijau)),
          const SizedBox(height: 2),
          Text(d.subtitle, style: const TextStyle(fontSize: 13, color: Colors.black87)),
          const SizedBox(height: 8),
          for (final n in d.notes.take(3))
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text('• $n', style: const TextStyle(fontSize: 12, color: Colors.black87)),
            ),
          if (validated != null) ...[
            const SizedBox(height: 4),
            Text('Saran: ${d.recommendations.first}', style: const TextStyle(fontSize: 12)),
          ],
          const SizedBox(height: 10),
          if (validated == null)
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 6,
                color: _hijau,
                backgroundColor: Colors.black12,
              ),
            )
          else
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: _hijau),
                    onPressed: _saving ? null : _simpan,
                    icon: const Icon(Icons.save_alt),
                    label: const Text('Simpan ke Riwayat'),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(onPressed: _session.restart, child: const Text('Pindai ulang')),
              ],
            ),
          const SizedBox(height: 8),
          const Text(
            'Kotak di layar adalah visualisasi hasil analisis, bukan diagnosis. $kDisclaimer',
            style: TextStyle(fontSize: 10, color: Colors.black54),
          ),
        ],
      ),
    );
  }
}
