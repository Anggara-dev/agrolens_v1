// Kolom "Hasil Diagnosis" PHM di halaman Scan AR.
// Urutan isi mengikuti format keluaran PHM:
//   1. nama indikasi/kondisi + status hasil + tingkat risiko
//   2. ringkasan hasil analisis
//   3. gejala visual yang terdeteksi SC (+ ciri khas dari basis pengetahuan untuk dipastikan di lahan)
//   4. skor model SC (bukan peluang tanaman sakit)
//   5. interpretasi kondisi IoT (empat parameter)
//   6. alasan diagnosis (hubungan bukti visual dan kondisi lingkungan)
//   7. tingkat risiko beserta dasarnya
//   8. rekomendasi tindak lanjut
//   9. catatan, keterbatasan, dan disclaimer NFR-20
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

IconData _sensorIcon(String key) => switch (key) {
      'temp' => Icons.thermostat_rounded,
      'hum' => Icons.water_outlined,
      'soil' => Icons.grass_outlined,
      _ => Icons.science_outlined,
    };

class PhmDiagnosisPlaceholder extends StatelessWidget {
  const PhmDiagnosisPlaceholder({super.key});

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: const Color(0xFFF3F7EC), borderRadius: BorderRadius.circular(14)),
        child: Text(
          tr('Hasil Diagnosis akan muncul di sini setelah pindaian tervalidasi: gejala yang ditemukan kamera, kondisi '
                  'lingkungan dari sensor, alasan diagnosis, tingkat risiko, dan saran tindakan.',
              'The Diagnosis Result appears here after a scan is validated: symptoms found by the camera, environmental '
                  'conditions from the sensors, the reasons, risk level, and suggested actions.'),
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

  static Widget _bullet(String text, {Color color = _kDark, double size = 12.5}) => Padding(
        padding: const EdgeInsets.only(bottom: 3),
        child: Text('• $text', style: TextStyle(fontSize: size, color: color)),
      );

  @override
  Widget build(BuildContext context) {
    final tc = termColor(r.term);
    final rc = riskColor(r.risk);
    final kb = r.visual.knowledge;
    final hasDisease = r.label != null && r.label != 'Healthy' && r.term != 'belum dapat dipastikan';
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
          // ---- 1. nama indikasi + status + risiko
          InkWell(
            onTap: onToggle,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(tr('HASIL DIAGNOSIS', 'DIAGNOSIS RESULT'),
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Colors.black45, letterSpacing: 0.6)),
                      const SizedBox(height: 2),
                      Text(healthTitle(r), style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: tc)),
                      const SizedBox(height: 2),
                      Text(phmStatusName(r), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: tc)),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(color: rc.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(20)),
                  child: Text(tr('Risiko ${kNamaRisiko[r.risk]!.toLowerCase()}', '${kNamaRisiko[r.risk]} risk'),
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: rc)),
                ),
                if (onToggle != null) Icon(open ? Icons.expand_less : Icons.expand_more, color: Colors.black45),
              ],
            ),
          ),
          const SizedBox(height: 6),
          // ---- 2. ringkasan
          Text(healthNarrative(r),
              style: const TextStyle(fontSize: 13, height: 1.35, color: _kDark),
              maxLines: open ? null : 3,
              overflow: open ? null : TextOverflow.ellipsis),
          if (open) ...[
            // ---- 3. gejala visual (SC) + basis pengetahuan
            _section(tr('GEJALA VISUAL (KAMERA)', 'VISUAL SYMPTOMS (CAMERA)')),
            Text(r.visual.description, style: const TextStyle(fontSize: 12.5, color: _kDark)),
            if (hasDisease && kb != null) ...[
              const SizedBox(height: 4),
              Text(
                  tr('Ciri khas ${kb.name.toLowerCase()} (${kb.agent}, ${kb.pathogen}) yang perlu dipastikan di lahan:',
                      'Typical signs of ${kb.name.toLowerCase()} (${kb.agent}, ${kb.pathogen}) to confirm in the field:'),
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.black87)),
              for (final s in kb.signs) _bullet(s, size: 12),
              for (final s in kb.lookAlike) _bullet(tr('Bedakan dengan $s', 'Distinguish from $s'), color: Colors.black54, size: 12),
            ],
            if (r.alsoDetected.isNotEmpty)
              Text(
                  tr('Juga terdeteksi: ${r.alsoDetected.map((n) => kNamaPenyakit[n] ?? n).join(', ')}',
                      'Also detected: ${r.alsoDetected.map((n) => kNamaPenyakit[n] ?? n).join(', ')}'),
                  style: const TextStyle(fontSize: 12, color: Colors.black54)),

            // ---- 4. skor model
            _section(tr('SKOR MODEL', 'MODEL SCORE')),
            Text(phmScoreText(r), style: const TextStyle(fontSize: 12.5, color: _kDark)),
            Text(
                tr('Skor menunjukkan kemiripan gambar dengan data latih model, bukan peluang tanaman benar-benar sakit.',
                    'The score shows how similar the image is to the model\'s training data, not the probability that the plant is truly diseased.'),
                style: const TextStyle(fontSize: 11.5, color: Colors.black54)),

            // ---- 5. kondisi IoT
            _section(tr('KONDISI LINGKUNGAN (SENSOR)', 'ENVIRONMENT (SENSORS)')),
            Text(r.relevance.envFinding, style: const TextStyle(fontSize: 12, color: Colors.black54)),
            const SizedBox(height: 4),
            for (final e in r.envReadings) _EnvRow(e),

            // ---- 6. alasan diagnosis
            _section(tr('ALASAN DIAGNOSIS', 'WHY THIS RESULT')),
            for (final e in r.evidence) _bullet(e),
            if (r.relevance.combined && r.relevance.reasons.length > 1)
              _bullet(r.relevance.reasons[1], color: Colors.black54, size: 12),

            // ---- 7. tingkat risiko
            _section(tr('TINGKAT RISIKO', 'RISK LEVEL')),
            Text(
                r.risk == 'tidak_dapat_dinilai'
                    ? tr('Belum dapat dinilai karena ${r.riskReasons.join(', ')}.', 'Cannot be assessed yet because ${r.riskReasons.join(', ')}.')
                    : tr('${kNamaRisiko[r.risk]}: ${r.riskReasons.join(', ')}.', '${kNamaRisiko[r.risk]}: ${r.riskReasons.join(', ')}.'),
                style: TextStyle(fontSize: 12.5, color: rc, fontWeight: FontWeight.w600)),

            // ---- 8. rekomendasi
            if (r.actions.isNotEmpty) ...[
              _section(tr('REKOMENDASI TINDAK LANJUT', 'RECOMMENDED ACTIONS')),
              for (final a in r.actions)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(actionIcon(a.category), size: 16, color: const Color(0xFF2E7D32)),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text.rich(TextSpan(children: [
                          TextSpan(text: a.text, style: const TextStyle(fontSize: 13, color: _kDark)),
                          if (a.sources.isNotEmpty)
                            TextSpan(text: '  [${a.sources.join(', ')}]', style: const TextStyle(fontSize: 10.5, color: Colors.black38)),
                        ])),
                      ),
                    ],
                  ),
                ),
            ],

            // ---- 9. catatan & keterbatasan
            if (r.notes.isNotEmpty || r.limitations.isNotEmpty) ...[
              _section(tr('CATATAN & KETERBATASAN', 'NOTES & LIMITATIONS')),
              for (final n in [...r.notes, ...r.limitations]) _bullet(n, color: Colors.black54, size: 12),
            ],
            const SizedBox(height: 6),
            Text(kDisclaimer, style: const TextStyle(fontSize: 11, fontStyle: FontStyle.italic, color: Colors.black45)),
          ],
        ],
      ),
    );
  }
}

/// Satu parameter sensor: nilai + keadaannya, lalu kaitannya dengan temuan kamera.
class _EnvRow extends StatelessWidget {
  final EnvReading e;
  const _EnvRow(this.e);

  @override
  Widget build(BuildContext context) {
    final (_, color, tag) = e.relation == null
        ? (Icons.circle, e.used ? const Color(0xFF2E7D32) : const Color(0xFF9E9E9E), e.used ? tr('Dipakai', 'Used') : tr('Tidak dipakai', 'Not used'))
        : relationStyle(e.relation!);
    final bad = e.quality == 'di_luar_rentang' || e.quality == 'macet';
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(_sensorIcon(e.key), size: 16, color: bad ? const Color(0xFFD32F2F) : Colors.black54),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text.rich(TextSpan(children: [
              TextSpan(text: '${kNamaSensor[e.key]}: ', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: _kDark)),
              TextSpan(text: e.reading, style: TextStyle(fontSize: 12.5, color: bad ? const Color(0xFFD32F2F) : _kDark)),
              TextSpan(text: '\n$tag · ', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: color)),
              TextSpan(text: e.meaning, style: const TextStyle(fontSize: 11.5, color: Colors.black54)),
            ])),
          ),
        ],
      ),
    );
  }
}

/// Detail diagnosis RINGKAS untuk Scan AR (dibuka lewat "Tekan untuk detailnya"). Hanya lima bagian:
/// hasil diagnosis, ringkasan, gejala visual (SC), tingkat risiko, dan rekomendasi. Semua isi diambil dari
/// hasil PHM yang sudah ada; tidak ada teks diagnosis atau data sensor baru.
class PhmDiagnosisSummary extends StatelessWidget {
  final PlantHealthResult r;
  final int maxActions;
  const PhmDiagnosisSummary(this.r, {super.key, this.maxActions = 3});

  static Widget _label(String t) => Padding(
        padding: const EdgeInsets.only(top: 10, bottom: 3),
        child: Text(t, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: Colors.black54, letterSpacing: 0.4)),
      );

  /// Dua kalimat pertama ringkasan PHM (temuan visual + kaitan lingkungan).
  static String _short(String text, {int sentences = 2}) {
    final parts = text.split(RegExp(r'(?<=[.!?])\s+'));
    return parts.take(sentences).join(' ');
  }

  @override
  Widget build(BuildContext context) {
    final tc = termColor(r.term);
    final rc = riskColor(r.risk);
    final kb = r.visual.knowledge;
    final hasDisease = r.label != null && r.label != 'Healthy' && r.term != 'belum dapat dipastikan';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        // 1. hasil diagnosis
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(healthTitle(r), style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: tc)),
                  Text(phmStatusName(r), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: tc)),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(color: rc.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(20)),
              child: Text(tr('Risiko ${kNamaRisiko[r.risk]!.toLowerCase()}', '${kNamaRisiko[r.risk]} risk'),
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: rc)),
            ),
          ],
        ),
        // 2. ringkasan
        _label(tr('RINGKASAN', 'SUMMARY')),
        Text(_short(healthNarrative(r)), style: const TextStyle(fontSize: 13, height: 1.35, color: _kDark)),
        // 3. gejala visual
        _label(tr('GEJALA VISUAL (KAMERA)', 'VISUAL SYMPTOMS (CAMERA)')),
        Text(r.visual.description, style: const TextStyle(fontSize: 12.5, color: _kDark)),
        if (hasDisease && kb != null && kb.signs.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Text(tr('Pastikan di lahan: ${kb.signs.first}', 'Confirm in the field: ${kb.signs.first}'),
                style: const TextStyle(fontSize: 12, color: Colors.black54)),
          ),
        // 4. tingkat risiko
        _label(tr('TINGKAT RISIKO', 'RISK LEVEL')),
        Text(
            r.risk == 'tidak_dapat_dinilai'
                ? tr('Belum dapat dinilai: ${r.riskReasons.join(', ')}.', 'Cannot be assessed yet: ${r.riskReasons.join(', ')}.')
                : '${kNamaRisiko[r.risk]}: ${r.riskReasons.join(', ')}.',
            style: TextStyle(fontSize: 12.5, color: rc, fontWeight: FontWeight.w600)),
        // 5. rekomendasi
        if (r.actions.isNotEmpty) ...[
          _label(tr('REKOMENDASI', 'RECOMMENDATIONS')),
          for (final a in r.actions.take(maxActions))
            Padding(
              padding: const EdgeInsets.only(bottom: 3),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(actionIcon(a.category), size: 16, color: const Color(0xFF2E7D32)),
                  const SizedBox(width: 6),
                  Expanded(child: Text(a.text, style: const TextStyle(fontSize: 12.5, color: _kDark))),
                ],
              ),
            ),
        ],
        const SizedBox(height: 6),
        Text(kDisclaimer, style: const TextStyle(fontSize: 10.5, fontStyle: FontStyle.italic, color: Colors.black45)),
      ],
    );
  }
}
