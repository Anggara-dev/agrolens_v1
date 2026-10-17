import 'package:flutter/material.dart';
import '../state.dart';
import 'auth.dart';
import 'common.dart';
import 'history.dart';
import 'pages.dart';

class AccountPage extends StatelessWidget {
  const AccountPage({super.key});

  Widget row(BuildContext context, IconData ic, String t, String s, VoidCallback onTap, {String? badge}) => InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(children: [
            Icon(ic, color: kGreen, size: 30),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(t, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: kDark)),
                Text(s, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: Colors.black54)),
              ]),
            ),
            if (badge != null) ...[
              const SizedBox(width: 8),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * .36),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(color: kChip, borderRadius: BorderRadius.circular(16)),
                  child: Text(badge, maxLines: 2, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: kDark)),
                ),
              ),
            ],
            const SizedBox(width: 4),
            const Icon(Icons.chevron_right),
          ]),
        ),
      );

  Widget group(String title, List<Widget> c) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(padding: const EdgeInsets.fromLTRB(22, 16, 22, 8), child: Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: kDark))),
        cardBox(Column(children: c), padding: const EdgeInsets.symmetric(vertical: 6)),
      ]);

  void _pick(BuildContext c, String title, List<String> opts, String cur, void Function(String) onPick) => showDialog(
        context: c,
        builder: (_) => SimpleDialog(title: Text(title), children: [
          for (final o in opts)
            ListTile(title: Text(o), trailing: o == cur ? const Icon(Icons.check, color: kGreen) : null, onTap: () {
              onPick(o);
              Navigator.pop(c);
            }),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    const metric = 'Metrik (ton, ha, kwintal)', imperial = 'Imperial (°F, ton AS, acre)';
    return AnimatedBuilder(
      animation: app,
      builder: (_, __) => ListView(padding: EdgeInsets.zero, children: [
        Container(
          decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFE6F1DA), Color(0xFFEFF6E3)])),
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
          child: SafeArea(
            child: Row(children: [
              CircleAvatar(radius: 52, backgroundColor: Colors.white, child: CircleAvatar(radius: 48, backgroundColor: const Color(0xFFBBD9B0), child: const Icon(Icons.person_outline, size: 46, color: kGreen))),
              const SizedBox(width: 14),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(app.name, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: kDark)),
                Text(app.email, style: const TextStyle(color: Colors.black54)),
              ])),
            ]),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(right: 16),
          child: Align(alignment: Alignment.centerRight, child: OutlinedButton.icon(onPressed: () => go(context, const ProfilePage()), style: OutlinedButton.styleFrom(backgroundColor: Colors.white, side: BorderSide.none, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20))), icon: const Icon(Icons.edit_outlined, size: 16, color: kGreen), label: const Text('Edit Profil', style: TextStyle(fontWeight: FontWeight.bold, color: kDark)))),
        ),
        group('Akun Saya', [
          row(context, Icons.person_outline, 'Data Diri', 'Informasi pribadi dan kontak', () => go(context, const ProfilePage())),
          row(context, Icons.sensors, 'Perangkat IoT', 'Kelola perangkat dan sensor', () => go(context, const DevicesPage()), badge: '${app.activeDevices} Perangkat Terhubung'),
          row(context, Icons.history, 'Riwayat Scan', 'Lihat riwayat deteksi dan analisis', () => go(context, const AllRecordsPage())),
        ]),
        group('Preferensi', [
          row(context, Icons.notifications_none, 'Notifikasi', 'Atur preferensi notifikasi', () => go(context, const NotifSettingsPage())),
          row(context, Icons.language, 'Bahasa', 'Pilih bahasa aplikasi', () => _pick(context, 'Bahasa', ['Bahasa Indonesia', 'English'], app.lang, (v) {
                app.update(() => app.lang = v);
                if (v == 'English') ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Terjemahan English belum tersedia, tampilan tetap Bahasa Indonesia.')));
              }), badge: app.lang),
          row(context, Icons.straighten, 'Satuan', 'Pilih satuan pengukuran', () => _pick(context, 'Satuan', [metric, imperial], app.metric ? metric : imperial, (v) => app.update(() => app.metric = v == metric)), badge: app.metric ? metric : imperial),
        ]),
        group('Bantuan', [
          row(context, Icons.help_outline, 'Pusat Bantuan', 'FAQ, panduan, dan kontak dukungan', () => go(context, const HelpPage())),
          row(context, Icons.eco_outlined, 'Tentang AgroLens', 'Versi aplikasi dan informasi lainnya', () => showAboutDialog(context: context, applicationName: 'AgroLens', applicationVersion: 'v1.2.0', applicationLegalese: 'Monitoring dan deteksi tanaman padi.'), badge: 'v1.2.0'),
        ]),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 110),
          child: TextButton.icon(
            onPressed: () {
              app.logout();
              tabIndex.value = 0;
              toLogin(context);
            },
            icon: const Icon(Icons.logout, color: Colors.red),
            label: const Text('Keluar', style: TextStyle(color: Colors.red)),
          ),
        ),
      ]),
    );
  }
}
