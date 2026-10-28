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

  /// Gambar pratinjau frame ini (sudah diputar ke orientasi tampilan) untuk disimpan ke Riwayat.
  /// Hasil RGBA 8-bit; lebar maksimal [width] piksel, tinggi mengikuti rasio frame.
  ({Uint8List rgba, int width, int height}) previewRgba({int width = 240}) {
    final w = _msg['w'] as int, h = _msg['h'] as int, rot = _msg['rot'] as int;
    final rot90 = rot == 90 || rot == 270;
    final rw = rot90 ? h : w, rh = rot90 ? w : h;
    final ow = width < rw ? width : rw;
    final oh = (rh * ow / rw).round();
    final Float64List hwc;
    if (_msg['kind'] == 'yuv') {
      hwc = areaResizeYuv(
        YuvFrame(
          width: w,
          height: h,
          y: _msg['y'] as Uint8List,
          u: _msg['u'] as Uint8List,
          v: _msg['v'] as Uint8List,
          yRowStride: _msg['yRow'] as int,
          uvRowStride: _msg['uvRow'] as int,
          uvPixelStride: _msg['uvPix'] as int,
        ),
        ow,
        oh,
        rotation: rot,
      );
    } else {
      hwc = areaResizeRgb(RgbImage(w, h, _msg['rgb'] as Uint8List), ow, oh, rotation: rot);
    }
    final rgba = Uint8List(ow * oh * 4);
    for (var p = 0; p < ow * oh; p++) {
      rgba[p * 4] = hwc[p * 3].round().clamp(0, 255);
      rgba[p * 4 + 1] = hwc[p * 3 + 1].round().clamp(0, 255);
      rgba[p * 4 + 2] = hwc[p * 3 + 2].round().clamp(0, 255);
      rgba[p * 4 + 3] = 255;
    }
    return (rgba: rgba, width: ow, height: oh);
  }
}

class InferenceOutput {
  final Float32List yoloRaw; // [300*6]
  final Float32List? cnnProbs; // [5]; null bila CNN dilewati pada frame ini (runtime.cnn_every)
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
    String? delegate,
    int? threads,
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
          cnnProbs: m['cnn'] as Float32List?,
          preprocessMs: (m['preMs'] as num).toDouble(),
          yoloMs: (m['yoloMs'] as num).toDouble(),
          cnnMs: (m['cnnMs'] as num).toDouble(),
          yoloChecksum: (m['yoloSum'] as Map?)?.cast<String, Object>(),
          cnnChecksum: (m['cnnSum'] as Map?)?.cast<String, Object>(),
        ));
      }
    }
  }

  Future<InferenceOutput> process(FrameInput frame, {bool debugChecksum = false, bool runCnn = true}) {
    if (_closed) return Future.error(StateError('Worker sudah ditutup'));
    final id = _nextId++;
    final c = Completer<InferenceOutput>();
    _pending[id] = c;
    _toWorker.send({...frame._msg, 'cmd': 'frame', 'id': id, 'checksum': debugChecksum, 'runCnn': runCnn});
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
      rp.close();
    }
  });
}

void _handleInit(_WorkerState st, Map m, SendPort toMain) {
  try {
    st.yoloSize = m['yoloSize'] as int;
    st.cnnSize = m['cnnSize'] as int;
    final threads = m['threads'] as int;
    final delegate = m['delegate'] as String;
    final yolo = Interpreter.fromBuffer(m['yolo'] as Uint8List,
        options: _makeOptions(delegate, threads, st.delegates));
    final cnn = Interpreter.fromBuffer(m['cnn'] as Uint8List,
        options: _makeOptions(delegate, threads, st.delegates));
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
    _closeAll(st);
    toMain.send({'cmd': 'error', 'message': e.toString()});
  }
}

void _handleFrame(_WorkerState st, Map m, SendPort toMain) {
  final id = m['id'] as int;
  try {
    final sw = Stopwatch()..start();
    final rot = m['rot'] as int;
    final runCnn = m['runCnn'] != false;
    final Float64List yHwc;
    Float64List? cHwc;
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
      if (runCnn) cHwc = areaResizeRgb(img, st.cnnSize, st.cnnSize, rotation: rot);
    }
    final yIn = toYoloNchw(yHwc, st.yoloSize);
    final cIn = cHwc == null ? null : toCnnNhwc(cHwc);
    final preMs = sw.elapsedMicroseconds / 1000.0;

    sw.reset();
    final yOut = _run(st.yolo!, yIn);
    final yoloMs = sw.elapsedMicroseconds / 1000.0;
    sw.reset();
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
      'yoloSum': withSum ? tensorChecksum(yIn) : null,
      'cnnSum': (withSum && cIn != null) ? tensorChecksum(cIn) : null,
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
