// Plant Health Model v5 (rule-based, Dart murni).
//
// PHM v5 MENGHUBUNGKAN hasil Smart Computing (YOLO + CNN) dengan data IoT, bukan menampilkannya terpisah:
//   1. SC menentukan kondisi/indikasi tanaman (kasus K1–K7, aturan SC-01..SC-03).
//   2. Data IoT diperiksa kualitas & kesegarannya, lalu dievaluasi terhadap aturan per penyakit
//      (BL-, HD-, BC-, TG-) untuk menilai apakah lingkungan MENDUKUNG perkembangan penyakit itu.
//   3. Skor risiko = istilah kondisi + faktor lingkungan yang mendukung + fase rentan + jumlah bercak.
//   4. Saran tindakan dipilih per penyakit, pemicu aturan, dan fase pertumbuhan.
// Acuan: PHM_v5_kontrak_data.md dan PHM_v5_matriks_relasi.md (sumber [S1]–[S22]).
//
// Prinsip:
//   - Label penyakit HANYA dari SC. Data IoT tidak pernah mengganti label.
//   - Tidak menyimpulkan sebab-akibat: lingkungan hanya "mendukung"/"tidak mendukung" perkembangan penyakit.
//   - Istilah "indikasi" (yakin & model sepakat) atau "dugaan" (belum pasti). Tidak pernah "positif"/"pasti".
//   - Ketinggian air TIDAK diukur alat; faktor genangan selalu "tidak dapat dinilai".
//   - Hasil adalah informasi pendukung, bukan pengganti pemeriksaan ahli (SRS NFR-20).
import 'crop_context.dart';
import '../l10n.dart';
import 'detection.dart';
import 'sensor_reading.dart';

const String kPhmName = 'PHM v5';

const List<String> kYoloLabels = ['Blast', 'Blight', 'Brown Spot', 'Healthy', 'Tungro'];
const List<String> kDiseases = ['Blast', 'Blight', 'Brown Spot', 'Tungro'];
const List<String> kLesionClasses = ['Blast', 'Brown Spot']; // dianotasi per bercak

class PlantHealthConfig {
  final double detConfMin; // kotak YOLO minimal yang dihitung (0,25)
  final double uncertainBelow; // di bawah ini = belum dapat dipastikan (0,35)
  final double confHigh, confMid; // 0,70 / 0,50
  final double cnnMin; // keyakinan CNN minimal untuk K4/K5 (0,60, rancangan)
  final double cnnDiseaseMin; // keyakinan CNN minimal untuk K5 (penyakit tanpa kotak YOLO) (0,85, rancangan)
  final double minPlantCoverage; // porsi warna tanaman minimal untuk K4–K6 (0,15, rancangan)
  final int lesionMid, lesionHigh;
  final Duration freshMax; // <= ini: terkini (60 detik)
  final Duration lateMax; // <= ini: terlambat; lebih dari ini: usang (3 jam)
  final double phLow, phHigh; // 5,5–7,0
  final double soilDry; // tanah < ini dianggap mengering (70 %, rancangan)
  final double soilSaturated; // tanah >= ini dianggap jenuh (95 %, rancangan)
  final double canopyArea; // dipakai refineDetections (kotak kelompok); bukan logika kanopi v4
  final int maxActions;

  /// Batas "data terkini" untuk label riwayat (dipakai history.dart).
  Duration get sensorMaxAge => freshMax;

  const PlantHealthConfig({
    this.detConfMin = 0.25,
    this.uncertainBelow = 0.35,
    this.confHigh = 0.70,
    this.confMid = 0.50,
    this.cnnMin = 0.60,
    this.cnnDiseaseMin = 0.85,
    this.minPlantCoverage = 0.15,
    this.lesionMid = 3,
    this.lesionHigh = 10,
    this.freshMax = const Duration(seconds: 60),
    this.lateMax = const Duration(hours: 3),
    this.phLow = 5.5,
    this.phHigh = 7.0,
    this.soilDry = 70,
    this.soilSaturated = 95,
    this.canopyArea = 0.90,
    this.maxActions = 4,
  });
}

// ------------------------------------------------------------------ struktur output (kontrak bagian 5)

/// Satu nilai sensor beserta statusnya.
class SensorField {
  final String key; // temp | hum | ph | soil
  final double? value;
  final String quality; // ok | tidak_tersedia | di_luar_rentang | macet
  const SensorField(this.key, this.value, this.quality);
  bool get usable => quality == 'ok';
}

/// Hubungan satu faktor dengan kondisi yang terdeteksi SC.
class PhmLink {
  final String factor; // airHumidity | airTemp | soilMoisture | soilPh | waterLevel | phase | sensor
  final String relation; // mendukung | tidak_mendukung | tidak_berkaitan | tidak_dapat_dinilai | perlu_diperhatikan
  final String? ruleId; // aturan di matriks relasi
  final String message; // kalimat untuk petani
  const PhmLink(this.factor, this.relation, this.ruleId, this.message);
  bool get supports => relation == 'mendukung';
}

class PhmAction {
  final String category; // pemeriksaan_lanjutan | air | lingkungan | pemupukan | pengendalian | pemantauan
  final String text;
  const PhmAction(this.category, this.text);
}

class PlantHealthResult {
  /// Status lama (dipakai validator, Riwayat, NLP): 'terindikasi' (indikasi) | 'waspada' (dugaan) |
  /// 'sehat' (tampak sehat) | 'tidak_pasti' (belum dapat dipastikan).
  final String status;

  /// v5: 'indikasi' | 'dugaan' | 'tampak sehat' | 'belum dapat dipastikan'
  final String term;

  /// Kelas YOLO (Blast, Blight, Brown Spot, Healthy, Tungro) atau null bila belum dapat dipastikan.
  final String? label;
  final double score; // keyakinan kelas terpilih (0..1)
  final String level; // keyakinan: tinggi | sedang | rendah
  final String caseId; // K1..K7
  final String confidenceSource; // yolo | cnn | -
  final bool modelsAgree;
  final String? cnnTop;
  final double cnnConf;
  final List<String> alsoDetected; // SC-03
  final int lesionCount;
  final String? lesionLevel; // sedikit | sedang | banyak (Blas / Bercak Cokelat)
  final double? plantCoverage;

  // ---- IoT ----
  final SensorReading? sensor;
  final String freshness; // terkini | terlambat | usang | tidak_tersedia
  final Map<String, SensorField> fields;
  final bool historyUsed; // ringkasan 24 jam cukup & dipakai

  // ---- konteks tanaman ----
  final CropContext crop;

  // ---- hasil penggabungan ----
  final List<PhmLink> links;
  final String risk; // rendah | sedang | tinggi | tidak_dapat_dinilai
  final int riskScore;
  final List<String> riskReasons;
  final List<PhmAction> actions;
  final List<String> notes; // catatan singkat (SC-01, data terlambat, dst.)

  /// Bukti per kelas yang dipakai keputusan (YOLO bila ada kotak, selain itu CNN).
  final Map<String, double> fused;

  // ---- kompatibilitas v4 ----
  final List<String> visualNotes; // menunggu_cnn | hanya_cnn | bukan_tanaman
  String get scene => confidenceSource == 'yolo' ? 'closeup' : (confidenceSource == 'cnn' ? 'kanopi' : 'tidak_ada');
  String get envState => freshness == 'terlambat' ? 'kedaluwarsa' : freshness;

  const PlantHealthResult({
    required this.status,
    required this.term,
    required this.label,
    required this.score,
    required this.level,
    required this.caseId,
    required this.confidenceSource,
    required this.modelsAgree,
    required this.cnnTop,
    required this.cnnConf,
    required this.alsoDetected,
    required this.lesionCount,
    required this.lesionLevel,
    required this.plantCoverage,
    required this.sensor,
    required this.freshness,
    required this.fields,
    required this.historyUsed,
    required this.crop,
    required this.links,
    required this.risk,
    required this.riskScore,
    required this.riskReasons,
    required this.actions,
    required this.notes,
    required this.fused,
    required this.visualNotes,
  });

  /// Faktor lingkungan yang perlu diperhatikan (kontrak: relasi mendukung/perlu_diperhatikan
  /// atau data sensor bermasalah).
  List<String> get envFactors => [
        for (final l in links)
          if (l.relation == 'mendukung' || l.relation == 'perlu_diperhatikan') l.message,
        for (final f in fields.values)
          if (f.quality == 'di_luar_rentang' || f.quality == 'macet') _qualityMessage(f),
      ];

  bool get envUsable => freshness == 'terkini' || freshness == 'terlambat';

  /// Pesan untuk data sensor bermasalah (di luar rentang / macet).
  static String qualityText(SensorField f) => _qualityMessage(f);
}

// ------------------------------------------------------------------ evaluasi

PlantHealthResult evaluatePlantHealth(
  List<Detection> dets,
  Map<String, double>? cnnProbs,
  SensorReading? sensor,
  DateTime now, {
  PlantHealthConfig cfg = const PlantHealthConfig(),
  CropContext crop = CropContext.unknown,
  double? plantCoverage,
}) {
  // ---------------- 1. kondisi dari SC (K1–K7)
  final yolo = {for (final n in kYoloLabels) n: 0.0};
  final counts = {for (final n in kYoloLabels) n: 0};
  Detection? top;
  for (final d in dets) {
    if (!kDiseases.contains(d.label) || d.conf < cfg.detConfMin) continue;
    if (d.conf > yolo[d.label]!) yolo[d.label] = d.conf;
    counts[d.label] = counts[d.label]! + 1;
    if (top == null || d.conf > top.conf) top = d;
  }
  final cnn = cnnProbs ?? const <String, double>{};
  final hasCnn = cnn.isNotEmpty;
  String? cnnTop;
  var cnnConf = 0.0;
  if (hasCnn) {
    for (final n in kYoloLabels) {
      final v = cnn[n] ?? 0.0;
      if (cnnTop == null || v > cnnConf) {
        cnnTop = n;
        cnnConf = v;
      }
    }
  }

  final visualNotes = <String>[];
  String term;
  String caseId;
  String? label;
  var score = 0.0;
  var source = '-';
  if (top != null && top.conf >= cfg.uncertainBelow) {
    label = top.label;
    score = top.conf;
    source = 'yolo';
    if (top.conf >= cfg.confHigh) {
      if (hasCnn && cnnTop == label) {
        term = 'indikasi';
        caseId = 'K1';
      } else {
        term = 'dugaan';
        caseId = 'K2';
        if (!hasCnn) visualNotes.add('menunggu_cnn');
      }
    } else {
      term = 'dugaan';
      caseId = 'K3';
    }
  } else if (top != null) {
    term = 'belum dapat dipastikan';
    caseId = 'K7';
  } else if (plantCoverage != null && plantCoverage < cfg.minPlantCoverage) {
    // gerbang padi: tanpa kotak YOLO dan sedikit warna tanaman = bukan pindaian tanaman
    term = 'belum dapat dipastikan';
    caseId = 'K6';
    visualNotes.add('bukan_tanaman');
  } else if (!hasCnn) {
    term = 'belum dapat dipastikan';
    caseId = 'K6';
    visualNotes.add('menunggu_cnn');
    } else if (cnnTop == 'Healthy' && cnnConf >= cfg.cnnMin) {
    label = cnnTop;
    score = cnnConf;
    source = 'cnn';
    term = 'tampak sehat';
    caseId = 'K4';
  } else if (cnnTop != 'Healthy' && cnnConf >= cfg.cnnDiseaseMin) {
    // K5: penyakit HANYA dari CNN (YOLO tidak menemukan gejala) -> ambang lebih ketat
    label = cnnTop;
    score = cnnConf;
    source = 'cnn';
    term = 'dugaan';
    caseId = 'K5';
    visualNotes.add('hanya_cnn');
  } else {
    term = 'belum dapat dipastikan';
    caseId = 'K6';
  }
  final status = switch (term) {
    'indikasi' => 'terindikasi',
    'dugaan' => 'waspada',
    'tampak sehat' => 'sehat',
    _ => 'tidak_pasti',
  };
  final isDisease = label != null && kDiseases.contains(label);

  // SC-03: kelas penyakit lain yang juga terdeteksi
  final others = <String>[
    for (final n in kDiseases)
      if (n != label && yolo[n]! >= cfg.uncertainBelow) n,
  ]..sort((a, b) => yolo[b]!.compareTo(yolo[a]!));

  final lesions = label == null ? 0 : (counts[label] ?? 0);
  String? lesionLevel;
  if (label != null && kLesionClasses.contains(label) && source == 'yolo') {
    lesionLevel = lesions >= cfg.lesionHigh ? 'banyak' : (lesions >= cfg.lesionMid ? 'sedang' : 'sedikit');
  }
  final level = term == 'belum dapat dipastikan'
      ? 'rendah'
      : (score >= cfg.confHigh ? 'tinggi' : (score >= cfg.confMid ? 'sedang' : 'rendah'));
  final agree = hasCnn && label != null && cnnTop == label;
  final fused = source == 'yolo' || !hasCnn
      ? Map<String, double>.of(yolo)
      : {for (final n in kYoloLabels) n: cnn[n] ?? 0.0};

  // ---------------- 2. data IoT: kesegaran & kualitas
  String freshness;
  if (sensor == null) {
    freshness = 'tidak_tersedia';
  } else {
    final age = now.difference(sensor.timestamp);
    freshness = age <= cfg.freshMax ? 'terkini' : (age <= cfg.lateMax ? 'terlambat' : 'usang');
  }
  final stuck = sensor?.history?.stuck ?? const <String>{};
  final fields = <String, SensorField>{};
  for (final k in kValidRange.keys) {
    final v = sensor?.valueOf(k);
    String q;
    if (v == null) {
      q = 'tidak_tersedia';
    } else if (!inValidRange(k, v)) {
      q = 'di_luar_rentang';
    } else if (stuck.contains(k)) {
      q = 'macet';
    } else {
      q = 'ok';
    }
    fields[k] = SensorField(k, v, q);
  }
  final envUsable = freshness == 'terkini' || freshness == 'terlambat';
  double? cur(String k) => envUsable && fields[k]!.usable ? fields[k]!.value : null;
  final h = sensor?.history;
  final hist = envUsable && h != null && h.enough && now.difference(h.until) <= cfg.lateMax ? h : null;

  // ---------------- 3. hubungan SC–IoT per penyakit (matriks relasi bagian 5)
  final links = <PhmLink>[];
  final ctx = _Ctx(cfg, hist, cur, crop, fields, envUsable);
  if (isDisease) {
    switch (label) {
      case 'Blast':
        links.addAll(_blastLinks(ctx));
        break;
      case 'Blight':
        links.addAll(_blightLinks(ctx));
        break;
      case 'Brown Spot':
        links.addAll(_brownSpotLinks(ctx));
        break;
      case 'Tungro':
        links.addAll(_tungroLinks(ctx));
        break;
    }
  }

  // ---------------- 4. risiko (matriks bagian 6)
  var riskScore = 0;
  final reasons = <String>[];
  String risk;
  if (term == 'belum dapat dipastikan') {
    risk = 'tidak_dapat_dinilai';
  } else if (term == 'tampak sehat') {
    risk = 'rendah';
  } else {
    riskScore = term == 'indikasi' ? 2 : 1;
    reasons.add(term == 'indikasi' ? 'gejala visual kuat dan kedua model sepakat' : 'gejala masih berupa dugaan');
    final envSupport = links.where((l) => l.supports && l.factor != 'phase').length;
    if (envSupport >= 1) {
      riskScore += envSupport >= 2 ? 2 : 1;
      reasons.add(envSupport >= 2 ? '$envSupport faktor lingkungan mendukung' : '1 faktor lingkungan mendukung');
    }
    if (links.any((l) => l.supports && l.factor == 'phase')) {
      riskScore += 1;
      reasons.add('fase ${kNamaFase[crop.phase]} rentan');
    }
    if (lesionLevel == 'banyak') {
      riskScore += 1;
      reasons.add('bercak banyak ($lesions)');
    }
    risk = riskScore >= 4 ? 'tinggi' : (riskScore >= 2 ? 'sedang' : 'rendah');
  }

  // ---------------- 5. catatan
  final notes = <String>[];
  if (term == 'tampak sehat') {
    notes.add('Satu kali pindai belum memastikan tanaman bebas penyakit; periksa beberapa rumpun.'); // SC-01
    final fungal = hist != null &&
        (((hist.rhHours90 ?? 0) >= 6 && _between(hist.tempMean, 22, 28)) ||
            ((hist.rhHours85 ?? 0) >= 8 && _between(hist.tempMean, 20, 34)));
    if (fungal) {
      notes.add('Kondisi lingkungan 24 jam terakhir mendukung penyakit jamur/bakteri daun; lanjutkan pemantauan.');
    }
  }
  if (others.isNotEmpty) {
    notes.add('Juga terdeteksi: ${others.map((n) => '${kNamaPenyakit[n]} ${(yolo[n]! * 100).round()}%').join(', ')}.');
  }
  if (caseId == 'K2' && hasCnn) {
    notes.add('Model klasifikasi (CNN) memilih ${kNamaPenyakit[cnnTop] ?? cnnTop}; hasil kedua model belum sepakat.');
  }
  if (caseId == 'K5') {
    notes.add('Gejala tidak ditandai oleh model deteksi; hasil berasal dari klasifikasi seluruh gambar.');
  }
  if (freshness == 'terlambat') {
    notes.add('Data sensor dibaca ${_when(sensor!.timestamp)} (bukan data terkini).');
  } else if (freshness == 'usang') {
    notes.add('Data sensor terakhir dibaca ${_when(sensor!.timestamp)}, lebih dari 3 jam lalu, sehingga tidak dipakai.');
  }
  if (envUsable && h != null && !h.enough && isDisease && label != 'Tungro') {
    notes.add('Riwayat sensor 24 jam baru mencakup ${h.coverageHours} jam (perlu ≥ $kMinHistoryHours jam).');
  }
  if (crop.approx && crop.phase != 'tidak_diketahui') {
    notes.add('Varietas lahan belum diisi; fase dihitung dari acuan umur panen $kDefaultHarvestHst HST (perkiraan).');
  }

  // ---------------- 6. saran tindakan (matriks bagian 7)
  final actions = _actions(term, caseId, label, crop.phase, links, risk, visualNotes, cfg.maxActions);

  return PlantHealthResult(
    status: status,
    term: term,
    label: label,
    score: score,
    level: level,
    caseId: caseId,
    confidenceSource: source,
    modelsAgree: agree,
    cnnTop: cnnTop,
    cnnConf: cnnConf,
    alsoDetected: others,
    lesionCount: lesions,
    lesionLevel: lesionLevel,
    plantCoverage: plantCoverage,
    sensor: sensor,
    freshness: freshness,
    fields: fields,
    historyUsed: hist != null,
    crop: crop,
    links: links,
    risk: risk,
    riskScore: riskScore,
    riskReasons: reasons,
    actions: actions,
    notes: notes,
    fused: fused,
    visualNotes: visualNotes,
  );
}

class _Ctx {
  final PlantHealthConfig cfg;
  final EnvSummary? hist;
  final double? Function(String) cur;
  final CropContext crop;
  final Map<String, SensorField> fields;
  final bool envUsable;
  const _Ctx(this.cfg, this.hist, this.cur, this.crop, this.fields, this.envUsable);

  /// Kelembapan tanah untuk aturan: minimum per jam 24 jam terakhir, atau pembacaan terakhir.
  (double, bool)? get soil {
    final m = hist?.soilMin;
    if (m != null) return (m, true);
    final c = cur('soil');
    return c == null ? null : (c, false);
  }
}

bool _between(double? v, double lo, double hi) => v != null && v >= lo && v <= hi;

String _noEnv(_Ctx c) => c.envUsable ? 'riwayat 24 jam belum cukup' : 'data sensor tidak tersedia/usang';

PhmLink _waterLevel(String ruleId, String disease) => PhmLink('waterLevel', 'tidak_dapat_dinilai', ruleId,
    'Ketinggian air tidak diukur oleh alat, sehingga pengaruh genangan terhadap $disease tidak dapat dinilai.');

List<PhmLink> _blastLinks(_Ctx c) {
  final out = <PhmLink>[];
  final h = c.hist;
  // BL-01: RH >= 90 % >= 6 jam DAN suhu rata-rata 22–28 °C
  if (h != null && h.rhHours90 != null) {
    final rh = h.rhHours90!, t = h.tempMean;
    if (rh >= 6 && _between(t, 22, 28)) {
      out.add(PhmLink('airHumidity', 'mendukung', 'BL-01',
          'Kelembapan udara ≥ 90 % selama $rh jam dalam 24 jam terakhir dengan suhu rata-rata ${_fmt(t)} °C, '
          'kondisi yang mendukung perkembangan jamur blas.'));
    } else if (rh < 2) {
      out.add(PhmLink('airHumidity', 'tidak_mendukung', 'BL-01b',
          'Kelembapan udara ≥ 90 % hanya $rh jam dalam 24 jam terakhir; kondisi ini tidak mendukung penyebaran blas.'));
    } else {
      out.add(PhmLink('airHumidity', 'tidak_mendukung', 'BL-01',
          'Kelembapan udara ≥ 90 % selama $rh jam dengan suhu rata-rata ${_fmt(t)} °C belum memenuhi kondisi '
          'yang mendukung blas (≥ 6 jam pada 22–28 °C).'));
    }
  } else {
    final t = c.cur('temp');
    out.add(PhmLink('airHumidity', 'tidak_dapat_dinilai', 'BL-01c',
        'Kaitan suhu${t == null ? '' : ' ${_fmt(t)} °C'} dan kelembapan udara dengan blas tidak dapat dinilai '
        '(${_noEnv(c)}); suhu saja tidak cukup.'));
  }
  // BL-02: tanah mengering (< 70 %)
  final s = c.soil;
  if (s != null) {
    final (v, isMin) = s;
    final what = isMin ? 'Kelembapan tanah terendah 24 jam terakhir' : 'Kelembapan tanah';
    if (v < c.cfg.soilDry) {
      out.add(PhmLink('soilMoisture', 'mendukung', 'BL-02',
          '$what ${_fmt(v, 0)} %: tanah mulai mengering. Kekurangan air termasuk kondisi yang memperparah blas.'));
    } else {
      out.add(PhmLink('soilMoisture', 'tidak_mendukung', 'BL-02',
          '$what ${_fmt(v, 0)} % tidak menunjukkan kekurangan air.'));
    }
  } else {
    out.add(PhmLink('soilMoisture', 'tidak_dapat_dinilai', 'BL-02', 'Kelembapan tanah tidak dapat dinilai (${_soilWhy(c)}).'));
  }
  out.add(_waterLevel('BL-02', 'blas'));
  // BL-03: fase reproduktif
  if (c.crop.phase == 'reproduktif') {
    out.add(const PhmLink('phase', 'mendukung', 'BL-03',
        'Tanaman dalam fase reproduktif, saat blas dapat menyerang leher malai.'));
  }
  return out;
}

List<PhmLink> _blightLinks(_Ctx c) {
  final out = <PhmLink>[];
  final h = c.hist;
  if (h != null && h.tempMean != null && h.rhHours85 != null) {
    final t = h.tempMean!, rh = h.rhHours85!;
    if (_between(t, 25, 34) && rh >= 8) {
      out.add(PhmLink('airHumidity', 'mendukung', 'HD-01',
          'Suhu rata-rata ${_fmt(t)} °C dengan kelembapan udara ≥ 85 % selama $rh jam dalam 24 jam terakhir, '
          'kondisi yang mendukung perkembangan bakteri hawar daun.'));
    } else if (t < 25) {
      out.add(PhmLink('airTemp', 'tidak_mendukung', 'HD-01b',
          'Suhu rata-rata 24 jam ${_fmt(t)} °C di bawah rentang yang disukai bakteri hawar daun (25–34 °C).'));
    } else {
      out.add(PhmLink('airHumidity', 'tidak_mendukung', 'HD-01',
          'Suhu rata-rata ${_fmt(t)} °C dan kelembapan udara ≥ 85 % selama $rh jam belum memenuhi kondisi '
          'yang mendukung hawar daun bakteri.'));
    }
  } else {
    out.add(PhmLink('airHumidity', 'tidak_dapat_dinilai', 'HD-01',
        'Kaitan suhu dan kelembapan udara dengan hawar daun bakteri tidak dapat dinilai (${_noEnv(c)}).'));
  }
  // HD-02: genangan/banjir tidak diukur
  final s = c.cur('soil');
  if (s != null && s >= c.cfg.soilSaturated) {
    out.add(PhmLink('soilMoisture', 'tidak_dapat_dinilai', 'HD-02',
        'Tanah jenuh air (${_fmt(s, 0)} %). Genangan dalam dapat menyebarkan bakteri, tetapi kedalaman air tidak diukur.'));
  }
  out.add(_waterLevel('HD-02', 'hawar daun bakteri'));
  // HD-03: fase vegetatif/reproduktif
  if (c.crop.phase == 'vegetatif' || c.crop.phase == 'reproduktif') {
    out.add(PhmLink('phase', 'mendukung', 'HD-03',
        'Tanaman dalam fase ${kNamaFase[c.crop.phase]}, fase yang rentan terhadap hawar daun bakteri.'));
  }
  return out;
}

List<PhmLink> _brownSpotLinks(_Ctx c) {
  final out = <PhmLink>[];
  final h = c.hist;
  if (h != null && h.rhHours85 != null) {
    final rh = h.rhHours85!, t = h.tempMean;
    if (rh >= 8 && _between(t, 20, 30)) {
      out.add(PhmLink('airHumidity', 'mendukung', 'BC-01',
          'Kelembapan udara ≥ 85 % selama $rh jam dengan suhu rata-rata ${_fmt(t)} °C, '
          'kondisi yang mendukung perkembangan bercak cokelat.'));
    } else {
      out.add(PhmLink('airHumidity', 'tidak_mendukung', 'BC-01',
          'Kelembapan udara ≥ 85 % selama $rh jam dengan suhu rata-rata ${_fmt(t)} °C belum memenuhi kondisi '
          'yang mendukung bercak cokelat.'));
    }
  } else {
    out.add(PhmLink('airHumidity', 'tidak_dapat_dinilai', 'BC-01',
        'Kaitan kelembapan udara dengan bercak cokelat tidak dapat dinilai (${_noEnv(c)}).'));
  }
  final s = c.soil;
  if (s != null) {
    final (v, isMin) = s;
    final what = isMin ? 'Kelembapan tanah terendah 24 jam terakhir' : 'Kelembapan tanah';
    out.add(v < c.cfg.soilDry
        ? PhmLink('soilMoisture', 'mendukung', 'BC-02',
            '$what ${_fmt(v, 0)} %: tanaman berisiko kekurangan air, kondisi yang mendukung bercak cokelat.')
        : PhmLink('soilMoisture', 'tidak_mendukung', 'BC-02', '$what ${_fmt(v, 0)} % tidak menunjukkan kekurangan air.'));
  }
  final ph = c.cur('ph');
  if (ph != null) {
    if (ph < c.cfg.phLow || ph > c.cfg.phHigh) {
      out.add(PhmLink('soilPh', 'perlu_diperhatikan', 'BC-03',
          'pH tanah ${_fmt(ph)} di luar 5,5–7,0. Ini penanda kemungkinan masalah hara, bukan penyebab bercak.'));
    }
    final soilNow = c.cur('soil');
    if (ph < c.cfg.phLow && soilNow != null && soilNow >= c.cfg.soilSaturated) {
      out.add(const PhmLink('soilPh', 'perlu_diperhatikan', 'BC-04',
          'Tanah masam dan jenuh air: bintik cokelat bisa juga berasal dari keracunan besi, bukan penyakit.'));
    }
  } else if (c.fields['ph']!.quality != 'ok' && c.envUsable) {
    out.add(const PhmLink('soilPh', 'tidak_dapat_dinilai', 'BC-03', 'pH tanah tidak dapat dinilai (data pH bermasalah).'));
  }
  if (c.crop.phase == 'pemasakan') {
    out.add(const PhmLink('phase', 'perlu_diperhatikan', 'BC-05',
        'Fase pemasakan: bercak cokelat juga dapat menyerang gabah.'));
  }
  return out;
}

List<PhmLink> _tungroLinks(_Ctx c) => [
      const PhmLink('sensor', 'tidak_berkaitan', 'TG-01',
          'Tungro ditularkan wereng hijau; data suhu, kelembapan, dan tanah tidak menentukan risiko tungro.'),
      if (c.crop.phase == 'vegetatif')
        const PhmLink('phase', 'mendukung', 'TG-02', 'Tanaman dalam fase vegetatif, fase yang paling rentan terhadap tungro.'),
    ];

String _soilWhy(_Ctx c) {
  if (!c.envUsable) return 'data sensor tidak tersedia/usang';
  final q = c.fields['soil']!.quality;
  return switch (q) {
    'di_luar_rentang' => 'nilai di luar rentang wajar, periksa probe',
    'macet' => 'nilai tidak berubah, periksa probe',
    _ => 'sensor tidak mengirim data',
  };
}

// ------------------------------------------------------------------ saran tindakan

class _A {
  final String cat, text;
  final Set<String>? phases; // null = semua fase
  final bool triggered; // dipicu aturan lingkungan
  const _A(this.cat, this.text, {this.phases, this.triggered = false});
}

const _vegRep = {'vegetatif', 'reproduktif'};

List<PhmAction> _actions(String term, String caseId, String? label, String phase, List<PhmLink> links, String risk,
    List<String> visualNotes, int max) {
  bool rule(String id) => links.any((l) => l.ruleId == id && (l.supports || l.relation == 'perlu_diperhatikan'));
  final list = <_A>[];
  if (term == 'belum dapat dipastikan') {
    list.add(visualNotes.contains('bukan_tanaman')
        ? const _A('pemeriksaan_lanjutan', 'Arahkan kamera ke daun atau rumpun padi.')
        : const _A('pemeriksaan_lanjutan',
            'Dekatkan kamera ke daun (±20–30 cm), pastikan cahaya cukup, dan tahan kamera tetap stabil.'));
    list.add(const _A('pemeriksaan_lanjutan', 'Bila terlihat gejala, periksa langsung daun dan rumpun di sekitarnya.'));
  } else if (term == 'tampak sehat') {
    list.add(const _A('pemantauan', 'Lanjutkan pemantauan rutin dan pindai beberapa rumpun lain.'));
    if (phase == 'lewat_umur') list.add(const _A('pemantauan', 'Periksa kesiapan panen (gabah menguning ±90 %).'));
  } else {
    switch (label) {
      case 'Blast':
        list.addAll([
          const _A('pemeriksaan_lanjutan', 'Periksa bercak serupa pada daun dan rumpun lain.'),
          const _A('pemeriksaan_lanjutan', 'Periksa leher malai dan buku batang (menghitam atau patah).',
              phases: {'reproduktif', 'pemasakan', 'lewat_umur'}),
          if (rule('BL-02'))
            const _A('air', 'Bila memungkinkan, genangi lahan; kekurangan air memperparah blas.',
                phases: _vegRep, triggered: true),
          if (rule('BL-01'))
            const _A('lingkungan', 'Hindari kegiatan di lahan saat tanaman basah agar spora tidak menyebar.',
                triggered: true),
          const _A('pemupukan', 'Hindari nitrogen berlebih; berikan N bertahap (2–3 kali), bukan sekaligus.',
              phases: _vegRep),
          if (risk == 'tinggi') const _A('pengendalian', 'Konsultasikan fungisida yang sesuai dengan penyuluh pertanian.'),
        ]);
        break;
      case 'Blight':
        list.addAll([
          const _A('pemeriksaan_lanjutan',
              'Periksa tepi daun: garis kebasahan yang berubah kuning-oranye memanjang, kadang ada tetesan bakteri.'),
          const _A('air', 'Jaga drainase; air genangan atau banjir menyebarkan bakteri antartanaman.'),
          const _A('pemupukan', 'Berikan N secukupnya; tunda pemupukan N tambahan.', phases: _vegRep),
          const _A('lingkungan', 'Kurangi pelukaan tanaman; jangan memotong ujung bibit saat tanam.', phases: {'vegetatif'}),
          const _A('pengendalian', 'Setelah panen, keringkan lahan dan benamkan atau bajak tunggul jerami.',
              phases: {'pemasakan', 'lewat_umur'}),
        ]);
        break;
      case 'Brown Spot':
        list.addAll([
          const _A('pemeriksaan_lanjutan', 'Periksa bercak oval cokelat berpusat abu-abu pada daun dan gabah.'),
          if (rule('BC-04'))
            const _A('pemeriksaan_lanjutan',
                'Periksa tanda keracunan besi: daun kecokelatan merata dari ujung daun bawah dan akar berlapis oranye-cokelat.',
                triggered: true),
          if (rule('BC-03')) const _A('pemeriksaan_lanjutan', 'Uji hara tanah (K, Si) dan pH.', triggered: true),
          if (rule('BC-02'))
            const _A('air', 'Hindari tanaman kekurangan air.', phases: _vegRep, triggered: true),
          const _A('pemupukan', 'Pupuk berimbang: urea sesuai dosis atau bagan warna daun, dan cukupi kalium.',
              phases: _vegRep),
        ]);
        break;
      case 'Tungro':
        list.addAll([
          if (term == 'dugaan')
            const _A('pemeriksaan_lanjutan',
                'Periksa rumpun lain: daun menguning-oranye dari ujung, tanaman kerdil, dan anakan sedikit.'),
          const _A('pengendalian', 'Cabut dan musnahkan tanaman bergejala sedini mungkin.'),
          const _A('pemantauan', 'Pantau populasi wereng hijau di lahan secara rutin.'),
          const _A('lingkungan',
              'Musim berikutnya: tanam serempak dengan lahan sekitar, beri masa bera, dan gunakan varietas tahan.'),
        ]);
        break;
    }
    if (phase == 'lewat_umur') list.add(const _A('pemantauan', 'Periksa kesiapan panen.'));
  }

  // filter fase: tanpa pemupukan pada pemasakan/lewat_umur; fase tidak diketahui = hanya saran umum
  final ok = [
    for (final a in list)
      if (!(a.cat == 'pemupukan' && (phase == 'pemasakan' || phase == 'lewat_umur')) &&
          (a.phases == null || (phase != 'tidak_diketahui' && a.phases!.contains(phase))))
        a,
  ];
  // urutan: pemeriksaan_lanjutan -> dipicu aturan lingkungan -> sisanya
  int rank(_A a) => a.cat == 'pemeriksaan_lanjutan' ? 0 : (a.triggered ? 1 : 2);
  final sorted = [...ok]..sort((a, b) => rank(a).compareTo(rank(b)));
  final out = <PhmAction>[];
  for (final a in sorted) {
    if (out.length >= max) break;
    if (out.any((x) => x.text == a.text)) continue;
    out.add(PhmAction(a.cat, a.text));
  }
  return out;
}

// ------------------------------------------------------------------ teks untuk pengguna (NFR-05)

const Map<String, String> _namaId = {
  'Blast': 'Blas',
  'Blight': 'Hawar Daun Bakteri',
  'Brown Spot': 'Bercak Cokelat',
  'Tungro': 'Tungro',
  'Healthy': 'Sehat',
};
const Map<String, String> _namaEn = {
  'Blast': 'Blast',
  'Blight': 'Bacterial Leaf Blight',
  'Brown Spot': 'Brown Spot',
  'Tungro': 'Tungro',
  'Healthy': 'Healthy',
};

const Map<String, String> kNamaSensor = {
  'temp': 'Suhu udara',
  'hum': 'Kelembapan udara',
  'ph': 'pH tanah',
  'soil': 'Kelembapan tanah',
};

const Map<String, String> kNamaRisiko = {
  'rendah': 'Rendah',
  'sedang': 'Sedang',
  'tinggi': 'Tinggi',
  'tidak_dapat_dinilai': 'Belum dapat dinilai',
};

/// Nama penyakit untuk pengguna, mengikuti bahasa aktif.
Map<String, String> get kNamaPenyakit => isEn ? _namaEn : _namaId;

String get kDisclaimer => tr('Hasil ini adalah informasi pendukung, bukan pengganti pemeriksaan oleh ahli/penyuluh pertanian.',
    'This result is supporting information, not a substitute for an examination by an agricultural expert/extension officer.');

String _fmt(double? v, [int digits = 1]) => v == null ? '-' : v.toStringAsFixed(digits).replaceAll('.', ',');

/// Waktu pembacaan sensor, mis. "08.05, 2/11".
String _when(DateTime t) => '${t.hour.toString().padLeft(2, '0')}.${t.minute.toString().padLeft(2, '0')}, ${t.day}/${t.month}';

String _unit(String k) => switch (k) { 'temp' => ' °C', 'ph' => '', _ => ' %' };

String _qualityMessage(SensorField f) => switch (f.quality) {
      'di_luar_rentang' =>
        '${kNamaSensor[f.key]} ${_fmt(f.value, f.key == 'ph' ? 1 : 0)}${_unit(f.key)} di luar rentang wajar; periksa sensor (data tidak dipakai).',
      'macet' => '${kNamaSensor[f.key]} tidak berubah pada $kStuckRun pembacaan terakhir; periksa sensor (data tidak dipakai).',
      _ => '',
    };

/// Judul kondisi, mis. "Indikasi Penyakit Blas".
String healthTitle(PlantHealthResult r) {
  final name = r.label == null ? null : (kNamaPenyakit[r.label] ?? r.label!);
  return switch (r.term) {
    'indikasi' => 'Indikasi Penyakit $name',
    'dugaan' => 'Dugaan Penyakit $name',
    'tampak sehat' => 'Tanaman Tampak Sehat',
    _ => 'Belum Dapat Dipastikan',
  };
}

/// Ringkasan nilai sensor terakhir, mis. "suhu 27,0 °C, kelembapan udara 88 %, kelembapan tanah 80 %".
String sensorSummaryText(PlantHealthResult r) {
  final parts = <String>[];
  for (final f in r.fields.values) {
    if (!f.usable) continue;
    parts.add('${kNamaSensor[f.key]!.toLowerCase()} ${_fmt(f.value, f.key == 'ph' || f.key == 'temp' ? 1 : 0)}${_unit(f.key)}');
  }
  return parts.join(', ');
}

/// Narasi singkat (2–4 kalimat) yang menyusun hubungan SC–IoT menjadi satu penjelasan.
String healthNarrative(PlantHealthResult r) {
  final name = r.label == null ? '' : (kNamaPenyakit[r.label] ?? r.label!).toLowerCase();
  final pct = '${(r.score * 100).round()} %';
  final s = <String>[];

  // 1. kondisi
  switch (r.term) {
    case 'indikasi':
      s.add('Hasil pindaian menunjukkan indikasi penyakit $name (keyakinan $pct, kedua model sepakat).');
      break;
    case 'dugaan':
      final why = switch (r.caseId) {
        'K2' => 'model deteksi dan klasifikasi belum sepakat',
        'K5' => 'gejala hanya dikenali model klasifikasi',
        _ => 'keyakinan model masih sedang',
      };
      s.add('Hasil pindaian mengarah pada dugaan penyakit $name (keyakinan $pct; $why), '
          'sehingga perlu dipastikan dengan pemeriksaan langsung.');
      break;
    case 'tampak sehat':
      s.add('Tidak ditemukan gejala penyakit pada bagian yang dipindai; tanaman tampak sehat (keyakinan $pct).');
      break;
    default:
      s.add(r.visualNotes.contains('bukan_tanaman')
          ? 'Kamera belum mengarah ke tanaman padi, sehingga kondisi tanaman belum dapat dinilai.'
          : (r.visualNotes.contains('menunggu_cnn')
              ? 'Pindaian sedang dianalisis; kondisi tanaman belum dapat dipastikan.'
              : 'Kondisi tanaman belum dapat dipastikan dari pindaian ini.'));
  }

  // 2. lingkungan (hanya bila ada kondisi penyakit)
  final disease = r.label != null && kDiseases.contains(r.label) && r.term != 'belum dapat dipastikan';
  if (disease) {
    if (r.label == 'Tungro') {
      s.add('Tungro ditularkan wereng hijau; data suhu, kelembapan, dan tanah tidak menentukan risiko tungro.');
    } else if (!r.envUsable) {
      s.add(r.freshness == 'usang'
          ? 'Penilaian tanpa data lingkungan karena data sensor terakhir sudah lebih dari 3 jam.'
          : 'Penilaian tanpa data lingkungan karena data sensor tidak tersedia.');
    } else {
      final vals = sensorSummaryText(r);
      final sup = r.links.where((l) => l.supports && l.factor != 'phase').toList();
      final no = r.links.where((l) => l.relation == 'tidak_mendukung').toList();
      final prefix = vals.isEmpty ? '' : 'Data sensor menunjukkan $vals. ';
      if (sup.isNotEmpty) {
        s.add('${prefix}PHM menilai ${sup.length} faktor lingkungan mendukung perkembangan $name '
            '(${sup.map(_factorName).join(', ')}).');
      } else if (no.isNotEmpty) {
        s.add('${prefix}Kondisi lingkungan yang terukur tidak menunjukkan faktor yang mendukung perkembangan $name; '
            'gejala yang sudah tampak tetap perlu diperiksa.');
      } else {
        s.add('${prefix}Data lingkungan belum cukup untuk menilai kaitannya dengan $name.');
      }
    }
  }

  // 3. fase
  final c = r.crop;
  if (c.hst != null && c.phase != 'tidak_diketahui') {
    s.add('Tanaman berumur ${c.hst} HST${c.variety == null || c.variety!.isEmpty ? '' : ' (${c.variety})'}, '
        'fase ${kNamaFase[c.phase]}${c.approx ? ' (perkiraan)' : ''}.');
  }

  // 4. risiko
  if (r.risk != 'tidak_dapat_dinilai' && disease) {
    s.add('Tingkat risiko ${r.risk} karena ${r.riskReasons.join(', ')}.');
  }
  return s.join(' ');
}

String _factorName(PhmLink l) => switch (l.factor) {
      'airHumidity' => 'kelembapan udara 24 jam',
      'airTemp' => 'suhu udara',
      'soilMoisture' => 'kelembapan tanah',
      'soilPh' => 'pH tanah',
      _ => l.factor,
    };

class HealthDescription {
  final String title;
  final String subtitle;
  final List<String> notes;
  final List<String> recommendations;
  const HealthDescription(this.title, this.subtitle, this.notes, this.recommendations);
}

/// Teks lengkap untuk Scan AR (label, Riwayat) dan halaman pengembang (live scan).
HealthDescription describeHealth(PlantHealthResult r, {PlantHealthConfig cfg = const PlantHealthConfig()}) {
  final pct = '${(r.score * 100).round()}%';
  final src = r.confidenceSource == 'cnn' ? 'klasifikasi CNN' : 'deteksi YOLO';
  final subtitle = r.term == 'belum dapat dipastikan'
      ? (r.visualNotes.contains('menunggu_cnn') ? 'Menganalisis…' : 'Arahkan kamera lebih dekat ke daun')
      : 'Keyakinan ${r.level} ($pct dari $src) · Risiko ${kNamaRisiko[r.risk]!.toLowerCase()}';
  final notes = <String>[
    healthNarrative(r),
    for (final l in r.links)
      if (l.relation != 'tidak_berkaitan' || l.factor != 'sensor') l.message,
    for (final f in r.fields.values)
      if (f.quality == 'di_luar_rentang' || f.quality == 'macet') _qualityMessage(f),
    ...r.notes,
  ];
  return HealthDescription(healthTitle(r), subtitle, notes, [for (final a in r.actions) a.text]);
}
