// Detail hasil Scan: diagnosis kamera, validasi sensor IoT, penyebab daun menguning, dan saran tindakan.
// Dipakai oleh label Scan AR (diketuk), hasil Scan 2D, dan detail Riwayat.
import 'package:flutter/material.dart';

import '../../l10n.dart';
import '../../ml/plant_health_model.dart' show kDisclaimer, kNamaPenyakit;
import '../../ml/sensor_validation.dart';
import 'detection_painter.dart' show kWarnaKelas;

/// Ringkasan satu baris kemungkinan penyakit lain, mis. "Bercak Cokelat 41% · Blas 37%".
String othersText(SensorValidation v) =>
    [for (final o in v.others) '${kNamaPenyakit[o.label] ?? o.label} ${(o.score * 100).round()}%'].join(' · ');

/// Warna latar, warna teks, dan ikon untuk tiap hasil validasi sensor.
(Color, Color, IconData) verdictStyle(String verdict) => switch (verdict) {
      'didukung' || 'sesuai' => (const Color(0xFFDDF0D5), const Color(0xFF1E6B2A), Icons.verified_rounded),
      'sebagian' => (const Color(0xFFF6E7B8), const Color(0xFF7A5600), Icons.rule_rounded),
      'waspada' => (const Color(0xFFF6E7B8), const Color(0xFF7A5600), Icons.warning_amber_rounded),
      'tidak_didukung' => (const Color(0xFFFBDADA), const Color(0xFFB02A2A), Icons.help_outline_rounded),
      _ => (const Color(0xFFEEEEEE), Colors.black54, Icons.sensors_off_rounded),
    };

class VerdictPill extends StatelessWidget {
  final SensorValidation v;
  final double size;
  const VerdictPill(this.v, {super.key, this.size = 12.5});

  @override
  Widget build(BuildContext context) {
    final (bg, fg, icon) = verdictStyle(v.verdict);
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 4, 10, 4),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(14)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: size + 3, color: fg),
        const SizedBox(width: 5),
        Flexible(child: Text(v.headline, style: TextStyle(fontSize: size, fontWeight: FontWeight.w800, color: fg))),
      ]),
    );
  }
}

/// Isi validasi sensor: ringkasan, hasil tiap sensor, dan penyebab daun menguning.
class SensorCheckView extends StatelessWidget {
  final SensorValidation v;
  const SensorCheckView(this.v, {super.key});

  static (IconData, Color) _icon(CheckState s) => switch (s) {
        CheckState.mendukung => (Icons.check_circle_rounded, const Color(0xFF2E7D32)),
        CheckState.tidakMendukung => (Icons.remove_circle_outline_rounded, const Color(0xFFB02A2A)),
        CheckState.catatan => (Icons.info_outline_rounded, const Color(0xFF7A5600)),
        CheckState.tidakAda => (Icons.sensors_off_rounded, Colors.black38),
        CheckState.normal => (Icons.circle_outlined, Colors.black38),
      };

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        VerdictPill(v),
        const SizedBox(height: 6),
        Text(v.summary, style: const TextStyle(fontSize: 13.5)),
        for (final c in v.checks)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(_icon(c.state).$1, size: 18, color: _icon(c.state).$2),
              const SizedBox(width: 8),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${c.sensor}: ${c.value}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                  Text(c.text, style: const TextStyle(fontSize: 12.5, color: Colors.black54)),
                ]),
              ),
            ]),
          ),
        if (v.yellowing) ...[
          const SizedBox(height: 12),
          Text(tr('Daun menguning (±${v.yellowPct}% area kuning): kemungkinan penyebab', 'Yellowing leaves (±${v.yellowPct}% yellow area): possible causes'),
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
          for (final c in v.causes)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('•  ', style: TextStyle(fontSize: 13)),
                Expanded(child: Text(c, style: const TextStyle(fontSize: 12.5))),
              ]),
            ),
        ],
        if (v.others.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text(tr('Kemungkinan penyakit lain', 'Other possible diseases'), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
          const SizedBox(height: 2),
          Text(tr('Juga terdeteksi kamera dengan keyakinan lebih rendah. Diagnosis utama tetap hasil di atas.', 'Also detected by the camera with lower confidence. The main diagnosis is still the result above.'),
              style: const TextStyle(fontSize: 12, color: Colors.black54)),
          for (final o in v.others) _AltRow(o),
        ],
      ]);
}

class _AltRow extends StatelessWidget {
  final AltDiagnosis o;
  const _AltRow(this.o);

  @override
  Widget build(BuildContext context) {
    final (bg, fg, icon) = verdictStyle(o.verdict);
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: Colors.black12)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Container(width: 10, height: 10, decoration: BoxDecoration(color: kWarnaKelas[o.label] ?? Colors.grey, shape: BoxShape.circle)),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${kNamaPenyakit[o.label] ?? o.label} · ${(o.score * 100).round()}%',
                style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            Container(
              padding: const EdgeInsets.fromLTRB(6, 2, 8, 2),
              decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(icon, size: 13, color: fg),
                const SizedBox(width: 4),
                Flexible(child: Text(o.headline, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: fg))),
              ]),
            ),
            if (o.summary.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(o.summary, style: const TextStyle(fontSize: 12, color: Colors.black54)),
            ],
          ]),
        ),
      ]),
    );
  }
}

/// Lembar detail hasil Scan (bottom sheet).
Future<void> showScanDetail(
  BuildContext context, {
  required String title,
  required String status,
  int? conf,
  String? level,
  required List<String> advice,
  SensorValidation? check,
  Color color = const Color(0xFF2E6B34),
}) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.72,
        minChildSize: 0.4,
        maxChildSize: 0.95,
        builder: (_, scroll) => ScanDetailBody(
          title: title,
          status: status,
          conf: conf,
          level: level,
          advice: advice,
          check: check,
          color: color,
          controller: scroll,
        ),
      ),
    );

class ScanDetailBody extends StatelessWidget {
  final String title, status;
  final int? conf;
  final String? level;
  final List<String> advice;
  final SensorValidation? check;
  final Color color;
  final ScrollController? controller;
  const ScanDetailBody({
    super.key,
    required this.title,
    required this.status,
    this.conf,
    this.level,
    required this.advice,
    this.check,
    this.color = const Color(0xFF2E6B34),
    this.controller,
  });

  static String statusText(String s) => switch (s) {
        'terindikasi' => tr('Terindikasi', 'Indicated'),
        'sehat' => tr('Sehat', 'Healthy'),
        'waspada' => tr('Waspada', 'Caution'),
        _ => tr('Tidak pasti', 'Uncertain'),
      };

  Widget _cap(String t) => Padding(
        padding: const EdgeInsets.only(top: 18, bottom: 8),
        child: Text(t, style: const TextStyle(fontSize: 11, color: Colors.black54, letterSpacing: 1, fontWeight: FontWeight.w700)),
      );

  @override
  Widget build(BuildContext context) {
    final c = check;
    return ListView(
      controller: controller,
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 28),
      children: [
        Center(child: Container(width: 40, height: 4, decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(2)))),
        const SizedBox(height: 14),
        Row(children: [
          Container(width: 14, height: 14, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
          const SizedBox(width: 10),
          Expanded(child: Text(title, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800))),
        ]),
        const SizedBox(height: 4),
        Text(
          '${statusText(status)}${conf == null ? '' : tr(' · keyakinan $conf%', ' · confidence $conf%')}${level == null ? '' : ' (${levelName(level)})'}',
          style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        Text(
          tr('Diagnosis dari kamera: YOLO dan MobileNetV3 mencocokkan gambar dengan dataset gambar penyakit padi.',
              'Camera diagnosis: YOLO and MobileNetV3 match the image against a dataset of rice disease images.'),
          style: const TextStyle(fontSize: 12, color: Colors.black54),
        ),
        _cap(tr('VALIDASI SENSOR IoT', 'IoT SENSOR VALIDATION')),
        if (c == null)
          Text(tr('Belum ada validasi sensor untuk hasil ini.', 'No sensor validation for this result yet.'), style: const TextStyle(fontSize: 13))
        else
          SensorCheckView(c),
        _cap(tr('SARAN TINDAKAN', 'SUGGESTED ACTIONS')),
        for (final (i, a) in advice.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(width: 22, child: Text('${i + 1}.', style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700))),
              Expanded(child: Text(a, style: const TextStyle(fontSize: 13.5))),
            ]),
          ),
        const SizedBox(height: 10),
        Text(kDisclaimer, style: const TextStyle(fontSize: 11, color: Colors.black45)),
      ],
    );
  }
}
