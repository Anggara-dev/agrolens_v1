import 'package:flutter/material.dart';
import '../l10n.dart';
import '../data.dart';
import '../features/scan_live/app_bridge.dart';
import '../features/scan_live/detection_painter.dart';
import '../ml/plant_health_model.dart' show PlantHealthConfig, kNamaPenyakit;
import '../state.dart';
import 'common.dart';
import 'scan.dart';

/// Gambar frame saat Scan tervalidasi + kotak deteksi. null bila gambar tidak ada
/// (mis. aplikasi sudah ditutup — gambar disimpan di memori, teks & kotak tersimpan permanen).
Widget? scanImageOf(ScanRecord r) {
  final t = scanThumbs[r.time.millisecondsSinceEpoch];
  if (t == null) return null;
  return AspectRatio(
    aspectRatio: t.width / t.height,
    child: Stack(fit: StackFit.expand, children: [
      Image.memory(t.png, fit: BoxFit.fill, gaplessPlayback: true),
      CustomPaint(painter: DetectionPainter(r.dets)),
    ]),
  );
}

String adviceFor(ScanRecord r) =>
    r.advice ??
    (switch (r.status) {
      'gangguan' => tr('Terindikasi penyakit. Periksa daun dan batang, ikuti saran pengendalian dari penyuluh, dan scan ulang dalam 2–3 hari.',
          'Disease indicated. Check leaves and stems, follow the control advice from your extension officer, and rescan in 2–3 days.'),
      'pantau' => tr('Ada tanda ringan. Pantau kondisi dan scan ulang besok.', 'Mild signs. Monitor the condition and rescan tomorrow.'),
      _ => tr('Kondisi baik. Lanjutkan perlakuan dan periksa ulang besok.', 'Good condition. Continue the current care and check again tomorrow.'),
    });

/// Judul rekaman Riwayat. Hasil model (ada label kelas) dinamai ulang sesuai bahasa aktif, jadi
/// rekaman lama pun ikut berganti; rekaman tanpa label memakai judul yang tersimpan.
String recordTitle(ScanRecord r) {
  final l = r.label;
  if (l == null || !kNamaPenyakit.containsKey(l)) return r.title;
  return l == 'Healthy' ? tr('Padi Sehat', 'Healthy Rice') : kNamaPenyakit[l]!;
}

class RecordTile extends StatelessWidget {
  final ScanRecord r;
  const RecordTile(this.r, {super.key});
  @override
  Widget build(BuildContext context) {
    final st = statusStyle(r.status);
    return InkWell(
      onTap: () => go(context, RecordDetailPage(r)),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(children: [
          Container(width: 48, height: 48, decoration: BoxDecoration(color: kChip, borderRadius: BorderRadius.circular(14)), child: Icon(r.pest ? Icons.bug_report : Icons.eco, color: kGreen)),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(recordTitle(r), style: const TextStyle(fontWeight: FontWeight.w600)),
            Text('${fmtDate(r.time)} • ${tr('Skor', 'Score')} ${r.score}%${r.fromAr ? ' • Scan AR' : ''}', style: const TextStyle(color: Colors.black54, fontSize: 12)),
          ])),
          pill(st.label, bg: st.bg, fg: st.fg, size: 11),
        ]),
      ),
    );
  }
}

class RecordCard extends StatelessWidget {
  final ScanRecord r;
  const RecordCard(this.r, {super.key});
  Widget _cap(String t) => Padding(padding: const EdgeInsets.only(top: 14), child: Text(t, style: const TextStyle(fontSize: 11, color: Colors.black54, letterSpacing: 1)));
  Widget _metric(String l, int v) => Column(children: [
        const SizedBox(height: 8),
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Text(l), Text('$v%', style: const TextStyle(fontWeight: FontWeight.bold))]),
        const SizedBox(height: 4),
        ClipRRect(borderRadius: BorderRadius.circular(6), child: LinearProgressIndicator(value: v / 100, minHeight: 7, color: const Color(0xFF8DC21F), backgroundColor: Colors.black12)),
      ]);
  /// Nilai sensor riwayat: '–' bila tidak tersedia, ditandai '⚠' bila di luar rentang / macet.
  static String _sv(ScanRecord r, String key, String? v) {
    if (v == null) return '–';
    final q = r.sensorQuality?[key];
    return (q == 'di_luar_rentang' || q == 'macet') ? '$v ⚠' : v;
  }

  Widget _chip(String l, String v) => Container(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10), decoration: BoxDecoration(color: const Color(0xFFEFEFE8), borderRadius: BorderRadius.circular(14)), child: Column(children: [Text(l, style: const TextStyle(fontSize: 12)), Text(v, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16))]));

  @override
  Widget build(BuildContext context) {
    final st = statusStyle(r.status);
    return cardBox(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: Container(width: 64, height: 64, color: const Color(0xFF2E5A1E), child: const Icon(Icons.grass, color: Color(0xFFE0A93B))),
        ),
        const SizedBox(width: 14),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(recordTitle(r), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
          Text('🕒 ${fmtTime(r.time)} · ${tr('Skor', 'Score')} ${r.score}%${r.fromAr ? ' · Scan AR' : ''}', style: const TextStyle(color: Colors.black54, fontSize: 12)),
        ])),
        pill(st.label, bg: st.bg, fg: st.fg, size: 11),
      ]),
      const Divider(height: 28),
      if (scanImageOf(r) case final img?) ...[
        ClipRRect(borderRadius: BorderRadius.circular(18), child: img),
        const SizedBox(height: 4),
      ],
      _cap(tr('HASIL COMPUTER VISION', 'COMPUTER VISION RESULT')),
      _metric(tr('Area bebas bercak', 'Spot-free area'), r.spot),
      _metric(tr('Kematangan malai', 'Panicle maturity'), r.maturity),
      const SizedBox(height: 6),
      Text(r.note, style: const TextStyle(fontSize: 12, color: Colors.black54)),
      _cap('HEALTH ASSESSMENT'),
      _metric(tr('Skor kesehatan tanaman', 'Plant health score'), r.score),
      if (r.term != null) ...[
        const SizedBox(height: 8),
        Text('${tr('Kondisi', 'Condition')}: ${termName(r.term)}${r.risk == null ? '' : tr(' · risiko ${riskName(r.risk)}', ' · ${riskName(r.risk)} risk')}',
            style: const TextStyle(fontWeight: FontWeight.w600)),
        if (r.hst != null || r.phase != null)
          Text(
              '${tr('Umur', 'Age')} ${r.hst == null ? '–' : tr('${r.hst} HST', '${r.hst} DAP')}${r.phase == null ? '' : tr(' · fase ${phaseName(r.phase)}', ' · ${phaseName(r.phase)} stage')}${r.variety == null ? '' : ' · ${r.variety}'}',
              style: const TextStyle(fontSize: 12, color: Colors.black54)),
      ],
      if (r.conf != null) _metric('${tr('Skor keyakinan', 'Confidence score')}${r.level == null ? '' : ' (${levelName(r.level)})'}', r.conf!),
      _cap(tr('DATA SENSOR SAAT PEMERIKSAAN', 'SENSOR DATA AT INSPECTION')),
      const SizedBox(height: 8),
      // PHM v5: nilai yang tidak tersedia ditampilkan '–' (tanpa angka bawaan), yang bermasalah diberi tanda.
      Wrap(spacing: 8, runSpacing: 8, children: [
        _chip(tr('Suhu', 'Temperature'), _sv(r, 'temp', r.temp == null ? null : app.temp(r.temp!))),
        _chip(tr('Kelembapan Udara', 'Air Humidity'), _sv(r, 'hum', r.hum == null ? null : '${r.hum!.round()}%')),
        _chip('pH', _sv(r, 'ph', r.ph == null ? null : decStr(r.ph!))),
        _chip(tr('Kelembapan Tanah', 'Soil Moisture'), _sv(r, 'soil', r.soil == null ? null : '${r.soil!.round()}%')),
      ]),
      if (const {'usang', 'tidak_valid', 'tidak_tersedia'}.contains(r.sensorFreshness))
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
              r.sensorFreshness == 'tidak_valid'
                  ? tr('Waktu data sensor lebih maju dari waktu pemindaian; data tidak dipakai dalam diagnosis.', 'The sensor data time is ahead of the scan time; not used in the diagnosis.')
                  : r.sensorFreshness == 'usang'
                  ? tr('Data sensor lebih dari 3 jam; tidak dipakai dalam diagnosis.', 'Sensor data is older than 3 hours; not used in the diagnosis.')
                  : tr('Diagnosis tanpa data sensor.', 'Diagnosis without sensor data.'),
              style: const TextStyle(fontSize: 11, color: Colors.black54)),
        ),
      const SizedBox(height: 8),
      // FR-32 / NFR-09: waktu pembacaan sensor, ditandai bila bukan data terkini saat pemeriksaan.
      if (r.sensorAt != null)
        Text(
            '${tr('Data sensor dibaca', 'Sensor data read')} ${fmtDate(r.sensorAt!)}, ${fmtTime(r.sensorAt!)}${r.time.difference(r.sensorAt!) > const PlantHealthConfig().sensorMaxAge ? tr(' · bukan data terkini', ' · not current data') : ''}',
            style: const TextStyle(fontSize: 11, color: Colors.black54)),
      Text(
          '${tr('Diperiksa', 'Inspected')} ${fmtDate(r.time)}, ${fmtTime(r.time)}${r.validSec == null ? "" : tr(" · tervalidasi dalam ${decStr(r.validSec!)} detik", " · validated in ${decStr(r.validSec!)} s")}${r.fromAr ? ' · Scan AR' : ''} · ${r.model}',
          style: const TextStyle(fontSize: 11, color: Colors.black45)),
      _cap(tr('REKOMENDASI AI', 'AI RECOMMENDATION')),
      const SizedBox(height: 8),
      Container(
        width: double.infinity, padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), gradient: const LinearGradient(colors: [Color(0xFFF6F8D8), Color(0xFFF3E4F6)])),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(tr('✨ Saran tindakan', '✨ Suggested actions'), style: const TextStyle(fontWeight: FontWeight.bold)), const SizedBox(height: 4), Text(adviceFor(r))]),
      ),
    ]));
  }
}

class RecordDetailPage extends StatelessWidget {
  final ScanRecord r;
  const RecordDetailPage(this.r, {super.key});
  @override
  Widget build(BuildContext context) => SubPage(
        title: tr('Detail Pemeriksaan', 'Inspection Detail'),
        action: IconButton(
          icon: const Icon(Icons.delete_outline),
          onPressed: () {
            app.update(() => app.records.remove(r));
            Navigator.pop(context);
          },
        ),
        children: [
          RecordCard(r),
        ],
      );
}

class AllRecordsPage extends StatelessWidget {
  const AllRecordsPage({super.key});
  @override
  Widget build(BuildContext context) => SubPage(title: tr('Semua Pemeriksaan', 'All Inspections'), children: [
        AnimatedBuilder(
          animation: app,
          builder: (_, __) => cardBox(app.records.isEmpty
              ? Padding(padding: const EdgeInsets.all(20), child: Center(child: Text(tr('Belum ada riwayat.', 'No history yet.'))))
              : Column(children: [for (final r in app.records) RecordTile(r)])),
        ),
      ]);
}

class HistoryPage extends StatefulWidget {
  const HistoryPage({super.key});
  @override
  State<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<HistoryPage> {
  DateTime sel = DateTime.now();
  static List<String> get names => isEn ? const ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'] : const ['Min', 'Sen', 'Sel', 'Rab', 'Kam', 'Jum', 'Sab'];

  Widget _bar(String l, double v, Color c) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(l, style: const TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          ClipRRect(borderRadius: BorderRadius.circular(6), child: LinearProgressIndicator(value: v.clamp(0.0, 1.0).toDouble(), minHeight: 6, color: c, backgroundColor: Colors.black12)),
        ]),
      );

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: app,
        builder: (_, __) => ValueListenableBuilder<SensorData>(
          valueListenable: sensorNotifier,
          builder: (_, s, __) {
            final now = DateTime.now();
            final start = DateTime(now.year, now.month, now.day).subtract(Duration(days: now.weekday % 7));
            final days = List.generate(7, (i) => start.add(Duration(days: i)));
            final dayRecs = app.records.where((r) => sameDay(r.time, sel)).toList();
            final shown = dayRecs.isEmpty ? null : dayRecs.first;
            final score = (shown ?? app.latest)?.score ?? 0;

            Widget day(DateTime d) {
              final off = d.isAfter(now);
              final recs = app.records.where((r) => sameDay(r.time, d)).toList();
              final ring = off ? Colors.black12 : recs.isEmpty ? Colors.black26 : (recs.first.score < 90 ? Colors.orange : const Color(0xFF8DC21F));
              final isSel = sameDay(d, sel);
              return GestureDetector(
                onTap: off ? null : () => setState(() => sel = d),
                child: Column(children: [
                  Text(names[d.weekday % 7], style: TextStyle(color: off ? Colors.black26 : Colors.black87)),
                  const SizedBox(height: 6),
                  Container(
                    width: 40, height: 40, alignment: Alignment.center,
                    decoration: BoxDecoration(shape: BoxShape.circle, color: isSel ? const Color(0xFF8DC21F) : Colors.transparent, border: Border.all(color: ring, width: 2)),
                    child: Text('${d.day}', style: TextStyle(fontWeight: FontWeight.w600, color: off ? Colors.black26 : (isSel ? Colors.white : Colors.black87))),
                  ),
                ]),
              );
            }

            return SafeArea(
              bottom: false,
              child: ListView(padding: const EdgeInsets.only(top: 8, bottom: 100), children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                    GestureDetector(onTap: () => tabIndex.value = 0, child: const CircleAvatar(backgroundColor: Colors.white, child: Icon(Icons.chevron_left, color: Colors.black))),
                    Text(tr('Riwayat', 'History'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                    PopupMenuButton<String>(
                      onSelected: (v) {
                        if (v == 'all') {
                          go(context, const AllRecordsPage());
                        } else {
                          app.update(() => app.records.clear());
                        }
                      },
                      itemBuilder: (_) => [
                        PopupMenuItem(value: 'all', child: Text(tr('Lihat semua', 'View all'))),
                        PopupMenuItem(value: 'clear', child: Text(tr('Hapus semua riwayat', 'Delete all history'))),
                      ],
                      child: const CircleAvatar(backgroundColor: Colors.white, child: Icon(Icons.more_vert, color: Colors.black)),
                    ),
                  ]),
                ),
                Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
                    child: Text(
                        app.land == null ? tr('Lahan Sawah · Padi · 2 ha', 'Rice Field · Rice · 2 ha') : '${app.land!.name} · ${tr('Padi', 'Rice')} · ${app.land!.areaText}',
                        style: const TextStyle(color: Colors.black54))),
                Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [for (final d in days) day(d)])),
                const SizedBox(height: 20),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Row(children: [
                    SizedBox(
                      width: 170, height: 170,
                      child: Stack(alignment: Alignment.center, children: [
                        SizedBox(width: 170, height: 170, child: CircularProgressIndicator(value: score / 100, strokeWidth: 16, color: const Color(0xFF8DC21F), backgroundColor: const Color(0xFFD99A1E))),
                        Column(mainAxisSize: MainAxisSize.min, children: [
                          Text(tr('Skor terbaru', 'Latest score'), style: const TextStyle(fontSize: 12)),
                          Text('$score', style: const TextStyle(fontSize: 46, fontWeight: FontWeight.w800)),
                          Text(tr('dari 100', 'out of 100'), style: const TextStyle(fontSize: 12)),
                        ]),
                      ]),
                    ),
                    const SizedBox(width: 20),
                    Expanded(child: Column(children: [
                      _bar('${app.temp(s.temp)} ${tr('Suhu', 'Temperature')}', (s.temp - 20) / 15, const Color(0xFF8DC21F)),
                      _bar('${s.soil.round()}% ${tr('Kelembapan tanah', 'Soil moisture')}', s.soil / 100, Colors.orange),
                      _bar('${decStr(s.ph)} ${tr('pH tanah', 'Soil pH')}', s.ph / 14, Colors.purple),
                    ])),
                  ]),
                ),
                GestureDetector(
                  onTap: () => go(context, const ScanPage()),
                  child: Container(
                    margin: const EdgeInsets.fromLTRB(16, 20, 16, 14), padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(borderRadius: BorderRadius.circular(22), border: Border.all(color: Colors.black12)),
                    child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                      Text(tr('Periksa daun sekarang', 'Check leaves now'), style: const TextStyle(color: Colors.black54, fontSize: 16)),
                      const Icon(Icons.camera_alt),
                    ]),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(children: [
                    Expanded(child: Container(padding: const EdgeInsets.all(16), decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(22)), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(tr('Konsistensi periksa', 'Inspection streak')), const SizedBox(height: 8), Text(tr('${app.streak} hari ✓', '${app.streak} days ✓'), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Color(0xFF7DB51A)))]))),
                    const SizedBox(width: 12),
                    Expanded(child: Container(padding: const EdgeInsets.all(16), decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(22)), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(tr('Total bulan ini', 'Total this month')), const SizedBox(height: 8), Text(tr('${app.monthCount} pemeriksaan', '${app.monthCount} inspections'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold))]))),
                  ]),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 22, 20, 8),
                  child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                    Text(tr('Pemeriksaan', 'Inspections'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                    Text('${sameDay(sel, now) ? tr("Hari ini, ", "Today, ") : ""}${fmtDate(sel)} · ${dayRecs.length} data', style: const TextStyle(color: Colors.black54)),
                  ]),
                ),
                if (shown != null)
                  RecordCard(shown)
                else
                  cardBox(Column(children: [
                    const SizedBox(height: 8),
                    Text(tr('Belum ada pemeriksaan di tanggal ini.', 'No inspections on this date.'), style: const TextStyle(color: Colors.black54)),
                    TextButton.icon(onPressed: () => go(context, const ScanPage()), icon: const Icon(Icons.center_focus_strong), label: Text(tr('Scan sekarang', 'Scan now'))),
                  ])),
                cardBox(Column(children: [
                  Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                    Text(tr('Riwayat Pemeriksaan', 'Inspection History'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                    GestureDetector(onTap: () => go(context, const AllRecordsPage()), child: Text(tr('Lihat semua ›', 'View all ›'), style: const TextStyle(color: kGreen))),
                  ]),
                  if (app.records.isEmpty) Padding(padding: const EdgeInsets.all(16), child: Text(tr('Belum ada riwayat.', 'No history yet.'))),
                  for (final r in app.records.take(3)) RecordTile(r),
                ])),
              ]),
            );
          },
        ),
      );
}
