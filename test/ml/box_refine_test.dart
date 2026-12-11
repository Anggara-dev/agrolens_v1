// Revisi bounding box & gerbang "hanya objek padi". Vektor dari referensi Python
// (tools/box_gate/refine_ref.py & gate_ref.py) yang dihitung pada deteksi model asli (eval_cache).
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Size;

import 'package:agrolens_v1/features/scan_live/detection_painter.dart';
import 'package:agrolens_v1/ml/detection.dart';
import 'package:agrolens_v1/ml/rice_gate.dart';
import 'package:flutter_test/flutter_test.dart';

Detection _det(Map<String, dynamic> m) {
  final b = (m['box'] as List).cast<num>();
  return Detection(m['label'] as String, (m['conf'] as num).toDouble(), b[0].toDouble(), b[1].toDouble(), b[2].toDouble(), b[3].toDouble());
}

void main() {
  final v = jsonDecode(File('test/vectors/box_vectors.json').readAsStringSync()) as Map<String, dynamic>;

  test('refineDetections sama dengan referensi Python pada deteksi model asli', () {
    final cases = (v['refine'] as List).cast<Map<String, dynamic>>();
    expect(cases.length, greaterThan(50));
    for (final c in cases) {
      final input = [for (final m in (c['in'] as List).cast<Map<String, dynamic>>()) _det(m)];
      final want = [for (final m in (c['out'] as List).cast<Map<String, dynamic>>()) _det(m)];
      final got = refineDetections(input);
      expect(got.length, want.length, reason: c['file'] as String);
      for (var i = 0; i < got.length; i++) {
        expect(got[i].label, want[i].label, reason: c['file'] as String);
        expect(got[i].conf, closeTo(want[i].conf, 1e-9));
        expect(got[i].x1, closeTo(want[i].x1, 1e-9));
        expect(got[i].y2, closeTo(want[i].y2, 1e-9));
      }
    }
  });

  test('kotak ganda objek yang sama -> satu kotak (NMS per kelas)', () {
    const a = Detection('Blast', 0.80, 0.10, 0.10, 0.30, 0.30);
    const b = Detection('Blast', 0.60, 0.11, 0.11, 0.31, 0.31); // IoU ~0,82
    const c = Detection('Brown Spot', 0.50, 0.11, 0.11, 0.31, 0.31); // kelas lain tetap
    final r = refineDetections([b, a, c]);
    expect(r.map((d) => d.conf), [0.80, 0.50]);
  });

  test('kotak kelompok yang membungkus beberapa bercak dibuang; tiap bercak punya kotak sendiri', () {
    const group = Detection('Brown Spot', 0.70, 0.10, 0.10, 0.60, 0.60);
    const s1 = Detection('Brown Spot', 0.50, 0.15, 0.15, 0.25, 0.25);
    const s2 = Detection('Brown Spot', 0.45, 0.40, 0.40, 0.50, 0.50);
    final r = refineDetections([group, s1, s2]);
    expect(r, [s1, s2]);
  });

  test('kotak kanopi (foto sawah satu gambar penuh) tidak dibuang', () {
    const scene = Detection('Tungro', 0.40, 0.0, 0.003, 0.999, 1.0);
    const spot1 = Detection('Tungro', 0.30, 0.1, 0.1, 0.2, 0.2);
    const spot2 = Detection('Tungro', 0.30, 0.5, 0.5, 0.6, 0.6);
    expect(isSceneBox(scene), isTrue);
    expect(refineDetections([scene, spot1, spot2]).length, 3);
  });

  test('grid warna tanaman & rasio di sekitar kotak sama dengan referensi Python', () {
    final g = v['gate'] as Map<String, dynamic>;
    final size = g['size'] as int;
    final hwc = Float64List.fromList([for (final x in (g['hwc'] as List)) (x as num).toDouble()]);
    final grid = plantGrid(hwc, size);
    expect(grid, Uint8List.fromList((g['grid'] as List).cast<int>()));
    for (final b in (g['boxes'] as List).cast<Map<String, dynamic>>()) {
      final bx = (b['box'] as List).cast<num>();
      final d = Detection('Healthy', 1, bx[0].toDouble(), bx[1].toDouble(), bx[2].toDouble(), bx[3].toDouble());
      expect(plantRatioAround(grid, d), closeTo((b['ratio'] as num).toDouble(), 1e-12));
    }
    for (final c in (g['isPlant'] as List).cast<Map<String, dynamic>>()) {
      final rgb = (c['rgb'] as List).cast<num>();
      expect(isPlantRgb(rgb[0].toDouble(), rgb[1].toDouble(), rgb[2].toDouble()), c['plant'], reason: '$rgb');
    }
  });

  test('bukan padi: kotak pada objek abu-abu/biru ditolak, pada daun hijau diterima', () {
    Float64List solid(int r, int gg, int b) {
      final out = Float64List(416 * 416 * 3);
      for (var i = 0; i < out.length; i += 3) {
        out[i] = r.toDouble();
        out[i + 1] = gg.toDouble();
        out[i + 2] = b.toDouble();
      }
      return out;
    }

    const d = Detection('Healthy', 0.9, 0.2, 0.2, 0.8, 0.8);
    expect(riceDetections([d], plantGrid(solid(128, 128, 128), 416)), isEmpty); // dinding abu-abu
    expect(riceDetections([d], plantGrid(solid(40, 60, 200), 416)), isEmpty); // layar/langit biru
    expect(riceDetections([d], plantGrid(solid(60, 140, 40), 416)), [d]); // daun hijau
    expect(riceDetections([d], null), [d]); // tanpa grid (Uji Model) = tidak disaring
  });

  test('bukan padi: kotak di area gelap di sebelah tanaman ditolak (isi kotak harus berwarna tanaman)', () {
    // Separuh kanan gambar daun hijau, separuh kiri gelap (bingkai layar / bayangan).
    final img = Float64List(416 * 416 * 3);
    for (var y = 0; y < 416; y++) {
      for (var x = 0; x < 416; x++) {
        final i = (y * 416 + x) * 3;
        final leaf = x >= 208;
        img[i] = leaf ? 60 : 20;
        img[i + 1] = leaf ? 140 : 22;
        img[i + 2] = leaf ? 40 : 25;
      }
    }
    final grid = plantGrid(img, 416);
    const gelap = Detection('Blast', 0.34, 0.15, 0.05, 0.45, 0.25); // seluruhnya di area gelap, dekat daun
    const daun = Detection('Healthy', 0.88, 0.55, 0.2, 0.95, 0.8); // di atas daun
    const tepi = Detection('Brown Spot', 0.6, 0.35, 0.3, 0.65, 0.6); // separuh di daun
    expect(plantRatioAround(grid, gelap), greaterThan(kMinRicePlantRatio)); // aturan lama saja: lolos
    expect(riceDetections([gelap, daun, tepi], grid), [daun, tepi]);
  });

  group('plantCropRect (potongan CNN ke area tanaman)', () {
    Uint8List grid(bool Function(int i, int j) on) {
      final g = Uint8List(kPlantGrid * kPlantGrid);
      for (var j = 0; j < kPlantGrid; j++) {
        for (var i = 0; i < kPlantGrid; i++) {
          if (on(i, j)) g[j * kPlantGrid + i] = 1;
        }
      }
      return g;
    }

    bool blob(int i, int j) => i >= 20 && i < 32 && j >= 20 && j < 32; // 144 sel (5,3 %) di tengah

    test('tanpa grid, grid penuh, atau tanaman terlalu sedikit -> frame utuh (null)', () {
      expect(plantCropRect(null, 480, 640), isNull);
      expect(plantCropRect(Uint8List(10), 480, 640), isNull);
      expect(plantCropRect(grid((i, j) => true), 480, 640), isNull); // luas >= 0,80
      expect(plantCropRect(grid((i, j) => i < 10 && j < 10), 480, 640), isNull); // 100 sel < 4 %
    });

    test('gumpalan kecil di tengah -> diperbesar ke sisi minimal 0,30 di sekitar pusatnya', () {
      final r = plantCropRect(grid(blob), 480, 640)!;
      expect(r.x1, closeTo(0.35, 1e-9));
      expect(r.x2, closeTo(0.65, 1e-9));
      expect(r.y1, closeTo(0.35, 1e-9));
      expect(r.y2, closeTo(0.65, 1e-9));
    });

    test('satu sel nyasar di pojok dibuang oleh trim 2 %', () {
      final r = plantCropRect(grid((i, j) => blob(i, j) || (i == 51 && j == 51)), 480, 640)!;
      expect(r.x2, closeTo(0.65, 1e-9));
      expect(r.y2, closeTo(0.65, 1e-9));
    });

    test('pita mendatar -> tinggi ditambah sampai rasio piksel 4:3, tetap di tengah', () {
      final r = plantCropRect(grid((i, j) => j >= 24 && j < 28), 480, 640)!;
      expect((r.x2 - r.x1) * 480 / ((r.y2 - r.y1) * 640), closeTo(4 / 3, 1e-9));
      expect((r.y1 + r.y2) / 2, closeTo(0.5, 1e-9));
    });

    test('gumpalan di pojok -> digeser masuk, tidak keluar dari 0..1', () {
      final r = plantCropRect(grid((i, j) => i < 12 && j < 12), 480, 640)!;
      expect((r.x1, r.y1), (0.0, 0.0));
      expect(r.x2, closeTo(0.30, 1e-9));
      expect(r.y2, closeTo(0.30, 1e-9));
    });
  });

  test('pemetaan kotak ke pratinjau saat rasio frame berbeda (4:3 frame, 3:2 pratinjau)', () {
    // frame potret 480x640 (0,75), pratinjau 480x720 (0,667): pratinjau = tengah lebar frame.
    const view = Size(300, 450);
    const d = Detection('Blast', 0.9, 0.5, 0.25, 0.75, 0.5);
    final same = mapBoxToView(d, const Size(300, 400), 0.75)!; // rasio sama -> tanpa geser
    expect(same.left, closeTo(150, 1e-9));
    expect(same.top, closeTo(100, 1e-9));
    final r = mapBoxToView(d, view, 0.75)!;
    final k = (300 / 450) / 0.75, o = (1 - k) / 2;
    expect(r.left, closeTo((0.5 - o) / k * 300, 1e-9));
    expect(r.right, closeTo((0.75 - o) / k * 300, 1e-9));
    expect(r.top, closeTo(0.25 * 450, 1e-9)); // tinggi tidak berubah
    expect(mapBoxToView(const Detection('Blast', 0.9, 0.0, 0.1, 0.04, 0.2), view, 0.75), isNull); // di luar tampilan
  });

  test('kotak tetap di dalam layar saat pratinjau diperbesar menutupi layar', () {
    // Frame & pratinjau potret 3:4 (0,75), layar HP 1080x2460 (±0,44): hanya bagian tengah lebar yang terlihat.
    const screen = Size(1080, 2460);
    const lebar = Detection('Tungro', 0.34, 0.02, 0.2, 0.98, 0.7); // hampir selebar frame
    final r = mapBoxToView(lebar, screen, 0.75, previewAspect: 0.75)!;
    expect(r.left, 0);
    expect(r.right, screen.width);
    expect(r.top, closeTo(0.2 * 2460, 1e-6)); // tinggi pratinjau = tinggi layar
    // Kotak di tengah frame ikut membesar sesuai potongan.
    const tengah = Detection('Blast', 0.9, 0.4, 0.4, 0.6, 0.6);
    final m = mapBoxToView(tengah, screen, 0.75, previewAspect: 0.75)!;
    final k = (1080 / 2460) / 0.75, o = (1 - k) / 2;
    expect(m.left, closeTo((0.4 - o) / k * 1080, 1e-6));
    expect(m.right, closeTo((0.6 - o) / k * 1080, 1e-6));
    // Kotak di tepi kiri frame tidak terlihat di layar.
    expect(mapBoxToView(const Detection('Blast', 0.9, 0.0, 0.3, 0.1, 0.5), screen, 0.75, previewAspect: 0.75), isNull);
  });
}
