import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../data.dart';
import '../state.dart';
import 'common.dart';

class MonitorPage extends StatefulWidget {
  const MonitorPage({super.key});
  @override
  State<MonitorPage> createState() => _MonitorPageState();
}

class _MonitorPageState extends State<MonitorPage> {
  int period = 1, env = 0;

  // MOCK series (ganti dengan data historis dari backend)
  static const List<List<double>> health = [
    [.80, .85, .90, .88, .92, .90, .92],
    [.60, .66, .70, .74, .78, .85, .92, 1.0, .95, .80, .90, .92, .85, .90, .95],
    [.50, .55, .62, .70, .76, .82, .85, .88, .90, .91, .92, .92],
  ];
  static const orange = [3, 9, 5];
  static const lbl = [('7 hari lalu', 'Hari ini'), ('1 Sep', '30 Sep'), ('Jan', 'Des')];
  static const delta = ['▲ 1% dari kemarin', '▼ 2% dari minggu lalu', '▲ 8% dari bulan lalu'];
  static const List<List<double>> envSeries = [
    [26.5, 27, 28.5, 30, 29, 28, 28.5],
    [60, 58, 61, 64, 63, 62, 62],
    [6.3, 6.4, 6.4, 6.5, 6.4, 6.4, 6.4],
  ];

  Widget stat(IconData ic, String l, String v) => Expanded(
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 4), padding: const EdgeInsets.all(12), height: 150,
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
            final h = health[period];
            final score = app.latest?.score ?? 92;
            final envNow = [app.temp(d.temp), '${d.soil.round()}%', d.ph.toStringAsFixed(1)][env];
            final days = app.daysSincePlanting;

            return ListView(padding: EdgeInsets.zero, children: [
              Stack(children: [
                Positioned.fill(child: Container(color: const Color(0xFF7FA34A))),
                Positioned.fill(child: AppImage('monitor_bg', fallback: const SizedBox())),
                Positioned.fill(child: Container(color: const Color(0xFF5E8A33).withOpacity(.55))),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  child: SafeArea(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const SizedBox(height: 8),
                      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                        const Text('LAHAN SAWAH · PADI', style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800)),
                        pill('● live', bg: const Color(0xFFE5484D), fg: Colors.white),
                      ]),
                      Text('2 ha • Tanam ${fmtDate(app.plantDate)}', style: const TextStyle(color: Colors.white70)),
                      const SizedBox(height: 14),
                      Row(children: [stat(Icons.eco, 'Kesehatan tanaman', '$score%'), stat(Icons.water_drop, 'Kondisi air', '85%'), stat(Icons.landscape, 'Kualitas tanah', '74%')]),
                      const SizedBox(height: 14),
                      ClipRRect(borderRadius: BorderRadius.circular(8), child: LinearProgressIndicator(value: days / 110, minHeight: 6, color: kLime, backgroundColor: Colors.white30)),
                      const SizedBox(height: 6),
                      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Text('${110 - days} hari menuju panen', style: const TextStyle(color: Colors.white, fontSize: 12)), Text('$days/110 hari', style: const TextStyle(color: Colors.white, fontSize: 12))]),
                    ]),
                  ),
                ),
              ]),
              const SizedBox(height: 14),
              cardBox(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                  const Flexible(child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text('Perubahan Kesehatan', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)))),
                  const SizedBox(width: 8),
                  seg(const ['M', 'B', 'T'], period, (i) => setState(() => period = i)),
                ]),
                const SizedBox(height: 8),
                Row(children: [Text('$score%', style: const TextStyle(fontSize: 30, fontWeight: FontWeight.bold)), const SizedBox(width: 10), Text(delta[period], style: TextStyle(color: delta[period].startsWith('▲') ? kGreen : Colors.red))]),
                const SizedBox(height: 10),
                SizedBox(
                  height: 130,
                  child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    for (var i = 0; i < h.length; i++)
                      Expanded(child: Container(margin: const EdgeInsets.symmetric(horizontal: 3), height: 130 * h[i], decoration: BoxDecoration(color: i == orange[period] ? const Color(0xFFE9A94B) : const Color(0xFF4C7F42), borderRadius: BorderRadius.circular(6)))),
                  ]),
                ),
                const SizedBox(height: 6),
                Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Text(lbl[period].$1, style: const TextStyle(fontSize: 12)), const SizedBox(width: 6), const Flexible(child: FittedBox(fit: BoxFit.scaleDown, child: Text('Bar oranye: serangan hama ringan', style: TextStyle(fontSize: 12, color: Colors.black54)))), const SizedBox(width: 6), Text(lbl[period].$2, style: const TextStyle(fontSize: 12))]),
              ])),
              cardBox(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                  const Flexible(child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text('Kondisi Lingkungan', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)))),
                  const SizedBox(width: 8),
                  seg(const ['Suhu', 'Lembap', 'pH'], env, (i) => setState(() => env = i)),
                ]),
                const SizedBox(height: 8),
                Row(children: [Text(envNow, style: const TextStyle(fontSize: 30, fontWeight: FontWeight.bold)), const SizedBox(width: 8), const Text('stabil', style: TextStyle(color: kGreen))]),
                SizedBox(height: 120, width: double.infinity, child: CustomPaint(painter: _LinePainter(envSeries[env]))),
                const Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Text('06.00'), Text('12.00'), Text('18.00'), Text('Sekarang')]),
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
                  for (final sp in sensorSpecs) _GaugeCard(sp, d.of(sp.key)),
                ]),
              ),
              const Padding(padding: EdgeInsets.fromLTRB(20, 8, 20, 0), child: Text('Sensor terakhir sinkron baru saja (data simulasi)', style: TextStyle(color: Colors.black54, fontSize: 12))),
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
  const _GaugeCard(this.sp, this.v);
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
            Positioned.fill(child: CustomPaint(painter: _GaugePainter(sp.frac(v)))),
            Padding(padding: const EdgeInsets.only(bottom: 14), child: Text(app.sv(sp.key, v), style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800, color: kDark))),
          ]),
        ),
        const SizedBox(height: 8),
        pill(ok ? 'Optimal' : 'Perlu cek', bg: ok ? kChip : const Color(0xFFF6DDB0), fg: ok ? kDark : const Color(0xFF8A5A00), size: 14),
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
    final filled = (frac * n).round().clamp(1, n);
    for (var i = 0; i < n; i++) {
      final p = Paint()..style = PaintingStyle.stroke..strokeWidth = 15..strokeCap = StrokeCap.round..color = i < filled ? const Color(0xFF2E6B34) : const Color(0xFFD3E3D8);
      c.drawArc(Rect.fromCircle(center: center, radius: r), math.pi + i * step + .1, step - .2, false, p);
    }
  }

  @override
  bool shouldRepaint(_GaugePainter o) => o.frac != frac;
}
