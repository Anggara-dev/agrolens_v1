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

/// Potongan tengah: koordinat 0..1 pada gambar ber-rasio [src] menjadi 0..1 pada bagian tengahnya
/// yang ber-rasio [dst] (rasio = lebar/tinggi). Nilai di luar 0..1 berarti di luar potongan.
List<double> _centerCrop(List<double> b, double src, double dst) {
  if (src <= 0 || dst <= 0 || (src - dst).abs() <= 0.01) return b;
  if (src > dst) {
    final k = dst / src, o = (1 - k) / 2; // potongan = bagian tengah lebar
    return [(b[0] - o) / k, b[1], (b[2] - o) / k, b[3]];
  }
  final k = src / dst, o = (1 - k) / 2; // potongan = bagian tengah tinggi
  return [b[0], (b[1] - o) / k, b[2], (b[3] - o) / k];
}

/// Memetakan kotak (0..1 terhadap frame analisis) ke area tampilan [view].
/// Kamera Android (CameraX) dapat memberi frame analisis dan pratinjau dengan rasio berbeda (mis. 4:3 vs 3:2);
/// keduanya dipotong dari tengah sensor, sehingga pratinjau hanya menampilkan bagian tengah frame.
/// Bila [previewAspect] diisi, [view] adalah layar yang ditutupi pratinjau (diperbesar sampai penuh, tepinya
/// terpotong), sehingga kotak dipotong sekali lagi ke bagian pratinjau yang benar-benar terlihat.
/// Semua rasio = lebar/tinggi (orientasi tampilan). Mengembalikan null bila kotak di luar tampilan.
Rect? mapBoxToView(Detection d, Size view, double? frameAspect, {double? previewAspect}) {
  final va = view.height > 0 ? view.width / view.height : 0.0;
  var b = [d.x1, d.y1, d.x2, d.y2];
  if (frameAspect != null && frameAspect > 0 && va > 0) {
    if (previewAspect != null && previewAspect > 0) {
      b = _centerCrop(b, frameAspect, previewAspect); // frame -> pratinjau
      b = _centerCrop(b, previewAspect, va); // pratinjau -> bagian yang terlihat di layar
    } else {
      b = _centerCrop(b, frameAspect, va);
    }
  }
  double c(double v) => v < 0 ? 0 : (v > 1 ? 1 : v);
  final x1 = c(b[0]), y1 = c(b[1]), x2 = c(b[2]), y2 = c(b[3]);
  if (x2 - x1 <= 0 || y2 - y1 <= 0) return null;
  return Rect.fromLTRB(x1 * view.width, y1 * view.height, x2 * view.width, y2 * view.height);
}

class DetectionPainter extends CustomPainter {
  final List<Detection> detections;

  /// Rasio lebar/tinggi frame yang dianalisis model (orientasi tampilan). null = sama dengan area gambar.
  final double? frameAspect;

  /// Rasio lebar/tinggi pratinjau kamera bila pratinjau diperbesar menutupi area gambar (pratinjau kamera penuh).
  final double? previewAspect;

  /// Area yang tertutup bilah sistem (status bar, gestur); kotak dan label dijaga di dalamnya.
  final EdgeInsets insets;
  DetectionPainter(this.detections, {this.frameAspect, this.previewAspect, this.insets = EdgeInsets.zero});

  static const _stroke = 2.5;

  @override
  void paint(Canvas canvas, Size size) {
    // Batas aman: seluruh kotak (termasuk tebal garis) dan label tetap di dalam layar.
    final safe = Rect.fromLTRB(
      insets.left + _stroke / 2,
      insets.top + _stroke / 2,
      size.width - insets.right - _stroke / 2,
      size.height - insets.bottom - _stroke / 2,
    );
    if (safe.width <= 0 || safe.height <= 0) return;
    var sceneRow = 0;
    for (final d in detections) {
      final color = kWarnaKelas[d.label] ?? Colors.white;
      final name = ' ${kNamaPenyakit[d.label] ?? d.label} ${(d.conf * 100).round()}% ';
      if (isSceneBox(d)) {
        // Label foto kanopi (satu gambar penuh), bukan satu objek: tanpa kotak agar tidak menutupi
        // kotak tiap objek; ditampilkan sebagai label di pojok kiri atas.
        final tp = _label(' Kanopi:$name', safe.width);
        final top = safe.top + 2 + sceneRow++ * (tp.height + 4);
        canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(safe.left + 2, top, tp.width, tp.height), const Radius.circular(4)), Paint()..color = color);
        tp.paint(canvas, Offset(safe.left + 2, top));
        continue;
      }
      final mapped = mapBoxToView(d, size, frameAspect, previewAspect: previewAspect);
      if (mapped == null) continue;
      final rect = mapped.intersect(safe);
      if (rect.width <= 0 || rect.height <= 0) continue;
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(6)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = _stroke
          ..color = color,
      );
      final tp = _label(name, safe.width);
      // Di atas kotak; bila tidak muat (kotak menempel tepi atas), di dalam kotak.
      final above = rect.top - tp.height;
      final top = _clamp(above >= safe.top ? above : rect.top, safe.top, safe.bottom - tp.height);
      final left = _clamp(rect.left, safe.left, safe.right - tp.width);
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(left, top, tp.width, tp.height), const Radius.circular(4)),
        Paint()..color = color,
      );
      tp.paint(canvas, Offset(left, top));
    }
  }

  static TextPainter _label(String text, double maxWidth) => TextPainter(
        text: TextSpan(text: text, style: const TextStyle(color: Colors.black, fontSize: 12, fontWeight: FontWeight.w600)),
        textDirection: TextDirection.ltr,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: maxWidth);

  static double _clamp(double v, double min, double max) {
    if (max <= min) return min;
    return v < min ? min : (v > max ? max : v);
  }

  @override
  bool shouldRepaint(DetectionPainter old) =>
      !identical(old.detections, detections) || old.frameAspect != frameAspect || old.previewAspect != previewAspect || old.insets != insets;
}
