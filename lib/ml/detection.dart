// Parsing output model. Dart murni. Kembaran parse_yolo() di agrolens_reference.py.
import 'dart:typed_data';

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
