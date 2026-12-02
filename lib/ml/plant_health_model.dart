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

  // Fusi YOLO–CNN (revisi v5.1, dari uji sampel golden model v3):
  // - CNN sangat yakin "sehat" mengalahkan bukti YOLO yang lemah (alarm palsu, mis. kotak Tungro 0,71 pada daun sehat).
  // - CNN sangat yakin pada penyakit yang SAMA menguatkan kotak YOLO sedang (Blast YOLO 0,39 + CNN 1,00 = indikasi).
  final double cnnHealthyVeto; // CNN "sehat" >= ini menahan kotak penyakit yang lemah (0,95)
  final double vetoYoloMax; // kotak penyakit < ini dianggap lemah terhadap veto CNN (0,80)
  final int vetoMaxBoxes; // ... dan jumlah kotaknya <= ini (2); bercak banyak tidak ditahan
  final double cnnConfirm; // CNN penyakit sama >= ini menaikkan K3 menjadi indikasi (0,95)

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
    this.cnnHealthyVeto = 0.95,
    this.vetoYoloMax = 0.80,
    this.vetoMaxBoxes = 2,
    this.cnnConfirm = 0.95,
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
  PhmLink(this.factor, this.relation, this.ruleId, this.message);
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
  final List<String> visualNotes; // menunggu_cnn | hanya_cnn | bukan_tanaman | model_bertentangan | dikuatkan_cnn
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
  // Veto CNN: kotak penyakit yang lemah (keyakinan < 0,80, paling banyak 2 kotak) berlawanan dengan CNN yang
  // sangat yakin tanaman sehat. Kedua model bertentangan, jadi hasilnya belum dapat dipastikan (bukan "dugaan").
  final vetoed = top != null &&
      top.conf >= cfg.uncertainBelow &&
      hasCnn &&
      cnnTop == 'Healthy' &&
      cnnConf >= cfg.cnnHealthyVeto &&
      top.conf < cfg.vetoYoloMax &&
      counts[top.label]! <= cfg.vetoMaxBoxes;
  if (vetoed) {
    term = 'belum dapat dipastikan';
    caseId = 'K7';
    visualNotes.add('model_bertentangan');
  } else if (top != null && top.conf >= cfg.uncertainBelow) {
    label = top.label;
    score = top.conf;
    source = 'yolo';
    if (top.conf < cfg.confHigh && hasCnn && cnnTop == label && cnnConf >= cfg.cnnConfirm) {
      // YOLO sedang + CNN sangat yakin pada penyakit yang sama: dua model independen sepakat = indikasi.
      // Keyakinan = rata-rata keduanya (YOLO saja untuk bercak kecil seperti blas jarang > 0,5).
      term = 'indikasi';
      caseId = 'K1';
      score = (top.conf + cnnConf) / 2;
      visualNotes.add('dikuatkan_cnn');
    } else if (top.conf >= cfg.confHigh) {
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
    reasons.add(term == 'indikasi'
        ? tr('gejala visual kuat dan kedua model sepakat', 'strong visual symptoms and both models agree')
        : tr('gejala masih berupa dugaan', 'symptoms are still only suspected'));
    final envSupport = links.where((l) => l.supports && l.factor != 'phase').length;
    if (envSupport >= 1) {
      riskScore += envSupport >= 2 ? 2 : 1;
      reasons.add(envSupport >= 2
          ? tr('$envSupport faktor lingkungan mendukung', '$envSupport environmental factors are favorable')
          : tr('1 faktor lingkungan mendukung', '1 environmental factor is favorable'));
    }
    if (links.any((l) => l.supports && l.factor == 'phase')) {
      riskScore += 1;
      reasons.add(tr('fase ${phaseName(crop.phase)} rentan', 'the ${phaseName(crop.phase)} stage is susceptible'));
    }
    if (lesionLevel == 'banyak') {
      riskScore += 1;
      reasons.add(tr('bercak banyak ($lesions)', 'many lesions ($lesions)'));
    }
    risk = riskScore >= 4 ? 'tinggi' : (riskScore >= 2 ? 'sedang' : 'rendah');
  }

  // ---------------- 5. catatan
  final notes = <String>[];
  if (term == 'tampak sehat') {
    notes.add(tr('Satu kali pindai belum memastikan tanaman bebas penyakit; periksa beberapa rumpun.',
        'A single scan does not confirm the plant is disease-free; check several clumps.')); // SC-01
    final fungal = hist != null &&
        (((hist.rhHours90 ?? 0) >= 6 && _between(hist.tempMean, 22, 28)) ||
            ((hist.rhHours85 ?? 0) >= 8 && _between(hist.tempMean, 20, 34)));
    if (fungal) {
      notes.add(tr('Kondisi lingkungan 24 jam terakhir mendukung penyakit jamur/bakteri daun; lanjutkan pemantauan.',
          'Conditions over the last 24 hours favor fungal/bacterial leaf diseases; keep monitoring.'));
    }
  }
  if (vetoed) {
    final marked = '${kNamaPenyakit[top.label] ?? top.label} ${(top.conf * 100).round()}%';
    final healthy = '${(cnnConf * 100).round()}%';
    notes.add(tr('Model deteksi menandai $marked, tetapi model klasifikasi menilai tanaman sehat ($healthy). '
            'Dekatkan kamera ke bagian yang ditandai untuk memastikan.',
        'The detection model marked $marked, but the classification model rates the plant as healthy ($healthy). '
            'Move the camera closer to the marked part to confirm.'));
  } else if (others.isNotEmpty) {
    final list = others.map((n) => '${kNamaPenyakit[n]} ${(yolo[n]! * 100).round()}%').join(', ');
    notes.add(tr('Juga terdeteksi: $list.', 'Also detected: $list.'));
  }
  if (caseId == 'K2' && hasCnn) {
    final pick = kNamaPenyakit[cnnTop] ?? cnnTop;
    notes.add(tr('Model klasifikasi (CNN) memilih $pick; hasil kedua model belum sepakat.',
        'The classification model (CNN) chose $pick; the two models do not agree yet.'));
  }
  if (caseId == 'K5') {
    notes.add(tr('Gejala tidak ditandai oleh model deteksi; hasil berasal dari klasifikasi seluruh gambar.',
        'The detection model did not mark any symptom; the result comes from classifying the whole image.'));
  }
  if (freshness == 'terlambat') {
    notes.add(tr('Data sensor dibaca ${_when(sensor!.timestamp)} (bukan data terkini).',
        'Sensor data was read at ${_when(sensor.timestamp)} (not current).'));
  } else if (freshness == 'usang') {
    notes.add(tr('Data sensor terakhir dibaca ${_when(sensor!.timestamp)}, lebih dari 3 jam lalu, sehingga tidak dipakai.',
        'The last sensor data was read at ${_when(sensor.timestamp)}, more than 3 hours ago, so it is not used.'));
  }
  if (envUsable && h != null && !h.enough && isDisease && label != 'Tungro') {
    notes.add(tr('Riwayat sensor 24 jam baru mencakup ${h.coverageHours} jam (perlu ≥ $kMinHistoryHours jam).',
        'The 24-hour sensor history covers only ${h.coverageHours} hours (needs ≥ $kMinHistoryHours hours).'));
  }
  if (crop.approx && crop.phase != 'tidak_diketahui') {
    notes.add(tr('Varietas lahan belum diisi; fase dihitung dari acuan umur panen $kDefaultHarvestHst HST (perkiraan).',
        'The field variety is not set; the stage is estimated from a reference harvest age of $kDefaultHarvestHst DAP.'));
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

String _noEnv(_Ctx c) => c.envUsable
    ? tr('riwayat 24 jam belum cukup', 'not enough 24-hour history')
    : tr('data sensor tidak tersedia/usang', 'sensor data unavailable/outdated');

PhmLink _waterLevel(String ruleId, String disease) => PhmLink('waterLevel', 'tidak_dapat_dinilai', ruleId,
    tr('Ketinggian air tidak diukur oleh alat, sehingga pengaruh genangan terhadap $disease tidak dapat dinilai.',
        'The device does not measure water depth, so the effect of flooding on $disease cannot be assessed.'));

List<PhmLink> _blastLinks(_Ctx c) {
  final out = <PhmLink>[];
  final h = c.hist;
  // BL-01: RH >= 90 % >= 6 jam DAN suhu rata-rata 22–28 °C
  if (h != null && h.rhHours90 != null) {
    final rh = h.rhHours90!, t = h.tempMean;
    if (rh >= 6 && _between(t, 22, 28)) {
      out.add(PhmLink('airHumidity', 'mendukung', 'BL-01',
          tr('Kelembapan udara ≥ 90 % selama $rh jam dalam 24 jam terakhir dengan suhu rata-rata ${_fmt(t)} °C, '
              'kondisi yang mendukung perkembangan jamur blas.',
              'Air humidity ≥ 90 % for $rh hours in the last 24 hours with an average temperature of ${_fmt(t)} °C, '
              'conditions that favor the blast fungus.')));
    } else if (rh < 2) {
      out.add(PhmLink('airHumidity', 'tidak_mendukung', 'BL-01b',
          tr('Kelembapan udara ≥ 90 % hanya $rh jam dalam 24 jam terakhir; kondisi ini tidak mendukung penyebaran blas.',
              'Air humidity was ≥ 90 % for only $rh hours in the last 24 hours; this does not favor the spread of blast.')));
    } else {
      out.add(PhmLink('airHumidity', 'tidak_mendukung', 'BL-01',
          tr('Kelembapan udara ≥ 90 % selama $rh jam dengan suhu rata-rata ${_fmt(t)} °C belum memenuhi kondisi '
              'yang mendukung blas (≥ 6 jam pada 22–28 °C).',
              'Air humidity ≥ 90 % for $rh hours with an average temperature of ${_fmt(t)} °C does not yet meet the '
              'conditions that favor blast (≥ 6 hours at 22–28 °C).')));
    }
  } else {
    final t = c.cur('temp');
    out.add(PhmLink('airHumidity', 'tidak_dapat_dinilai', 'BL-01c',
        tr('Kaitan suhu${t == null ? '' : ' ${_fmt(t)} °C'} dan kelembapan udara dengan blas tidak dapat dinilai '
            '(${_noEnv(c)}); suhu saja tidak cukup.',
            'The link between temperature${t == null ? '' : ' ${_fmt(t)} °C'}, air humidity, and blast cannot be assessed '
            '(${_noEnv(c)}); temperature alone is not enough.')));
  }
  // BL-02: tanah mengering (< 70 %)
  final s = c.soil;
  if (s != null) {
    final (v, isMin) = s;
    final what = isMin ? tr('Kelembapan tanah terendah 24 jam terakhir', 'Lowest soil moisture in the last 24 hours') : tr('Kelembapan tanah', 'Soil moisture');
    if (v < c.cfg.soilDry) {
      out.add(PhmLink('soilMoisture', 'mendukung', 'BL-02',
          tr('$what ${_fmt(v, 0)} %: tanah mulai mengering. Kekurangan air termasuk kondisi yang memperparah blas.',
              '$what ${_fmt(v, 0)} %: the soil is drying out. Water shortage is one of the conditions that worsen blast.')));
    } else {
      out.add(PhmLink('soilMoisture', 'tidak_mendukung', 'BL-02',
          tr('$what ${_fmt(v, 0)} % tidak menunjukkan kekurangan air.', '$what ${_fmt(v, 0)} % shows no water shortage.')));
    }
  } else {
    out.add(PhmLink('soilMoisture', 'tidak_dapat_dinilai', 'BL-02',
        tr('Kelembapan tanah tidak dapat dinilai (${_soilWhy(c)}).', 'Soil moisture cannot be assessed (${_soilWhy(c)}).')));
  }
  out.add(_waterLevel('BL-02', tr('blas', 'blast')));
  // BL-03: fase reproduktif
  if (c.crop.phase == 'reproduktif') {
    out.add(PhmLink('phase', 'mendukung', 'BL-03',
        tr('Tanaman dalam fase reproduktif, saat blas dapat menyerang leher malai.',
            'The plant is in the reproductive stage, when blast can attack the panicle neck.')));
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
          tr('Suhu rata-rata ${_fmt(t)} °C dengan kelembapan udara ≥ 85 % selama $rh jam dalam 24 jam terakhir, '
              'kondisi yang mendukung perkembangan bakteri hawar daun.',
              'Average temperature ${_fmt(t)} °C with air humidity ≥ 85 % for $rh hours in the last 24 hours, '
              'conditions that favor the leaf blight bacteria.')));
    } else if (t < 25) {
      out.add(PhmLink('airTemp', 'tidak_mendukung', 'HD-01b',
          tr('Suhu rata-rata 24 jam ${_fmt(t)} °C di bawah rentang yang disukai bakteri hawar daun (25–34 °C).',
              'The 24-hour average temperature of ${_fmt(t)} °C is below the range favored by leaf blight bacteria (25–34 °C).')));
    } else {
      out.add(PhmLink('airHumidity', 'tidak_mendukung', 'HD-01',
          tr('Suhu rata-rata ${_fmt(t)} °C dan kelembapan udara ≥ 85 % selama $rh jam belum memenuhi kondisi '
              'yang mendukung hawar daun bakteri.',
              'An average temperature of ${_fmt(t)} °C and air humidity ≥ 85 % for $rh hours do not yet meet the '
              'conditions that favor bacterial leaf blight.')));
    }
  } else {
    out.add(PhmLink('airHumidity', 'tidak_dapat_dinilai', 'HD-01',
        tr('Kaitan suhu dan kelembapan udara dengan hawar daun bakteri tidak dapat dinilai (${_noEnv(c)}).',
            'The link between temperature, air humidity, and bacterial leaf blight cannot be assessed (${_noEnv(c)}).')));
  }
  // HD-02: genangan/banjir tidak diukur
  final s = c.cur('soil');
  if (s != null && s >= c.cfg.soilSaturated) {
    out.add(PhmLink('soilMoisture', 'tidak_dapat_dinilai', 'HD-02',
        tr('Tanah jenuh air (${_fmt(s, 0)} %). Genangan dalam dapat menyebarkan bakteri, tetapi kedalaman air tidak diukur.',
            'The soil is saturated (${_fmt(s, 0)} %). Deep flooding can spread the bacteria, but water depth is not measured.')));
  }
  out.add(_waterLevel('HD-02', tr('hawar daun bakteri', 'bacterial leaf blight')));
  // HD-03: fase vegetatif/reproduktif
  if (c.crop.phase == 'vegetatif' || c.crop.phase == 'reproduktif') {
    out.add(PhmLink('phase', 'mendukung', 'HD-03',
        tr('Tanaman dalam fase ${phaseName(c.crop.phase)}, fase yang rentan terhadap hawar daun bakteri.',
            'The plant is in the ${phaseName(c.crop.phase)} stage, which is susceptible to bacterial leaf blight.')));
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
          tr('Kelembapan udara ≥ 85 % selama $rh jam dengan suhu rata-rata ${_fmt(t)} °C, '
              'kondisi yang mendukung perkembangan bercak cokelat.',
              'Air humidity ≥ 85 % for $rh hours with an average temperature of ${_fmt(t)} °C, '
              'conditions that favor brown spot.')));
    } else {
      out.add(PhmLink('airHumidity', 'tidak_mendukung', 'BC-01',
          tr('Kelembapan udara ≥ 85 % selama $rh jam dengan suhu rata-rata ${_fmt(t)} °C belum memenuhi kondisi '
              'yang mendukung bercak cokelat.',
              'Air humidity ≥ 85 % for $rh hours with an average temperature of ${_fmt(t)} °C does not yet meet the '
              'conditions that favor brown spot.')));
    }
  } else {
    out.add(PhmLink('airHumidity', 'tidak_dapat_dinilai', 'BC-01',
        tr('Kaitan kelembapan udara dengan bercak cokelat tidak dapat dinilai (${_noEnv(c)}).',
            'The link between air humidity and brown spot cannot be assessed (${_noEnv(c)}).')));
  }
  final s = c.soil;
  if (s != null) {
    final (v, isMin) = s;
    final what = isMin ? tr('Kelembapan tanah terendah 24 jam terakhir', 'Lowest soil moisture in the last 24 hours') : tr('Kelembapan tanah', 'Soil moisture');
    out.add(v < c.cfg.soilDry
        ? PhmLink('soilMoisture', 'mendukung', 'BC-02',
            tr('$what ${_fmt(v, 0)} %: tanaman berisiko kekurangan air, kondisi yang mendukung bercak cokelat.',
                '$what ${_fmt(v, 0)} %: the plant risks water shortage, a condition that favors brown spot.'))
        : PhmLink('soilMoisture', 'tidak_mendukung', 'BC-02',
            tr('$what ${_fmt(v, 0)} % tidak menunjukkan kekurangan air.', '$what ${_fmt(v, 0)} % shows no water shortage.')));
  }
  final ph = c.cur('ph');
  if (ph != null) {
    if (ph < c.cfg.phLow || ph > c.cfg.phHigh) {
      out.add(PhmLink('soilPh', 'perlu_diperhatikan', 'BC-03',
          tr('pH tanah ${_fmt(ph)} di luar 5,5–7,0. Ini penanda kemungkinan masalah hara, bukan penyebab bercak.',
              'Soil pH ${_fmt(ph)} is outside 5.5–7.0. This hints at a possible nutrient problem, not the cause of the spots.')));
    }
    final soilNow = c.cur('soil');
    if (ph < c.cfg.phLow && soilNow != null && soilNow >= c.cfg.soilSaturated) {
      out.add(PhmLink('soilPh', 'perlu_diperhatikan', 'BC-04',
          tr('Tanah masam dan jenuh air: bintik cokelat bisa juga berasal dari keracunan besi, bukan penyakit.',
              'Acidic, saturated soil: brown specks may also come from iron toxicity, not disease.')));
    }
  } else if (c.fields['ph']!.quality != 'ok' && c.envUsable) {
    out.add(PhmLink('soilPh', 'tidak_dapat_dinilai', 'BC-03',
        tr('pH tanah tidak dapat dinilai (data pH bermasalah).', 'Soil pH cannot be assessed (problematic pH data).')));
  }
  if (c.crop.phase == 'pemasakan') {
    out.add(PhmLink('phase', 'perlu_diperhatikan', 'BC-05',
        tr('Fase pemasakan: bercak cokelat juga dapat menyerang gabah.', 'Ripening stage: brown spot can also attack the grains.')));
  }
  return out;
}

List<PhmLink> _tungroLinks(_Ctx c) => [
      PhmLink('sensor', 'tidak_berkaitan', 'TG-01', _tungroSensorText),
      if (c.crop.phase == 'vegetatif')
        PhmLink('phase', 'mendukung', 'TG-02',
            tr('Tanaman dalam fase vegetatif, fase yang paling rentan terhadap tungro.',
                'The plant is in the vegetative stage, the stage most susceptible to tungro.')),
    ];

String get _tungroSensorText => tr('Tungro ditularkan wereng hijau; data suhu, kelembapan, dan tanah tidak menentukan risiko tungro.',
    'Tungro is spread by green leafhoppers; temperature, humidity, and soil data do not determine tungro risk.');

String _soilWhy(_Ctx c) {
  if (!c.envUsable) return tr('data sensor tidak tersedia/usang', 'sensor data unavailable/outdated');
  final q = c.fields['soil']!.quality;
  return switch (q) {
    'di_luar_rentang' => tr('nilai di luar rentang wajar, periksa probe', 'value outside the normal range, check the probe'),
    'macet' => tr('nilai tidak berubah, periksa probe', 'value is not changing, check the probe'),
    _ => tr('sensor tidak mengirim data', 'the sensor is not sending data'),
  };
}

// ------------------------------------------------------------------ saran tindakan

class _A {
  final String cat, text;
  final Set<String>? phases; // null = semua fase
  final bool triggered; // dipicu aturan lingkungan
  _A(this.cat, this.text, {this.phases, this.triggered = false});
}

const _vegRep = {'vegetatif', 'reproduktif'};

List<PhmAction> _actions(String term, String caseId, String? label, String phase, List<PhmLink> links, String risk,
    List<String> visualNotes, int max) {
  bool rule(String id) => links.any((l) => l.ruleId == id && (l.supports || l.relation == 'perlu_diperhatikan'));
  final list = <_A>[];
  if (term == 'belum dapat dipastikan') {
    list.add(visualNotes.contains('bukan_tanaman')
        ? _A('pemeriksaan_lanjutan', tr('Arahkan kamera ke daun atau rumpun padi.', 'Point the camera at rice leaves or clumps.'))
        : _A('pemeriksaan_lanjutan',
            tr('Dekatkan kamera ke daun (±20–30 cm), pastikan cahaya cukup, dan tahan kamera tetap stabil.', 'Bring the camera close to the leaves (±20–30 cm), make sure there is enough light, and hold it steady.')));
    list.add(_A('pemeriksaan_lanjutan', tr('Bila terlihat gejala, periksa langsung daun dan rumpun di sekitarnya.', 'If symptoms are visible, inspect the leaves and nearby clumps directly.')));
  } else if (term == 'tampak sehat') {
    list.add(_A('pemantauan', tr('Lanjutkan pemantauan rutin dan pindai beberapa rumpun lain.', 'Continue routine monitoring and scan a few other clumps.')));
    if (phase == 'lewat_umur') list.add(_A('pemantauan', tr('Periksa kesiapan panen (gabah menguning ±90 %).', 'Check harvest readiness (±90 % of grains yellow).')));
  } else {
    switch (label) {
      case 'Blast':
        list.addAll([
          _A('pemeriksaan_lanjutan', tr('Periksa bercak serupa pada daun dan rumpun lain.', 'Look for similar spots on other leaves and clumps.')),
          _A('pemeriksaan_lanjutan', tr('Periksa leher malai dan buku batang (menghitam atau patah).', 'Check the panicle neck and stem nodes (blackened or broken).'),
              phases: {'reproduktif', 'pemasakan', 'lewat_umur'}),
          if (rule('BL-02'))
            _A('air', tr('Bila memungkinkan, genangi lahan; kekurangan air memperparah blas.', 'If possible, flood the field; water shortage worsens blast.'),
                phases: _vegRep, triggered: true),
          if (rule('BL-01'))
            _A('lingkungan', tr('Hindari kegiatan di lahan saat tanaman basah agar spora tidak menyebar.', 'Avoid working in the field while plants are wet so spores do not spread.'),
                triggered: true),
          _A('pemupukan', tr('Hindari nitrogen berlebih; berikan N bertahap (2–3 kali), bukan sekaligus.', 'Avoid excess nitrogen; apply N in 2–3 splits, not all at once.'),
              phases: _vegRep),
          if (risk == 'tinggi') _A('pengendalian', tr('Konsultasikan fungisida yang sesuai dengan penyuluh pertanian.', 'Consult an agricultural extension officer about a suitable fungicide.')),
        ]);
        break;
      case 'Blight':
        list.addAll([
          _A('pemeriksaan_lanjutan',
              tr('Periksa tepi daun: garis kebasahan yang berubah kuning-oranye memanjang, kadang ada tetesan bakteri.', 'Check the leaf edges: water-soaked streaks turning long and yellow-orange, sometimes with bacterial droplets.')),
          _A('air', tr('Jaga drainase; air genangan atau banjir menyebarkan bakteri antartanaman.', 'Keep drainage working; standing water or floods spread the bacteria between plants.')),
          _A('pemupukan', tr('Berikan N secukupnya; tunda pemupukan N tambahan.', 'Apply only enough N; postpone extra N fertilizer.'), phases: _vegRep),
          _A('lingkungan', tr('Kurangi pelukaan tanaman; jangan memotong ujung bibit saat tanam.', 'Reduce plant injuries; do not cut seedling tips when transplanting.'), phases: {'vegetatif'}),
          _A('pengendalian', tr('Setelah panen, keringkan lahan dan benamkan atau bajak tunggul jerami.', 'After harvest, dry the field and plow under or bury the stubble.'),
              phases: {'pemasakan', 'lewat_umur'}),
        ]);
        break;
      case 'Brown Spot':
        list.addAll([
          _A('pemeriksaan_lanjutan', tr('Periksa bercak oval cokelat berpusat abu-abu pada daun dan gabah.', 'Look for oval brown spots with gray centers on leaves and grains.')),
          if (rule('BC-04'))
            _A('pemeriksaan_lanjutan',
                tr('Periksa tanda keracunan besi: daun kecokelatan merata dari ujung daun bawah dan akar berlapis oranye-cokelat.', 'Check for iron toxicity: lower leaves evenly browning from the tip and roots coated orange-brown.'),
                triggered: true),
          if (rule('BC-03')) _A('pemeriksaan_lanjutan', tr('Uji hara tanah (K, Si) dan pH.', 'Test soil nutrients (K, Si) and pH.'), triggered: true),
          if (rule('BC-02'))
            _A('air', tr('Hindari tanaman kekurangan air.', 'Do not let the plants run short of water.'), phases: _vegRep, triggered: true),
          _A('pemupukan', tr('Pupuk berimbang: urea sesuai dosis atau bagan warna daun, dan cukupi kalium.', 'Balanced fertilizer: urea at the right dose or by leaf color chart, with enough potassium.'),
              phases: _vegRep),
        ]);
        break;
      case 'Tungro':
        list.addAll([
          if (term == 'dugaan')
            _A('pemeriksaan_lanjutan',
                tr('Periksa rumpun lain: daun menguning-oranye dari ujung, tanaman kerdil, dan anakan sedikit.', 'Check other clumps: leaves yellow-orange from the tip, stunted plants, and few tillers.')),
          _A('pengendalian', tr('Cabut dan musnahkan tanaman bergejala sedini mungkin.', 'Uproot and destroy symptomatic plants as early as possible.')),
          _A('pemantauan', tr('Pantau populasi wereng hijau di lahan secara rutin.', 'Monitor the green leafhopper population in the field regularly.')),
          _A('lingkungan',
              tr('Musim berikutnya: tanam serempak dengan lahan sekitar, beri masa bera, dan gunakan varietas tahan.', 'Next season: plant at the same time as nearby fields, leave a fallow period, and use resistant varieties.')),
        ]);
        break;
    }
    if (phase == 'lewat_umur') list.add(_A('pemantauan', tr('Periksa kesiapan panen.', 'Check harvest readiness.')));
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

/// Nama sensor untuk pengguna, mengikuti bahasa aktif.
Map<String, String> get kNamaSensor => isEn
    ? const {'temp': 'Air temperature', 'hum': 'Air humidity', 'ph': 'Soil pH', 'soil': 'Soil moisture'}
    : const {'temp': 'Suhu udara', 'hum': 'Kelembapan udara', 'ph': 'pH tanah', 'soil': 'Kelembapan tanah'};

/// Tingkat risiko untuk pengguna, mengikuti bahasa aktif.
Map<String, String> get kNamaRisiko => isEn
    ? const {'rendah': 'Low', 'sedang': 'Medium', 'tinggi': 'High', 'tidak_dapat_dinilai': 'Cannot be assessed yet'}
    : const {'rendah': 'Rendah', 'sedang': 'Sedang', 'tinggi': 'Tinggi', 'tidak_dapat_dinilai': 'Belum dapat dinilai'};

/// Nama penyakit untuk pengguna, mengikuti bahasa aktif.
Map<String, String> get kNamaPenyakit => isEn ? _namaEn : _namaId;

String get kDisclaimer => tr('Hasil ini adalah informasi pendukung, bukan pengganti pemeriksaan oleh ahli/penyuluh pertanian.',
    'This result is supporting information, not a substitute for an examination by an agricultural expert/extension officer.');

String _fmt(double? v, [int digits = 1]) => v == null ? '-' : decStr(v, digits);

/// Waktu pembacaan sensor, mis. "08.05, 2/11".
String _when(DateTime t) => '${t.hour.toString().padLeft(2, '0')}.${t.minute.toString().padLeft(2, '0')}, ${t.day}/${t.month}';

String _unit(String k) => switch (k) { 'temp' => ' °C', 'ph' => '', _ => ' %' };

String _qualityMessage(SensorField f) => switch (f.quality) {
      'di_luar_rentang' =>
        tr('${kNamaSensor[f.key]} ${_fmt(f.value, f.key == 'ph' ? 1 : 0)}${_unit(f.key)} di luar rentang wajar; periksa sensor (data tidak dipakai).',
            '${kNamaSensor[f.key]} ${_fmt(f.value, f.key == 'ph' ? 1 : 0)}${_unit(f.key)} is outside the normal range; check the sensor (data not used).'),
      'macet' => tr('${kNamaSensor[f.key]} tidak berubah pada $kStuckRun pembacaan terakhir; periksa sensor (data tidak dipakai).',
          '${kNamaSensor[f.key]} has not changed over the last $kStuckRun readings; check the sensor (data not used).'),
      _ => '',
    };

/// Judul kondisi, mis. "Indikasi Penyakit Blas".
String healthTitle(PlantHealthResult r) {
  final name = r.label == null ? null : (kNamaPenyakit[r.label] ?? r.label!);
  return switch (r.term) {
    'indikasi' => tr('Indikasi Penyakit $name', '$name Disease Indicated'),
    'dugaan' => tr('Dugaan Penyakit $name', 'Suspected $name Disease'),
    'tampak sehat' => tr('Tanaman Tampak Sehat', 'Plant Looks Healthy'),
    _ => tr('Belum Dapat Dipastikan', 'Not Yet Conclusive'),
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
      s.add(tr('Hasil pindaian menunjukkan indikasi penyakit $name (keyakinan $pct, kedua model sepakat).',
          'The scan indicates $name (confidence $pct, both models agree).'));
      break;
    case 'dugaan':
      final why = switch (r.caseId) {
        'K2' => tr('model deteksi dan klasifikasi belum sepakat', 'the detection and classification models do not agree yet'),
        'K5' => tr('gejala hanya dikenali model klasifikasi', 'only the classification model recognized the symptoms'),
        _ => tr('keyakinan model masih sedang', 'model confidence is only moderate'),
      };
      s.add(tr('Hasil pindaian mengarah pada dugaan penyakit $name (keyakinan $pct; $why), '
              'sehingga perlu dipastikan dengan pemeriksaan langsung.',
          'The scan suggests suspected $name (confidence $pct; $why), so it should be confirmed by direct inspection.'));
      break;
    case 'tampak sehat':
      s.add(tr('Tidak ditemukan gejala penyakit pada bagian yang dipindai; tanaman tampak sehat (keyakinan $pct).',
          'No disease symptoms were found in the scanned part; the plant looks healthy (confidence $pct).'));
      break;
    default:
      s.add(r.visualNotes.contains('bukan_tanaman')
          ? tr('Kamera belum mengarah ke tanaman padi, sehingga kondisi tanaman belum dapat dinilai.',
              'The camera is not pointing at rice plants yet, so the plant condition cannot be assessed.')
          : r.visualNotes.contains('model_bertentangan')
          ? tr('Model deteksi dan model klasifikasi memberi hasil yang bertentangan, sehingga kondisi tanaman belum dapat dipastikan.',
              'The detection and classification models disagree, so the plant condition cannot be determined yet.')
          : (r.visualNotes.contains('menunggu_cnn')
              ? tr('Pindaian sedang dianalisis; kondisi tanaman belum dapat dipastikan.',
                  'The scan is being analyzed; the plant condition is not yet conclusive.')
              : tr('Kondisi tanaman belum dapat dipastikan dari pindaian ini.',
                  'The plant condition cannot be determined from this scan.')));
  }

  // 2. lingkungan (hanya bila ada kondisi penyakit)
  final disease = r.label != null && kDiseases.contains(r.label) && r.term != 'belum dapat dipastikan';
  if (disease) {
    if (r.label == 'Tungro') {
      s.add(_tungroSensorText);
    } else if (!r.envUsable) {
      s.add(r.freshness == 'usang'
          ? tr('Penilaian tanpa data lingkungan karena data sensor terakhir sudah lebih dari 3 jam.',
              'Assessed without environmental data because the last sensor data is more than 3 hours old.')
          : tr('Penilaian tanpa data lingkungan karena data sensor tidak tersedia.',
              'Assessed without environmental data because sensor data is unavailable.'));
    } else {
      final vals = sensorSummaryText(r);
      final sup = r.links.where((l) => l.supports && l.factor != 'phase').toList();
      final no = r.links.where((l) => l.relation == 'tidak_mendukung').toList();
      final prefix = vals.isEmpty ? '' : tr('Data sensor menunjukkan $vals. ', 'Sensor data shows $vals. ');
      if (sup.isNotEmpty) {
        final f = sup.map(_factorName).join(', ');
        s.add(prefix +
            tr('PHM menilai ${sup.length} faktor lingkungan mendukung perkembangan $name ($f).',
                'PHM finds ${sup.length} environmental factor${sup.length == 1 ? '' : 's'} favoring $name ($f).'));
      } else if (no.isNotEmpty) {
        s.add(prefix +
            tr('Kondisi lingkungan yang terukur tidak menunjukkan faktor yang mendukung perkembangan $name; '
                    'gejala yang sudah tampak tetap perlu diperiksa.',
                'The measured conditions show no factor favoring $name; visible symptoms still need checking.'));
      } else {
        s.add(prefix +
            tr('Data lingkungan belum cukup untuk menilai kaitannya dengan $name.',
                'There is not enough environmental data to assess its link with $name.'));
      }
    }
  }

  // 3. fase
  final c = r.crop;
  if (c.hst != null && c.phase != 'tidak_diketahui') {
    final v = c.variety == null || c.variety!.isEmpty ? '' : ' (${c.variety})';
    s.add(tr('Tanaman berumur ${c.hst} HST$v, fase ${phaseName(c.phase)}${c.approx ? ' (perkiraan)' : ''}.',
        'The plant is ${c.hst} DAP$v, ${phaseName(c.phase)} stage${c.approx ? ' (estimated)' : ''}.'));
  }

  // 4. risiko
  if (r.risk != 'tidak_dapat_dinilai' && disease) {
    s.add(tr('Tingkat risiko ${riskName(r.risk)} karena ${r.riskReasons.join(', ')}.',
        'Risk level is ${riskName(r.risk)} because ${r.riskReasons.join(', ')}.'));
  }
  return s.join(' ');
}

String _factorName(PhmLink l) => switch (l.factor) {
      'airHumidity' => tr('kelembapan udara 24 jam', '24-hour air humidity'),
      'airTemp' => tr('suhu udara', 'air temperature'),
      'soilMoisture' => tr('kelembapan tanah', 'soil moisture'),
      'soilPh' => tr('pH tanah', 'soil pH'),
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
  final src = r.confidenceSource == 'cnn' ? tr('klasifikasi CNN', 'CNN classification') : tr('deteksi YOLO', 'YOLO detection');
  final subtitle = r.term == 'belum dapat dipastikan'
      ? (r.visualNotes.contains('menunggu_cnn')
          ? tr('Menganalisis…', 'Analyzing…')
          : tr('Arahkan kamera lebih dekat ke daun', 'Move the camera closer to the leaves'))
      : tr('Keyakinan ${levelName(r.level)} ($pct dari $src) · Risiko ${kNamaRisiko[r.risk]!.toLowerCase()}',
          '${levelName(r.level)} confidence ($pct from $src) · ${kNamaRisiko[r.risk]} risk');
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
