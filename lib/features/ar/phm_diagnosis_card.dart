// Kolom "Hasil Diagnosis" PHM v5 di halaman Scan AR.
// Menampilkan empat bagian output PHM (kontrak data bagian 5):
//   1. kondisi/indikasi tanaman (+ keyakinan dan tingkat risiko),
//   2. narasi singkat hubungan SC–IoT,
//   3. faktor lingkungan yang berkaitan (relasi tiap faktor terhadap penyakit),
//   4. saran tindakan yang dapat dilakukan petani,
// lalu catatan dan disclaimer NFR-20.
import 'package:flutter/material.dart';

import '../../l10n.dart';
import '../../ml/plant_health_model.dart';

const _kDark = Color(0xFF1B1F1A);

Color riskColor(String risk) => switch (risk) {
      'tinggi' => const Color(0xFFD32F2F),
      'sedang' => const Color(0xFFF57C00),
      'rendah' => const Color(0xFF2E7D32),
      _ => const Color(0xFF757575),
    };

Color termColor(String term) => switch (term) {
      'indikasi' => const Color(0xFFD32F2F),
      'dugaan' => const Color(0xFFF57C00),
      'tampak sehat' => const Color(0xFF2E7D32),
      _ => const Color(0xFF757575),
    };

(IconData, Color, String) relationStyle(String relation) => switch (relation) {
      'mendukung' => (Icons.trending_up_rounded, const Color(0xFFF57C00), tr('Mendukung', 'Favorable')),
      'tidak_mendukung' => (Icons.trending_flat_rounded, const Color(0xFF2E7D32), tr('Tidak mendukung', 'Not favorable')),
      'perlu_diperhatikan' => (Icons.priority_high_rounded, const Color(0xFFF9A825), tr('Perlu diperhatikan', 'Needs attention')),
      'tidak_berkaitan' => (Icons.link_off_rounded, const Color(0xFF757575), tr('Tidak berkaitan', 'Not related')),
      _ => (Icons.help_outline_rounded, const Color(0xFF9E9E9E), tr('Tidak dapat dinilai', 'Cannot be assessed')),
    };

IconData actionIcon(String category) => switch (category) {
      'pemeriksaan_lanjutan' => Icons.search_rounded,
      'air' => Icons.water_drop_outlined,
      'lingkungan' => Icons.eco_outlined,
      'pemupukan' => Icons.grass_rounded,
      'pengendalian' => Icons.shield_outlined,
      _ => Icons.visibility_outlined,
    };

class PhmDiagnosisPlaceholder extends StatelessWidget {
  const PhmDiagnosisPlaceholder({super.key});

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: const Color(0xFFF3F7EC), borderRadius: BorderRadius.circular(14)),
        child: Text(
          tr('Hasil Diagnosis akan muncul di sini setelah pindaian tervalidasi: kondisi tanaman, kaitannya dengan '
              'data sensor, tingkat risiko, dan saran tindakan.',
              'The Diagnosis Result appears here after a scan is validated: plant condition, its link with '
              'sensor data, risk level, and suggested actions.'),
          style: const TextStyle(fontSize: 12.5, color: Colors.black54),
        ),
      );
}

class PhmDiagnosisCard extends StatelessWidget {
  final PlantHealthResult r;
  final bool open;
  final VoidCallback? onToggle;
  const PhmDiagnosisCard(this.r, {super.key, this.open = true, this.onToggle});

  static Widget _section(String title) => Padding(
        padding: const EdgeInsets.only(top: 10, bottom: 4),
        child: Text(title, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Colors.black54, letterSpacing: 0.4)),
      );

  @override
  Widget build(BuildContext context) {
    final tc = termColor(r.term);
    final rc = riskColor(r.risk);
    final narrative = healthNarrative(r);
    final links = r.links;
    final quality = [
      for (final f in r.fields.values)
        if (f.quality == 'di_luar_rentang' || f.quality == 'macet') f,
    ];
    final values = sensorSummaryText(r);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: const Color(0xFFF7F9F3),
        borderRadius: BorderRadius.circular(14),
        border: Border(left: BorderSide(color: tc, width: 4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          // ---- 1. kondisi + risiko
          InkWell(
            onTap: onToggle,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(tr('HASIL DIAGNOSIS', 'DIAGNOSIS RESULT'), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Colors.black45, letterSpacing: 0.6)),
                      const SizedBox(height: 2),
                      Text(healthTitle(r), style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: tc)),
                      if (r.term != 'belum dapat dipastikan')
                        Text(tr('Keyakinan ${levelName(r.level)} (${(r.score * 100).round()}%)', '${levelName(r.level)} confidence (${(r.score * 100).round()}%)'),
                            style: const TextStyle(fontSize: 12, color: Colors.black54)),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(color: rc.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(20)),
                  child: Text(tr('Risiko ${kNamaRisiko[r.risk]!.toLowerCase()}', '${kNamaRisiko[r.risk]} risk'),
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: rc)),
                ),
                if (onToggle != null)
                  Icon(open ? Icons.expand_less : Icons.expand_more, color: Colors.black45),
              ],
            ),
          ),
          const SizedBox(height: 6),
          // ---- 2. narasi hubungan SC–IoT
          Text(narrative, style: const TextStyle(fontSize: 13, height: 1.35, color: _kDark), maxLines: open ? null : 3, overflow: open ? null : TextOverflow.ellipsis),
          if (open) ...[
            // ---- 3. faktor lingkungan
            if (links.isNotEmpty || quality.isNotEmpty || values.isNotEmpty) ...[
              _section(tr('FAKTOR LINGKUNGAN', 'ENVIRONMENTAL FACTORS')),
              if (values.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text('Sensor${r.freshness == 'terlambat' ? tr(' (bukan data terkini)', ' (not current)') : ''}: $values',
                      style: const TextStyle(fontSize: 12, color: Colors.black54)),
                ),
              for (final l in links) _LinkRow(l),
              for (final f in quality)
                _Row(Icons.sensors_off_outlined, const Color(0xFFD32F2F), tr('Periksa sensor', 'Check sensor'),
                    PlantHealthResult.qualityText(f)),
            ],
            // ---- 4. saran tindakan
            if (r.actions.isNotEmpty) ...[
              _section(tr('SARAN TINDAKAN', 'SUGGESTED ACTIONS')),
              for (final a in r.actions)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(actionIcon(a.category), size: 16, color: const Color(0xFF2E7D32)),
                      const SizedBox(width: 6),
                      Expanded(child: Text(a.text, style: const TextStyle(fontSize: 13, color: _kDark))),
                    ],
                  ),
                ),
            ],
            // ---- catatan
            if (r.notes.isNotEmpty) ...[
              _section(tr('CATATAN', 'NOTES')),
              for (final n in r.notes)
                Padding(
                  padding: const EdgeInsets.only(bottom: 2),
                  child: Text('• $n', style: const TextStyle(fontSize: 12, color: Colors.black54)),
                ),
            ],
            const SizedBox(height: 6),
            Text(kDisclaimer, style: const TextStyle(fontSize: 11, fontStyle: FontStyle.italic, color: Colors.black45)),
          ],
        ],
      ),
    );
  }
}

class _LinkRow extends StatelessWidget {
  final PhmLink l;
  const _LinkRow(this.l);

  @override
  Widget build(BuildContext context) {
    final (icon, color, text) = relationStyle(l.relation);
    return _Row(icon, color, text, l.message);
  }
}

class _Row extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String tag, message;
  const _Row(this.icon, this.color, this.tag, this.message);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 5),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(padding: const EdgeInsets.only(top: 1), child: Icon(icon, size: 16, color: color)),
            const SizedBox(width: 6),
            Expanded(
              child: Text.rich(TextSpan(children: [
                TextSpan(text: '$tag · ', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: color)),
                TextSpan(text: message, style: const TextStyle(fontSize: 12.5, color: _kDark)),
              ])),
            ),
          ],
        ),
      );
}
