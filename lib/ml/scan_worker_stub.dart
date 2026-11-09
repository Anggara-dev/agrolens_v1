// Pengganti ScanWorker untuk platform tanpa dart:ffi (web). tflite_flutter tidak bisa berjalan di
// web, jadi Scan memakai mode simulasi. Dipilih lewat impor bersyarat di scan_session.dart:
//   import '../../ml/scan_worker_stub.dart' if (dart.library.ffi) '../../ml/scan_worker.dart';
import 'dart:typed_data';

import 'frame_input.dart';
import 'model_info.dart';

export 'frame_input.dart';

class ScanWorker {
  ScanWorker._();

  static Future<ScanWorker> start({
    required ModelInfo info,
    required Uint8List yoloModel,
    required Uint8List cnnModel,
    String? delegate,
    int? threads,
  }) =>
      Future.error(UnsupportedError('Model AI (TFLite) hanya tersedia di Android.'));

  Future<InferenceOutput> process(FrameInput frame, {bool debugChecksum = false, bool runCnn = true}) =>
      Future.error(UnsupportedError('Model AI (TFLite) hanya tersedia di Android.'));

  Future<void> close({Duration timeout = const Duration(seconds: 5)}) => Future<void>.value();

  void dispose() {}
}
