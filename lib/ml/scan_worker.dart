// Isolate latar belakang: memegang 2 interpreter TFLite (YOLO26n & CNN), melakukan pra-proses
// + inferensi agar UI kamera tetap lancar (SRS NFR-04).
//
// Cara pakai:
//   final worker = await ScanWorker.start(info: info, yoloModel: bytes1, cnnModel: bytes2);
//   final res = await worker.process(FrameInput.fromYuv(...));
//   worker.dispose();
import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:tflite_flutter/tflite_flutter.dart';

import 'frame_preprocess.dart';
import 'model_info.dart';

/// Frame yang dikirim ke worker (YUV dari kamera, atau RGB untuk uji golden).
class FrameInput {
  final Map<String, Object?> _msg;
  FrameInput._(this._msg);

  factory FrameInput.fromYuv(YuvFrame f, {required int rotation}) => FrameInput._({
        'kind': 'yuv',
        'w': f.width,
        'h': f.height,
        'y': f.y,
        'u': f.u,
        'v': f.v,
        'yRow': f.yRowStride,
        'uvRow': f.uvRowStride,
        'uvPix': f.uvPixelStride,
        'rot': rotation,
      });

  factory FrameInput.fromRgb(RgbImage img, {int rotation = 0}) => FrameInput._({
        'kind': 'rgb',
        'w': img.width,
        'h': img.height,
        'rgb': img.data,
        'rot': rotation,
      });
}

class InferenceOutput {
  final Float32List yoloRaw; // [300*6]
  final Float32List cnnProbs; // [5]
  final double preprocessMs, yoloMs, cnnMs;
  final Map<String, Object>? yoloChecksum, cnnChecksum; // hanya bila debugChecksum = true

  const InferenceOutput({
    required this.yoloRaw,
    required this.cnnProbs,
    required this.preprocessMs,
    required this.yoloMs,
    required this.cnnMs,
    this.yoloChecksum,
    this.cnnChecksum,
  });

  double get totalMs => preprocessMs + yoloMs + cnnMs;
}

class ScanWorker {
  final Isolate _isolate;
  final SendPort _toWorker;
  final ReceivePort _fromWorker;
  final Map<int, Completer<InferenceOutput>> _pending = {};
  int _nextId = 0;
  bool _closed = false;

  ScanWorker._(this._isolate, this._toWorker, this._fromWorker);

  static Future<ScanWorker> start({
    required ModelInfo info,
    required Uint8List yoloModel,
    required Uint8List cnnModel,
    int threads = 4,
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
      'threads': threads,
      'yoloSize': info.yolo.inputSize,
      'cnnSize': info.cnn.inputSize,
      'cnnClasses': info.cnn.labels.length,
    });
    if (!await events.moveNext()) throw StateError('Worker tidak merespons');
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
      final c = _pending.remove(m['id'] as int);
      if (c == null) continue;
      if (m['cmd'] == 'error') {
        c.completeError(StateError(m['message'] as String));
      } else {
        c.complete(InferenceOutput(
          yoloRaw: m['yolo'] as Float32List,
          cnnProbs: m['cnn'] as Float32List,
          preprocessMs: (m['preMs'] as num).toDouble(),
          yoloMs: (m['yoloMs'] as num).toDouble(),
          cnnMs: (m['cnnMs'] as num).toDouble(),
          yoloChecksum: (m['yoloSum'] as Map?)?.cast<String, Object>(),
          cnnChecksum: (m['cnnSum'] as Map?)?.cast<String, Object>(),
        ));
      }
    }
  }

  Future<InferenceOutput> process(FrameInput frame, {bool debugChecksum = false}) {
    if (_closed) return Future.error(StateError('Worker sudah ditutup'));
    final id = _nextId++;
    final c = Completer<InferenceOutput>();
    _pending[id] = c;
    _toWorker.send({...frame._msg, 'cmd': 'frame', 'id': id, 'checksum': debugChecksum});
    return c.future;
  }

  void dispose() {
    if (_closed) return;
    _closed = true;
    _toWorker.send({'cmd': 'close'});
    for (final c in _pending.values) {
      c.completeError(StateError('Worker ditutup'));
    }
    _pending.clear();
    _fromWorker.close();
    _isolate.kill(priority: Isolate.beforeNextEvent);
  }
}

// =========================================================================== isolate
class _WorkerState {
  Interpreter? yolo, cnn;
  int yoloSize = 416, cnnSize = 224;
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
      st.yolo?.close();
      st.cnn?.close();
      rp.close();
    }
  });
}

void _handleInit(_WorkerState st, Map m, SendPort toMain) {
  try {
    st.yoloSize = m['yoloSize'] as int;
    st.cnnSize = m['cnnSize'] as int;
    final threads = m['threads'] as int;
    final yolo = Interpreter.fromBuffer(m['yolo'] as Uint8List, options: InterpreterOptions()..threads = threads);
    final cnn = Interpreter.fromBuffer(m['cnn'] as Uint8List, options: InterpreterOptions()..threads = threads);
    yolo.allocateTensors();
    cnn.allocateTensors();
    _checkShape(yolo.getInputTensor(0).shape, [1, 3, st.yoloSize, st.yoloSize], 'input YOLO');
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
    toMain.send({'cmd': 'error', 'message': e.toString()});
  }
}

void _handleFrame(_WorkerState st, Map m, SendPort toMain) {
  final id = m['id'] as int;
  try {
    final sw = Stopwatch()..start();
    final rot = m['rot'] as int;
    final Float64List yHwc, cHwc;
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
      cHwc = areaResizeYuv(f, st.cnnSize, st.cnnSize, rotation: rot);
    } else {
      final img = RgbImage(m['w'] as int, m['h'] as int, m['rgb'] as Uint8List);
      yHwc = areaResizeRgb(img, st.yoloSize, st.yoloSize, rotation: rot);
      cHwc = areaResizeRgb(img, st.cnnSize, st.cnnSize, rotation: rot);
    }
    final yIn = toYoloNchw(yHwc, st.yoloSize);
    final cIn = toCnnNhwc(cHwc);
    final preMs = sw.elapsedMicroseconds / 1000.0;

    sw.reset();
    final yOut = _run(st.yolo!, yIn);
    final yoloMs = sw.elapsedMicroseconds / 1000.0;
    sw.reset();
    final cOut = _run(st.cnn!, cIn);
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
      'yoloSum': withSum ? tensorChecksum(yIn) : null,
      'cnnSum': withSum ? tensorChecksum(cIn) : null,
    });
  } catch (e) {
    toMain.send({'cmd': 'error', 'id': id, 'message': e.toString()});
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
