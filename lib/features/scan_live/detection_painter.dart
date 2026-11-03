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

/// Memetakan kotak (0..1 terhadap frame analisis) ke area pratinjau kamera.
/// Kamera Android (CameraX) dapat memberi frame analisis dan pratinjau dengan rasio berbeda (mis. 4:3 vs 3:2);
/// keduanya dipotong dari tengah sensor, sehingga pratinjau hanya menampilkan bagian tengah frame.
/// [frameAspect] dan [viewAspect] = lebar/tinggi (orientasi tampilan). Mengembalikan null bila kotak di luar tampilan.
Rect? mapBoxToView(Detection d, Size view, double? frameAspect) {
  var x1 = d.x1, y1 = d.y1, x2 = d.x2, y2 = d.y2;
  final va = view.height > 0 ? view.width / view.height : 0.0;
  if (frameAspect != null && frameAspect > 0 && va > 0 && (frameAspect - va).abs() > 0.01) {
    if (frameAspect > va) {
      final k = va / frameAspect, o = (1 - k) / 2; // pratinjau = bagian tengah lebar frame
      x1 = (x1 - o) / k;
      x2 = (x2 - o) / k;
    } else {
      final k = frameAspect / va, o = (1 - k) / 2; // pratinjau = bagian tengah tinggi frame
      y1 = (y1 - o) / k;
      y2 = (y2 - o) / k;
    }
  }
  double c(double v) => v < 0 ? 0 : (v > 1 ? 1 : v);
  x1 = c(x1);
  x2 = c(x2);
  y1 = c(y1);
  y2 = c(y2);
  if (x2 - x1 <= 0 || y2 - y1 <= 0) return null;
  return Rect.fromLTRB(x1 * view.width, y1 * view.height, x2 * view.width, y2 * view.height);
}

class DetectionPainter extends CustomPainter {
  final List<Detection> detections;

  /// Rasio lebar/tinggi frame yang dianalisis model (orientasi tampilan). null = sama dengan area gambar.
  final double? frameAspect;
  DetectionPainter(this.detections, {this.frameAspect});

  @override
  void paint(Canvas canvas, Size size) {
    var sceneRow = 0;
    for (final d in detections) {
      final color = kWarnaKelas[d.label] ?? Colors.white;
      final name = ' ${kNamaPenyakit[d.label] ?? d.label} ${(d.conf * 100).round()}% ';
      if (isSceneBox(d)) {
        // Label foto kanopi (satu gambar penuh), bukan satu objek: tanpa kotak agar tidak menutupi
        // kotak tiap objek; ditampilkan sebagai label di pojok kiri atas.
        final tp = TextPainter(
          text: TextSpan(text: ' Kanopi:$name', style: const TextStyle(color: Colors.black, fontSize: 12, fontWeight: FontWeight.w600)),
          textDirection: TextDirection.ltr,
        )..layout(maxWidth: size.width);
        final top = 4.0 + sceneRow++ * (tp.height + 4);
        canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(4, top, tp.width, tp.height), const Radius.circular(4)), Paint()..color = color);
        tp.paint(canvas, Offset(4, top));
        continue;
      }
      final rect = mapBoxToView(d, size, frameAspect);
      if (rect == null) continue;
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(6)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5
          ..color = color,
      );
      final tp = TextPainter(
        text: TextSpan(
          text: name,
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
  bool shouldRepaint(DetectionPainter old) => !identical(old.detections, detections) || old.frameAspect != frameAspect;
}
