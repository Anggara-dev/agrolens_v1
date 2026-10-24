import 'package:flutter/material.dart';
import '../data.dart';
import '../state.dart';
import 'common.dart';

class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key});
  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  final n = TextEditingController(text: app.name), e = TextEditingController(text: app.email), p = TextEditingController(text: app.phone);
  @override
  void dispose() {
    n.dispose();
    e.dispose();
    p.dispose();
    super.dispose();
  }

  Widget _f(String l, TextEditingController c, TextInputType t) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: TextField(controller: c, keyboardType: t, decoration: InputDecoration(labelText: l, filled: true, fillColor: const Color(0xFFF3F7EC), border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none))),
      );

  @override
  Widget build(BuildContext context) => SubPage(title: 'Data Diri', children: [
        cardBox(Column(children: [
          _f('Nama', n, TextInputType.name),
          _f('Email', e, TextInputType.emailAddress),
          _f('No. HP', p, TextInputType.phone),
          SizedBox(
            width: double.infinity, height: 50,
            child: FilledButton(
              style: FilledButton.styleFrom(backgroundColor: kGreen),
              onPressed: () async {
                final msg = await app.saveProfile(n.text.trim().isEmpty ? app.name : n.text.trim(), e.text.trim(), p.text.trim());
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
                Navigator.pop(context);
              },
              child: const Text('Simpan'),
            ),
          ),
        ])),
      ]);
}

class DevicesPage extends StatelessWidget {
  const DevicesPage({super.key});
  @override
  Widget build(BuildContext context) => SubPage(title: 'Perangkat IoT', children: [
        AnimatedBuilder(
          animation: app,
          builder: (_, __) => cardBox(Column(children: [
            for (final d in app.devices)
              SwitchListTile(
                value: d.on, activeColor: kGreen,
                onChanged: (v) => app.setDevice(d, v),
                title: Text(d.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                subtitle: Text('${d.type} • ${d.on ? "Terhubung · data ${sensorTime.value == null ? "belum tersedia" : "terakhir ${fmtHm(sensorTime.value!)}"}" : "Terputus · data tidak diperbarui"}'),
              ),
          ])),
        ),
        const Padding(padding: EdgeInsets.symmetric(horizontal: 24), child: Text('Perangkat nyata belum tersambung; data masih simulasi.', style: TextStyle(color: Colors.black54, fontSize: 12))),
      ]);
}

class NotifSettingsPage extends StatelessWidget {
  const NotifSettingsPage({super.key});
  @override
  Widget build(BuildContext context) => SubPage(title: 'Notifikasi', children: [
        AnimatedBuilder(
          animation: app,
          builder: (_, __) => cardBox(Column(children: [
            for (final k in app.notif.keys) SwitchListTile(value: app.notif[k]!, activeColor: kGreen, title: Text(k), onChanged: (v) => app.update(() => app.notif[k] = v)),
          ])),
        ),
        const Padding(padding: EdgeInsets.symmetric(horizontal: 24), child: Text('Notifikasi tampil di dalam aplikasi (ikon lonceng). Notifikasi push saat aplikasi tertutup belum aktif.', style: TextStyle(color: Colors.black54, fontSize: 12))),
      ]);
}

class HelpPage extends StatelessWidget {
  const HelpPage({super.key});
  static const faq = [
    ('Bagaimana cara scan tanaman?', 'Ketuk tombol Deteksi, kamera langsung aktif. Arahkan kamera ke malai atau daun padi; analisis berjalan otomatis tanpa perlu mengambil atau mengunggah foto. Hasil muncul sebagai overlay AR setelah stabil ±1,5 detik.'),
    ('Seberapa akurat hasilnya?', 'Versi ini memakai analisis warna frame kamera (Computer Vision heuristik) yang digabung dengan data sensor oleh Plant Health Model. Hasilnya informasi pendukung, bukan pengganti pemeriksaan penyuluh/ahli pertanian.'),
    ('Apakah AR mendiagnosis tanaman?', 'Tidak. AR hanya media visualisasi hasil analisis pada tampilan kamera.'),
    ('Kenapa data sensor berubah sendiri?', 'Perangkat IoT belum tersambung, data yang tampil masih simulasi.'),
    ('Di mana data saya disimpan?', 'Akun, riwayat, notifikasi, dan chat disimpan lokal di perangkat ini.'),
  ];
  @override
  Widget build(BuildContext context) => SubPage(title: 'Pusat Bantuan', children: [
        cardBox(Column(children: [
          for (final f in faq) ExpansionTile(title: Text(f.$1, style: const TextStyle(fontWeight: FontWeight.w600)), childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12), children: [Text(f.$2)]),
        ])),
      ]);
}
