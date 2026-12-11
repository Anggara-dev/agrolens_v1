// Gerbang "hanya objek padi" untuk Scan (revisi). Dart murni, dapat diuji.
//
// Model YOLO hanya mengenal 5 kelas padi (Blast, Blight, Brown Spot, Healthy, Tungro) dan tidak punya
// kelas "bukan padi". Pada objek lain (dinding, tangan, layar, meja) model kadang tetap mengeluarkan kotak.
// Karena itu sebuah kotak hanya dianggap OBJEK PADI bila di sekitarnya ada piksel berwarna tanaman
// (hijau sampai kuning, cukup jenuh dan terang).
//
// Kalibrasi (tools/box_gate/hasil_kalibrasi.json):
//   - 1.420 foto padi uji (Paddy Doctor + Roboflow) dengan kotak hasil model: 99,6 % gambar tetap lolos.
//     Yang ditolak hanya daun tipis di atas telapak tangan/kertas yang mengisi < 2 % sekitar kotak.
//   - Foto bukan tanaman berwarna netral (dinding, kertas, langit malam, logam, wajah abu-abu): 0 % lolos.
// Batasan: tanaman hijau lain (rumput, gulma) dan benda berwarna hijau/kuning tetap bisa lolos; untuk
// menolaknya perlu model yang dilatih dengan kelas/gambar latar "bukan padi".
import 'dart:typed_data';

import 'detection.dart';

/// Ukuran grid warna tanaman (52 x 52 sel; tiap sel 8 x 8 piksel pada input YOLO 416).
const int kPlantGrid = 52;

/// Porsi minimal sel berwarna tanaman di sekitar kotak agar kotak dianggap objek padi.
const double kMinRicePlantRatio = 0.015;

/// Porsi minimal sel berwarna tanaman DI DALAM kotak itu sendiri. Kotak pada daun padi (sehat maupun
/// berbercak, menguning, atau coklat kering) hampir selalu memuat warna tanaman; kotak yang hanya berada
/// di sebelah tanaman (bingkai layar, meja, bayangan gelap, langit) tidak, sehingga ditolak.
const double kMinRiceInBoxRatio = 0.10;

/// Warna rata-rata sel termasuk warna tanaman? (hue 28°–170°, cukup jenuh dan terang)
bool isPlantRgb(double r, double g, double b) {
  final mx = r > g ? (r > b ? r : b) : (g > b ? g : b);
  final mn = r < g ? (r < b ? r : b) : (g < b ? g : b);
  final d = mx - mn;
  if (mx < 46 || d == 0 || d / mx <= .25) return false;
  double h;
  if (mx == r) {
    h = 60 * (((g - b) / d) % 6);
  } else if (mx == g) {
    h = 60 * ((b - r) / d + 2);
  } else {
    h = 60 * ((r - g) / d + 4);
  }
  return h >= 28 && h <= 170;
}

/// Grid 1/0 warna tanaman dari gambar input YOLO (HWC, nilai 0..255, [size] x [size]).
/// Dihitung di isolate worker dari gambar yang sama dengan yang dilihat model.
Uint8List plantGrid(Float64List hwc, int size, {int grid = kPlantGrid}) {
  final out = Uint8List(grid * grid);
  for (var gy = 0; gy < grid; gy++) {
    final y0 = gy * size ~/ grid;
    var y1 = (gy + 1) * size ~/ grid;
    if (y1 <= y0) y1 = y0 + 1;
    for (var gx = 0; gx < grid; gx++) {
      final x0 = gx * size ~/ grid;
      var x1 = (gx + 1) * size ~/ grid;
      if (x1 <= x0) x1 = x0 + 1;
      var sr = 0.0, sg = 0.0, sb = 0.0;
      var n = 0;
      for (var y = y0; y < y1; y++) {
        var p = (y * size + x0) * 3;
        for (var x = x0; x < x1; x++, p += 3) {
          sr += hwc[p];
          sg += hwc[p + 1];
          sb += hwc[p + 2];
          n++;
        }
      }
      if (isPlantRgb(sr / n, sg / n, sb / n)) out[gy * grid + gx] = 1;
    }
  }
  return out;
}

/// Porsi sel tanaman di sekitar kotak: kotak diperbesar 1,5x dan minimal 25 % lebar/tinggi frame,
/// agar bercak kecil (coklat/abu) ikut dinilai bersama daun hijau di sekitarnya.
double plantRatioAround(Uint8List grid, Detection d, {int g = kPlantGrid, double expand = 1.5, double minFrac = 0.25}) {
  final cx = (d.x1 + d.x2) / 2, cy = (d.y1 + d.y2) / 2;
  final w = (d.width * expand) > minFrac ? d.width * expand : minFrac;
  final h = (d.height * expand) > minFrac ? d.height * expand : minFrac;
  final ax1 = (cx - w / 2) < 0 ? 0.0 : cx - w / 2, ax2 = (cx + w / 2) > 1 ? 1.0 : cx + w / 2;
  final ay1 = (cy - h / 2) < 0 ? 0.0 : cy - h / 2, ay2 = (cy + h / 2) > 1 ? 1.0 : cy + h / 2;
  int lo(double v) {
    final i = (v * g).floor();
    return i > g - 1 ? g - 1 : i;
  }

  int hi(double v, int from) {
    var i = (v * g).ceil();
    if (i < from + 1) i = from + 1;
    return i > g ? g : i;
  }

  final i1 = lo(ax1), i2 = hi(ax2, i1), j1 = lo(ay1), j2 = hi(ay2, j1);
  var s = 0;
  for (var j = j1; j < j2; j++) {
    for (var i = i1; i < i2; i++) {
      s += grid[j * g + i];
    }
  }
  return s / ((j2 - j1) * (i2 - i1));
}

/// Hanya kotak yang berada pada objek berwarna tanaman: sekitar kotak DAN isi kotak itu sendiri.
/// [grid] null (mis. Uji Model) = tanpa penyaringan.
List<Detection> riceDetections(List<Detection> dets, Uint8List? grid,
    {double minRatio = kMinRicePlantRatio, double minInBox = kMinRiceInBoxRatio}) {
  if (grid == null || grid.length != kPlantGrid * kPlantGrid) return dets;
  return [
    for (final d in dets)
      if (plantRatioAround(grid, d) >= minRatio && plantRatioAround(grid, d, expand: 1.0, minFrac: 0.0) >= minInBox) d
  ];
}

/// Potongan frame untuk CNN: kotak pembungkus sel berwarna tanaman (0..1, x1, y1, x2, y2), atau null bila
/// seluruh frame dipakai.
///
/// CNN dilatih dengan foto yang hampir seluruhnya berisi tanaman. Saat kamera juga menangkap latar lain
/// (bingkai dan keyboard laptop, meja, tangan), CNN membaca latar itu ikut sebagai bukti dan mudah salah
/// dengan sangat yakin. Uji Scan AR 10 Des 2026 (40 frame kamera HP dari foto penyakit di layar laptop):
/// seluruh frame 10/40 benar dan 16 salah dengan keyakinan >= 95 %; potongan ini 31/40 benar dan 0 salah
/// dengan keyakinan >= 95 %. Frame yang hampir penuh tanaman tidak dipotong (luas potongan >= [maxArea]),
/// sehingga 10 sampel golden dan foto uji lapangan memberi hasil yang sama persis seperti sebelumnya.
///
/// Aturan: posisi sel tanaman diurutkan per sumbu, [trim] bagian di kedua ujung dibuang (sel liar), lalu
/// setiap sisi minimal [minSide] frame dan rasio piksel dijaga antara 3:4 dan 4:3 (seperti foto dataset)
/// dengan memperbesar sisi yang pendek di sekitar pusatnya. Kembaran Python: crop_rect() pada skrip uji.
({double x1, double y1, double x2, double y2})? plantCropRect(Uint8List? grid, int frameW, int frameH,
    {int g = kPlantGrid, double trim = 0.02, double minCoverage = 0.04, double maxArea = 0.80, double minSide = 0.30}) {
  if (grid == null || grid.length != g * g || frameW <= 0 || frameH <= 0) return null;
  final xs = <int>[], ys = <int>[];
  for (var j = 0; j < g; j++) {
    for (var i = 0; i < g; i++) {
      if (grid[j * g + i] != 0) {
        xs.add(i);
        ys.add(j);
      }
    }
  }
  final n = xs.length;
  if (n < minCoverage * g * g) return null;
  xs.sort();
  ys.sort();
  final k = (trim * n).floor();
  var x1 = xs[k] / g, x2 = (xs[n - 1 - k] + 1) / g;
  var y1 = ys[k] / g, y2 = (ys[n - 1 - k] + 1) / g;
  (double, double) grow(double a1, double a2, double need) {
    if (a2 - a1 >= need) return (a1, a2);
    final c = (a1 + a2) / 2;
    a1 = c - need / 2;
    a2 = c + need / 2;
    if (a1 < 0) {
      a2 -= a1;
      a1 = 0;
    }
    if (a2 > 1) {
      a1 -= a2 - 1;
      a2 = 1;
    }
    return (a1 < 0 ? 0 : a1, a2 > 1 ? 1 : a2);
  }

  (x1, x2) = grow(x1, x2, minSide);
  (y1, y2) = grow(y1, y2, minSide);
  final wpx = (x2 - x1) * frameW, hpx = (y2 - y1) * frameH;
  if (wpx < hpx * 0.75) {
    (x1, x2) = grow(x1, x2, hpx * 0.75 / frameW);
  } else if (hpx < wpx * 0.75) {
    (y1, y2) = grow(y1, y2, wpx * 0.75 / frameH);
  }
  if ((x2 - x1) * (y2 - y1) >= maxArea) return null;
  return (x1: x1, y1: y1, x2: x2, y2: y2);
}

/// Porsi sel berwarna tanaman di seluruh frame (0..1); null bila grid tidak tersedia.
/// PHM v5: tanpa kotak YOLO, hasil "tampak sehat"/dugaan dari CNN hanya berlaku bila porsi ini
/// >= PlantHealthConfig.minPlantCoverage (0,15, rancangan).
double? plantCoverageOf(Uint8List? grid) {
  if (grid == null || grid.isEmpty) return null;
  var n = 0;
  for (final v in grid) {
    if (v != 0) n++;
  }
  return n / grid.length;
}
