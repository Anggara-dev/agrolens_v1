import 'package:flutter/material.dart';
import '../cloud.dart' show useFirebase, deviceId;
import '../data.dart';
import '../land.dart';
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
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Text(
            useFirebase ? 'Data dibaca dari alat ESP32 lewat Firebase (devices/$deviceId).' : 'Versi web: data sensor masih simulasi.',
            style: const TextStyle(color: Colors.black54, fontSize: 12),
          ),
        ),
        if (app.sensorError != null)
          Padding(padding: const EdgeInsets.fromLTRB(24, 6, 24, 0), child: Text(app.sensorError!, style: const TextStyle(color: Color(0xFFB02A2A), fontSize: 12, fontWeight: FontWeight.w600))),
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
    ('Seberapa akurat hasilnya?', 'Scan memakai dua model AI di perangkat: YOLO26n (mendeteksi letak gejala penyakit) dan MobileNetV3 (mengklasifikasi kondisi daun/sawah) untuk 5 kelas: blas, hawar daun bakteri, bercak cokelat, tungro, dan sehat. Plant Health Model menggabungkannya; pada uji foto lapangan ketepatannya ±88% untuk foto sawah dan ±84% untuk close-up daun. Bila model ragu, hasil ditandai “tidak pasti”. Hasilnya informasi pendukung, bukan pengganti pemeriksaan penyuluh/ahli pertanian.'),
    ('Apakah AR mendiagnosis tanaman?', 'Tidak. AR hanya media visualisasi hasil analisis pada tampilan kamera.'),
    ('Dari mana data sensor berasal?', 'Dari alat IoT AgroLens (ESP32) di lahan. Alat mengirim suhu udara, kelembapan udara, pH tanah, dan kelembapan tanah lewat internet ke Firebase setiap ±20 detik, jadi HP tidak perlu berada di dekat alat. Bila tidak ada data baru selama 60 detik, muncul "Perangkat IoT tidak terhubung" dan nilai terakhir ditandai belum diperbarui.'),
    ('Apakah Scan bisa dipakai tanpa internet?', 'Bisa. Analisis berjalan di HP. Data sensor terakhir yang tersimpan tetap dipakai dan ditampilkan bersama waktu pembacaannya, dengan keterangan bila bukan data terkini.'),
    ('Di mana data saya disimpan?', 'Riwayat, notifikasi, chat, dan data lahan disimpan di perangkat lalu disinkronkan ke akun Anda di cloud (Firebase) saat ada internet. Gambar kamera tidak pernah dikirim ke server.'),
  ];
  @override
  Widget build(BuildContext context) => SubPage(title: 'Pusat Bantuan', children: [
        cardBox(Column(children: [
          for (final f in faq) ExpansionTile(title: Text(f.$1, style: const TextStyle(fontWeight: FontWeight.w600)), childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12), children: [Text(f.$2)]),
        ])),
      ]);
}


// ---------------- Data Lahan (SRS 4.3 ERD entitas Lahan) ----------------
class LandPage extends StatelessWidget {
  const LandPage({super.key});

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: app,
        builder: (_, __) => SubPage(
          title: 'Data Lahan',
          action: IconButton(tooltip: 'Tambah lahan', icon: const Icon(Icons.add_circle_outline, color: kGreen, size: 28), onPressed: () => go(context, const LandFormPage())),
          children: [
            if (app.lands.isEmpty)
              cardBox(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Belum ada data lahan', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: kDark)),
                const SizedBox(height: 6),
                const Text('Tambahkan lahan agar lokasi, luas, umur tanaman (HST), dan jadwal panen sesuai dengan sawah Anda.', style: TextStyle(color: Colors.black54)),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity, height: 50,
                  child: FilledButton.icon(style: FilledButton.styleFrom(backgroundColor: kGreen), onPressed: () => go(context, const LandFormPage()), icon: const Icon(Icons.add), label: const Text('Tambah Lahan')),
                ),
              ]))
            else
              cardBox(Column(children: [
                for (final l in app.lands)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(l.id == app.land?.id ? Icons.radio_button_checked : Icons.radio_button_unchecked, color: kGreen),
                    title: Text(l.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: Text([
                      l.areaText,
                      if (l.location.isNotEmpty) l.location,
                      if (l.plant != null) 'Tanam ${fmtDate(l.plant!)} · ${l.daysSincePlanting(DateTime.now())} HST',
                    ].join(' • ')),
                    trailing: IconButton(tooltip: 'Ubah', icon: const Icon(Icons.edit_outlined), onPressed: () => go(context, LandFormPage(land: l))),
                    onTap: () => app.setActiveLand(l.id),
                  ),
              ])),
            if (app.lands.isNotEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 24),
                child: Text('Lahan yang dipilih dipakai di halaman Utama, Monitor, dan Scan. Ketuk lahan untuk memilihnya.', style: TextStyle(color: Colors.black54, fontSize: 12)),
              ),
          ],
        ),
      );
}

class LandFormPage extends StatefulWidget {
  final Land? land; // null = lahan baru
  const LandFormPage({super.key, this.land});
  @override
  State<LandFormPage> createState() => _LandFormPageState();
}

class _LandFormPageState extends State<LandFormPage> {
  late final name = TextEditingController(text: widget.land?.name ?? ''),
      area = TextEditingController(text: widget.land == null ? '' : widget.land!.areaText.replaceAll(' ha', '')),
      loc = TextEditingController(text: widget.land?.location ?? ''),
      desc = TextEditingController(text: widget.land?.desc ?? '');
  late DateTime? plant = widget.land?.plant;
  String? err;

  @override
  void dispose() {
    for (final c in [name, area, loc, desc]) {
      c.dispose();
    }
    super.dispose();
  }

  Widget _f(String l, TextEditingController c, TextInputType t, {String? hint, int lines = 1}) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: TextField(
          controller: c, keyboardType: t, maxLines: lines,
          decoration: InputDecoration(labelText: l, hintText: hint, filled: true, fillColor: const Color(0xFFF3F7EC), border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none)),
        ),
      );

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: plant ?? now,
      firstDate: now.subtract(const Duration(days: 365)),
      lastDate: now,
      helpText: 'Tanggal tanam',
      cancelText: 'Batal',
      confirmText: 'Pilih',
    );
    if (d != null) setState(() => plant = d);
  }

  void _save() {
    final e = validateLand(name: name.text, area: area.text, location: loc.text, desc: desc.text);
    if (e != null) return setState(() => err = e);
    app.saveLand(Land(
      id: widget.land?.id ?? DateTime.now().millisecondsSinceEpoch.toString(),
      name: name.text.trim(),
      area: parseArea(area.text)!,
      location: loc.text.trim(),
      desc: desc.text.trim(),
      plant: plant,
    ));
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Data lahan disimpan')));
    Navigator.pop(context);
  }

  Future<void> _delete() async {
    final l = widget.land;
    if (l == null) return;
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Hapus lahan?'),
        content: Text('Data lahan "${l.name}" akan dihapus. Riwayat pemeriksaan tidak ikut terhapus.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Batal')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Hapus', style: TextStyle(color: Color(0xFFD32F2F)))),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    app.deleteLand(l.id);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => SubPage(
        title: widget.land == null ? 'Tambah Lahan' : 'Ubah Lahan',
        action: widget.land == null ? null : IconButton(tooltip: 'Hapus', icon: const Icon(Icons.delete_outline, color: Color(0xFFD32F2F)), onPressed: _delete),
        children: [
          cardBox(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _f('Nama lahan', name, TextInputType.text, hint: 'mis. Sawah Utara'),
            _f('Luas (hektare)', area, const TextInputType.numberWithOptions(decimal: true), hint: 'mis. 2 atau 0,5'),
            _f('Lokasi', loc, TextInputType.streetAddress, hint: 'mis. Wajo, Sulawesi Selatan'),
            _f('Deskripsi (opsional)', desc, TextInputType.multiline, hint: 'mis. varietas, sumber air', lines: 2),
            InkWell(
              onTap: _pickDate,
              borderRadius: BorderRadius.circular(16),
              child: Container(
                width: double.infinity, padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
                decoration: BoxDecoration(color: const Color(0xFFF3F7EC), borderRadius: BorderRadius.circular(16)),
                child: Row(children: [
                  const Icon(Icons.event_outlined, color: kGreen),
                  const SizedBox(width: 10),
                  Expanded(child: Text(plant == null ? 'Tanggal tanam (opsional)' : 'Tanggal tanam: ${fmtDate(plant!)}', style: TextStyle(color: plant == null ? Colors.black54 : kDark))),
                  if (plant != null) IconButton(tooltip: 'Kosongkan', icon: const Icon(Icons.close, size: 18), onPressed: () => setState(() => plant = null)),
                ]),
              ),
            ),
            const SizedBox(height: 6),
            const Text('Tanggal tanam dipakai untuk menghitung HST dan perkiraan panen (±110 hari).', style: TextStyle(color: Colors.black54, fontSize: 12)),
            if (err != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(err!, style: const TextStyle(color: Colors.red, fontSize: 13))),
            const SizedBox(height: 14),
            SizedBox(width: double.infinity, height: 50, child: FilledButton(style: FilledButton.styleFrom(backgroundColor: kGreen), onPressed: _save, child: const Text('Simpan'))),
          ])),
        ],
      );
}
