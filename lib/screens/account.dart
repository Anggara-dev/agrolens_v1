import 'package:flutter/material.dart';
import '../data.dart' show activeModelVersion;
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
            Container(
              width: 44, height: 44,
              decoration: BoxDecoration(color: const Color(0x8CD3EE9E), borderRadius: BorderRadius.circular(14)),
              child: Icon(ic, color: kGreen, size: 24),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(t, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16, color: kDark)),
                const SizedBox(height: 2),
                Text(s, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, height: 1.25, color: Colors.black54)),
              ]),
            ),
            if (badge != null) ...[
              const SizedBox(width: 8),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * .32),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(color: kChip, borderRadius: BorderRadius.circular(14)),
                  child: Text(badge, maxLines: 2, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, height: 1.2, fontWeight: FontWeight.w600, color: kDark)),
                ),
              ),
            ],
            const SizedBox(width: 2),
            const Icon(Icons.chevron_right, color: Colors.black38),
          ]),
        ),
      );

  /// Garis pemisah antar baris, dimulai sejajar teks (bukan dari tepi kartu).
  Widget get _div => const Divider(height: 1, thickness: 1, indent: 74, endIndent: 16, color: Color(0xFFEAF0E0));

  Widget group(String title, List<Widget> c) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(padding: const EdgeInsets.fromLTRB(24, 20, 24, 10), child: Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: kDark))),
        cardBox(
          Column(children: [
            for (var i = 0; i < c.length; i++) ...[if (i > 0) _div, c[i]],
          ]),
          padding: const EdgeInsets.symmetric(vertical: 4),
          margin: const EdgeInsets.symmetric(horizontal: 16),
        ),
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
          decoration: const BoxDecoration(
            gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFE6F1DA), Color(0xFFEFF6E3)]),
            borderRadius: BorderRadius.vertical(bottom: Radius.circular(32)),
          ),
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 22),
          child: SafeArea(
            bottom: false,
            child: Row(children: [
              CircleAvatar(radius: 44, backgroundColor: Colors.white, child: CircleAvatar(radius: 40, backgroundColor: const Color(0xFFBBD9B0), child: const Icon(Icons.person_outline, size: 42, color: kGreen))),
              const SizedBox(width: 16),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Text(app.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: kDark)),
                  const SizedBox(height: 2),
                  Text(app.email, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13.5, color: Colors.black54)),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () => go(context, const ProfilePage()),
                    style: OutlinedButton.styleFrom(
                      backgroundColor: Colors.white, side: BorderSide.none, minimumSize: const Size(0, 36),
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                    ),
                    icon: const Icon(Icons.edit_outlined, size: 16, color: kGreen),
                    label: const Text('Edit Profil', style: TextStyle(fontWeight: FontWeight.bold, color: kDark)),
                  ),
                ]),
              ),
            ]),
          ),
        ),
        group('Akun Saya', [
          row(context, Icons.person_outline, 'Data Diri', 'Informasi pribadi dan kontak', () => go(context, const ProfilePage())),
          row(context, Icons.landscape_outlined, 'Data Lahan', 'Nama, luas, lokasi, dan tanggal tanam', () => go(context, const LandPage()), badge: app.land?.name),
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
          row(context, Icons.eco_outlined, 'Tentang AgroLens', 'Versi aplikasi dan informasi lainnya', () => showAboutDialog(context: context, applicationName: 'AgroLens', applicationVersion: 'v1.3.0', applicationLegalese: 'Sistem cerdas pemantauan dan diagnosis kesehatan tanaman padi berbasis IoT, Computer Vision, dan Augmented Reality.\nModel: $activeModelVersion\nKelompok 404 not Found · ITH Parepare'), badge: 'v1.3.0'),
        ]),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 24, 16, 110),
          child: OutlinedButton.icon(
            onPressed: () async {
              await app.logout();
              tabIndex.value = 0;
              if (context.mounted) toLogin(context);
            },
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(52),
              backgroundColor: const Color(0xFFFDECEC),
              side: BorderSide.none,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
            ),
            icon: const Icon(Icons.logout, color: Color(0xFFD32F2F)),
            label: const Text('Keluar', style: TextStyle(color: Color(0xFFD32F2F), fontWeight: FontWeight.w800, fontSize: 16)),
          ),
        ),
      ]),
    );
  }
}