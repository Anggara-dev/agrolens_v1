import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../l10n.dart';
import '../data.dart';
import '../land.dart' show kHarvestDays;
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

  static List<(String, String)> get lbl => [
        (tr('7 hari lalu', '7 days ago'), tr('Hari ini', 'Today')),
        (tr('30 hari lalu', '30 days ago'), tr('Hari ini', 'Today')),
        (tr('12 bln lalu', '12 mo ago'), tr('Bulan ini', 'This month')),
      ];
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
    if (v.length < 2) return tr('Belum cukup data', 'Not enough data yet');
    final d = ((v.last - v[v.length - 2]) * 100).round();
    return d == 0 ? tr('= sama dengan sebelumnya', '= same as before') : tr('${d > 0 ? "▲" : "▼"} ${d.abs()}% dari sebelumnya', '${d > 0 ? "▲" : "▼"} ${d.abs()}% from before');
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
            final envNow = !envOn ? '–' : [app.temp(d.temp), '${d.hum.round()}%', '${d.soil.round()}%', decStr(d.ph)][env];
            final pts = [for (final e in sensorLog) e.$1.of(ek)];
            final trend = pts.length < 2 ? '' : ((pts.last - pts.first).abs() < (ek == 'ph' ? .15 : 1.5) ? tr('stabil', 'stable') : (pts.last > pts.first ? tr('naik', 'rising') : tr('turun', 'falling')));
            final land = app.land; // ERD Lahan: nama, luas, lokasi, tanggal tanam
            final days = app.daysSincePlanting ?? 0; // hanya ditampilkan bila tanggal tanam diisi
            final total = land?.harvestDays ?? kHarvestDays;
            final left = days > total ? 0 : total - days;
            final t = sensorTime.value;
            final off = app.devices.where((x) => !x.on).toList();

            return ListView(padding: EdgeInsets.zero, children: [
              Stack(children: [
                Positioned.fill(child: Container(color: const Color(0xFF7FA34A))),
                Positioned.fill(child: AppImage('monitor_bg', fallback: const SizedBox())),
                Positioned.fill(child: Container(color: const Color(0xFF5E8A33).withValues(alpha: .55))),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  // bottom: false — Shell memakai extendBody, jadi inset bawah berisi tinggi bilah
                  // navigasi; tanpa ini gambar padi memanjang jauh di bawah kartu indikator.
                  child: SafeArea(
                    bottom: false,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const SizedBox(height: 8),
                      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                        Flexible(child: Text(land == null ? tr('LAHAN SAWAH · PADI', 'RICE FIELD · RICE') : '${land.name.toUpperCase()} · ${tr('PADI', 'RICE')}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800))),
                        pill(app.sensorFresh ? '● live' : '● offline', bg: app.sensorFresh ? const Color(0xFFE5484D) : Colors.black45, fg: Colors.white),
                      ]),
                      GestureDetector(
                        onTap: () => go(context, const LandPage()),
                        child: Text(
                            land == null
                                ? tr('Data lahan belum diatur · ketuk untuk mengisi', 'Field data not set · tap to fill in')
                                : '${land.areaText}${land.location.isEmpty ? '' : ' • ${land.location}'} • ${land.plant == null ? tr('tanggal tanam belum diisi', 'planting date not set') : tr('Tanam ${fmtDate(land.plant!)}', 'Planted ${fmtDate(land.plant!)}')}',
                            style: const TextStyle(color: Colors.white70)),
                      ),
                      const SizedBox(height: 14),
                      Row(children: [
                        stat(Icons.eco, tr('Kesehatan tanaman', 'Plant health'), score == null ? '–' : '$score%'),
                        stat(Icons.water_drop, tr('Kadar air', 'Water level'), app.sensorOn('soil') ? '${waterIndex(d)}%' : '–'),
                        stat(Icons.landscape, tr('Kualitas tanah', 'Soil quality'), app.sensorOn('soil') && app.sensorOn('ph') ? '${soilQualityIndex(d)}%' : '–'),
                      ]),
                      if (land?.plant != null) ...[
                      const SizedBox(height: 14),
                      ClipRRect(borderRadius: BorderRadius.circular(8), child: LinearProgressIndicator(value: (days / total).clamp(0.0, 1.0).toDouble(), minHeight: 6, color: kLime, backgroundColor: Colors.white30)),
                      const SizedBox(height: 6),
                      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                        Text(tr('$left hari menuju panen', '$left days to harvest'), style: const TextStyle(color: Colors.white, fontSize: 12)),
                        Text(tr('$days/$total hari', '$days/$total days'), style: const TextStyle(color: Colors.white, fontSize: 12)),
                      ]),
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
                    Text(app.iotOnline ? tr('${off.length} sensor tidak terhubung', '${off.length} sensors not connected') : tr('Perangkat IoT tidak terhubung', 'IoT device not connected'),
                        style: const TextStyle(fontWeight: FontWeight.w800)),
                    Text(
                        app.iotOnline
                            ? off.map(AppState.deviceName).join(', ')
                            : tr('Data tidak dapat diperbarui. Nilai terakhir tidak ditampilkan sebagai data terkini.', 'Data cannot be updated. The last values are not shown as current data.'),
                        style: const TextStyle(fontSize: 12, color: Colors.black54)),
                    if (app.sensorError != null)
                      Padding(padding: const EdgeInsets.only(top: 4), child: Text(app.sensorError!, style: const TextStyle(fontSize: 12, color: Color(0xFFB02A2A), fontWeight: FontWeight.w600))),
                    Row(children: [
                      TextButton(onPressed: app.reconnectDevices, child: Text(tr('Coba lagi', 'Try again'))),
                      TextButton(onPressed: () => go(context, const DevicesPage()), child: Text(tr('Kelola perangkat', 'Manage devices'))),
                    ]),
                  ])),
                ])),
              cardBox(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                  Flexible(
                      child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(tr('Perubahan Kesehatan', 'Health Change'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)))),
                  const SizedBox(width: 8),
                  seg(isEn ? const ['W', 'M', 'Y'] : const ['M', 'B', 'T'], period, (i) => setState(() => period = i)),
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
                Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Text(lbl[period].$1, style: const TextStyle(fontSize: 12)), const SizedBox(width: 6), Flexible(
                      child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(tr('Bar oranye: ada indikasi penyakit', 'Orange bar: signs of disease'), style: const TextStyle(fontSize: 12, color: Colors.black54)))), const SizedBox(width: 6), Text(lbl[period].$2, style: const TextStyle(fontSize: 12))]),
              ])),
              cardBox(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, runSpacing: 8, children: [
                  Text(tr('Kondisi Lingkungan', 'Environmental Conditions'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                  // Diperkecil otomatis di layar sempit agar tidak overflow.
                  FittedBox(
                      fit: BoxFit.scaleDown,
                      child: seg([tr('Suhu', 'Temp'), tr('Lembap Udara', 'Air Humidity'), tr('Lembap Tanah', 'Soil Moisture'), 'pH'], env, (i) => setState(() => env = i))),
                ]),
                const SizedBox(height: 8),
                Row(children: [
                  Text(envNow, style: const TextStyle(fontSize: 30, fontWeight: FontWeight.bold)),
                  const SizedBox(width: 8),
                  Text(envOn ? trend : tr('sensor tidak tersedia', 'sensor unavailable'), style: TextStyle(color: envOn ? kGreen : Colors.black54)),
                ]),
                SizedBox(
                  height: 120, width: double.infinity,
                  child: pts.length < 2
                      ? Center(child: Text(tr('Mengumpulkan data sensor…', 'Collecting sensor data…'), style: const TextStyle(color: Colors.black54)))
                      : CustomPaint(painter: _LinePainter(pts)),
                ),
                if (sensorLog.length >= 2) Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Text(fmtHm(sensorLog.first.$2)), Text(t == null ? '' : fmtHm(t))]),
              ])),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
                child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                  Text(tr('Data Sensor IoT', 'IoT Sensor Data'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: kDark)),
                  Text(tr('${app.activeDevices} aktif · geser ›', '${app.activeDevices} active · swipe ›'), style: const TextStyle(color: kGreen, fontWeight: FontWeight.w700)),
                ]),
              ),
              SizedBox(
                height: 250,
                child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16), children: [
                  for (final sp in sensorSpecs) _GaugeCard(sp, d.of(sp.key), app.sensorOn(sp.key)),
                ]),
              ),
              Padding(padding: const EdgeInsets.fromLTRB(20, 8, 20, 0), child: Text(
                      t == null
                          ? tr('Belum ada pembacaan sensor.', 'No sensor readings yet.')
                          : tr('Pembacaan sensor terakhir: ${fmtTime(t)}, ${fmtDate(t)}${app.sensorFresh ? "" : " (belum diperbarui)"}${useFirebase ? "" : " · data simulasi"}',
                              'Last sensor reading: ${fmtTime(t)}, ${fmtDate(t)}${app.sensorFresh ? "" : " (not updated)"}${useFirebase ? "" : " · simulated data"}'),
                      style: const TextStyle(color: Colors.black54, fontSize: 12))),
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
            ? pill(ok ? 'Optimal' : tr('Perlu cek', 'Check'), bg: ok ? kChip : const Color(0xFFF6DDB0), fg: ok ? kDark : const Color(0xFF8A5A00), size: 14)
            : pill(tr('Tidak tersedia', 'Unavailable'), bg: const Color(0xFFEEEEEE), fg: Colors.black54, size: 14),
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
