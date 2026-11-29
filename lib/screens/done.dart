import 'package:flutter/material.dart';
import '../l10n.dart';
import 'common.dart';

class DonePage extends StatelessWidget {
  const DonePage({super.key});

  void _goto(BuildContext c, int tab) {
    tabIndex.value = tab;
    Navigator.of(c).popUntil((r) => r.isFirst);
  }

  @override
  Widget build(BuildContext context) => NavScaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(30, 0, 30, 100),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Stack(alignment: Alignment.bottomRight, children: [
                Container(width: 220, height: 220, decoration: const BoxDecoration(color: Color(0xFFECF3EC), shape: BoxShape.circle), child: const Icon(Icons.eco, size: 110, color: Color(0xFF5A9040))),
                const CircleAvatar(radius: 30, backgroundColor: Colors.white, child: CircleAvatar(radius: 26, backgroundColor: Color(0xFF2E5E48), child: Icon(Icons.check, color: Colors.white))),
              ]),
              const SizedBox(height: 40),
              Text(tr('Pemeriksaan Selesai!', 'Inspection Complete!'), style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800, color: Color(0xFF1F2E1F))),
              const SizedBox(height: 12),
              Text(tr('Terima kasih sudah menggunakan AgroLens. Tetap pantau kondisi tanamanmu secara berkala.', 'Thank you for using AgroLens. Keep monitoring your plants regularly.'),
                  textAlign: TextAlign.center, style: const TextStyle(color: Colors.black54, fontSize: 17)),
              const SizedBox(height: 36),
              SizedBox(width: double.infinity, height: 56, child: OutlinedButton(onPressed: () => _goto(context, 3), style: OutlinedButton.styleFrom(backgroundColor: Colors.white, side: const BorderSide(color: Color(0xFF2E5E48))), child: Text(tr('Lihat Riwayat', 'View History'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Color(0xFF2E5E48))))),
              const SizedBox(height: 14),
              SizedBox(width: double.infinity, height: 56, child: FilledButton(onPressed: () => _goto(context, 0), style: FilledButton.styleFrom(backgroundColor: const Color(0xFF2E5E48)), child: Text(tr('Kembali ke Beranda', 'Back to Home'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)))),
            ]),
          ),
        ),
      );
}
