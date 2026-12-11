// Ikon aplikasi AgroLens, digambar dengan kode agar bisa dibuat ulang di semua ukuran.
// Mengikuti logo merek (assets/images/logo.png): cincin lensa dengan titik, segi enam, malai padi, matahari, sawah.
// Latar krem terang dengan lambang hijau, seperti logo merek.
// Koordinat dalam satuan ikon adaptif Android: kanvas 108 × 108, area aman lingkaran r = 33 di tengah.
import 'dart:math' as math;
import 'dart:ui';

class IconPalette {
  final Color bgInner, bgOuter, ring, hex, sun, fieldBack, fieldFront, road, stalk, grain, leaf;
  const IconPalette({
    required this.bgInner,
    required this.bgOuter,
    required this.ring,
    required this.hex,
    required this.sun,
    required this.fieldBack,
    required this.fieldFront,
    required this.road,
    required this.stalk,
    required this.grain,
    required this.leaf,
  });

  /// Latar krem terang, cincin emas, lambang hijau: paling mirip logo merek.
  static const light = IconPalette(
    bgInner: Color(0xFFFBFDF3),
    bgOuter: Color(0xFFE6F0CF),
    ring: Color(0xFFD3C94E),
    hex: Color(0x99D3C94E),
    sun: Color(0xFFF2A933),
    fieldBack: Color(0xFF9DC456),
    fieldFront: Color(0xFF5E8F30),
    road: Color(0xFFFFFFFF),
    stalk: Color(0xFF6C9A38),
    grain: Color(0xFF8DB04A),
    leaf: Color(0xFF7FAF3F),
  );
}

/// Latar ikon (lapisan background ikon adaptif).
void paintBackground(Canvas c, double size, IconPalette p) {
  final s = size / 108;
  c.drawRect(
      Rect.fromLTWH(0, 0, size, size),
      Paint()..shader = Gradient.radial(Offset(54 * s, 46 * s), 76 * s, [p.bgInner, p.bgOuter]));
}

/// Lambang (lapisan foreground ikon adaptif). [mono] = siluet satu warna untuk ikon bertema Android 13.
void paintForeground(Canvas c, double size, IconPalette p, {bool mono = false}) {
  c.save();
  c.scale(size / 108);
  // lambang sedikit diperkecil agar cincin tidak mepet ke tepi bentuk ikon launcher (lingkaran / squircle)
  c.translate(54, 54);
  c.scale(0.86);
  c.translate(-54, -54);
  const white = Color(0xFFFFFFFF);
  Color col(Color x) => mono ? white : x;
  const center = Offset(54, 54);

  // cincin lensa dengan celah di kanan atas tempat titik (seperti logo); celah dipotong, bukan ditutup warna latar,
  // agar benar pada lapisan adaptif yang terpisah dan ikon bertema satu warna
  final ring = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2.6
    ..strokeCap = StrokeCap.round
    ..color = col(p.ring);
  const knobAngle = -math.pi / 4;
  const gap = 0.2; // radian, setengah celah
  c.drawArc(Rect.fromCircle(center: center, radius: 30), knobAngle + gap, 2 * math.pi - 2 * gap, false, ring);
  final knob = center + Offset(math.cos(knobAngle), math.sin(knobAngle)) * 30;
  c.drawCircle(knob, 2.8, ring..strokeWidth = 2.0);

  // segi enam (ujung di atas)
  final hex = Path();
  for (var i = 0; i < 6; i++) {
    final a = -math.pi / 2 + i * math.pi / 3;
    final pt = center + Offset(math.cos(a), math.sin(a)) * 24.5;
    i == 0 ? hex.moveTo(pt.dx, pt.dy) : hex.lineTo(pt.dx, pt.dy);
  }
  hex.close();
  c.drawPath(
      hex,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.3
        ..strokeJoin = StrokeJoin.round
        ..color = mono ? const Color(0x99FFFFFF) : p.hex);

  // pemandangan di dalam lingkaran lensa: matahari, sawah, jalan
  c.save();
  c.clipPath(Path()..addOval(Rect.fromCircle(center: center, radius: 21.5)));
  if (mono) {
    // ikon bertema satu warna: sawah sebagai garis, agar batang padi tidak menyatu dengan bidang putih
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round
      ..color = white;
    c.drawPath(
        Path()
          ..moveTo(30, 63)
          ..quadraticBezierTo(52, 54.5, 78, 58),
        line);
    c.drawPath(
        Path()
          ..moveTo(40, 80)
          ..quadraticBezierTo(51, 67.5, 78, 64.5),
        line);
    c.drawPath(
        Path()
          ..moveTo(30, 70)
          ..quadraticBezierTo(41, 66, 50, 80),
        line);
  } else {
    c.drawCircle(const Offset(43.5, 59), 6.2, Paint()..color = p.sun);
    final back = Path()
      ..moveTo(30, 63)
      ..quadraticBezierTo(52, 54.5, 78, 58)
      ..lineTo(78, 80)
      ..lineTo(30, 80)
      ..close();
    c.drawPath(back, Paint()..color = p.fieldBack);
    final road = Path()
      ..moveTo(39, 80)
      ..quadraticBezierTo(50, 66.5, 78, 63)
      ..lineTo(78, 66.2)
      ..quadraticBezierTo(55, 69.5, 46, 80)
      ..close();
    c.drawPath(road, Paint()..color = p.road);
    final front = Path()
      ..moveTo(30, 70)
      ..quadraticBezierTo(41, 66, 50, 80)
      ..lineTo(30, 80)
      ..close();
    c.drawPath(front, Paint()..color = p.fieldFront);
    final front2 = Path()
      ..moveTo(55, 80)
      ..quadraticBezierTo(62, 69.5, 78, 68.5)
      ..lineTo(78, 80)
      ..close();
    c.drawPath(front2, Paint()..color = p.fieldFront);
  }
  c.restore();

  // malai padi: tiga batang dari tengah sawah, bulir berselang kiri-kanan di bagian atas
  final stalkPaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.8
    ..strokeCap = StrokeCap.round
    ..color = col(p.stalk);
  final grainPaint = Paint()..color = col(p.grain);
  void stalk(Offset base, Offset ctrl, Offset top, int grains) {
    c.drawPath(
        Path()
          ..moveTo(base.dx, base.dy)
          ..quadraticBezierTo(ctrl.dx, ctrl.dy, top.dx, top.dy),
        stalkPaint);
    Offset at(double t) => Offset.lerp(Offset.lerp(base, ctrl, t)!, Offset.lerp(ctrl, top, t)!, t)!;
    Offset tangent(double t) {
      final d = (ctrl - base) * (2 * (1 - t)) + (top - ctrl) * (2 * t);
      return d / d.distance;
    }

    for (var i = 0; i < grains; i++) {
      final t = 0.5 + 0.47 * i / (grains - 1);
      final pos = at(t);
      final tan = tangent(t);
      final ang = math.atan2(tan.dy, tan.dx);
      for (final side in const [-1.0, 1.0]) {
        final a = ang + side * 0.62;
        final off = Offset(math.cos(a), math.sin(a)) * 2.1;
        c.save();
        c.translate(pos.dx + off.dx, pos.dy + off.dy);
        c.rotate(a);
        c.drawOval(Rect.fromCenter(center: Offset.zero, width: 4.0, height: 2.0), grainPaint);
        c.restore();
      }
    }
    // bulir di ujung
    final tipAng = math.atan2(tangent(1).dy, tangent(1).dx);
    c.save();
    c.translate(top.dx + math.cos(tipAng) * 1.2, top.dy + math.sin(tipAng) * 1.2);
    c.rotate(tipAng);
    c.drawOval(Rect.fromCenter(center: Offset.zero, width: 3.8, height: 1.8), grainPaint);
    c.restore();
  }

  stalk(const Offset(53, 64), const Offset(50, 50.5), const Offset(45.5, 38), 4);
  stalk(const Offset(54, 64), const Offset(54.5, 48.5), const Offset(54, 33.5), 5);
  stalk(const Offset(55, 64), const Offset(58, 50.5), const Offset(62.5, 38), 4);

  // dua daun di pangkal
  final leaf = Paint()..color = col(p.leaf);
  c.drawPath(
      Path()
        ..moveTo(53.5, 64)
        ..quadraticBezierTo(44, 60, 40.5, 50.5)
        ..quadraticBezierTo(49, 54, 53.5, 64)
        ..close(),
      leaf);
  c.drawPath(
      Path()
        ..moveTo(54.5, 64)
        ..quadraticBezierTo(64, 60, 67.5, 50.5)
        ..quadraticBezierTo(59, 54, 54.5, 64)
        ..close(),
      leaf);
  c.restore();
}
