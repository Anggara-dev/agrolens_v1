// Gerbang relevansi PHM (Dart murni).
//
// PHM TIDAK langsung mencocokkan semua data SC dengan semua data IoT. Sebelum aturan relasi
// (BL-/HD-/BC-/TG-) dijalankan, PHM memutuskan dulu APAKAH kedua sumber layak dianalisis bersama:
//
//   R1  Temuan visual       : SC harus menemukan penyakit (indikasi/dugaan). "Tampak sehat" atau
//                             "belum dapat dipastikan" tidak dikaitkan dengan lingkungan.
//   R2  Relevansi penyakit  : penyakit itu memang dipengaruhi faktor yang diukur IoT
//                             (tungro ditularkan wereng hijau -> sensor tidak relevan) [S2][S3][S18].
//   R3  Relevansi waktu     : data sensor terkini (<= 60 detik) atau terlambat (<= 3 jam);
//                             usang, tidak ada, atau waktunya tidak wajar -> tidak dipakai.
//   R4  Kelayakan data      : minimal satu faktor RELEVAN untuk penyakit itu terbaca dan lolos cek kualitas.
//   R5  Kecukupan riwayat   : kelembapan udara hanya bermakna sebagai lama jam lembap (riwayat >= 18 jam);
//                             pembacaan sesaat tidak dipakai untuk menilai kelembapan [S1][S9].
//   Lokasi : perangkat IoT diasumsikan terpasang di lahan aktif, dan asumsi ini ditampilkan.
//
// Faktor yang TIDAK relevan untuk penyakit tertentu (mis. pH untuk blas) tidak dipakai dan dicatat alasannya.
import '../l10n.dart';
import 'crop_context.dart';

/// Faktor IoT yang berkaitan dengan tiap penyakit (matriks relasi bagian 4).
const Map<String, List<String>> kRelevantFactorKeys = {
  'Blast': ['hum', 'temp', 'soil'],
  'Blight': ['temp', 'hum', 'soil'],
  'Brown Spot': ['hum', 'temp', 'soil', 'ph'],
  'Tungro': [],
};

/// Alasan tiap faktor berkaitan dengan penyakit, mengikuti bahasa aktif.
String factorReason(String label, String key) => switch ((label, key)) {
      ('Blast', 'hum') => tr('lama daun basah menentukan perkecambahan spora blas', 'leaf wetness duration drives blast spore germination'),
      ('Blast', 'temp') => tr('suhu 22–28 °C mendukung infeksi blas', '22–28 °C favors blast infection'),
      ('Blast', 'soil') => tr('kekurangan air memperparah blas', 'water shortage worsens blast'),
      ('Blight', 'temp') => tr('suhu 25–34 °C mendukung bakteri hawar daun', '25–34 °C favors leaf blight bacteria'),
      ('Blight', 'hum') => tr('kelembapan tinggi mendukung penyebaran bakteri', 'high humidity favors the spread of bacteria'),
      ('Blight', 'soil') => tr('tanah jenuh menandai air berlebih yang dapat menyebarkan bakteri', 'saturated soil signals excess water that can spread bacteria'),
      ('Brown Spot', 'hum') => tr('kelembapan tinggi mendukung jamur bercak cokelat', 'high humidity favors the brown spot fungus'),
      ('Brown Spot', 'temp') => tr('suhu 20–30 °C mendukung bercak cokelat', '20–30 °C favors brown spot'),
      ('Brown Spot', 'soil') => tr('tanaman kekurangan air lebih rentan', 'water-stressed plants are more susceptible'),
      ('Brown Spot', 'ph') => tr('pH di luar 5,5–7,0 menandai kemungkinan masalah hara yang sering menyertai bercak cokelat',
          'pH outside 5.5–7.0 hints at nutrient problems that often accompany brown spot'),
      _ => '',
    };

/// Nama faktor (huruf kecil) untuk kalimat, mengikuti bahasa aktif.
Map<String, String> get kNamaFaktor => isEn
    ? const {'temp': 'air temperature', 'hum': 'air humidity', 'ph': 'soil pH', 'soil': 'soil moisture'}
    : const {'temp': 'suhu udara', 'hum': 'kelembapan udara', 'ph': 'pH tanah', 'soil': 'kelembapan tanah'};

String _diseaseName(String? label) => switch (label) {
      'Blast' => tr('blas', 'blast'),
      'Blight' => tr('hawar daun bakteri', 'bacterial leaf blight'),
      'Brown Spot' => tr('bercak cokelat', 'brown spot'),
      'Tungro' => 'tungro',
      _ => '',
    };

class PhmRelevance {
  /// true = hasil SC dan data IoT dianalisis bersama (aturan relasi lingkungan ikut menentukan risiko).
  final bool combined;

  /// Gerbang yang menentukan keputusan: R1..R4, atau 'ok'.
  final String gate;

  /// Apa yang ditemukan SC.
  final String visualFinding;

  /// Kondisi lingkungan yang tercatat IoT.
  final String envFinding;

  /// Faktor sensor yang relevan untuk penyakit ini DAN layak dipakai.
  final List<String> usedFactors;

  /// Faktor sensor yang tidak dipakai beserta alasannya.
  final Map<String, String> excluded;

  /// Alasan keputusan; kalimat pertama = alasan utama.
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

String _value(String k, double v) => switch (k) {
      'temp' => '${decStr(v, 1)} °C',
      'ph' => decStr(v, 1),
      _ => '${decStr(v, 0)} %',
    };

/// Memutuskan apakah temuan SC dan data IoT relevan untuk dianalisis bersama.
///
/// [freshness]: terkini | terlambat | usang | tidak_valid | tidak_tersedia.
/// [quality]: temp/hum/ph/soil -> ok | tidak_tersedia | di_luar_rentang | macet.
PhmRelevance assessRelevance({
  required String term,
  required String? label,
  required String caseId,
  required double score,
  required String freshness,
  required Map<String, String> quality,
  required Map<String, double?> values,
  required bool historyUsed,
  required int? historyHours,
  CropContext crop = CropContext.unknown,
}) {
  final disease = _diseaseName(label);
  final pct = '${(score * 100).round()} %';

  // ---- apa yang ditemukan SC
  final String visual = switch (term) {
    'indikasi' => tr('Indikasi $disease (skor model $pct, kedua model sepakat)', 'Indication of $disease (model score $pct, both models agree)'),
    'dugaan' => '${tr('Dugaan $disease (skor model $pct', 'Suspected $disease (model score $pct')}'
        '${caseId == 'K5' ? tr(', hanya dari klasifikasi CNN', ', from CNN classification only') : ''}'
        '${caseId == 'K2' ? tr(', model belum sepakat', ', models do not agree') : ''})',
    'tampak sehat' => tr('Tidak ditemukan gejala penyakit (skor model $pct)', 'No disease symptoms found (model score $pct)'),
    _ => tr('Temuan visual belum dapat dipastikan', 'Visual finding is not yet conclusive'),
  };

  // ---- apa yang tercatat IoT
  final okVals = [
    for (final k in const ['temp', 'hum', 'soil', 'ph'])
      if (quality[k] == 'ok' && values[k] != null) '${kNamaFaktor[k]} ${_value(k, values[k]!)}',
  ];
  final fresh = switch (freshness) {
    'terkini' => tr('data terkini', 'current data'),
    'terlambat' => tr('data terlambat, ≤ 3 jam', 'delayed data, ≤ 3 hours'),
    'usang' => tr('data lebih dari 3 jam lalu', 'data older than 3 hours'),
    'tidak_valid' => tr('waktu data tidak wajar', 'invalid data time'),
    _ => tr('tidak ada data', 'no data'),
  };
  final env = freshness == 'tidak_tersedia'
      ? tr('Tidak ada data sensor', 'No sensor data')
      : (okVals.isEmpty
          ? tr('Tidak ada nilai sensor yang layak ($fresh)', 'No usable sensor values ($fresh)')
          : '${okVals.join(', ')} ($fresh)');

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
    return no(
        'R1',
        tr('SC tidak menemukan gejala penyakit, sehingga tidak ada penyakit yang dikaitkan dengan data lingkungan; '
                'data sensor hanya menjadi catatan pemantauan.',
            'The camera found no disease symptoms, so no disease is linked with environmental data; '
                'sensor data serves only as a monitoring note.'));
  }
  if ((term != 'indikasi' && term != 'dugaan') || disease.isEmpty) {
    return no(
        'R1',
        tr('Temuan visual belum dapat dipastikan, sehingga belum dikaitkan dengan data lingkungan '
                'agar tidak menghasilkan kesimpulan yang tidak berdasar.',
            'The visual finding is not yet conclusive, so it is not linked with environmental data '
                'to avoid unfounded conclusions.'));
  }

  // R2 — relevansi penyakit terhadap faktor yang diukur
  final factors = kRelevantFactorKeys[label] ?? const <String>[];
  if (factors.isEmpty) {
    return no(
        'R2',
        tr('Tungro ditularkan wereng hijau; suhu, kelembapan, dan kondisi tanah yang diukur alat tidak menentukan '
                'risiko tungro, sehingga data sensor tidak dianalisis bersama.',
            'Tungro is spread by green leafhoppers; the temperature, humidity, and soil conditions measured by the device '
                'do not determine tungro risk, so sensor data is not analyzed together.'),
        {for (final k in kNamaFaktor.keys) k: tr('tidak berkaitan dengan penularan tungro', 'not related to tungro transmission')});
  }

  // faktor yang memang tidak berkaitan dengan penyakit ini
  final excluded = <String, String>{
    for (final k in kNamaFaktor.keys)
      if (!factors.contains(k)) k: tr('tidak berkaitan langsung dengan $disease', 'not directly related to $disease'),
  };

  // R3 — relevansi waktu
  if (freshness != 'terkini' && freshness != 'terlambat') {
    final why = switch (freshness) {
      'usang' => tr('Data sensor terakhir sudah lebih dari 3 jam dan tidak mewakili kondisi saat pemindaian',
          'The latest sensor data is more than 3 hours old and does not represent conditions at scan time'),
      'tidak_valid' => tr('Waktu data sensor tidak wajar (lebih maju dari waktu pemindaian)',
          'The sensor data time is invalid (ahead of the scan time)'),
      _ => tr('Data sensor tidak tersedia', 'Sensor data is not available'),
    };
    return no(
        'R3',
        tr('$why, sehingga penilaian dilakukan tanpa data lingkungan (hanya temuan visual).',
            '$why, so the assessment is made without environmental data (visual finding only).'),
        {...excluded, for (final k in factors) k: tr('data tidak tersedia/tidak sesuai waktu pemindaian', 'data unavailable or not matching scan time')});
  }

  // R4 + R5 — kelayakan tiap faktor relevan
  final used = <String>[];
  for (final k in factors) {
    final q = quality[k] ?? 'tidak_tersedia';
    if (q != 'ok') {
      excluded[k] = switch (q) {
        'di_luar_rentang' => tr('nilai di luar rentang wajar, periksa sensor', 'value outside the normal range, check the sensor'),
        'macet' => tr('nilai tidak berubah, periksa sensor', 'value is not changing, check the sensor'),
        _ => tr('tidak terbaca/sensor tidak aktif', 'not read / sensor inactive'),
      };
      continue;
    }
    if (k == 'hum' && !historyUsed) {
      excluded[k] = tr('riwayat 24 jam baru ${historyHours ?? 0} jam; pembacaan sesaat tidak cukup untuk menilai lama kelembapan',
          '24-hour history covers only ${historyHours ?? 0} hours; a single reading is not enough to judge humidity duration');
      continue;
    }
    used.add(k);
  }
  if (used.isEmpty) {
    return no(
        'R4',
        tr('Tidak ada data sensor yang relevan untuk $disease dan layak dipakai, sehingga penilaian dilakukan '
                'tanpa data lingkungan (hanya temuan visual).',
            'No sensor data relevant to $disease is usable, so the assessment is made without environmental data '
                '(visual finding only).'),
        excluded);
  }

  final land = crop.landName == null || crop.landName!.isEmpty ? null : crop.landName!;
  return PhmRelevance(
    combined: true,
    gate: 'ok',
    visualFinding: visual,
    envFinding: env,
    usedFactors: used,
    excluded: excluded,
    reasons: [
      tr('Temuan $disease dianalisis bersama ${used.map((k) => kNamaFaktor[k]).join(', ')} karena '
              '${used.map((k) => factorReason(label!, k)).join('; ')}.',
          'The $disease finding is analyzed together with ${used.map((k) => kNamaFaktor[k]).join(', ')} because '
              '${used.map((k) => factorReason(label!, k)).join('; ')}.'),
      tr('Data sensor diasumsikan berasal dari perangkat di lahan ${land == null ? 'aktif' : '"$land"'} yang sama dengan tanaman yang dipindai.',
          'Sensor data is assumed to come from the device in the ${land == null ? 'active field' : 'field "$land"'}, the same as the scanned plant.'),
    ],
  );
}
