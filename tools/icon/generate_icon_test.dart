// Membuat ikon aplikasi AgroLens (Android) dari tools/icon/agrolens_icon.dart.
//   Pratinjau saja : flutter test tools/icon/generate_icon_test.dart --dart-define=ICON_OUT=<folder>
//   Pasang ke res  : flutter test tools/icon/generate_icon_test.dart --dart-define=ICON_INSTALL=1
// Tidak ikut `flutter test` biasa karena berada di luar folder test/.
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

import 'agrolens_icon.dart';

const _out = String.fromEnvironment('ICON_OUT');
const _install = String.fromEnvironment('ICON_INSTALL');
const _res = 'android/app/src/main/res';

typedef _Draw = void Function(Canvas c, double size);

Future<List<int>> _png(int w, int h, _Draw draw) async {
  final rec = ui.PictureRecorder();
  final c = Canvas(rec);
  draw(c, w.toDouble());
  final img = await rec.endRecording().toImage(w, h);
  final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
  return bytes!.buffer.asUint8List();
}

/// Ikon lama (sebelum Android 8) dan ikon Play Store: latar + lambang dalam kotak bersudut membulat.
/// Area tampak ikon adaptif 72 dari 108 satuan, jadi lambang diperbesar 108/72.
void _legacy(Canvas c, double size, IconPalette p, {double radius = 0.22}) {
  final r = RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, size, size), Radius.circular(size * radius));
  c.save();
  c.clipRRect(r);
  final scale = size / 72;
  c.save();
  c.translate(-18 * scale, -18 * scale);
  paintBackground(c, 108 * scale, p);
  paintForeground(c, 108 * scale, p);
  c.restore();
  c.restore();
}

/// Lembar pratinjau: bentuk lingkaran, squircle, kotak membulat, dan ukuran kecil seperti di layar HP.
void _sheet(Canvas c, double w) {
  c.drawRect(Rect.fromLTWH(0, 0, w, 320), Paint()..color = const Color(0xFFEDEFE6));
  final variants = [IconPalette.light];
  for (var row = 0; row < variants.length; row++) {
    final p = variants[row];
    final y = 40.0 + row * 300;
    for (var i = 0; i < 3; i++) {
      final x = 40.0 + i * 280;
      const s = 240.0;
      c.save();
      c.translate(x, y);
      final rect = const Rect.fromLTWH(0, 0, s, s);
      final clip = switch (i) {
        0 => Path()..addOval(rect),
        1 => _squircle(s),
        _ => Path()..addRRect(RRect.fromRectAndRadius(rect, const Radius.circular(s * 0.22))),
      };
      c.clipPath(clip);
      // tampilan launcher: lapisan 108 diperbesar sehingga 72 satuan tengah mengisi bentuk
      final scale = s / 72;
      c.translate(-18 * scale, -18 * scale);
      paintBackground(c, 108 * scale, p);
      paintForeground(c, 108 * scale, p);
      c.restore();
    }
    // ukuran sebenarnya di layar utama (±48 dp pada layar 3x = 144 px, dan 48 px)
    for (final (k, s) in [(0, 144.0), (1, 64.0)]) {
      c.save();
      c.translate(890 + k * 170.0, y + (240 - s) / 2);
      c.clipPath(Path()..addOval(Rect.fromLTWH(0, 0, s, s)));
      final scale = s / 72;
      c.translate(-18 * scale, -18 * scale);
      paintBackground(c, 108 * scale, p);
      paintForeground(c, 108 * scale, p);
      c.restore();
    }
  }
}

Path _squircle(double s) {
  final path = Path();
  const n = 4.0;
  for (var i = 0; i <= 120; i++) {
    final t = i / 120 * 2 * math.pi;
    final ct = math.cos(t), st = math.sin(t);
    final x = math.pow(ct.abs(), 2 / n) * ct.sign;
    final y = math.pow(st.abs(), 2 / n) * st.sign;
    final pt = Offset(s / 2 + x * s / 2, s / 2 + y * s / 2);
    i == 0 ? path.moveTo(pt.dx, pt.dy) : path.lineTo(pt.dx, pt.dy);
  }
  return path..close();
}

Future<void> _write(String path, List<int> bytes) async {
  final f = File(path);
  await f.parent.create(recursive: true);
  await f.writeAsBytes(bytes);
}

void main() {
  testWidgets('ikon AgroLens', (tester) async {
    await tester.runAsync(() async {
      if (_out.isNotEmpty) {
        await _write('$_out/icon_sheet.png', await _png(1240, 320, _sheet));
        // ikon bertema Android 13 (satu warna di atas latar gelap)
        await _write('$_out/icon_mono.png', await _png(240, 240, (c, s) {
          c.clipPath(Path()..addOval(Rect.fromLTWH(0, 0, s, s)));
          c.drawRect(Rect.fromLTWH(0, 0, s, s), Paint()..color = const Color(0xFF3B4A3E));
          final scale = s / 72;
          c.translate(-18 * scale, -18 * scale);
          paintForeground(c, 108 * scale, IconPalette.light, mono: true);
        }));
      }
      if (_install.isEmpty) return;
      const p = IconPalette.light;
      const densities = {'mdpi': 1.0, 'hdpi': 1.5, 'xhdpi': 2.0, 'xxhdpi': 3.0, 'xxxhdpi': 4.0};
      for (final e in densities.entries) {
        final fg = (108 * e.value).round();
        final legacy = (48 * e.value).round();
        await _write('$_res/mipmap-${e.key}/ic_launcher_foreground.png', await _png(fg, fg, (c, s) => paintForeground(c, s, p)));
        await _write('$_res/mipmap-${e.key}/ic_launcher_background.png', await _png(fg, fg, (c, s) => paintBackground(c, s, p)));
        await _write('$_res/mipmap-${e.key}/ic_launcher_monochrome.png', await _png(fg, fg, (c, s) => paintForeground(c, s, p, mono: true)));
        await _write('$_res/mipmap-${e.key}/ic_launcher.png', await _png(legacy, legacy, (c, s) => _legacy(c, s, p)));
      }
      // ikon 512 px untuk Play Store / dokumen
      await _write('assets/images/app_icon.png', await _png(512, 512, (c, s) => _legacy(c, s, p, radius: 0.22)));
    });
  });
}
