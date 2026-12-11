// Pra-proses frame kamera -> tensor model. Dart murni (tanpa Flutter), bisa dipakai di isolate.
//
// Algoritma IDENTIK dengan colab/agrolens_reference.py (area_resize_rgb / area_resize_yuv):
//   1. Frame sensor diputar sesuai sensorOrientation (via pemetaan indeks, tanpa salinan).
//   2. Di-"stretch" ke ukuran model memakai rata-rata kotak (box filter) sx*sy titik sampel
//      per piksel output (sx, sy = ceil(skala), dibatasi 1..4). Ini setara antialias,
//      sehingga cocok dengan cara Roboflow/PIL memperkecil gambar dataset.
//   3. YOLO: NCHW float32, piksel/255.  CNN: NHWC float32, piksel 0..255 (tanpa normalisasi).
import 'dart:typed_data';

/// Gambar RGB padat (r,g,b,r,g,b,...) dalam orientasi sensor.
class RgbImage {
  final int width;
  final int height;
  final Uint8List data;

  RgbImage(this.width, this.height, this.data) {
    if (data.length < width * height * 3) {
      throw ArgumentError('RgbImage: data terlalu pendek');
    }
  }
}

/// Frame YUV 4:2:0 (Android YUV_420_888 / NV21) dalam orientasi sensor.
class YuvFrame {
  final int width;
  final int height;
  final Uint8List y;
  final Uint8List u;
  final Uint8List v;
  final int yRowStride;
  final int uvRowStride;
  final int uvPixelStride;

  const YuvFrame({
    required this.width,
    required this.height,
    required this.y,
    required this.u,
    required this.v,
    required this.yRowStride,
    required this.uvRowStride,
    required this.uvPixelStride,
  });
}

int _clampInt(int v, int lo, int hi) => v < lo ? lo : (v > hi ? hi : v);

double _clamp255(double v) => v < 0.0 ? 0.0 : (v > 255.0 ? 255.0 : v);

class _Grid {
  final int sx, sy;
  final Int32List cx; // koordinat-x sampel (ruang terotasi), panjang outW*sx
  final Int32List cy; // koordinat-y sampel, panjang outH*sy
  _Grid(this.sx, this.sy, this.cx, this.cy);
}

_Grid _makeGrid(int w, int h, int rotation, int outW, int outH) {
  if (rotation != 0 && rotation != 90 && rotation != 180 && rotation != 270) {
    throw ArgumentError('rotation harus 0/90/180/270, bukan $rotation');
  }
  final rot90 = rotation == 90 || rotation == 270;
  final rw = rot90 ? h : w;
  final rh = rot90 ? w : h;
  final sx = _clampInt((rw + outW - 1) ~/ outW, 1, 4);
  final sy = _clampInt((rh + outH - 1) ~/ outH, 1, 4);
  final cx = Int32List(outW * sx);
  for (var o = 0; o < outW; o++) {
    for (var i = 0; i < sx; i++) {
      cx[o * sx + i] = ((2 * (o * sx + i) + 1) * rw) ~/ (2 * sx * outW);
    }
  }
  final cy = Int32List(outH * sy);
  for (var o = 0; o < outH; o++) {
    for (var j = 0; j < sy; j++) {
      cy[o * sy + j] = ((2 * (o * sy + j) + 1) * rh) ~/ (2 * sy * outH);
    }
  }
  return _Grid(sx, sy, cx, cy);
}

/// Peta satu koordinat sampel (ruang terotasi) ke sumbu sensor.
/// Hasil: (isX, nilai) — isX=true berarti nilai adalah kolom sensor (sxp), false = baris sensor (syp).
(bool, int) _mapRx(int rx, int rotation, int w, int h) {
  switch (rotation) {
    case 90:
      return (false, h - 1 - rx);
    case 180:
      return (true, w - 1 - rx);
    case 270:
      return (false, rx);
    default:
      return (true, rx);
  }
}

(bool, int) _mapRy(int ry, int rotation, int w, int h) {
  switch (rotation) {
    case 90:
      return (true, ry);
    case 180:
      return (false, h - 1 - ry);
    case 270:
      return (true, w - 1 - ry);
    default:
      return (false, ry);
  }
}

/// Salinan bagian gambar [x1,y1]-[x2,y2] (0..1). Batas piksel: kiri/atas dibulatkan ke bawah, kanan/bawah
/// ke atas, minimal 1 piksel (sama dengan potongan pada skrip uji Python).
RgbImage cropRgb(RgbImage src, double x1, double y1, double x2, double y2) {
  final w = src.width, h = src.height;
  final c0 = _clampInt((x1 * w).floor(), 0, w - 1), r0 = _clampInt((y1 * h).floor(), 0, h - 1);
  final c1 = _clampInt((x2 * w).ceil(), c0 + 1, w), r1 = _clampInt((y2 * h).ceil(), r0 + 1, h);
  final cw = c1 - c0, ch = r1 - r0;
  final out = Uint8List(cw * ch * 3);
  for (var y = 0; y < ch; y++) {
    final s = ((r0 + y) * w + c0) * 3;
    out.setRange(y * cw * 3, (y + 1) * cw * 3, src.data, s);
  }
  return RgbImage(cw, ch, out);
}

/// Resize (+rotasi) RGB. Hasil: Float64List panjang outW*outH*3, nilai 0..255, urutan baris (HWC).
/// v3: offset piksel dipisah per kolom & per baris (dihitung sekali), hasil identik dengan v2.
Float64List areaResizeRgb(RgbImage src, int outW, int outH, {int rotation = 0}) {
  final w = src.width, h = src.height, d = src.data;
  final g = _makeGrid(w, h, rotation, outW, outH);
  final colOff = Int32List(g.cx.length);
  for (var k = 0; k < g.cx.length; k++) {
    final (isX, v) = _mapRx(g.cx[k], rotation, w, h);
    colOff[k] = isX ? v * 3 : v * w * 3;
  }
  final rowOff = Int32List(g.cy.length);
  for (var k = 0; k < g.cy.length; k++) {
    final (isX, v) = _mapRy(g.cy[k], rotation, w, h);
    rowOff[k] = isX ? v * 3 : v * w * 3;
  }
  final sx = g.sx, sy = g.sy;
  final n = (sx * sy).toDouble();
  final out = Float64List(outW * outH * 3);
  var k = 0;
  for (var oy = 0; oy < outH; oy++) {
    for (var ox = 0; ox < outW; ox++) {
      var r = 0, gg = 0, b = 0;
      for (var j = 0; j < sy; j++) {
        final rb = rowOff[oy * sy + j];
        for (var i = 0; i < sx; i++) {
          final p = rb + colOff[ox * sx + i];
          r += d[p];
          gg += d[p + 1];
          b += d[p + 2];
        }
      }
      out[k++] = r / n;
      out[k++] = gg / n;
      out[k++] = b / n;
    }
  }
  return out;
}

/// Resize (+rotasi) langsung dari YUV 4:2:0, konversi BT.601 full-range per titik sampel.
/// v3: indeks Y & UV dipisah per kolom & per baris (dihitung sekali), hasil identik dengan v2.
Float64List areaResizeYuv(YuvFrame f, int outW, int outH, {int rotation = 0}) {
  final w = f.width, h = f.height;
  final g = _makeGrid(w, h, rotation, outW, outH);
  final yRow = f.yRowStride, uvRow = f.uvRowStride, uvPix = f.uvPixelStride;
  final colY = Int32List(g.cx.length), colUv = Int32List(g.cx.length);
  for (var k = 0; k < g.cx.length; k++) {
    final (isX, v) = _mapRx(g.cx[k], rotation, w, h);
    colY[k] = isX ? v : v * yRow;
    colUv[k] = isX ? (v >> 1) * uvPix : (v >> 1) * uvRow;
  }
  final rowY = Int32List(g.cy.length), rowUv = Int32List(g.cy.length);
  for (var k = 0; k < g.cy.length; k++) {
    final (isX, v) = _mapRy(g.cy[k], rotation, w, h);
    rowY[k] = isX ? v : v * yRow;
    rowUv[k] = isX ? (v >> 1) * uvPix : (v >> 1) * uvRow;
  }
  final yp = f.y, up = f.u, vp = f.v;
  final sx = g.sx, sy = g.sy;
  final n = (sx * sy).toDouble();
  final out = Float64List(outW * outH * 3);
  var k = 0;
  for (var oy = 0; oy < outH; oy++) {
    for (var ox = 0; ox < outW; ox++) {
      var r = 0.0, gg = 0.0, b = 0.0;
      for (var j = 0; j < sy; j++) {
        final ryY = rowY[oy * sy + j], ryUv = rowUv[oy * sy + j];
        for (var i = 0; i < sx; i++) {
          final c = ox * sx + i;
          final yv = yp[ryY + colY[c]].toDouble();
          final uvIdx = ryUv + colUv[c];
          final u = up[uvIdx] - 128.0;
          final v = vp[uvIdx] - 128.0;
          r += _clamp255(yv + 1.402 * v);
          gg += _clamp255(yv - 0.344136 * u - 0.714136 * v);
          b += _clamp255(yv + 1.772 * u);
        }
      }
      out[k++] = r / n;
      out[k++] = gg / n;
      out[k++] = b / n;
    }
  }
  return out;
}

/// HWC 0..255 (size x size) -> NCHW float32 dibagi 255 (input YOLO26 [1,3,size,size]).
Float32List toYoloNchw(Float64List hwc, int size) {
  final plane = size * size;
  final t = Float32List(3 * plane);
  for (var p = 0; p < plane; p++) {
    t[p] = hwc[p * 3] / 255.0;
    t[plane + p] = hwc[p * 3 + 1] / 255.0;
    t[2 * plane + p] = hwc[p * 3 + 2] / 255.0;
  }
  return t;
}

/// HWC 0..255 -> NHWC float32 dibagi 255 (input YOLO ekspor 'tflite' [1,size,size,3], v2).
/// Urutan memori sudah sama dengan HWC, jadi cukup satu pembagian per nilai (tanpa transpose).
Float32List toYoloNhwc(Float64List hwc) {
  final t = Float32List(hwc.length);
  for (var i = 0; i < hwc.length; i++) {
    t[i] = hwc[i] / 255.0;
  }
  return t;
}

/// HWC 0..255 -> NHWC float32 tanpa normalisasi (input MobileNetV3 [1,size,size,3]).
Float32List toCnnNhwc(Float64List hwc) => Float32List.fromList(hwc);

/// Ringkasan tensor untuk uji golden (dibandingkan dengan hasil Colab).
Map<String, Object> tensorChecksum(Float32List t) {
  var s = 0.0, s2 = 0.0;
  for (final v in t) {
    s += v;
    s2 += v * v;
  }
  return {
    'n': t.length,
    'sum': s,
    'sum_sq': s2,
    'first8': [for (var i = 0; i < 8 && i < t.length; i++) t[i].toDouble()],
  };
}
