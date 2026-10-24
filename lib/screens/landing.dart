import 'package:flutter/material.dart';
import '../state.dart';
import 'auth.dart';
import 'common.dart';
import 'shell.dart';

/// Landing Page (geser "Mulai Sekarang") -> After Landing Page (ketuk "Mulai Sekarang") -> Login/Utama.
class LandingPage extends StatefulWidget {
  const LandingPage({super.key});
  @override
  State<LandingPage> createState() => _LandingPageState();
}

class _LandingPageState extends State<LandingPage> {
  int step = 0;
  double dx = 0;
  bool done = false;

  void _finish() {
    if (done) return;
    setState(() => done = true);
    Future.delayed(const Duration(milliseconds: 500), () {
      if (!mounted) return;
      Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => app.loggedIn ? const Shell() : const LoginPage()));
    });
  }

  Widget _ring(Widget inner) => Container(
        height: 68, padding: const EdgeInsets.all(5),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(40)),
        child: inner,
      );

  Widget _button() => GestureDetector(
        onTap: _finish,
        child: _ring(Container(
          decoration: BoxDecoration(color: const Color(0xFFC8DBA0), borderRadius: BorderRadius.circular(40)),
          child: const Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Text('Mulai Sekarang', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w500)),
                SizedBox(width: 24),
                Icon(Icons.keyboard_double_arrow_right),
              ]),
            ),
          ),
        )),
      );

  Widget _slider() => LayoutBuilder(builder: (_, c) {
        const thumb = 58.0;
        final max = c.maxWidth - 10 - thumb;
        return _ring(Stack(alignment: Alignment.centerLeft, children: [
          Center(child: Opacity(opacity: (1 - dx / max * 1.4).clamp(0.0, 1.0).toDouble(), child: const Text('Mulai Sekarang', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w500)))),
          Align(
            alignment: Alignment.centerRight,
            child: Container(width: thumb, height: thumb, decoration: const BoxDecoration(color: Color(0xFFD9D9D9), shape: BoxShape.circle), child: const Icon(Icons.check)),
          ),
          Positioned(
            left: dx,
            child: GestureDetector(
              onHorizontalDragUpdate: (d) {
                if (done) return;
                setState(() => dx = (dx + d.delta.dx).clamp(0.0, max).toDouble());
              },
              onHorizontalDragCancel: () {
                if (!done) setState(() => dx = 0);
              },
              onHorizontalDragEnd: (_) {
                if (done) return;
                if (dx > max * .8) {
                  setState(() => dx = max);
                  Future.delayed(const Duration(milliseconds: 200), () {
                    if (mounted) setState(() => step = 1);
                  });
                } else {
                  setState(() => dx = 0);
                }
              },
              child: Container(width: thumb, height: thumb, decoration: const BoxDecoration(color: Color(0xFFC8DBA0), shape: BoxShape.circle), child: const Icon(Icons.keyboard_double_arrow_right)),
            ),
          ),
        ]));
      });

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Stack(fit: StackFit.expand, children: [
          gradientBox(const [Color(0xFFA6BF6B), Color(0xFFE9F5D2), Color(0xFFEAF4D6)]),
          const LandingArt(),
          SafeArea(
            child: Stack(fit: StackFit.expand, children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Image.asset('assets/images/logo.png', height: 72, errorBuilder: (_, __, ___) => const Text('AgroLens', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w900, color: Color(0xFF6B8E3A)))),
                    const Spacer(),
                    Padding(
                      padding: const EdgeInsets.only(top: 14),
                      child: Row(children: [
                        Container(width: 70, height: 9, decoration: BoxDecoration(color: const Color(0xFF9DB56A), borderRadius: BorderRadius.circular(8))),
                        const SizedBox(width: 6),
                        Container(width: 24, height: 9, decoration: BoxDecoration(color: const Color(0xFFFFF6C8), borderRadius: BorderRadius.circular(8))),
                      ]),
                    ),
                  ]),
                  const SizedBox(height: 18),
                  const Text('Lihat Kondisinya', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  const Text('Pahami Masalahnya, Jaga Padinya.', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700, height: 1.4)),
                ]),
              ),
              Positioned(left: 40, right: 40, bottom: 56, child: AnimatedSwitcher(duration: const Duration(milliseconds: 250), child: step == 0 ? KeyedSubtree(key: const ValueKey(0), child: _slider()) : KeyedSubtree(key: const ValueKey(1), child: _button()))),
            ]),
          ),
        ]),
      );
}