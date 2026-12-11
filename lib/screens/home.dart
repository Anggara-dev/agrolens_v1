import 'dart:math' as math;

import 'package:flutter/material.dart';
import '../l10n.dart';
import '../data.dart';
import '../state.dart';
import 'chat.dart';
import 'common.dart';
import 'notifications.dart';
import 'pages.dart' show LandPage;

/// "Kelembapan tanah" -> "Kelembapan\ntanah": kata pertama di baris 1, sisanya di baris 2.
String sensorTileLabel(String label) => label.trim().replaceFirst(RegExp(r'\s+'), '\n');

class HomePage extends StatelessWidget {
  const HomePage({super.key});

  String get _greet {
    final h = DateTime.now().hour;
    return h < 11
        ? tr('Selamat Pagi', 'Good Morning')
        : (h < 15 ? tr('Selamat Siang', 'Good Afternoon') : (h < 18 ? tr('Selamat Sore', 'Good Afternoon') : tr('Selamat Malam', 'Good Evening')));
  }

  /// "Wajo, Sulawesi Selatan · Sawah Utara" dari lahan aktif.
  String get _landLine {
    final l = app.land;
    if (l == null) return tr('Atur data lahan', 'Set up field data');
    return l.location.isEmpty ? '${l.name} · ${l.areaText}' : l.location;
  }

  static const _labelStyle = TextStyle(fontSize: 10.5, color: Colors.black54, height: 1.1);
  static const _tileMargin = 3.0, _tilePad = 6.0;

  /// Ukuran huruf nama sensor yang sama untuk keempat kartu: kata terpanjang ("Kelembapan", "temperature") harus
  /// muat di kartu. Dulu tiap label diperkecil sendiri, sehingga "Kelembapan" tampak lebih kecil dari "Suhu udara".
  double _labelFontSize(BuildContext context, double rowWidth) {
    final inner = rowWidth / sensorSpecs.length - 2 * (_tileMargin + _tilePad) - 2;
    final style = DefaultTextStyle.of(context).style.merge(_labelStyle);
    final scaler = MediaQuery.textScalerOf(context);
    var widest = 0.0;
    for (final sp in sensorSpecs) {
      for (final word in sp.label.split(RegExp(r'\s+'))) {
        final tp = TextPainter(text: TextSpan(text: word, style: style), textDirection: TextDirection.ltr, textScaler: scaler)..layout();
        widest = math.max(widest, tp.width);
        tp.dispose();
      }
    }
    return widest <= inner || widest == 0 ? _labelStyle.fontSize! : _labelStyle.fontSize! * inner / widest;
  }

  /// Kartu kecil per sensor (SRS 4.6 no. 4): nama, nilai, bar progres, dan status.
  Widget _sensorTile(BuildContext context, Spec sp, SensorData s, bool online, double labelSize) {
    final on = app.sensorOn(sp.key);
    final v = s.of(sp.key);
    var txt = 'Optimal';
    var bg = kChip, fg = kDark, bar = kGreen;
    if (!on) {
      txt = tr('Tidak aktif', 'Inactive');
      bg = const Color(0xFFEEEEEE);
      fg = Colors.black54;
    } else if (!online) {
      txt = 'Offline';
      bg = const Color(0xFFEEEEEE);
      fg = Colors.black54;
    } else if (!sp.ok(v)) {
      txt = tr('Perlu cek', 'Check');
      bg = const Color(0xFFFFE2A8);
      fg = const Color(0xFF8A5A00);
      bar = const Color(0xFFF2A100);
    }
    return Expanded(
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: _tileMargin),
        padding: const EdgeInsets.fromLTRB(_tilePad, 10, _tilePad, 10),
        decoration: BoxDecoration(color: const Color(0xFFF3F8E8), borderRadius: BorderRadius.circular(16)),
        child: Column(children: [
          // Nama sensor selalu dua baris, dipecah per kata ("Kelembapan" / "tanah"). Dulu teks dibungkus otomatis,
          // sehingga di kartu sempit kata terpotong di tengah ("Kelembap" / "an tanah"). Ukuran huruf sama untuk
          // keempat kartu ([_labelFontSize]); FittedBox hanya pengaman. Tinggi ikut ukuran huruf sistem agar keempat
          // kartu tetap sejajar.
          SizedBox(
            height: math.max(28, MediaQuery.textScalerOf(context).scale(labelSize) * 1.1 * 2 + 4),
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(sensorTileLabel(sp.label), textAlign: TextAlign.center, maxLines: 2, style: _labelStyle.copyWith(fontSize: labelSize)),
              ),
            ),
          ),
          const SizedBox(height: 6),
          FittedBox(fit: BoxFit.scaleDown, child: Text(on ? app.sv(sp.key, v) : '–', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: kDark))),
          const SizedBox(height: 8),
          ClipRRect(borderRadius: BorderRadius.circular(4), child: LinearProgressIndicator(value: on ? sp.frac(v) : 0, minHeight: 4, color: bar, backgroundColor: Colors.black12)),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
            decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10)),
            child: FittedBox(fit: BoxFit.scaleDown, child: Text(txt, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: fg))),
          ),
        ]),
      ),
    );
  }

  ({String label, Color dot, Color bg, Color fg, String text}) _status(ScanRecord? r) => switch (r?.status) {
        'gangguan' => (
            label: tr('Perlu Penanganan', 'Needs Treatment'), dot: const Color(0xFFE5393A), bg: const Color(0xFFFBDADA), fg: const Color(0xFFB02A2A),
            text: tr('Terindikasi gangguan. Segera periksa tanaman.', 'Problem indicated. Inspect the plants soon.')),
        'pantau' => (
            label: tr('Perlu Perhatian', 'Needs Attention'), dot: const Color(0xFFF2A100), bg: const Color(0xFFFFEFCF), fg: const Color(0xFF8A5A00),
            text: tr('Ada indikasi yang perlu diperiksa lebih lanjut.', 'There are signs that need further inspection.')),
        null => (
            label: tr('Belum Ada Data', 'No Data Yet'), dot: Colors.grey, bg: const Color(0xFFEEEEEE), fg: Colors.black54,
            text: tr('Lakukan scan pertama untuk melihat kondisi padi.', 'Run your first scan to see the rice condition.')),
        _ => (
            label: tr('Kondisi Baik', 'Good Condition'), dot: const Color(0xFF2E7D32), bg: kChip, fg: kDark,
            text: tr('Tidak ada masalah terdeteksi pada pemeriksaan terakhir.', 'No problems detected in the last inspection.')),
      };

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: app,
        builder: (_, __) => ValueListenableBuilder<SensorData>(
          valueListenable: sensorNotifier,
          builder: (_, s, __) {
            final t = sensorTime.value;
            final online = app.iotOnline;
            final st = _status(app.latest);
            final last = app.latest;
            return ListView(padding: EdgeInsets.zero, children: [
              // Header tidak lagi memakai tinggi tetap (330) + kartu di top:215, karena
              // itu membuat kartu menimpa baris suhu/jam dan bisa overflow di layar kecil
              // atau saat font diperbesar. Sekarang tinggi header mengikuti isinya.
              Container(
                color: kOlive,
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
                child: SafeArea(
                    bottom: false,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                        GestureDetector(
                          onTap: () => go(context, const NotificationsPage()),
                          child: Stack(clipBehavior: Clip.none, children: [
                            const CircleAvatar(radius: 26, backgroundColor: Colors.white24, child: Icon(Icons.notifications_none, color: Colors.white, size: 30)),
                            if (app.unreadNotif > 0) Positioned(right: -2, top: -2, child: Container(padding: const EdgeInsets.all(5), decoration: const BoxDecoration(color: Color(0xFFE5393A), shape: BoxShape.circle), child: Text('${app.unreadNotif}', style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold)))),
                          ]),
                        ),
                        GestureDetector(onTap: () => tabIndex.value = 4, child: ClipOval(child: Image.asset('assets/images/avatar.png', width: 52, height: 52, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const CircleAvatar(radius: 26, backgroundColor: Colors.white24, child: Icon(Icons.agriculture, color: Colors.white))))),
                      ]),
                      const SizedBox(height: 18),
                      Text('Hi, $_greet ${app.name}!', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 8),
                      // Lokasi dari data Lahan (ERD); belum diisi -> ajakan mengatur data lahan.
                      GestureDetector(
                        onTap: () => go(context, const LandPage()),
                        child: Row(children: [
                          const Icon(Icons.location_on_outlined, color: Colors.white),
                          const SizedBox(width: 6),
                          Flexible(child: Text(_landLine, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 16))),
                        ]),
                      ),
                      const SizedBox(height: 4),
                      Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                        Padding(padding: const EdgeInsets.only(bottom: 52), child: Transform.rotate(angle: -.6, child: const Icon(Icons.thermostat, color: Color(0xFFE57373), size: 20))),
                        Text(app.sensorOn('temp') ? app.temp(s.temp) : '--°C', style: const TextStyle(color: Colors.white, fontSize: 60, fontWeight: FontWeight.w300)),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: FittedBox(
                              fit: BoxFit.scaleDown, alignment: Alignment.centerRight,
                              child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                                Row(mainAxisSize: MainAxisSize.min, children: [const Icon(Icons.access_time, color: Colors.white70), const SizedBox(width: 6), Text(app.sensorFresh ? tr('Data Terakhir', 'Latest Data') : tr('Data Belum Diperbarui', 'Data Not Updated'), style: const TextStyle(color: Colors.white, fontSize: 18))]),
                                Text(t == null ? tr('Belum ada data sensor', 'No sensor data yet') : '${fmtTime(t)} | ${fmtDate(t)}', style: const TextStyle(color: Colors.white70, fontSize: 12)),
                              ]),
                            ),
                          ),
                        ),
                      ]),
                    ]),
                  ),
              ),
              // Strip olive di belakang kartu: memberi efek kartu "menumpuk" di header
              // dengan jarak yang konsisten, tanpa angka posisi tetap.
              Stack(children: [
                Positioned(
                  top: 0, left: 0, right: 0, height: 90,
                  child: const DecoratedBox(decoration: BoxDecoration(color: kOlive, borderRadius: BorderRadius.vertical(bottom: Radius.circular(44)))),
                ),
                Padding(
                  padding: EdgeInsets.zero,
                  child: cardBox(
                    Column(children: [
                      Row(children: [
                        const CircleAvatar(radius: 24, backgroundColor: kChip, child: Icon(Icons.eco, color: kDark, size: 26)),
                        const SizedBox(width: 12),
                        Expanded(
                            child: FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Text(tr('Ringkasan Kondisi Tanaman', 'Plant Condition Summary'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)))),
                        const SizedBox(width: 8),
                        Text(tr('${app.activeDevices} sensor aktif', '${app.activeDevices} sensors active'), style: const TextStyle(color: kGreen, fontWeight: FontWeight.w700, fontSize: 12)),
                      ]),
                      const SizedBox(height: 14),
                      LayoutBuilder(builder: (context, c) {
                        final labelSize = _labelFontSize(context, c.maxWidth);
                        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          for (final sp in sensorSpecs) _sensorTile(context, sp, s, online, labelSize),
                        ]);
                      }),
                    ]),
                    margin: const EdgeInsets.fromLTRB(20, 0, 20, 0), padding: const EdgeInsets.fromLTRB(18, 18, 18, 14),
                  ),
                ),
              ]),
              const SizedBox(height: 20),
              Container(
                margin: const EdgeInsets.fromLTRB(20, 0, 20, 0),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: kOlive, borderRadius: BorderRadius.circular(32)),
                child: Column(children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(6, 2, 6, 12),
                    child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                      Flexible(
                          child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text(tr('Status Kesehatan Padi', 'Rice Health Status'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17, color: kDark)))),
                      const SizedBox(width: 10),
                      Material(
                        color: Colors.white,
                        elevation: 2,
                        shadowColor: Colors.black26,
                        shape: const StadiumBorder(),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () => go(context, ChatPage(ctx: app.lastResult)),
                          child: const Padding(
                            padding: EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                            child: Row(mainAxisSize: MainAxisSize.min, children: [
                              Icon(Icons.auto_awesome, size: 16, color: kGreen),
                              SizedBox(width: 6),
                              Text('Ask AgroLens', style: TextStyle(color: kGreen, fontWeight: FontWeight.w800, fontSize: 13)),
                              SizedBox(width: 2),
                              Icon(Icons.chevron_right_rounded, size: 18, color: kGreen),
                            ]),
                          ),
                        ),
                      ),
                    ]),
                  ),
                  Container(
                    width: double.infinity, padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
                    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(26)),
                    child: Column(children: [
                      Container(width: 100, height: 100, decoration: BoxDecoration(borderRadius: BorderRadius.circular(24), gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF3D7A2A), Color(0xFF16361F)])), child: const Center(child: Text('🌾', style: TextStyle(fontSize: 52)))),
                      const SizedBox(height: 14),
                      FittedBox(fit: BoxFit.scaleDown, child: Text(tr('Kondisi Padi', 'Rice Condition'), style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800, color: kDark))),
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
                        decoration: BoxDecoration(color: st.bg, borderRadius: BorderRadius.circular(24)),
                        child: FittedBox(fit: BoxFit.scaleDown, child: Row(mainAxisSize: MainAxisSize.min, children: [CircleAvatar(radius: 7, backgroundColor: st.dot), const SizedBox(width: 12), Text(st.label, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17, color: st.fg))])),
                      ),
                      const SizedBox(height: 14),
                      Text(st.text, textAlign: TextAlign.center, style: const TextStyle(color: Colors.black54, fontSize: 16)),
                      const SizedBox(height: 16),
                      Text(tr('Pemeriksaan terakhir', 'Last inspection'), style: const TextStyle(color: kGreen)),
                      const SizedBox(height: 2),
                      Text(last == null ? '-' : '${fmtDate(last.time)}, ${fmtHm(last.time)}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 20, color: kDark)),
                    ]),
                  ),
                ]),
              ),
              const SizedBox(height: 110),
            ]);
          },
        ),
      );
}
