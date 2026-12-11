// Data frame & hasil inferensi untuk ScanWorker. Dart murni (tanpa tflite_flutter), sehingga
// halaman Scan tetap bisa dikompilasi di web; ScanWorker sendiri hanya ada di Android.
import 'dart:typed_data';

import 'frame_preprocess.dart';

/// Frame yang dikirim ke worker (YUV dari kamera, atau RGB untuk uji golden).
class FrameInput {
  final Map<String, Object?> _msg;
  FrameInput._(this._msg);

  /// Isi pesan yang dikirim ke isolate worker (dipakai scan_worker.dart).
  Map<String, Object?> get message => _msg;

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
  /// Grid 52x52 warna tanaman dari gambar input YOLO (rice_gate.dart); null = tidak dihitung.
  final Uint8List? plantGrid;

  /// Bagian frame (0..1: x1, y1, x2, y2) yang diklasifikasi CNN (rice_gate.dart plantCropRect); null = seluruh frame.
  final List<double>? cnnCrop;

  const InferenceOutput({
    required this.yoloRaw,
    required this.cnnProbs,
    required this.preprocessMs,
    required this.yoloMs,
    required this.cnnMs,
    this.yoloChecksum,
    this.cnnChecksum,
    this.plantGrid,
    this.cnnCrop,
  });

  double get totalMs => preprocessMs + yoloMs + cnnMs;
}
