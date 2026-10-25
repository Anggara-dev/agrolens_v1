// Menggambar kotak deteksi di atas preview kamera (visualisasi, bukan diagnosis — NFR-21).
import 'package:flutter/material.dart';

import '../../ml/detection.dart';
import '../../ml/plant_health_model.dart';

const Map<String, Color> kWarnaKelas = {
  'Blast': Color(0xFFE53935),
  'Blight': Color(0xFFFB8C00),
  'Brown Spot': Color(0xFF8D6E63),
  'Healthy': Color(0xFF43A047),
  'Tungro': Color(0xFFFDD835),
};

class DetectionPainter extends CustomPainter {
  final List<Detection> detections;
  DetectionPainter(this.detections);

  @override
  void paint(Canvas canvas, Size size) {
    for (final d in detections) {
      final color = kWarnaKelas[d.label] ?? Colors.white;
      final rect = Rect.fromLTRB(d.x1 * size.width, d.y1 * size.height, d.x2 * size.width, d.y2 * size.height);
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(6)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5
          ..color = color,
      );
      final tp = TextPainter(
        text: TextSpan(
          text: ' ${kNamaPenyakit[d.label] ?? d.label} ${(d.conf * 100).round()}% ',
          style: const TextStyle(color: Colors.black, fontSize: 12, fontWeight: FontWeight.w600),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: size.width);
      final top = _clampSafe(rect.top - tp.height, size.height - tp.height);
      final left = _clampSafe(rect.left, size.width - tp.width);
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(left, top, tp.width, tp.height), const Radius.circular(4)),
        Paint()..color = color,
      );
      tp.paint(canvas, Offset(left, top));
    }
  }

  static double _clampSafe(double v, double max) {
    if (max <= 0) return 0;
    return v < 0 ? 0 : (v > max ? max : v);
  }

  @override
  bool shouldRepaint(DetectionPainter old) => !identical(old.detections, detections);
}
