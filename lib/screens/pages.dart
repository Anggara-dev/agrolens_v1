import 'package:flutter/material.dart';
import '../l10n.dart';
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
  Widget build(BuildContext context) => SubPage(title: tr('Data Diri', 'Personal Data'), children: [
        cardBox(Column(children: [
          _f(tr('Nama', 'Name'), n, TextInputType.name),
          _f('Email', e, TextInputType.emailAddress),
          _f(tr('No. HP', 'Phone No.'), p, TextInputType.phone),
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
              child: Text(tr('Simpan', 'Save')),
            ),
          ),
        ])),
      ]);
}

class DevicesPage extends StatelessWidget {
  const DevicesPage({super.key});
  @override
  Widget build(BuildContext context) => SubPage(title: tr('Perangkat IoT', 'IoT Devices'), children: [
        AnimatedBuilder(
          animation: app,
          builder: (_, __) => cardBox(Column(children: [
            for (final d in app.devices)
              SwitchListTile(
                value: d.on, activeThumbColor: kGreen,
                onChanged: (v) => app.setDevice(d, v),
                title: Text(AppState.deviceName(d), style: const TextStyle(fontWeight: FontWeight.w600)),
                subtitle: Text('${d.type} • ${d.on ? (sensorTime.value == null ? tr("Terhubung · data belum tersedia", "Connected · no data yet") : tr("Terhubung · data terakhir ${fmtHm(sensorTime.value!)}", "Connected · last data ${fmtHm(sensorTime.value!)}")) : tr("Terputus · data tidak diperbarui", "Disconnected · data not updated")}'),
              ),
          ])),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Text(
            useFirebase
                ? tr('Data dibaca dari alat ESP32 lewat Firebase (devices/$deviceId).', 'Data is read from the ESP32 device via Firebase (devices/$deviceId).')
                : tr('Versi web: data sensor masih simulasi.', 'Web version: sensor data is simulated.'),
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
  Widget build(BuildContext context) => SubPage(title: tr('Notifikasi', 'Notifications'), children: [
        AnimatedBuilder(
          animation: app,
          builder: (_, __) => cardBox(Column(children: [
            for (final k in app.notif.keys)
              SwitchListTile(value: app.notif[k]!, activeThumbColor: kGreen, title: Text(AppState.notifLabel(k)), onChanged: (v) => app.setNotif(k, v)),
          ])),
        ),
        Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Text(
                tr('Notifikasi tampil di dalam aplikasi (ikon lonceng) dan di status bar HP saat aplikasi di latar belakang atau ditutup. '
                        'Pengingat scan dan jadwal panen muncul sekitar pukul 07.00. Bila notifikasi tidak muncul, izinkan notifikasi dan matikan pembatasan baterai untuk AgroLens di pengaturan HP.',
                    'Notifications appear inside the app (bell icon) and in the phone status bar when the app is in the background or closed. '
                        'Scan and harvest reminders appear around 07:00. If notifications do not appear, allow notifications and turn off battery restrictions for AgroLens in the phone settings.'),
                style: const TextStyle(color: Colors.black54, fontSize: 12))),
      ]);
}

class HelpPage extends StatelessWidget {
  const HelpPage({super.key});
  static List<(String, String)> get faq => isEn ? _faqEn : _faqId;
  static const _faqEn = [
    ('How do I scan a plant?', 'Tap the Detect button and the camera turns on right away. Point the camera at rice panicles or leaves; analysis runs automatically without taking or uploading a photo. The result appears as an AR overlay after it is stable for ±1.5 seconds.'),
    ('How accurate are the results?', 'Scan uses two on-device AI models: YOLO26n (locates disease symptoms) and MobileNetV3 (classifies leaf/field condition) for 5 classes: blast, bacterial leaf blight, brown spot, tungro, and healthy. The Plant Health Model combines them; in field photo tests its accuracy is ±88% for field photos and ±84% for leaf close-ups. Results are stated as indication, suspected, looks healthy, or not yet conclusive when the models are unsure. The result is supporting information, not a substitute for an examination by an extension officer/agricultural expert.'),
    ('Does AR diagnose the plant?', 'No. AR is only a way to visualize the analysis result on the camera view.'),
    ('Where does the sensor data come from?', 'From the AgroLens IoT device (ESP32) in the field. The device sends air temperature, air humidity, soil pH, and soil moisture over the internet to Firebase every ±20 seconds, so the phone does not need to be near the device. If no new data arrives for 60 seconds, "IoT device not connected" appears and the last values are marked as not updated.'),
    ('Can Scan be used without internet?', 'Yes. Analysis runs on the phone. The last stored sensor data is still used and shown together with its reading time, with a note when it is not current.'),
    ('Where is my data stored?', 'History, notifications, chats, and field data are stored on the device and synced to your cloud account (Firebase) when there is internet. Camera images are never sent to a server.'),
  ];
  static const _faqId = [
    ('Bagaimana cara scan tanaman?', 'Ketuk tombol Deteksi, kamera langsung aktif. Arahkan kamera ke malai atau daun padi; analisis berjalan otomatis tanpa perlu mengambil atau mengunggah foto. Hasil muncul sebagai overlay AR setelah stabil ±1,5 detik.'),
    ('Seberapa akurat hasilnya?', 'Scan memakai dua model AI di perangkat: YOLO26n (mendeteksi letak gejala penyakit) dan MobileNetV3 (mengklasifikasi kondisi daun/sawah) untuk 5 kelas: blas, hawar daun bakteri, bercak cokelat, tungro, dan sehat. Plant Health Model menggabungkannya; pada uji foto lapangan ketepatannya ±88% untuk foto sawah dan ±84% untuk close-up daun. Hasil dinyatakan sebagai indikasi, dugaan, tampak sehat, atau belum dapat dipastikan bila model ragu. Hasilnya informasi pendukung, bukan pengganti pemeriksaan penyuluh/ahli pertanian.'),
    ('Apakah AR mendiagnosis tanaman?', 'Tidak. AR hanya media visualisasi hasil analisis pada tampilan kamera.'),
    ('Dari mana data sensor berasal?', 'Dari alat IoT AgroLens (ESP32) di lahan. Alat mengirim suhu udara, kelembapan udara, pH tanah, dan kelembapan tanah lewat internet ke Firebase setiap ±20 detik, jadi HP tidak perlu berada di dekat alat. Bila tidak ada data baru selama 60 detik, muncul "Perangkat IoT tidak terhubung" dan nilai terakhir ditandai belum diperbarui.'),
    ('Apakah Scan bisa dipakai tanpa internet?', 'Bisa. Analisis berjalan di HP. Data sensor terakhir yang tersimpan tetap dipakai dan ditampilkan bersama waktu pembacaannya, dengan keterangan bila bukan data terkini.'),
    ('Di mana data saya disimpan?', 'Riwayat, notifikasi, chat, dan data lahan disimpan di perangkat lalu disinkronkan ke akun Anda di cloud (Firebase) saat ada internet. Gambar kamera tidak pernah dikirim ke server.'),
  ];
  @override
  Widget build(BuildContext context) => SubPage(title: tr('Pusat Bantuan', 'Help Center'), children: [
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
          title: tr('Data Lahan', 'Field Data'),
          action: IconButton(tooltip: tr('Tambah lahan', 'Add field'), icon: const Icon(Icons.add_circle_outline, color: kGreen, size: 28), onPressed: () => go(context, const LandFormPage())),
          children: [
            if (app.lands.isEmpty)
              cardBox(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr('Belum ada data lahan', 'No field data yet'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: kDark)),
                const SizedBox(height: 6),
                Text(
                    tr('Tambahkan lahan agar lokasi, luas, umur tanaman (HST), dan jadwal panen sesuai dengan sawah Anda.',
                        'Add a field so the location, area, plant age (DAP), and harvest schedule match your rice field.'),
                    style: const TextStyle(color: Colors.black54)),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity, height: 50,
                  child: FilledButton.icon(style: FilledButton.styleFrom(backgroundColor: kGreen), onPressed: () => go(context, const LandFormPage()), icon: const Icon(Icons.add), label: Text(tr('Tambah Lahan', 'Add Field'))),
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
                      if (l.plant != null) tr('Tanam ${fmtDate(l.plant!)} · ${l.daysSincePlanting(DateTime.now())} HST', 'Planted ${fmtDate(l.plant!)} · ${l.daysSincePlanting(DateTime.now())} DAP'),
                    ].join(' • ')),
                    trailing: IconButton(tooltip: tr('Ubah', 'Edit'), icon: const Icon(Icons.edit_outlined), onPressed: () => go(context, LandFormPage(land: l))),
                    onTap: () => app.setActiveLand(l.id),
                  ),
              ])),
            if (app.lands.isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Text(
                    tr('Lahan yang dipilih dipakai di halaman Utama, Monitor, dan Scan. Ketuk lahan untuk memilihnya.',
                        'The selected field is used on the Home, Monitor, and Scan pages. Tap a field to select it.'),
                    style: const TextStyle(color: Colors.black54, fontSize: 12)),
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
      desc = TextEditingController(text: widget.land?.desc ?? ''),
      variety = TextEditingController(text: widget.land?.variety ?? ''),
      dur = TextEditingController(text: widget.land?.durationHss?.toString() ?? ''),
      seed = TextEditingController(text: widget.land?.seedlingAge?.toString() ?? '');
  late DateTime? plant = widget.land?.plant;
  late String method = widget.land?.method ?? 'pindah';
  String? err;

  @override
  void dispose() {
    for (final c in [name, area, loc, desc, variety, dur, seed]) {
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
      helpText: tr('Tanggal tanam', 'Planting date'),
      cancelText: tr('Batal', 'Cancel'),
      confirmText: tr('Pilih', 'Select'),
    );
    if (d != null) setState(() => plant = d);
  }

  void _save() {
    final e = validateLand(
        name: name.text, area: area.text, location: loc.text, desc: desc.text,
        variety: variety.text, durationHss: dur.text, seedlingAge: method == 'tabela' ? '' : seed.text);
    if (e != null) return setState(() => err = e);
    app.saveLand(Land(
      id: widget.land?.id ?? DateTime.now().millisecondsSinceEpoch.toString(),
      name: name.text.trim(),
      area: parseArea(area.text)!,
      location: loc.text.trim(),
      desc: desc.text.trim(),
      plant: plant,
      variety: variety.text.trim(),
      durationHss: int.tryParse(dur.text.trim()),
      method: method,
      seedlingAge: method == 'tabela' ? null : int.tryParse(seed.text.trim()),
    ));
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Data lahan disimpan', 'Field data saved'))));
    Navigator.pop(context);
  }

  Future<void> _delete() async {
    final l = widget.land;
    if (l == null) return;
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tr('Hapus lahan?', 'Delete field?')),
        content: Text(tr('Data lahan "${l.name}" akan dihapus. Riwayat pemeriksaan tidak ikut terhapus.', 'Field "${l.name}" will be deleted. Inspection history is not deleted.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('Batal', 'Cancel'))),
          TextButton(onPressed: () => Navigator.pop(c, true), child: Text(tr('Hapus', 'Delete'), style: const TextStyle(color: Color(0xFFD32F2F)))),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    app.deleteLand(l.id);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => SubPage(
        title: widget.land == null ? tr('Tambah Lahan', 'Add Field') : tr('Ubah Lahan', 'Edit Field'),
        action: widget.land == null ? null : IconButton(tooltip: tr('Hapus', 'Delete'), icon: const Icon(Icons.delete_outline, color: Color(0xFFD32F2F)), onPressed: _delete),
        children: [
          cardBox(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _f(tr('Nama lahan', 'Field name'), name, TextInputType.text, hint: tr('mis. Sawah Utara', 'e.g. North Field')),
            _f(tr('Luas (hektare)', 'Area (hectares)'), area, const TextInputType.numberWithOptions(decimal: true), hint: tr('mis. 2 atau 0,5', 'e.g. 2 or 0.5')),
            _f(tr('Lokasi', 'Location'), loc, TextInputType.streetAddress, hint: tr('mis. Wajo, Sulawesi Selatan', 'e.g. Wajo, South Sulawesi')),
            _f(tr('Deskripsi (opsional)', 'Description (optional)'), desc, TextInputType.multiline, hint: tr('mis. varietas, sumber air', 'e.g. variety, water source'), lines: 2),
            InkWell(
              onTap: _pickDate,
              borderRadius: BorderRadius.circular(16),
              child: Container(
                width: double.infinity, padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
                decoration: BoxDecoration(color: const Color(0xFFF3F7EC), borderRadius: BorderRadius.circular(16)),
                child: Row(children: [
                  const Icon(Icons.event_outlined, color: kGreen),
                  const SizedBox(width: 10),
                  Expanded(
                      child: Text(plant == null ? tr('Tanggal tanam (opsional)', 'Planting date (optional)') : tr('Tanggal tanam: ${fmtDate(plant!)}', 'Planting date: ${fmtDate(plant!)}'),
                          style: TextStyle(color: plant == null ? Colors.black54 : kDark))),
                  if (plant != null) IconButton(tooltip: tr('Kosongkan', 'Clear'), icon: const Icon(Icons.close, size: 18), onPressed: () => setState(() => plant = null)),
                ]),
              ),
            ),
            const SizedBox(height: 6),
            Text(tr('Tanggal tanam dipakai untuk menghitung HST, fase pertumbuhan, dan perkiraan panen.', 'The planting date is used to calculate DAP, growth stage, and the estimated harvest.'),
                style: const TextStyle(color: Colors.black54, fontSize: 12)),
            const SizedBox(height: 16),
            Text(tr('Varietas & cara tanam (untuk fase pertumbuhan pada diagnosis)', 'Variety & planting method (for the growth stage in the diagnosis)'),
                style: const TextStyle(fontWeight: FontWeight.w600, color: kDark)),
            const SizedBox(height: 10),
            _f(tr('Varietas (opsional)', 'Variety (optional)'), variety, TextInputType.text, hint: tr('mis. Inpari 32', 'e.g. Inpari 32')),
            _f(tr('Umur varietas (hari setelah sebar)', 'Variety duration (days after sowing)'), dur, TextInputType.number, hint: tr('lihat label benih, mis. 120', 'see the seed label, e.g. 120')),
            Wrap(spacing: 8, children: [
              ChoiceChip(label: Text(tr('Tanam pindah', 'Transplanted')), selected: method == 'pindah', onSelected: (_) => setState(() => method = 'pindah')),
              ChoiceChip(label: Text(tr('Tabela (benih langsung)', 'Direct seeding')), selected: method == 'tabela', onSelected: (_) => setState(() => method = 'tabela')),
            ]),
            const SizedBox(height: 12),
            if (method == 'pindah') _f(tr('Umur bibit saat tanam (hari)', 'Seedling age at transplanting (days)'), seed, TextInputType.number, hint: tr('bawaan 21', 'default 21')),
            Text(
                tr('Umur varietas di deskripsi resmi dihitung sejak sebar. Untuk tanam pindah, umur bibit ditambahkan ke HST. Tanpa umur varietas, fase dan jadwal panen memakai perkiraan 110 HST.',
                    'The official variety duration counts from sowing. For transplanted rice, seedling age is added to DAP. Without a variety duration, the stage and harvest schedule use an estimate of 110 DAP.'),
                style: const TextStyle(color: Colors.black54, fontSize: 12)),
            if (err != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(err!, style: const TextStyle(color: Colors.red, fontSize: 13))),
            const SizedBox(height: 14),
            SizedBox(width: double.infinity, height: 50, child: FilledButton(style: FilledButton.styleFrom(backgroundColor: kGreen), onPressed: _save, child: Text(tr('Simpan', 'Save')))),
          ])),
        ],
      );
}
