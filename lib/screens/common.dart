import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../l10n.dart';
import '../state.dart' show app;

const kDark = Color(0xFF1F4D2B);
const kGreen = Color(0xFF2E6B34);
const kBg = Color(0xFFE1EDCB);
const kLime = Color(0xFFD6F03B);
const kChip = Color(0xFFD3EE9E);
const kOlive = Color(0xFFA1B96C);

/// Tab aktif di Shell (0 Utama, 1 Monitor, 3 Riwayat, 4 Akun).
final ValueNotifier<int> tabIndex = ValueNotifier(0);

Widget cardBox(Widget child, {EdgeInsets padding = const EdgeInsets.all(18), EdgeInsets margin = const EdgeInsets.fromLTRB(16, 0, 16, 14)}) =>
    Container(margin: margin, padding: padding, decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(26)), child: child);

Widget pill(String t, {Color bg = kChip, Color fg = kDark, double size = 12}) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(20)),
      child: Text(t, style: TextStyle(color: fg, fontSize: size, fontWeight: FontWeight.w600)),
    );

/// Memuat `assets/images/<name>.jpg` atau `.png`; jika tidak ada tampil [fallback].
class AppImage extends StatelessWidget {
  final String name;
  final Widget fallback;
  final BoxFit fit;
  const AppImage(this.name, {super.key, required this.fallback, this.fit = BoxFit.cover});
  @override
  Widget build(BuildContext context) => Image.asset('assets/images/$name.jpg', fit: fit, width: double.infinity, height: double.infinity,
      errorBuilder: (_, __, ___) => Image.asset('assets/images/$name.png', fit: fit, width: double.infinity, height: double.infinity, errorBuilder: (_, __, ___) => fallback));
}

Widget gradientBox(List<Color> colors) => Container(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: colors)));

({String label, Color bg, Color fg}) statusStyle(String s) => switch (s) {
      'gangguan' => (label: tr('Terindikasi Gangguan', 'Problem Indicated'), bg: const Color(0xFFF8D0D0), fg: const Color(0xFFB02A2A)),
      'pantau' => (label: tr('Perlu Dipantau', 'Needs Monitoring'), bg: const Color(0xFFF6DDB0), fg: const Color(0xFF8A5A00)),
      'normal' => (label: 'Normal', bg: const Color(0xFF8DC21F), fg: Colors.white),
      _ => (label: tr('Kondisi Baik', 'Good Condition'), bg: kChip, fg: kDark),
    };

/// Tombol kecil "ID | EN" untuk mengganti bahasa sebelum masuk (Landing, Login). Di dalam aplikasi:
/// Akun → Preferensi → Bahasa.
class LangToggle extends StatelessWidget {
  const LangToggle({super.key});
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<AppLang>(valueListenable: appLang, builder: (context, _, _) => _build());

  Widget _build() {
    Widget opt(String code, String name) {
      final on = langCode == code;
      return InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: on ? null : () => app.setLang(name),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(color: on ? kGreen : Colors.transparent, borderRadius: BorderRadius.circular(14)),
          child: Text(code.toUpperCase(), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: on ? Colors.white : kDark)),
        ),
      );
    }

    return Semantics(
      label: tr('Bahasa', 'Language'),
      child: Container(
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(color: Colors.white.withValues(alpha: .85), borderRadius: BorderRadius.circular(17)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [opt('id', kLangId), opt('en', kLangEn)]),
      ),
    );
  }
}

void go(BuildContext c, Widget w) => Navigator.push(c, MaterialPageRoute(builder: (_) => w));

class SubPage extends StatelessWidget {
  final String title;
  final List<Widget> children;
  final Widget? action;
  const SubPage({super.key, required this.title, required this.children, this.action});
  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 16, 8),
              child: Row(children: [
                IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.chevron_left, color: kGreen, size: 30)),
                Expanded(child: Text(title, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: kDark))),
                if (action != null) action!,
              ]),
            ),
            Expanded(child: ListView(padding: const EdgeInsets.only(bottom: 24), children: children)),
          ]),
        ),
      );
}

// ---------------- Bottom navigation ----------------
class BottomBar extends StatelessWidget {
  final int current; // -1 = tidak ada yang aktif
  final ValueChanged<int> onTap;
  final VoidCallback onScan;
  const BottomBar({super.key, required this.current, required this.onTap, required this.onScan});

  Widget _icon(String asset, IconData fb, Color c) => asset.isEmpty
      ? Icon(fb, color: c, size: 26)
      : Image.asset('assets/images/$asset.png', width: 26, height: 26, color: c, errorBuilder: (_, __, ___) => Icon(fb, color: c, size: 26));

  @override
  Widget build(BuildContext context) {
    Widget item(int i, String asset, IconData ic, String l) {
      final c = current == i ? kGreen : Colors.black87;
      return Expanded(
        child: InkWell(
          onTap: () => onTap(i),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            _icon(asset, ic, c),
            const SizedBox(height: 3),
            Text(l, maxLines: 1, style: TextStyle(fontSize: 11, fontWeight: current == i ? FontWeight.bold : FontWeight.normal, color: current == i ? kGreen : Colors.black54)),
          ]),
        ),
      );
    }

    // Tinggi total 120: bar putih 76 di bawah, tombol Deteksi menonjol di atasnya (semua di dalam area sentuh).
    return SafeArea(
      child: SizedBox(
        height: 120,
        child: Stack(children: [
          Positioned(
            left: 10, right: 10, bottom: 6, height: 76,
            child: Container(
              padding: const EdgeInsets.only(bottom: 12),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(30), boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 12)]),
              child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                item(0, '', Icons.home_outlined, tr('Utama', 'Home')),
                item(1, 'nav_monitor', Icons.analytics_outlined, 'Monitor'),
                Expanded(child: Text(tr('Deteksi', 'Detect'), textAlign: TextAlign.center, maxLines: 1, style: const TextStyle(fontSize: 11, color: Colors.black54))),
                item(3, 'nav_history', Icons.history, tr('Riwayat', 'History')),
                item(4, '', Icons.person_outline, tr('Akun', 'Account')),
              ]),
            ),
          ),
          Positioned(
            left: 0, right: 0, bottom: 44,
            child: Center(
              child: GestureDetector(
                onTap: onScan,
                child: Container(
                  width: 68, height: 68,
                  decoration: BoxDecoration(color: kGreen, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 4), boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 8)]),
                  child: const Icon(Icons.center_focus_strong_outlined, color: Colors.white, size: 32),
                ),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

/// Halaman penuh yang tetap menampilkan bottom bar (Scan, Selesai, Notifikasi).
class NavScaffold extends StatelessWidget {
  final Widget body;
  final VoidCallback? onScan;
  const NavScaffold({super.key, required this.body, this.onScan});
  @override
  Widget build(BuildContext context) => Scaffold(
        extendBody: true,
        body: body,
        bottomNavigationBar: BottomBar(
          current: -1,
          onTap: (v) {
            tabIndex.value = v;
            Navigator.of(context).popUntil((r) => r.isFirst);
          },
          onScan: onScan ?? () {},
        ),
      );
}

// ---------------- Menggambar ----------------
void drawDashed(Canvas c, Path p, Paint paint, {double dash = 9, double gap = 6}) {
  for (final m in p.computeMetrics()) {
    var d = 0.0;
    while (d < m.length) {
      c.drawPath(m.extractPath(d, math.min(d + dash, m.length)), paint);
      d += dash + gap;
    }
  }
}

class _DashPainter extends CustomPainter {
  final Color color;
  final double radius, width;
  _DashPainter(this.color, this.radius, this.width);
  @override
  void paint(Canvas c, Size s) {
    final p = Path()..addRRect(RRect.fromRectAndRadius(Offset.zero & s, Radius.circular(radius)));
    drawDashed(c, p, Paint()..color = color..style = PaintingStyle.stroke..strokeWidth = width);
  }

  @override
  bool shouldRepaint(_DashPainter o) => o.color != color;
}

class DashBox extends StatelessWidget {
  final Color color;
  final double radius, width;
  final Widget? child;
  const DashBox({super.key, this.color = kLime, this.radius = 18, this.width = 3, this.child});
  @override
  Widget build(BuildContext context) => CustomPaint(painter: _DashPainter(color, radius, width), child: child ?? const SizedBox.expand());
}

/// Empat sudut bingkai bidik kamera + tanda plus.
class CornerFrame extends StatelessWidget {
  const CornerFrame({super.key});
  @override
  Widget build(BuildContext context) => CustomPaint(painter: _CornerPainter(), child: const Center(child: Icon(Icons.add, color: Colors.white, size: 30)));
}

class _CornerPainter extends CustomPainter {
  @override
  void paint(Canvas c, Size s) {
    final p = Paint()..color = Colors.white..style = PaintingStyle.stroke..strokeWidth = 4..strokeCap = StrokeCap.square;
    const l = 40.0;
    for (final (x, y, dx, dy) in [(0.0, 0.0, 1.0, 1.0), (s.width, 0.0, -1.0, 1.0), (0.0, s.height, 1.0, -1.0), (s.width, s.height, -1.0, -1.0)]) {
      c.drawLine(Offset(x, y), Offset(x + dx * l, y), p);
      c.drawLine(Offset(x, y), Offset(x, y + dy * l), p);
    }
  }

  @override
  bool shouldRepaint(_) => false;
}

/// Ilustrasi landing (satu gambar dari desain): termometer, padi, sungai, label 30°C / 65% / 78%.
class LandingArt extends StatelessWidget {
  final bool faded;
  const LandingArt({super.key, this.faded = false});
  @override
  Widget build(BuildContext context) => Opacity(
        opacity: faded ? .4 : 1,
        child: Image.asset('assets/images/landing_bg.jpg', fit: BoxFit.cover, alignment: Alignment.bottomCenter, width: double.infinity, height: double.infinity, errorBuilder: (_, __, ___) => const SizedBox()),
      );
}
