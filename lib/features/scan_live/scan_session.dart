// Orkestrasi satu sesi Scan: memuat model, mengirim frame ke worker, menjalankan
// Plant Health Model + validator, dan menyimpan state terbaru untuk UI.
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../ml/detection.dart';
import '../../ml/model_info.dart';
import '../../ml/plant_health_model.dart';
import '../../ml/scan_validator.dart';
import '../../ml/scan_worker.dart';
import '../../ml/sensor_reading.dart';

class ScanSession extends ChangeNotifier {
  final SensorSource sensors;
  final PlantHealthConfig config;
  final ScanValidator validator;

  ScanSession({
    this.sensors = const NoSensorSource(),
    this.config = const PlantHealthConfig(),
    ScanValidator? validator,
  }) : validator = validator ?? ScanValidator();

  ModelInfo? info;
  ScanWorker? _worker;
  String? error;
  bool _busy = false;
  bool _disposed = false;

  List<Detection> detections = const [];
  Map<String, double>? cnnProbs;
  PlantHealthResult? health;
  PlantHealthResult? validatedHealth;
  ValidationEvent? validatedEvent;
  InferenceOutput? lastOutput;
  double fps = 0;
  int _lastDoneMs = 0;

  bool get ready => _worker != null;
  bool get busy => _busy;
  ScanWorker? get worker => _worker;

  /// Memuat model_info.json + kedua model dari assets, lalu menyalakan worker isolate.
  Future<void> init() async {
    try {
      final i = ModelInfo.parse(await rootBundle.loadString(ModelInfo.assetPath));
      final y = await rootBundle.load(i.yolo.asset);
      final c = await rootBundle.load(i.cnn.asset);
      final w = await ScanWorker.start(
        info: i,
        yoloModel: y.buffer.asUint8List(y.offsetInBytes, y.lengthInBytes),
        cnnModel: c.buffer.asUint8List(c.offsetInBytes, c.lengthInBytes),
      );
      if (_disposed) {
        w.dispose();
        return;
      }
      info = i;
      _worker = w;
      error = null;
    } catch (e) {
      error = 'Model gagal dimuat: $e';
    }
    _notify();
  }

  /// Kirim satu frame. Frame diabaikan bila worker masih memproses frame sebelumnya.
  Future<void> submit(FrameInput frame) async {
    final w = _worker;
    if (_busy || w == null || _disposed) return;
    _busy = true;
    try {
      final out = await w.process(frame);
      if (!_disposed) _consume(out);
    } catch (e) {
      if (!_disposed) {
        error = 'Inferensi gagal: $e';
        _notify();
      }
    } finally {
      _busy = false;
    }
  }

  void _consume(InferenceOutput out) {
    final i = info!;
    lastOutput = out;
    detections = parseYoloEnd2End(out.yoloRaw, i.yolo.labels,
        confThreshold: i.yolo.confThreshold, inputSize: i.yolo.inputSize);
    cnnProbs = cnnProbsToYoloNames(out.cnnProbs, i.cnn.labels, i.cnn.toYolo);
    final now = DateTime.now();
    final h = evaluatePlantHealth(detections, cnnProbs, sensors.latest(), now, cfg: config);
    health = h;
    final ev = validator.add(now.millisecondsSinceEpoch, h.status, h.label, h.score);
    if (ev != null) {
      validatedEvent = ev;
      validatedHealth = h;
    }
    final t = now.millisecondsSinceEpoch;
    if (_lastDoneMs > 0) {
      final inst = 1000.0 / (t - _lastDoneMs).clamp(1, 100000);
      fps = fps == 0 ? inst : fps * 0.8 + inst * 0.2;
    }
    _lastDoneMs = t;
    error = null;
    _notify();
  }

  double validationProgress() => validator.progress(DateTime.now().millisecondsSinceEpoch);

  void restart() {
    validator.reset();
    validatedEvent = null;
    validatedHealth = null;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _worker?.dispose();
    _worker = null;
    super.dispose();
  }
}
