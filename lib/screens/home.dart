import 'package:flutter/material.dart';
import '../data.dart';
import '../state.dart';
import 'chat.dart';
import 'common.dart';
import 'notifications.dart';

class HomePage extends StatelessWidget {
  const HomePage({super.key});

  String get _greet {
    final h = DateTime.now().hour;
    return h < 11 ? 'Selamat Pagi' : (h < 15 ? 'Selamat Siang' : (h < 18 ? 'Selamat Sore' : 'Selamat Malam'));
  }

  Widget _metric(IconData ic, String v, String l) => Expanded(
        child: Column(children: [
          Icon(ic, color: kDark, size: 28),
          const SizedBox(height: 8),
          FittedBox(fit: BoxFit.scaleDown, child: Text(v, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: kDark))),
          FittedBox(fit: BoxFit.scaleDown, child: Text(l, textAlign: TextAlign.center, style: const TextStyle(fontSize: 13, color: Colors.black54))),
        ]),
      );

  ({String label, Color dot, Color bg, Color fg, String text}) _status(ScanRecord? r) => switch (r?.status) {
        'gangguan' => (label: 'Perlu Penanganan', dot: const Color(0xFFE5393A), bg: const Color(0xFFFBDADA), fg: const Color(0xFFB02A2A), text: 'Terindikasi gangguan. Segera periksa tanaman.'),
        'pantau' => (label: 'Perlu Perhatian', dot: const Color(0xFFF2A100), bg: const Color(0xFFFFEFCF), fg: const Color(0xFF8A5A00), text: 'Ada indikasi yang perlu diperiksa lebih lanjut.'),
        null => (label: 'Belum Ada Data', dot: Colors.grey, bg: const Color(0xFFEEEEEE), fg: Colors.black54, text: 'Lakukan scan pertama untuk melihat kondisi padi.'),
        _ => (label: 'Kondisi Baik', dot: const Color(0xFF2E7D32), bg: kChip, fg: kDark, text: 'Tidak ada masalah terdeteksi pada pemeriksaan terakhir.'),
      };

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: app,
        builder: (_, __) => ValueListenableBuilder<SensorData>(
          valueListenable: sensorNotifier,
          builder: (_, s, __) {
            final t = sensorTime.value;
            final avail = sensorSpecs.where((sp) => app.sensorOn(sp.key)).toList();
            final okCount = avail.where((sp) => sp.ok(s.of(sp.key))).length;
            final online = app.iotOnline;
            final allOk = online && okCount == avail.length;
            String val(String k) => app.sensorOn(k) ? app.sv(k, s.of(k)) : '–';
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
                      const Row(children: [Icon(Icons.location_on_outlined, color: Colors.white), SizedBox(width: 6), Flexible(child: Text('Wajo, Sulawesi Selatan', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: Colors.white, fontSize: 16)))]),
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
                                Row(mainAxisSize: MainAxisSize.min, children: [const Icon(Icons.access_time, color: Colors.white70), const SizedBox(width: 6), Text(app.sensorFresh ? 'Data Terakhir' : 'Data Belum Diperbarui', style: const TextStyle(color: Colors.white, fontSize: 18))]),
                                Text(t == null ? 'Belum ada data sensor' : '${fmtTime(t)} | ${fmtDate(t)}', style: const TextStyle(color: Colors.white70, fontSize: 12)),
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
                        const CircleAvatar(radius: 28, backgroundColor: kChip, child: Icon(Icons.eco, color: kDark, size: 30)),
                        const SizedBox(width: 12),
                        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          const FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text('Ringkasan Kondisi Tanaman', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16))),
                          Text('${app.activeDevices} sensor aktif', style: const TextStyle(color: Colors.black54)),
                        ])),
                        Container(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8), decoration: BoxDecoration(color: allOk ? const Color(0xFFC9E39A) : const Color(0xFFFFE2A8), borderRadius: BorderRadius.circular(20)), child: Text(!online ? 'Offline' : (allOk ? 'Optimal' : 'Perlu cek'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: kDark))),
                      ]),
                      const Divider(height: 28, thickness: 2, color: kDark),
                      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        _metric(Icons.thermostat, val('temp'), 'Suhu\nudara'),
                        _metric(Icons.water_drop_outlined, val('hum'), 'Kelembapan\nudara'),
                        _metric(Icons.science_outlined, val('ph'), 'pH\ntanah'),
                        _metric(Icons.waves, val('soil'), 'Kelembapan\ntanah'),
                      ]),
                      const SizedBox(height: 6),
                      SizedBox(
                        height: 96, width: double.infinity,
                        child: Stack(children: [
                          Positioned.fill(child: CustomPaint(painter: _ArcPainter(.2 + .45 * (avail.isEmpty ? 0 : okCount / avail.length)))),
                          Center(child: Padding(padding: const EdgeInsets.only(top: 34), child: Text(!online ? 'Perangkat IoT tidak terhubung' : (allOk ? 'Semua sensor dalam batas ideal' : '${avail.length - okCount} sensor di luar batas ideal'), style: const TextStyle(color: Colors.black54)))),
                          const Positioned(left: 4, bottom: 0, child: Text('Rendah', style: TextStyle(fontWeight: FontWeight.w800, color: kDark))),
                          const Positioned(right: 4, bottom: 0, child: Text('Tinggi', style: TextStyle(fontWeight: FontWeight.w800, color: kDark))),
                        ]),
                      ),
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
                      const Flexible(child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text('Status Kesehatan Padi', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17, color: kDark)))),
                      const SizedBox(width: 10),
                      GestureDetector(
                        onTap: () => go(context, ChatPage(ctx: app.lastResult)),
                        child: const Text('✨ Ask AgroLens', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, decoration: TextDecoration.underline, decorationColor: Colors.white)),
                      ),
                    ]),
                  ),
                  Container(
                    width: double.infinity, padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
                    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(26)),
                    child: Column(children: [
                      Container(width: 100, height: 100, decoration: BoxDecoration(borderRadius: BorderRadius.circular(24), gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF3D7A2A), Color(0xFF16361F)])), child: const Center(child: Text('🌾', style: TextStyle(fontSize: 52)))),
                      const SizedBox(height: 14),
                      const FittedBox(fit: BoxFit.scaleDown, child: Text('Kondisi Padi', style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800, color: kDark))),
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
                        decoration: BoxDecoration(color: st.bg, borderRadius: BorderRadius.circular(24)),
                        child: FittedBox(fit: BoxFit.scaleDown, child: Row(mainAxisSize: MainAxisSize.min, children: [CircleAvatar(radius: 7, backgroundColor: st.dot), const SizedBox(width: 12), Text(st.label, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17, color: st.fg))])),
                      ),
                      const SizedBox(height: 14),
                      Text(st.text, textAlign: TextAlign.center, style: const TextStyle(color: Colors.black54, fontSize: 16)),
                      const SizedBox(height: 16),
                      const Text('Pemeriksaan terakhir', style: TextStyle(color: kGreen)),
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

class _ArcPainter extends CustomPainter {
  final double frac;
  _ArcPainter(this.frac);
  @override
  void paint(Canvas c, Size s) {
    final w = s.width, h = s.height;
    final path = Path()
      ..moveTo(18, h - 26)
      ..cubicTo(w * .15, h * .05, w * .4, -h * .02, w * .62, h * .04)
      ..cubicTo(w * .8, h * .08, w * .92, h * .4, w - 24, h - 30);
    final m = path.computeMetrics().first;
    final cut = m.length * frac;
    c.drawPath(m.extractPath(0, cut), Paint()..color = kGreen..style = PaintingStyle.stroke..strokeWidth = 5..strokeCap = StrokeCap.round);
    drawDashed(c, m.extractPath(cut, m.length), Paint()..color = const Color(0xFFC3D6B0)..style = PaintingStyle.stroke..strokeWidth = 4, dash: 8, gap: 8);
    final pos = m.getTangentForOffset(cut)!.position;
    c.drawCircle(pos, 14, Paint()..color = const Color(0xFFCFE3BC));
    c.drawCircle(pos, 9, Paint()..color = Colors.white);
    c.drawCircle(pos, 9, Paint()..color = kGreen..style = PaintingStyle.stroke..strokeWidth = 4);
  }

  @override
  bool shouldRepaint(_ArcPainter o) => o.frac != frac;
}