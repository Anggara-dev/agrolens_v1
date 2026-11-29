import 'package:flutter/material.dart';
import '../l10n.dart';
import '../state.dart';
import 'auth.dart';
import 'common.dart';
import 'shell.dart';

/// Landing Page (SRS 4.6 no. 1): tombol "Mulai Sekarang »" -> langsung ke Login (atau Utama bila sudah masuk).
class LandingPage extends StatefulWidget {
  const LandingPage({super.key});
  @override
  State<LandingPage> createState() => _LandingPageState();
}

class _LandingPageState extends State<LandingPage> {
  bool done = false;

  void _finish() {
    if (done) return;
    setState(() => done = true);
    Future.delayed(const Duration(milliseconds: 500), () {
      if (!mounted) return;
      Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => app.loggedIn ? const Shell() : const LoginPage()));
    });
  }

  Widget _button() => GestureDetector(
        onTap: _finish,
        child: Container(
          height: 68, padding: const EdgeInsets.all(5),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(40)),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 22),
            decoration: BoxDecoration(color: const Color(0xFFC8DBA0), borderRadius: BorderRadius.circular(34)),
            child: Row(children: [
              Expanded(child: Center(child: Text(tr('Mulai Sekarang', 'Get Started'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)))),
              const Icon(Icons.keyboard_double_arrow_right),
            ]),
          ),
        ),
      );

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
                    const Padding(padding: EdgeInsets.only(top: 6, right: 10), child: LangToggle()),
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
                  Text(tr('Lihat Kondisinya', 'See the Condition'), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  Text(tr('Pahami Masalahnya, Jaga Padinya.', 'Understand the Problem, Protect Your Rice.'), style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700, height: 1.4)),
                ]),
              ),
              Positioned(left: 40, right: 40, bottom: 56, child: _button()),
            ]),
          ),
        ]),
      );
}