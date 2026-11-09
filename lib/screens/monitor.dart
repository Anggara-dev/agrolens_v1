import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../data.dart';
import '../state.dart';
import '../cloud.dart' show useFirebase;
import 'common.dart';
import 'pages.dart';

class MonitorPage extends StatefulWidget {
  const MonitorPage({super.key});
  @override
  State<MonitorPage> createState() => _MonitorPageState();
}

class _MonitorPageState extends State<MonitorPage> {
  int period = 1, env = 0;

  static const lbl = [('7 hari lalu', 'Hari ini'), ('30 hari lalu', 'Hari ini'), ('12 bln lalu', 'Bulan ini')];
  static const envKeys = ['temp', 'hum', 'soil', 'ph'];

  /// Rata-rata skor pemeriksaan per hari (M), per 2 hari (B), per bulan (T) dari Riwayat.
  List<(double, bool)> healthSeries() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final n = [7, 15, 12][period];
    return List.generate(n, (i) {
      final back = n - 1 - i;
      bool inBin(DateTime t) {
        if (period == 0) return sameDay(t, today.subtract(Duration(days: back)));
        if (period == 1) {
          final start = today.subtract(Duration(days: back * 2 + 1));
          return !t.isBefore(start) && t.isBefore(start.add(const Duration(days: 2)));
        }
        final m = DateTime(now.year, now.month - back);
        return t.year == m.year && t.month == m.month;
      }

      final rs = app.records.where((r) => inBin(r.time)).toList();
      if (rs.isEmpty) return (0.0, false);
      return (rs.fold<int>(0, (a, r) => a + r.score) / rs.length / 100, rs.any((r) => r.pest));
    });
  }

  String delta(List<(double, bool)> h) {
    final v = h.where((e) => e.$1 > 0).map((e) => e.$1).toList();
    if (v.length < 2) return 'Belum cukup data';
    final d = ((v.last - v[v.length - 2]) * 100).round();
    return d == 0 ? '= sama dengan sebelumnya' : '${d > 0 ? "▲" : "▼"} ${d.abs()}% dari sebelumnya';
  }

  Widget stat(IconData ic, String l, String v) => Expanded(
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 4), padding: const EdgeInsets.all(12), height: 136,
          decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(24)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            CircleAvatar(backgroundColor: kChip, child: Icon(ic, color: kGreen)),
            const Spacer(),
            Text(l, style: const TextStyle(color: Colors.white, fontSize: 12)),
            Text(v, style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.bold)),
          ]),
        ),
      );

  Widget seg(List<String> items, int sel, void Function(int) on) => Container(
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(color: Colors.black12, borderRadius: BorderRadius.circular(20)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          for (var i = 0; i < items.length; i++)
            GestureDetector(
              onTap: () => on(i),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(color: sel == i ? kChip : Colors.transparent, borderRadius: BorderRadius.circular(16)),
                child: Text(items[i], style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13, color: sel == i ? kDark : Colors.black54)),
              ),
            ),
        ]),
      );

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: app,
        builder: (_, __) => ValueListenableBuilder<SensorData>(
          valueListenable: sensorNotifier,
          builder: (_, d, __) {
            final h = healthSeries();
            final dl = delta(h);
            final score = app.latest?.score;
            final ek = envKeys[env];
            final envOn = app.sensorOn(ek);
            final envNow = !envOn ? '–' : [app.temp(d.temp), '${d.hum.round()}%', '${d.soil.round()}%', d.ph.toStringAsFixed(1)][env];
            final pts = [for (final e in sensorLog) e.$1.of(ek)];
            final trend = pts.length < 2 ? '' : ((pts.last - pts.first).abs() < (ek == 'ph' ? .15 : 1.5) ? 'stabil' : (pts.last > pts.first ? 'naik' : 'turun'));
            final days = app.daysSincePlanting;
            final land = app.land; // ERD Lahan: nama, luas, lokasi, tanggal tanam
            final t = sensorTime.value;
            final off = app.devices.where((x) => !x.on).toList();

            return ListView(padding: EdgeInsets.zero, children: [
              Stack(children: [
                Positioned.fill(child: Container(color: const Color(0xFF7FA34A))),
                Positioned.fill(child: AppImage('monitor_bg', fallback: const SizedBox())),
                Positioned.fill(child: Container(color: const Color(0xFF5E8A33).withOpacity(.55))),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  // bottom: false — Shell memakai extendBody, jadi inset bawah berisi tinggi bilah
                  // navigasi; tanpa ini gambar padi memanjang jauh di bawah kartu indikator.
                  child: SafeArea(
                    bottom: false,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const SizedBox(height: 8),
                      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                        Flexible(child: Text(land == null ? 'LAHAN SAWAH · PADI' : '${land.name.toUpperCase()} · PADI', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800))),
                        pill(app.sensorFresh ? '● live' : '● offline', bg: app.sensorFresh ? const Color(0xFFE5484D) : Colors.black45, fg: Colors.white),
                      ]),
                      GestureDetector(
                        onTap: () => go(context, const LandPage()),
                        child: Text(
                            land == null
                                ? 'Data lahan belum diatur · ketuk untuk mengisi'
                                : '${land.areaText}${land.location.isEmpty ? '' : ' • ${land.location}'} • ${land.plant == null ? 'tanggal tanam belum diisi' : 'Tanam ${fmtDate(land.plant!)}'}',
                            style: const TextStyle(color: Colors.white70)),
                      ),
                      const SizedBox(height: 14),
                      Row(children: [
                        stat(Icons.eco, 'Kesehatan tanaman', score == null ? '–' : '$score%'),
                        stat(Icons.water_drop, 'Kadar air', app.sensorOn('soil') ? '${waterIndex(d)}%' : '–'),
                        stat(Icons.landscape, 'Kualitas tanah', app.sensorOn('soil') && app.sensorOn('ph') ? '${soilQualityIndex(d)}%' : '–'),
                      ]),
                      if (land?.plant != null) ...[
                      const SizedBox(height: 14),
                      ClipRRect(borderRadius: BorderRadius.circular(8), child: LinearProgressIndicator(value: days / 110, minHeight: 6, color: kLime, backgroundColor: Colors.white30)),
                      const SizedBox(height: 6),
                      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Text('${110 - days} hari menuju panen', style: const TextStyle(color: Colors.white, fontSize: 12)), Text('$days/110 hari', style: const TextStyle(color: Colors.white, fontSize: 12))]),
                      ],
                    ]),
                  ),
                ),
              ]),
              const SizedBox(height: 14),
              if (off.isNotEmpty || !app.iotOnline)
                cardBox(Row(children: [
                  const CircleAvatar(backgroundColor: Color(0xFFFBDADA), child: Icon(Icons.wifi_off, color: Color(0xFFB02A2A))),
                  const SizedBox(width: 12),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(app.iotOnline ? '${off.length} sensor tidak terhubung' : 'Perangkat IoT tidak terhubung', style: const TextStyle(fontWeight: FontWeight.w800)),
                    Text(app.iotOnline ? off.map((x) => x.name).join(', ') : 'Data tidak dapat diperbarui. Nilai terakhir tidak ditampilkan sebagai data terkini.', style: const TextStyle(fontSize: 12, color: Colors.black54)),
                    if (app.sensorError != null)
                      Padding(padding: const EdgeInsets.only(top: 4), child: Text(app.sensorError!, style: const TextStyle(fontSize: 12, color: Color(0xFFB02A2A), fontWeight: FontWeight.w600))),
                    Row(children: [
                      TextButton(onPressed: app.reconnectDevices, child: const Text('Coba lagi')),
                      TextButton(onPressed: () => go(context, const DevicesPage()), child: const Text('Kelola perangkat')),
                    ]),
                  ])),
                ])),
              cardBox(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                  const Flexible(child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text('Perubahan Kesehatan', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)))),
                  const SizedBox(width: 8),
                  seg(const ['M', 'B', 'T'], period, (i) => setState(() => period = i)),
                ]),
                const SizedBox(height: 8),
                Row(children: [Text(score == null ? '–' : '$score%', style: const TextStyle(fontSize: 30, fontWeight: FontWeight.bold)), const SizedBox(width: 10), Flexible(child: Text(dl, style: TextStyle(color: dl.startsWith('▼') ? Colors.red : (dl.startsWith('▲') ? kGreen : Colors.black54))))]),
                const SizedBox(height: 10),
                SizedBox(
                  height: 130,
                  child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    for (var i = 0; i < h.length; i++)
                      Expanded(child: Container(margin: const EdgeInsets.symmetric(horizontal: 3), height: h[i].$1 == 0 ? 4 : 130 * h[i].$1, decoration: BoxDecoration(color: h[i].$1 == 0 ? Colors.black12 : (h[i].$2 ? const Color(0xFFE9A94B) : const Color(0xFF4C7F42)), borderRadius: BorderRadius.circular(6)))),
                  ]),
                ),
                const SizedBox(height: 6),
                Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Text(lbl[period].$1, style: const TextStyle(fontSize: 12)), const SizedBox(width: 6), const Flexible(child: FittedBox(fit: BoxFit.scaleDown, child: Text('Bar oranye: ada indikasi hama/bercak', style: TextStyle(fontSize: 12, color: Colors.black54)))), const SizedBox(width: 6), Text(lbl[period].$2, style: const TextStyle(fontSize: 12))]),
              ])),
              cardBox(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, runSpacing: 8, children: [
                  const Text('Kondisi Lingkungan', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                  // Diperkecil otomatis di layar sempit agar tidak overflow.
                  FittedBox(fit: BoxFit.scaleDown, child: seg(const ['Suhu', 'Lembap Udara', 'Lembap Tanah', 'pH'], env, (i) => setState(() => env = i))),
                ]),
                const SizedBox(height: 8),
                Row(children: [Text(envNow, style: const TextStyle(fontSize: 30, fontWeight: FontWeight.bold)), const SizedBox(width: 8), Text(envOn ? trend : 'sensor tidak tersedia', style: TextStyle(color: envOn ? kGreen : Colors.black54))]),
                SizedBox(
                  height: 120, width: double.infinity,
                  child: pts.length < 2 ? const Center(child: Text('Mengumpulkan data sensor…', style: TextStyle(color: Colors.black54))) : CustomPaint(painter: _LinePainter(pts)),
                ),
                if (sensorLog.length >= 2) Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Text(fmtHm(sensorLog.first.$2)), Text(t == null ? '' : fmtHm(t))]),
              ])),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
                child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                  const Text('Data Sensor IoT', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: kDark)),
                  Text('${app.activeDevices} aktif · geser ›', style: const TextStyle(color: kGreen, fontWeight: FontWeight.w700)),
                ]),
              ),
              SizedBox(
                height: 250,
                child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16), children: [
                  for (final sp in sensorSpecs) _GaugeCard(sp, d.of(sp.key), app.sensorOn(sp.key)),
                ]),
              ),
              Padding(padding: const EdgeInsets.fromLTRB(20, 8, 20, 0), child: Text(t == null ? 'Belum ada pembacaan sensor.' : 'Pembacaan sensor terakhir: ${fmtTime(t)}, ${fmtDate(t)}${app.sensorFresh ? "" : " (belum diperbarui)"}${useFirebase ? "" : " · data simulasi"}', style: const TextStyle(color: Colors.black54, fontSize: 12))),
              const SizedBox(height: 90),
            ]);
          },
        ),
      );
}

class _LinePainter extends CustomPainter {
  final List<double> pts;
  _LinePainter(this.pts);
  @override
  void paint(Canvas c, Size s) {
    final mn = pts.reduce(math.min), mx = pts.reduce(math.max);
    final span = (mx - mn) == 0 ? 1.0 : (mx - mn);
    Offset o(int i) => Offset(s.width * i / (pts.length - 1), s.height * (.85 - .7 * (pts[i] - mn) / span));
    final p = Path()..moveTo(o(0).dx, o(0).dy);
    for (var i = 1; i < pts.length; i++) {
      final a = o(i - 1), b = o(i), m = (a.dx + b.dx) / 2;
      p.cubicTo(m, a.dy, m, b.dy, b.dx, b.dy);
    }
    final fill = Path.from(p)..lineTo(s.width, s.height)..lineTo(0, s.height)..close();
    c.drawPath(fill, Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x66336B33), Color(0x00336B33)]).createShader(Offset.zero & s));
    c.drawPath(p, Paint()..color = const Color(0xFF2E6B34)..style = PaintingStyle.stroke..strokeWidth = 4);
    c.drawCircle(o(pts.length - 1), 6, Paint()..color = const Color(0xFF2E6B34));
  }

  @override
  bool shouldRepaint(_LinePainter old) => old.pts != pts;
}

class _GaugeCard extends StatelessWidget {
  final Spec sp;
  final double v;
  final bool on;
  const _GaugeCard(this.sp, this.v, this.on);
  @override
  Widget build(BuildContext context) {
    final ok = sp.ok(v);
    return Container(
      width: 250, margin: const EdgeInsets.only(right: 12), padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(34)),
      child: Column(children: [
        Text(sp.label, style: const TextStyle(fontWeight: FontWeight.w800, color: kDark, fontSize: 15)),
        const SizedBox(height: 10),
        SizedBox(
          width: 170, height: 100,
          child: Stack(alignment: Alignment.bottomCenter, children: [
            Positioned.fill(child: CustomPaint(painter: _GaugePainter(on ? sp.frac(v) : 0))),
            Padding(padding: const EdgeInsets.only(bottom: 14), child: Text(on ? app.sv(sp.key, v) : '–', style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800, color: kDark))),
          ]),
        ),
        const SizedBox(height: 8),
        on
            ? pill(ok ? 'Optimal' : 'Perlu cek', bg: ok ? kChip : const Color(0xFFF6DDB0), fg: ok ? kDark : const Color(0xFF8A5A00), size: 14)
            : pill('Tidak tersedia', bg: const Color(0xFFEEEEEE), fg: Colors.black54, size: 14),
        const SizedBox(height: 8),
        Text('Ideal ${sp.ideal}', style: const TextStyle(color: Colors.black54, fontSize: 12)),
      ]),
    );
  }
}

class _GaugePainter extends CustomPainter {
  final double frac;
  _GaugePainter(this.frac);
  @override
  void paint(Canvas c, Size s) {
    const n = 7;
    final center = Offset(s.width / 2, s.height - 8);
    final r = s.width / 2 - 14;
    const step = math.pi / n;
    final filled = (frac * n).round().clamp(0, n);
    for (var i = 0; i < n; i++) {
      final p = Paint()..style = PaintingStyle.stroke..strokeWidth = 15..strokeCap = StrokeCap.round..color = i < filled ? const Color(0xFF2E6B34) : const Color(0xFFD3E3D8);
      c.drawArc(Rect.fromCircle(center: center, radius: r), math.pi + i * step + .1, step - .2, false, p);
    }
  }

  @override
  bool shouldRepaint(_GaugePainter o) => o.frac != frac;
}
