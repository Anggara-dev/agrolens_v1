import 'crop_context.dart';

/// Faktor IoT yang berkaitan dengan tiap penyakit, beserta alasannya (matriks relasi bagian 5).
const Map<String, Map<String, String>> kRelevantFactors = {
  'Blast': {
    'hum': 'lama daun basah/lembap menentukan perkecambahan spora blas',
    'temp': 'suhu 22–28 °C mendukung infeksi blas',
    'soil': 'kekurangan air memperparah blas',
  },
  'Blight': {
    'temp': 'suhu 25–34 °C mendukung bakteri hawar daun',
    'hum': 'kelembapan tinggi mendukung penyebaran bakteri',
    'soil': 'tanah jenuh/tergenang membantu penyebaran bakteri (kedalaman air tidak diukur)',
  },
  'Brown Spot': {
    'hum': 'kelembapan tinggi mendukung jamur bercak cokelat',
    'temp': 'suhu 20–30 °C mendukung bercak cokelat',
    'soil': 'tanaman kekurangan air lebih rentan',
    'ph': 'pH di luar 5,5–7,0 menandai kemungkinan masalah hara yang sering menyertai bercak cokelat',
  },
  'Tungro': {},
};

const Map<String, String> kNamaFaktor = {
  'temp': 'suhu udara',
  'hum': 'kelembapan udara',
  'ph': 'pH tanah',
  'soil': 'kelembapan tanah',
};

const Map<String, String> _namaPenyakit = {
  'Blast': 'blas',
  'Blight': 'hawar daun bakteri',
  'Brown Spot': 'bercak cokelat',
  'Tungro': 'tungro',
};

class PhmRelevance {
  /// true = hasil SC dan data IoT dianalisis bersama (aturan relasi lingkungan ikut menentukan risiko).
  final bool combined;

  /// Gerbang yang menentukan keputusan: R1..R4, atau 'ok'.
  final String gate;

  /// Apa yang ditemukan SC, mis. "Indikasi blas (YOLO 92 %, CNN sepakat)".
  final String visualFinding;

  /// Kondisi lingkungan yang tercatat IoT, mis. "suhu 27,0 °C, kelembapan tanah 80 % (data terkini)".
  final String envFinding;

  /// Faktor sensor yang relevan untuk penyakit ini DAN layak dipakai.
  final List<String> usedFactors;

  /// Faktor sensor yang tidak dipakai beserta alasannya.
  final Map<String, String> excluded;

  /// Alasan keputusan, kalimat pertama = alasan utama (dipakai di narasi).
  final List<String> reasons;

  const PhmRelevance({
    required this.combined,
    required this.gate,
    required this.visualFinding,
    required this.envFinding,
    required this.usedFactors,
    required this.excluded,
    required this.reasons,
  });
}

String _fmt(double v, int d) => v.toStringAsFixed(d).replaceAll('.', ',');

String _value(String k, double v) => switch (k) {
      'temp' => '${_fmt(v, 1)} °C',
      'ph' => _fmt(v, 1),
      _ => '${_fmt(v, 0)} %',
    };

/// Memutuskan apakah temuan SC dan data IoT relevan untuk dianalisis bersama.
///
/// [quality]: temp/hum/ph/soil -> ok | tidak_tersedia | di_luar_rentang | macet.
/// [values]: nilai mentah sensor (boleh null).
PhmRelevance assessRelevance({
  required String term,
  required String? label,
  required String caseId,
  required double score,
  required bool modelsAgree,
  required String freshness,
  required Map<String, String> quality,
  required Map<String, double?> values,
  required bool historyUsed,
  required int? historyHours,
  CropContext crop = CropContext.unknown,
}) {
  final disease = _namaPenyakit[label];
  final pct = '${(score * 100).round()} %';

  // ---- apa yang ditemukan SC
  final String visual = switch (term) {
    'indikasi' => 'Indikasi $disease (keyakinan $pct, kedua model sepakat)',
    'dugaan' => 'Dugaan $disease (keyakinan $pct${caseId == 'K5' ? ', hanya dari klasifikasi CNN' : ''}'
        '${caseId == 'K2' ? ', model belum sepakat' : ''})',
    'tampak sehat' => 'Tidak ditemukan gejala penyakit (keyakinan $pct)',
    _ => 'Temuan visual belum dapat dipastikan',
  };

  // ---- apa yang tercatat IoT
  final okVals = [
    for (final k in const ['temp', 'hum', 'soil', 'ph'])
      if (quality[k] == 'ok' && values[k] != null) '${kNamaFaktor[k]} ${_value(k, values[k]!)}',
  ];
  final fresh = switch (freshness) {
    'terkini' => 'data terkini',
    'terlambat' => 'data terlambat, ≤ 3 jam',
    'usang' => 'data lebih dari 3 jam lalu',
    _ => 'tidak ada data',
  };
  final env = freshness == 'tidak_tersedia'
      ? 'Tidak ada data sensor'
      : (okVals.isEmpty ? 'Tidak ada nilai sensor yang layak ($fresh)' : '${okVals.join(', ')} ($fresh)');

  PhmRelevance no(String gate, String reason, [Map<String, String> excluded = const {}]) => PhmRelevance(
        combined: false,
        gate: gate,
        visualFinding: visual,
        envFinding: env,
        usedFactors: const [],
        excluded: excluded,
        reasons: [reason],
      );

  // R1 — temuan visual harus berupa penyakit
  if (term == 'tampak sehat') {
    return no('R1',
        'SC tidak menemukan gejala penyakit, sehingga tidak ada penyakit yang dikaitkan dengan data lingkungan; '
        'data sensor hanya menjadi catatan pemantauan.');
  }
  if ((term != 'indikasi' && term != 'dugaan') || disease == null) {
    return no('R1',
        'Temuan visual belum dapat dipastikan, sehingga belum dikaitkan dengan data lingkungan '
        'agar tidak menghasilkan kesimpulan yang tidak berdasar.');
  }

  // R2 — relevansi agronomis penyakit terhadap faktor yang diukur
  final factors = kRelevantFactors[label] ?? const <String, String>{};
  if (factors.isEmpty) {
    return no('R2',
        'Tungro ditularkan wereng hijau; suhu, kelembapan, dan kondisi tanah yang diukur alat tidak menentukan '
        'risiko tungro, sehingga data sensor tidak dianalisis bersama.',
        {for (final k in kNamaFaktor.keys) k: 'tidak berkaitan dengan penularan tungro'});
  }

  // faktor yang memang tidak berkaitan dengan penyakit ini
  final excluded = <String, String>{
    for (final k in kNamaFaktor.keys)
      if (!factors.containsKey(k)) k: 'tidak berkaitan langsung dengan $disease',
  };

  // R3 — relevansi waktu
  if (freshness == 'tidak_tersedia' || freshness == 'usang') {
    return no(
        'R3',
        freshness == 'usang'
            ? 'Data sensor terakhir sudah lebih dari 3 jam dan tidak mewakili kondisi saat pemindaian, sehingga '
                'penilaian dilakukan tanpa data lingkungan (hanya temuan visual).'
            : 'Data sensor tidak tersedia, sehingga penilaian dilakukan tanpa data lingkungan (hanya temuan visual).',
        {...excluded, for (final k in factors.keys) k: 'data tidak tersedia/usang'});
  }

  // R4 + R5 — kelayakan tiap faktor relevan
  final used = <String>[];
  for (final k in factors.keys) {
    final q = quality[k] ?? 'tidak_tersedia';
    if (q != 'ok') {
      excluded[k] = switch (q) {
        'di_luar_rentang' => 'nilai di luar rentang wajar, periksa sensor',
        'macet' => 'nilai tidak berubah, periksa sensor',
        _ => 'tidak terbaca/sensor tidak aktif',
      };
      continue;
    }
    if (k == 'hum' && !historyUsed) {
      excluded[k] = 'riwayat 24 jam baru ${historyHours ?? 0} jam; pembacaan sesaat tidak cukup untuk menilai lama kelembapan';
      continue;
    }
    used.add(k);
  }
  if (used.isEmpty) {
    return no('R4',
        'Tidak ada data sensor yang relevan untuk $disease dan layak dipakai, sehingga penilaian dilakukan '
        'tanpa data lingkungan (hanya temuan visual).',
        excluded);
  }

  return PhmRelevance(
    combined: true,
    gate: 'ok',
    visualFinding: visual,
    envFinding: env,
    usedFactors: used,
    excluded: excluded,
    reasons: [
      'Temuan $disease dianalisis bersama ${used.map((k) => kNamaFaktor[k]).join(', ')} karena '
          '${used.map((k) => factors[k]).join('; ')}.',
      'Data sensor diasumsikan berasal dari perangkat di lahan '
          '${crop.landName == null || crop.landName!.isEmpty ? 'aktif' : '"${crop.landName}"'} yang sama dengan tanaman yang dipindai.',
    ],
  );
}
