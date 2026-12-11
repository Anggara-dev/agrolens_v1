// Isolate latar belakang: memegang 2 interpreter TFLite (YOLO26n & CNN), melakukan pra-proses
// + inferensi agar UI kamera tetap lancar (SRS NFR-04).
//
// Cara pakai:
//   final worker = await ScanWorker.start(info: info, yoloModel: bytes1, cnnModel: bytes2);
//   final res = await worker.process(FrameInput.fromYuv(...));
//   await worker.close();   // atau worker.dispose() bila tidak perlu menunggu
import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:tflite_flutter/tflite_flutter.dart';

import 'frame_input.dart';
import 'frame_preprocess.dart';
import 'model_info.dart';
import 'rice_gate.dart';

export 'frame_input.dart';

class ScanWorker {
  final Isolate _isolate;
  final SendPort _toWorker;
  final ReceivePort _fromWorker;
  final Map<int, Completer<InferenceOutput>> _pending = {};
  int _nextId = 0;
  bool _closed = false;
  // Penutupan aman: isolate baru dimatikan SETELAH worker melepas interpreter & delegate
  // (memori native TFLite/GPU). Dulu isolate langsung di-kill sehingga pesan 'close' tidak
  // pernah diproses -> memori native bocor tiap kali worker dibuat ulang (Benchmark: 8x).
  final Completer<void> _closedAck = Completer<void>();
  Future<void>? _shutdown;

  ScanWorker._(this._isolate, this._toWorker, this._fromWorker);

  static Future<ScanWorker> start({
    required ModelInfo info,
    required Uint8List yoloModel,
    required Uint8List cnnModel,
    String? delegate,
    int? threads,
    // Batas waktu worker siap. Delegate GPU/NNAPI bisa macet di driver tertentu tanpa pernah
    // mengirim error; tanpa batas ini layar Scan menunggu selamanya.
    Duration readyTimeout = const Duration(seconds: 15),
  }) async {
    final rp = ReceivePort();
    final isolate = await Isolate.spawn(_workerMain, rp.sendPort, debugName: 'agrolens-ml');
    final events = StreamIterator(rp);
    if (!await events.moveNext()) throw StateError('Worker tidak merespons');
    final toWorker = events.current as SendPort;
    toWorker.send({
      'cmd': 'init',
      'yolo': yoloModel,
      'cnn': cnnModel,
      'threads': threads ?? info.runtime.threads,
      'delegate': delegate ?? info.runtime.delegate,
      'yoloSize': info.yolo.inputSize,
      'yoloNhwc': info.yolo.nhwc,
      'cnnSize': info.cnn.inputSize,
      'cnnClasses': info.cnn.labels.length,
    });
    bool got;
    try {
      got = await events.moveNext().timeout(readyTimeout);
    } on TimeoutException {
      // Jangan dimatikan seketika: worker sedang berada di dalam kode native (membuat delegate GPU).
      // Mematikan isolate di tengah panggilan native bisa membuat aplikasi tertutup sendiri (uji Scan AR).
      // beforeNextEvent menunggu panggilan native itu selesai; bila macet selamanya, isolate dibiarkan diam.
      isolate.kill(priority: Isolate.beforeNextEvent);
      rp.close();
      throw StateError('Gagal memuat model: delegate ${delegate ?? info.runtime.delegate} tidak siap '
          'dalam ${readyTimeout.inSeconds} detik');
    }
    if (!got) throw StateError('Worker tidak merespons');
    final ready = events.current as Map;
    if (ready['cmd'] == 'error') {
      isolate.kill(priority: Isolate.immediate);
      rp.close();
      throw StateError('Gagal memuat model: ${ready['message']}');
    }
    // ReceivePort hanya boleh di-listen sekali: teruskan pesan berikutnya lewat StreamIterator.
    final worker = ScanWorker._(isolate, toWorker, rp);
    unawaited(worker._pump(events));
    return worker;
  }

  Future<void> _pump(StreamIterator events) async {
    while (await events.moveNext()) {
      final m = events.current as Map;
      if (m['cmd'] == 'closed') {
        if (!_closedAck.isCompleted) _closedAck.complete();
        continue;
      }
      final id = m['id'];
      if (id is! int) continue;
      final c = _pending.remove(id);
      if (c == null) continue;
      if (m['cmd'] == 'error') {
        c.completeError(StateError(m['message'] as String));
      } else {
        c.complete(InferenceOutput(
          yoloRaw: m['yolo'] as Float32List,
          cnnProbs: m['cnn'] as Float32List?,
          preprocessMs: (m['preMs'] as num).toDouble(),
          yoloMs: (m['yoloMs'] as num).toDouble(),
          cnnMs: (m['cnnMs'] as num).toDouble(),
          yoloChecksum: (m['yoloSum'] as Map?)?.cast<String, Object>(),
          cnnChecksum: (m['cnnSum'] as Map?)?.cast<String, Object>(),
          plantGrid: m['grid'] as Uint8List?,
          cnnCrop: (m['cnnCrop'] as List?)?.cast<double>(),
        ));
      }
    }
  }

  Future<InferenceOutput> process(FrameInput frame, {bool debugChecksum = false, bool runCnn = true}) {
    if (_closed) return Future.error(StateError('Worker sudah ditutup'));
    final id = _nextId++;
    final c = Completer<InferenceOutput>();
    _pending[id] = c;
    // Uji golden (checksum) membandingkan tensor dengan Colab, jadi CNN memakai seluruh frame seperti referensi.
    _toWorker.send({...frame.message, 'cmd': 'frame', 'id': id, 'checksum': debugChecksum, 'runCnn': runCnn, 'cnnCrop': !debugChecksum});
    return c.future;
  }

  /// Menutup worker dan MENUNGGU interpreter/delegate dilepas di isolate (maks. [timeout]),
  /// baru kemudian isolate dimatikan. Aman dipanggil berkali-kali.
  Future<void> close({Duration timeout = const Duration(seconds: 5)}) {
    if (!_closed) {
      _closed = true;
      for (final c in _pending.values) {
        c.completeError(StateError('Worker ditutup'));
      }
      _pending.clear();
      _toWorker.send({'cmd': 'close'});
      _shutdown = _closedAck.future.timeout(timeout, onTimeout: () {}).whenComplete(() {
        _fromWorker.close();
        _isolate.kill(priority: Isolate.immediate);
      });
    }
    return _shutdown ?? Future<void>.value();
  }

  /// Versi tanpa menunggu (untuk dispose() widget). Pelepasan memori tetap terjadi di latar.
  void dispose() {
    unawaited(close());
  }
}

// =========================================================================== isolate
class _WorkerState {
  Interpreter? yolo, cnn;
  int yoloSize = 416, cnnSize = 224;
  bool yoloNhwc = false; // v2: input YOLO [1,S,S,3]
  final List<Delegate> delegates = [];
}

/// Opsi interpreter sesuai runtime.delegate (cpu | xnnpack | gpu | gpu_fp16 | nnapi).
InterpreterOptions _makeOptions(String delegate, int threads, List<Delegate> keep) {
  final o = InterpreterOptions();
  if (delegate == 'xnnpack') {
    o.threads = threads;
    final d = XNNPackDelegate(options: XNNPackDelegateOptions(numThreads: threads));
    o.addDelegate(d);
    keep.add(d);
  } else if (delegate == 'gpu' || delegate == 'gpu_fp16') {
    final d = GpuDelegateV2(options: GpuDelegateOptionsV2(isPrecisionLossAllowed: delegate == 'gpu_fp16'));
    o.addDelegate(d);
    keep.add(d);
  } else if (delegate == 'nnapi') {
    o.threads = threads;
    o.useNnApiForAndroid = true;
  } else {
    o.threads = threads;
  }
  return o;
}

void _closeAll(_WorkerState st) {
  st.yolo?.close();
  st.cnn?.close();
  st.yolo = null;
  st.cnn = null;
  for (final d in st.delegates) {
    try {
      d.delete();
    } catch (_) {}
  }
  st.delegates.clear();
}

void _workerMain(SendPort toMain) {
  final rp = ReceivePort();
  toMain.send(rp.sendPort);
  final st = _WorkerState();
  rp.listen((dynamic raw) {
    final m = raw as Map;
    final cmd = m['cmd'];
    if (cmd == 'init') {
      _handleInit(st, m, toMain);
    } else if (cmd == 'frame') {
      _handleFrame(st, m, toMain);
    } else if (cmd == 'close') {
      _closeAll(st);
      toMain.send({'cmd': 'closed'});
      rp.close();
    }
  });
}

void _handleInit(_WorkerState st, Map m, SendPort toMain) {
  // Nama langkah ikut dikirim bersama error, agar jelas bagian mana yang gagal di HP
  // (mis. "YOLO: allocateTensors" = runtime TFLite di HP tidak bisa menyiapkan model YOLO).
  var step = 'membaca konfigurasi';
  try {
    st.yoloSize = m['yoloSize'] as int;
    st.cnnSize = m['cnnSize'] as int;
    st.yoloNhwc = m['yoloNhwc'] == true;
    final threads = m['threads'] as int;
    final delegate = m['delegate'] as String;
    step = 'YOLO: membuat interpreter (delegate $delegate)';
    final yolo = Interpreter.fromBuffer(m['yolo'] as Uint8List,
        options: _makeOptions(delegate, threads, st.delegates));
    st.yolo = yolo;
    step = 'CNN: membuat interpreter (delegate $delegate)';
    final cnn = Interpreter.fromBuffer(m['cnn'] as Uint8List,
        options: _makeOptions(delegate, threads, st.delegates));
    st.cnn = cnn;
    step = 'YOLO: allocateTensors';
    yolo.allocateTensors();
    step = 'CNN: allocateTensors';
    cnn.allocateTensors();
    step = 'memeriksa bentuk tensor';
    _checkShape(yolo.getInputTensor(0).shape,
        st.yoloNhwc ? [1, st.yoloSize, st.yoloSize, 3] : [1, 3, st.yoloSize, st.yoloSize], 'input YOLO');
    final yo = yolo.getOutputTensor(0).shape;
    if (yo.length != 3 || yo[0] != 1 || yo[2] != 6) {
      throw StateError('output YOLO harus [1, N, 6], didapat $yo');
    }
    _checkShape(cnn.getInputTensor(0).shape, [1, st.cnnSize, st.cnnSize, 3], 'input CNN');
    _checkShape(cnn.getOutputTensor(0).shape, [1, m['cnnClasses'] as int], 'output CNN');
    st.yolo = yolo;
    st.cnn = cnn;
    toMain.send({'cmd': 'ready'});
  } catch (e) {
    _closeAll(st);
    toMain.send({'cmd': 'error', 'message': 'Gagal memuat model [$step]: $e'});
  }
}

void _handleFrame(_WorkerState st, Map m, SendPort toMain) {
  final id = m['id'] as int;
  var step = 'pra-proses';
  try {
    final sw = Stopwatch()..start();
    final rot = m['rot'] as int;
    final runCnn = m['runCnn'] != false;
    final Float64List yHwc;
    Float64List? cHwc;
    List<double>? cnnCrop; // bagian frame (0..1) yang diklasifikasi CNN; null = seluruh frame
    Uint8List? grid;
    if (m['kind'] == 'yuv') {
      final f = YuvFrame(
        width: m['w'] as int,
        height: m['h'] as int,
        y: m['y'] as Uint8List,
        u: m['u'] as Uint8List,
        v: m['v'] as Uint8List,
        yRowStride: m['yRow'] as int,
        uvRowStride: m['uvRow'] as int,
        uvPixelStride: m['uvPix'] as int,
      );
      yHwc = areaResizeYuv(f, st.yoloSize, st.yoloSize, rotation: rot);
      if (runCnn) cHwc = areaResizeYuv(f, st.cnnSize, st.cnnSize, rotation: rot);
    } else {
      final img = RgbImage(m['w'] as int, m['h'] as int, m['rgb'] as Uint8List);
      yHwc = areaResizeRgb(img, st.yoloSize, st.yoloSize, rotation: rot);
      if (runCnn) {
        // CNN hanya pada area tanaman bila frame juga memuat banyak latar lain (rice_gate.dart plantCropRect).
        // Frame tegak (rot 0, mis. dari Unity): koordinat grid = koordinat frame.
        final r = rot == 0 && m['cnnCrop'] != false ? plantCropRect(grid = plantGrid(yHwc, st.yoloSize), img.width, img.height) : null;
        if (r != null) cnnCrop = [r.x1, r.y1, r.x2, r.y2];
        cHwc = areaResizeRgb(r == null ? img : cropRgb(img, r.x1, r.y1, r.x2, r.y2), st.cnnSize, st.cnnSize, rotation: rot);
      }
    }
    final yIn = st.yoloNhwc ? toYoloNhwc(yHwc) : toYoloNchw(yHwc, st.yoloSize);
    final cIn = cHwc == null ? null : toCnnNhwc(cHwc);
    // Grid warna tanaman dari gambar yang sama dengan input YOLO: dipakai gerbang "hanya objek padi".
    grid ??= plantGrid(yHwc, st.yoloSize);
    final preMs = sw.elapsedMicroseconds / 1000.0;

    sw.reset();
    step = 'YOLO: invoke';
    final yOut = _run(st.yolo!, yIn);
    final yoloMs = sw.elapsedMicroseconds / 1000.0;
    sw.reset();
    step = 'CNN: invoke';
    final cOut = cIn == null ? null : _run(st.cnn!, cIn);
    final cnnMs = sw.elapsedMicroseconds / 1000.0;

    final withSum = m['checksum'] == true;
    toMain.send({
      'cmd': 'result',
      'id': id,
      'yolo': yOut,
      'cnn': cOut,
      'preMs': preMs,
      'yoloMs': yoloMs,
      'cnnMs': cnnMs,
      'grid': grid,
      'cnnCrop': cnnCrop,
      'yoloSum': withSum ? tensorChecksum(yIn) : null,
      'cnnSum': (withSum && cIn != null) ? tensorChecksum(cIn) : null,
    });
  } catch (e) {
    toMain.send({'cmd': 'error', 'id': id, 'message': 'Gagal inferensi [$step]: $e'});
  }
}

/// Salin input float32 apa adanya (byte mentah) -> invoke -> salin output float32.
Float32List _run(Interpreter itp, Float32List input) {
  itp.getInputTensor(0).setTo(input.buffer.asUint8List(input.offsetInBytes, input.lengthInBytes));
  itp.invoke();
  final bytes = Uint8List.fromList(itp.getOutputTensor(0).data);
  return bytes.buffer.asFloat32List();
}

void _checkShape(List<int> got, List<int> want, String what) {
  var ok = got.length == want.length;
  for (var i = 0; ok && i < got.length; i++) {
    ok = got[i] == want[i];
  }
  if (!ok) throw StateError('$what harus $want, didapat $got (cek io_spec.json & model_info.json)');
}
