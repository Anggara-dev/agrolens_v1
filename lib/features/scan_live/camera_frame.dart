// CameraImage (plugin camera) -> YuvFrame (pra-proses Dart murni).
import 'dart:typed_data';

import 'package:camera/camera.dart';

import '../../ml/frame_preprocess.dart';

/// Mendukung YUV_420_888 (3 plane, default Android) dan NV21 (1 plane).
/// Mengembalikan null bila format tidak didukung (mis. BGRA iOS — belum ditangani).
YuvFrame? yuvFromCameraImage(CameraImage img) {
  final group = img.format.group;
  if (group == ImageFormatGroup.yuv420 && img.planes.length >= 3) {
    final y = img.planes[0], u = img.planes[1], v = img.planes[2];
    return YuvFrame(
      width: img.width,
      height: img.height,
      y: y.bytes,
      u: u.bytes,
      v: v.bytes,
      yRowStride: y.bytesPerRow,
      uvRowStride: u.bytesPerRow,
      uvPixelStride: u.bytesPerPixel ?? 1,
    );
  }
  if (group == ImageFormatGroup.nv21 && img.planes.isNotEmpty) {
    // NV21: plane Y (row*h) lalu V,U berselang-seling.
    final p = img.planes[0];
    final b = p.bytes;
    final row = p.bytesPerRow;
    final ySize = row * img.height;
    return YuvFrame(
      width: img.width,
      height: img.height,
      y: b,
      u: Uint8List.sublistView(b, ySize + 1),
      v: Uint8List.sublistView(b, ySize),
      yRowStride: row,
      uvRowStride: row,
      uvPixelStride: 2,
    );
  }
  return null;
}
