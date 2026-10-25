import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import '../../lib/ml/frame_preprocess.dart';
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

  test('toCnnNhwc tidak menormalisasi', () {
    final t = toCnnNhwc(Float64List.fromList([0, 128, 255]));
    expect(t, [0.0, 128.0, 255.0]);
  });
}
