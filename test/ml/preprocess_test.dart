import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:agrolens_v1/ml/frame_preprocess.dart';
import '_vectors.dart';

void main() {
  final v = loadVectors();

  group('areaResizeRgb sama dengan referensi Python', () {
    final p = v['preprocess'] as Map<String, dynamic>;
    final img = RgbImage(p['src_w'] as int, p['src_h'] as int, Uint8List.fromList(ints(p['rgb'])));
    for (final c in (p['cases'] as List).cast<Map<String, dynamic>>()) {
      test('rotasi ${c['rotation']} -> ${c['out_w']}x${c['out_h']}', () {
        final got = areaResizeRgb(img, c['out_w'] as int, c['out_h'] as int, rotation: c['rotation'] as int);
        final exp = doubles(c['expected']);
        expect(got.length, exp.length);
        for (var i = 0; i < exp.length; i++) {
          expect(got[i], closeTo(exp[i], 1e-9), reason: 'indeks $i');
        }
      });
    }
  });

  group('areaResizeYuv sama dengan referensi Python', () {
    final p = v['preprocess_yuv'] as Map<String, dynamic>;
    final f = YuvFrame(
      width: p['w'] as int,
      height: p['h'] as int,
      y: Uint8List.fromList(ints(p['y'])),
      u: Uint8List.fromList(ints(p['u'])),
      v: Uint8List.fromList(ints(p['v'])),
      yRowStride: p['y_row'] as int,
      uvRowStride: p['uv_row'] as int,
      uvPixelStride: p['uv_pix'] as int,
    );
    for (final c in (p['cases'] as List).cast<Map<String, dynamic>>()) {
      test('YUV rotasi ${c['rotation']}', () {
        final got = areaResizeYuv(f, c['out_w'] as int, c['out_h'] as int, rotation: c['rotation'] as int);
        final exp = doubles(c['expected']);
        for (var i = 0; i < exp.length; i++) {
          expect(got[i], closeTo(exp[i], 1e-9), reason: 'indeks $i');
        }
      });
    }
  });

  test('toYoloNchw: susunan plane R, G, B dan dibagi 255', () {
    final hwc = Float64List.fromList([255, 0, 0, 0, 255, 0, 0, 0, 255, 51, 102, 153]); // 2x2
    final t = toYoloNchw(hwc, 2);
    expect(t.length, 12);
    expect(t.sublist(0, 4), [1.0, 0.0, 0.0, closeTo(0.2, 1e-6)]); // plane R
    expect(t[4 + 1], 1.0); // G piksel ke-2
    expect(t[8 + 2], 1.0); // B piksel ke-3
  });

  test('toYoloNhwc: urutan HWC tetap, dibagi 255 (v2) dan isinya sama dengan NCHW yang di-transpose', () {
    final hwc = Float64List.fromList([255, 0, 0, 0, 255, 0, 0, 0, 255, 51, 102, 153]); // 2x2
    final t = toYoloNhwc(hwc);
    expect(t.sublist(0, 3), [1.0, 0.0, 0.0]);
    expect(t.sublist(9, 12), [closeTo(0.2, 1e-6), closeTo(0.4, 1e-6), closeTo(0.6, 1e-6)]);
    final c = toYoloNchw(hwc, 2);
    for (var p = 0; p < 4; p++) {
      for (var ch = 0; ch < 3; ch++) {
        expect(t[p * 3 + ch], c[ch * 4 + p]);
      }
    }
  });

  test('cropRgb: tepi kiri/atas dibulatkan ke bawah, kanan/bawah ke atas, minimal 1 piksel', () {
    // 4x3, tiap piksel = (x, y, 7)
    final d = Uint8List(4 * 3 * 3);
    for (var y = 0; y < 3; y++) {
      for (var x = 0; x < 4; x++) {
        d.setAll((y * 4 + x) * 3, [x, y, 7]);
      }
    }
    final src = RgbImage(4, 3, d);
    final c = cropRgb(src, 0.25, 0.34, 0.75, 1.0); // kolom 1..2, baris 1..2
    expect((c.width, c.height), (2, 2));
    expect(c.data, [1, 1, 7, 2, 1, 7, 1, 2, 7, 2, 2, 7]);
    final p = cropRgb(src, 0.5, 0.5, 0.5, 0.5); // kotak kosong -> 1 piksel (2, 1)
    expect((p.width, p.height), (1, 1));
    expect(p.data, [2, 1, 7]);
    final full = cropRgb(src, 0, 0, 1, 1);
    expect(full.data, d);
  });

  test('toCnnNhwc tidak menormalisasi', () {
    final t = toCnnNhwc(Float64List.fromList([0, 128, 255]));
    expect(t, [0.0, 128.0, 255.0]);
  });
}
