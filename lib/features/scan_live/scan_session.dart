// Orkestrasi satu sesi Scan: memuat model, mengirim frame ke worker, menjalankan
// Plant Health Model + validator, dan menyimpan state terbaru untuk UI.
// v3: hasil yang tervalidasi DISIMPAN OTOMATIS ke riwayat (tanpa tombol), beserta gambar frame.
import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../l10n.dart';
import '../../data.dart' show activeModelVersion, kPhmVersion;
import '../../ml/crop_context.dart';
import '../../ml/detection.dart';
import '../../ml/model_info.dart';
import '../../ml/plant_health_model.dart';
import '../../ml/rice_gate.dart';
import '../../ml/scan_validator.dart';
// Web tidak punya dart:ffi (tflite_flutter): pakai stub, Scan jatuh ke mode simulasi.
import '../../ml/scan_worker_stub.dart' if (dart.library.ffi) '../../ml/scan_worker.dart';
import '../../ml/sensor_reading.dart';
import 'scan_repository.dart';

class ScanSession extends ChangeNotifier {
  final SensorSource sensors;
  final CropSource crops; // PHM v5: konteks tanaman (fase) lahan aktif
  final PlantHealthConfig config;
  final ScanValidator validator;
  final ScanRepository? repository; // null = tidak menyimpan otomatis lewat repository ini
  final Duration sameResultCooldown; // hasil yang sama tidak disimpan ulang dalam jeda ini

  /// Pengaturan runtime khusus (mis. Scan AR): null = memakai model_info.json.
  final String? delegateOverride;
  final int? threadsOverride;
  final int? cnnEveryOverride;

  /// Dipanggil tepat sekali saat hasil tervalidasi (stabil ±1,5 detik). Dipakai aplikasi utama
  /// untuk menyimpan ke Riwayatnya sendiri (app.addScan). [frame] = frame yang memicu validasi.
  void Function(PlantHealthResult health, ValidationEvent event, List<Detection> detections, FrameInput frame)?
      onValidated;

  ScanSession({
    this.sensors = const NoSensorSource(),
    this.crops = const NoCropSource(),
    this.config = const PlantHealthConfig(),
    this.repository,
    this.sameResultCooldown = const Duration(seconds: 10),
    this.delegateOverride,
    this.threadsOverride,
    this.cnnEveryOverride,
    ScanValidator? validator,
  }) : validator = validator ?? ScanValidator();

  ModelInfo? info;
  ScanWorker? _worker;
  String? error;
  String? backend; // delegate yang benar-benar dipakai (mis. gpu_fp16, atau 'cpu (cadangan)')
  int? backendThreads; // jumlah thread CPU yang dipakai (null = bawaan model_info.json)
  /// Alasan terakhir sebuah delegate gagal dipakai (mis. GPU ditolak driver), untuk ditampilkan saat uji.
  String? delegateError;
  bool _busy = false;
  bool _disposed = false;
  bool _switching = false;
  Uint8List? _yoloBytes, _cnnBytes; // disimpan agar worker bisa dibuat ulang dengan delegate lain

  List<Detection> detections = const []; // kotak OBJEK PADI pada frame terakhir (sudah dirapikan & disaring)

  /// true = frame terakhir memuat objek padi; false = tidak ada padi / objek lain (peringatan di layar Scan).
  bool riceInView = false;

  /// Porsi sel berwarna tanaman pada frame terakhir (0..1); null = grid tidak tersedia.
  double? plantCoverage;
  Map<String, double>? cnnProbs;
  PlantHealthResult? health;
  InferenceOutput? lastOutput;
  double fps = 0;
  int _lastDoneMs = 0;
  int _frameNo = 0;
  Map<String, double>? _lastCnn; // dipakai ulang pada frame saat CNN dilewati
  int _lastCnnMs = 0;

  /// Rekaman terakhir yang tersimpan otomatis (untuk notifikasi singkat di layar Scan).
  ScanRecord? lastSaved;
  DateTime? lastSavedAt;
  final Map<String, DateTime> _savedKeys = {};

  bool get ready => _worker != null;
  bool get busy => _busy;
  ScanWorker? get worker => _worker;

  /// Mencatat versi model yang benar-benar dipakai (NFR-17), untuk Riwayat dan Tentang aplikasi.
  void recordModelVersion() {
    final i = info;
    if (ready && i != null) activeModelVersion = '${i.yolo.version} + ${i.cnn.version} · $kPhmVersion';
  }

  /// Memuat model_info.json + kedua model dari assets, lalu menyalakan worker isolate.
  /// [delegate]/[threads] (opsional) menggantikan pengaturan konstruktor dan model_info.json.
  Future<void> init({String? delegate, int? threads}) async {
    try {
      final i = ModelInfo.parse(await rootBundle.loadString(ModelInfo.assetPath));
      final y = await rootBundle.load(i.yolo.asset);
      final c = await rootBundle.load(i.cnn.asset);
      final yBytes = y.buffer.asUint8List(y.offsetInBytes, y.lengthInBytes);
      final cBytes = c.buffer.asUint8List(c.offsetInBytes, c.lengthInBytes);
      _yoloBytes = yBytes;
      _cnnBytes = cBytes;
      final d = delegate ?? delegateOverride ?? i.runtime.delegate;
      final th = threads ?? threadsOverride;
      final sw = Stopwatch()..start();
      ScanWorker w;
      try {
        w = await ScanWorker.start(info: i, yoloModel: yBytes, cnnModel: cBytes, delegate: d, threads: th);
        backend = d;
        backendThreads = th;
      } catch (e) {
        // Delegate GPU/NNAPI/XNNPack bisa ditolak atau macet (driver HP): jangan gagalkan scan,
        // jalankan ulang di CPU (pilihan yang selalu didukung).
        if (d == 'cpu') rethrow;
        debugPrint('AgroLens ML: delegate $d gagal ($e) -> memakai CPU');
        delegateError = '$d: $e';
        w = await ScanWorker.start(info: i, yoloModel: yBytes, cnnModel: cBytes, delegate: 'cpu', threads: th);
        backend = 'cpu (cadangan)';
        backendThreads = th;
      }
      debugPrint('AgroLens ML: model siap, delegate $backend, ${sw.elapsedMilliseconds} ms');
      if (_disposed) {
        w.dispose();
        return;
      }
      info = i;
      _worker = w;
      error = null;
    } catch (e) {
      error = tr('Model gagal dimuat: $e', 'Model failed to load: $e');
    }
    _notify();
  }

  /// Kirim satu frame. Frame diabaikan bila worker masih memproses frame sebelumnya.
  Future<void> submit(FrameInput frame) async {
    final w = _worker;
    if (_busy || _switching || w == null || _disposed) return;
    _busy = true;
    try {
      final every = cnnEveryOverride ?? info?.runtime.cnnEvery ?? 1;
      final runCnn = _lastCnn == null || _frameNo % every == 0;
      _frameNo++;
      final out = await w.process(frame, runCnn: runCnn);
      if (!_disposed) _consume(out, frame);
    } catch (e) {
      if (!_disposed) {
        error = tr('Inferensi gagal: $e', 'Inference failed: $e');
        _notify();
      }
    } finally {
      _busy = false;
    }
  }

  void _consume(InferenceOutput out, FrameInput frame) {
    final i = info!;
    lastOutput = out;
    final raw0 = parseYoloEnd2End(out.yoloRaw, i.yolo.labels,
        confThreshold: i.yolo.confThreshold, inputSize: i.yolo.inputSize, normalized: i.yolo.normalizedBoxes);
    // Satu kotak per objek (NMS + buang kotak kelompok), lalu hanya kotak yang berada pada objek padi.
    detections = riceDetections(refineDetections(raw0, canopyArea: config.canopyArea), out.plantGrid);
    // PHM v5: tanpa kotak YOLO, padi dianggap ada bila porsi warna tanaman cukup (gerbang K4–K6).
    plantCoverage = plantCoverageOf(out.plantGrid);
    riceInView = detections.isNotEmpty || (plantCoverage ?? 0) >= config.minPlantCoverage;
    final now = DateTime.now();
    final raw = out.cnnProbs;
    if (raw != null) {
      _lastCnn = cnnProbsToYoloNames(raw, i.cnn.labels, i.cnn.toYolo);
      _lastCnnMs = now.millisecondsSinceEpoch;
    }
    // hasil CNN lama hanya dipakai bila masih segar (< 2 detik)
    cnnProbs = (now.millisecondsSinceEpoch - _lastCnnMs) < 2000 ? _lastCnn : null;
    final h = evaluatePlantHealth(detections, cnnProbs, sensors.latest(), now,
        cfg: config, crop: crops.current(now), plantCoverage: plantCoverage);
    health = h;
    final ev = validator.add(now.millisecondsSinceEpoch, h.status, h.label, h.score);
    if (ev != null) {
      onValidated?.call(h, ev, detections, frame);
      unawaited(_autoSave(h, ev, detections, frame, now));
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

  Future<void> _autoSave(
    PlantHealthResult h,
    ValidationEvent ev,
    List<Detection> dets,
    FrameInput frame,
    DateTime now,
  ) async {
    final repo = repository, i = info;
    if (repo == null || i == null) return;
    final prev = _savedKeys[ev.key];
    if (prev != null && now.difference(prev) < sameResultCooldown) return;
    _savedKeys[ev.key] = now;
    try {
      final p = frame.previewRgba(width: 240);
      final png = await encodePng(p.rgba, p.width, p.height);
      final rec = ScanRecord.fromValidated(
        health: h,
        event: ev,
        detections: dets,
        modelYolo: i.yolo.version,
        modelCnn: i.cnn.version,
        imagePng: png,
        imageWidth: p.width,
        imageHeight: p.height,
      );
      await repo.save(rec);
      if (_disposed) return;
      lastSaved = rec;
      lastSavedAt = DateTime.now();
      _notify();
    } catch (e) {
      if (!_disposed) {
        error = tr('Gagal menyimpan riwayat: $e', 'Failed to save history: $e');
        _notify();
      }
    }
  }

  /// RGBA 8-bit -> PNG (memakai dart:ui, tanpa package tambahan).
  static Future<Uint8List> encodePng(Uint8List rgba, int w, int h) async {
    final c = Completer<ui.Image>();
    ui.decodeImageFromPixels(rgba, w, h, ui.PixelFormat.rgba8888, (img) => c.complete(img));
    final img = await c.future;
    final bd = await img.toByteData(format: ui.ImageByteFormat.png);
    img.dispose();
    if (bd == null) throw StateError('encode PNG gagal');
    return bd.buffer.asUint8List(bd.offsetInBytes, bd.lengthInBytes);
  }

  /// Ganti mesin inferensi (mis. 'gpu_fp16' <-> 'xnnpack') tanpa memuat ulang file model.
  /// Menunggu frame yang sedang diproses selesai; bila delegate baru gagal, worker lama dipakai lagi.
  /// Mengembalikan true bila berhasil berganti.
  Future<bool> switchDelegate(String delegate, {int? threads}) async {
    final i = info, y = _yoloBytes, c = _cnnBytes, old = _worker;
    if (i == null || y == null || c == null || old == null || _disposed || _switching) return false;
    _switching = true;
    try {
      while (_busy && !_disposed) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      if (_disposed) return false;
      final ScanWorker w;
      try {
        w = await ScanWorker.start(info: i, yoloModel: y, cnnModel: c, delegate: delegate, threads: threads ?? threadsOverride);
      } catch (e) {
        debugPrint('AgroLens ML: ganti ke $delegate gagal ($e), tetap memakai $backend');
        delegateError = '$delegate: $e';
        _notify();
        return false;
      }
      if (_disposed) {
        w.dispose();
        return false;
      }
      _worker = w;
      backend = delegate;
      backendThreads = threads ?? threadsOverride;
      unawaited(old.close());
      _lastCnn = null; // hasil CNN berikutnya dari mesin baru
      _notify();
      return true;
    } finally {
      _switching = false;
    }
  }

  double validationProgress() => validator.progress(DateTime.now().millisecondsSinceEpoch);

  /// Mulai sesi validasi baru (mis. saat pengguna menekan Scan lagi).
  void resetValidation() {
    validator.reset();
    _lastCnn = null;
    detections = const [];
    riceInView = false;
    health = null;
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
