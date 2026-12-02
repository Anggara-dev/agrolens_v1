// Parsing output model. Dart murni. Kembaran parse_yolo() di agrolens_reference.py.
import 'dart:typed_data';
import 'dart:ui' show Offset, Rect;

/// Satu deteksi YOLO. Koordinat ternormalisasi 0..1 terhadap frame (sudah diputar ke portrait).
class Detection {
  final String label;
  final double conf;
  final double x1, y1, x2, y2;

  const Detection(this.label, this.conf, this.x1, this.y1, this.x2, this.y2);

  double get width => x2 - x1;
  double get height => y2 - y1;

  @override
  String toString() => 'Detection($label ${conf.toStringAsFixed(2)} '
      '[${x1.toStringAsFixed(3)}, ${y1.toStringAsFixed(3)}, ${x2.toStringAsFixed(3)}, ${y2.toStringAsFixed(3)}])';
}

double _clamp01(double v) => v < 0.0 ? 0.0 : (v > 1.0 ? 1.0 : v);

/// Deteksi yang pusatnya berada di [view] (bagian frame 0..1 yang tampak di layar); null = semua.
/// Scan AR: latar kamera memenuhi layar dan memotong sisi kiri-kanan gambar, jadi objek di bagian itu
/// tidak terlihat pengguna dan labelnya akan jatuh di luar layar.
List<Detection> detectionsInView(List<Detection> dets, Rect? view) {
  if (view == null) return dets;
  return [
    for (final d in dets)
      if (view.contains(Offset((d.x1 + d.x2) / 2, (d.y1 + d.y2) / 2))) d
  ];
}

/// Output YOLO26 end-to-end (NMS-free): [1, N, 6] = x1, y1, x2, y2, conf, class_id.
/// Koordinat dalam piksel input (ekspor 'litert', v1) atau sudah 0..1 ([normalized], ekspor 'tflite', v2).
/// conf = skor kelas langsung dari tensor output model (bukan nilai buatan).
List<Detection> parseYoloEnd2End(
  Float32List out,
  List<String> labels, {
  double confThreshold = 0.25,
  int inputSize = 416,
  bool normalized = false,
}) {
  if (out.length % 6 != 0) {
    throw ArgumentError('Output YOLO harus kelipatan 6, panjang=${out.length}');
  }
  final dets = <Detection>[];
  final s = normalized ? 1.0 : inputSize.toDouble();
  for (var i = 0; i + 5 < out.length; i += 6) {
    final conf = out[i + 4].toDouble();
    if (conf < confThreshold) continue;
    final c = out[i + 5].toDouble().round();
    if (c < 0 || c >= labels.length) continue;
    final x1 = _clamp01(out[i].toDouble() / s);
    final y1 = _clamp01(out[i + 1].toDouble() / s);
    final x2 = _clamp01(out[i + 2].toDouble() / s);
    final y2 = _clamp01(out[i + 3].toDouble() / s);
    if (x2 - x1 <= 0 || y2 - y1 <= 0) continue;
    dets.add(Detection(labels[c], conf, x1, y1, x2, y2));
  }
  dets.sort((a, b) => b.conf.compareTo(a.conf));
  return dets;
}

/// Probabilitas softmax CNN -> peta nama kelas YOLO -> probabilitas.
Map<String, double> cnnProbsToYoloNames(
  Float32List probs,
  List<String> cnnLabels,
  Map<String, String> toYolo,
) {
  if (probs.length != cnnLabels.length) {
    throw ArgumentError('Jumlah output CNN (${probs.length}) != jumlah label (${cnnLabels.length})');
  }
  return {
    for (var i = 0; i < probs.length; i++) toYolo[cnnLabels[i]]!: probs[i].toDouble(),
  };
}

double iou(Detection a, Detection b) {
  final ix = (a.x2 < b.x2 ? a.x2 : b.x2) - (a.x1 > b.x1 ? a.x1 : b.x1);
  final iy = (a.y2 < b.y2 ? a.y2 : b.y2) - (a.y1 > b.y1 ? a.y1 : b.y1);
  if (ix <= 0 || iy <= 0) return 0;
  final inter = ix * iy;
  return inter / (a.width * a.height + b.width * b.height - inter);
}

// ---------------------------------------------------------------------------------------------
// Perapian kotak deteksi (revisi bounding box).
//
// Model YOLO26 diekspor end-to-end ("NMS-free"), tetapi pada ambang 0,25 kepala satu-ke-satu masih
// mengeluarkan kotak GANDA untuk objek yang sama dan kotak KELOMPOK yang membungkus beberapa bercak
// sekaligus. Diukur pada 336 foto close-up uji: 47 kotak ganda, 5 kotak kelompok, 4 kotak kecil di
// dalam kotak lain (tools/box_gate/hasil_kalibrasi.json). Akibatnya beberapa objek tampak sebagai satu
// kotak besar. Fungsi ini menjadikan setiap objek punya kotaknya sendiri:
//   1. NMS per kelas (IoU >= [nmsIou]) — kotak ganda objek yang sama dibuang, yang paling yakin dipakai.
//   2. Kotak yang memuat >= 2 kotak sekelas yang jauh lebih kecil (luas <= [childRatio] dan >= [contain]
//      bagiannya berada di dalam) = kotak kelompok -> dibuang, kotak tiap objek dipertahankan.
//      Bila hanya memuat 1 kotak kecil, salah satunya duplikat -> yang keyakinannya lebih rendah dibuang.
//   3. Kotak "kanopi" (Healthy/Tungro seluas >= [canopyArea], label foto sawah satu gambar penuh)
//      tidak diubah; kotak ini menandai jenis foto untuk Plant Health Model, bukan satu objek.
// Kembaran Python: tools/box_gate/refine_ref.py (test vector: test/vectors/box_vectors.json).
// Akurasi Plant Health Model pada data uji lapangan tidak berubah (balanced accuracy 88,0 % / 84,1 %).

double boxArea(Detection d) => d.width * d.height;

double boxInter(Detection a, Detection b) {
  final ix = (a.x2 < b.x2 ? a.x2 : b.x2) - (a.x1 > b.x1 ? a.x1 : b.x1);
  final iy = (a.y2 < b.y2 ? a.y2 : b.y2) - (a.y1 > b.y1 ? a.y1 : b.y1);
  return (ix <= 0 || iy <= 0) ? 0 : ix * iy;
}

/// Kotak foto kanopi (satu gambar penuh), mis. "Tungro" seluas 99 % frame.
bool isSceneBox(Detection d, {double canopyArea = 0.90, List<String> canopyClasses = const ['Healthy', 'Tungro']}) =>
    canopyClasses.contains(d.label) && boxArea(d) >= canopyArea;

List<Detection> refineDetections(
  List<Detection> dets, {
  double nmsIou = 0.5,
  double contain = 0.8,
  double childRatio = 0.5,
  double canopyArea = 0.90,
}) {
  // Urut keyakinan menurun; bila sama, urutan asli dipertahankan (stabil, sama dengan referensi Python).
  final order = List<int>.generate(dets.length, (i) => i)
    ..sort((a, b) {
      final c = dets[b].conf.compareTo(dets[a].conf);
      return c != 0 ? c : a.compareTo(b);
    });
  final keep = <Detection>[];
  for (final i in order) {
    final d = dets[i];
    var dup = false;
    for (final k in keep) {
      if (k.label == d.label && iou(k, d) >= nmsIou) {
        dup = true;
        break;
      }
    }
    if (!dup) keep.add(d);
  }
  final drop = <int>{};
  for (var i = 0; i < keep.length; i++) {
    final big = keep[i];
    if (isSceneBox(big, canopyArea: canopyArea)) continue;
    final a = boxArea(big);
    final kids = <int>[];
    for (var j = 0; j < keep.length; j++) {
      if (j == i) continue;
      final s = keep[j];
      final sa = boxArea(s);
      if (s.label == big.label && sa > 0 && sa <= childRatio * a && boxInter(big, s) / sa >= contain) kids.add(j);
    }
    if (kids.length >= 2) {
      drop.add(i);
    } else if (kids.length == 1) {
      final j = kids.first;
      drop.add(keep[j].conf <= big.conf ? j : i);
    }
  }
  return [for (var i = 0; i < keep.length; i++) if (!drop.contains(i)) keep[i]];
}
