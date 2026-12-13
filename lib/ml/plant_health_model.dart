// Plant Health Model (PHM) AgroLens — rule-based, Dart murni.
//
// PHM tidak sekadar meneruskan nama kelas dari kamera. Setiap pindaian melewati tahapan berikut:
//   1. Validasi SC     : kelas didukung, skor 0..1, kotak wajar, ada tanaman padi di layar.
//   2. Kondisi visual  : kasus K1–K7 (matriks relasi bagian 3) -> indikasi / dugaan / tampak sehat /
//                        belum dapat dipastikan. SC adalah bukti utama; skor model BUKAN peluang tanaman sakit.
//   3. Analisis gejala : jumlah & sebaran gejala yang ditandai SC, dicocokkan dengan basis pengetahuan
//                        penyakit (phm_knowledge.dart): ciri khas yang perlu dipastikan dan kondisi yang mirip.
//   4. Validasi IoT    : ketersediaan, rentang wajar, sensor macet, dan waktu baca terhadap waktu pemindaian.
//   5. Relevansi       : apakah temuan SC dan data IoT layak dianalisis bersama (phm_relevance.dart, R1–R5).
//   6. Relasi SC–IoT   : aturan bersumber BL-/HD-/BC-/TG- menilai apakah lingkungan MENDUKUNG penyakit itu.
//                        Data IoT tidak pernah menentukan atau mengganti nama penyakit.
//   7. Risiko          : dasar = yang lebih tinggi antara tingkat keyakinan (dugaan paling tinggi sedang) dan
//                        keparahan gejala (jumlah & luas gejala yang ditandai SC, revisi v5.3), lalu naik paling
//                        banyak satu tingkat oleh faktor pendukung (matriks bagian 6); hanya bila ada temuan penyakit.
//   8. Saran           : per penyakit, aturan pemicu, dan fase pertumbuhan (matriks bagian 7), dengan kode sumber.
//   9. Keluaran        : status hasil, ringkasan, gejala, skor model, interpretasi IoT, alasan, risiko, saran,
//                        dan keterbatasan, semuanya disusun dari data pindaian (tidak ada teks diagnosis statis).
// Acuan: PHM_v5_kontrak_data.md dan PHM_v5_matriks_relasi.md (sumber [S1]–[S22]).
// Nilai bertanda (rancangan) adalah keputusan rancangan sistem yang perlu divalidasi dengan data lapangan.
// Sensor ketinggian air tidak digunakan.
import '../l10n.dart';
import 'crop_context.dart';
import 'detection.dart';
import 'phm_knowledge.dart';
import 'phm_relevance.dart';
import 'sensor_reading.dart';

const String kPhmName = 'PHM v5';

const List<String> kYoloLabels = ['Blast', 'Blight', 'Brown Spot', 'Healthy', 'Tungro'];
const List<String> kDiseases = ['Blast', 'Blight', 'Brown Spot', 'Tungro'];
const List<String> kLesionClasses = ['Blast', 'Brown Spot']; // dianotasi per bercak

class PlantHealthConfig {
  final double detConfMin; // kotak YOLO minimal yang dihitung (0,25)
  final double uncertainBelow; // di bawah ini = belum dapat dipastikan (0,35)
  final double confHigh, confMid; // 0,70 / 0,50
  final double cnnMin; // skor CNN minimal untuk K4 "tampak sehat" (0,60, rancangan)
  final double cnnDiseaseMin; // skor CNN minimal untuk K5 (penyakit tanpa kotak YOLO) (0,85, rancangan)
  final double minPlantCoverage; // porsi warna tanaman minimal untuk K4–K6 (0,15, rancangan)
  final int lesionMid, lesionHigh; // 3 / 10 bercak (rancangan)
  final Duration freshMax; // <= ini: terkini (60 detik)
  final Duration lateMax; // <= ini: terlambat; lebih dari ini: usang (3 jam)
  final Duration clockSkew; // waktu sensor lebih maju dari ini = tidak wajar (5 menit, rancangan)
  final double phLow, phHigh; // 5,5–7,0 [S16]
  final double soilDry; // tanah < ini dianggap mengering (70 %, rancangan)
  final double soilSaturated; // tanah >= ini dianggap jenuh (95 %, rancangan)
  final double canopyArea; // dipakai refineDetections (kotak kelompok)
  final int maxActions;

  // Fusi YOLO–CNN (revisi v5.1, dari uji sampel golden model v3):
  // - CNN sangat yakin "sehat" mengalahkan bukti YOLO yang lemah (alarm palsu, mis. kotak Tungro 0,71 pada daun sehat).
  // - CNN sangat yakin pada penyakit yang SAMA menguatkan kotak YOLO sedang (Blast YOLO 0,39 + CNN 1,00 = indikasi).
  final double cnnHealthyVeto; // CNN "sehat" >= ini menahan kotak penyakit yang lemah (0,95)
  final double vetoYoloMax; // kotak penyakit < ini dianggap lemah terhadap veto CNN (0,80)
  final int vetoMaxBoxes; // ... dan jumlah kotaknya <= ini (2); bercak banyak tidak ditahan
  final double cnnConfirm; // CNN penyakit sama >= ini menaikkan K3 menjadi indikasi (0,95)

  // Pengaman salah baca (revisi v5.2, uji foto asli IRRI/Bugwood 5 Des 2026):
  // - Daun Tungro terbaca CNN sebagai Blas 0,58–0,88 tanpa satu pun kotak YOLO. YOLO cukup andal untuk Blas,
  //   Bercak Cokelat, dan Hawar Daun Bakteri (semua foto HDB mendapat kotak 0,63–0,80), jadi bila YOLO tidak
  //   menandai apa pun, CNN saja harus hampir pasti. Tungro tetap memakai cnnDiseaseMin karena YOLO hampir
  //   tidak pernah memberi kotak Tungro.
  // - CNN yang memberi peluang cukup besar pada penyakit lain disebut sebagai kemungkinan lain.
  final double cnnDiseaseStrictMin; // K5 tanpa kotak untuk Blas / Bercak Cokelat / HDB (0,95)
  final double cnnAltMin; // peluang CNN penyakit lain >= ini disebut "kemungkinan lain" (0,20)

  // Keparahan gejala (revisi v5.3, uji lapangan Des 2026): serangan parah sempat berisiko "sedang/rendah" karena
  // risiko hanya mengikuti keyakinan model. Keparahan dinilai dari kotak YOLO kelas terpilih (rancangan, perlu
  // dikalibrasi dengan foto lapangan):
  // - per bercak (Blas, Bercak Cokelat): sedang >= lesionMid (3) bercak atau >= 5 % bidang; berat >= lesionHigh (10)
  //   bercak atau >= 20 % bidang.
  // - per area (HDB, Tungro): sedang >= 2 area atau >= 10 % bidang; berat >= 4 area atau >= 30 % bidang.
  final double sevSpotAreaMid, sevSpotAreaHigh; // 5 / 20 (% bidang gambar)

  // HDB tanpa kotak (revisi v5.3, uji foto Tungro 13 Des 2026): foto Tungro terbaca CNN sebagai HDB 95–99 % tanpa
  // satu pun kotak YOLO, sedangkan foto HDB asli selalu mendapat kotak HDB (0,63–0,80, uji v5.2). Jadi HDB yang
  // HANYA berasal dari CNN tidak dipakai sebagai diagnosis: hasilnya "belum dapat dipastikan" + pemeriksaan pembeda
  // HDB/Tungro. false = perilaku lama (K5 HDB tetap "dugaan").
  final bool blockCnnOnlyBlight;
  // ... dan bila true, pola itu dibaca sebagai "Dugaan Tungro" (keyakinan dibatasi sedang), bukan "belum dapat
  // dipastikan". Dasar: YOLO andal untuk HDB (selalu memberi kotak) tetapi hampir tidak pernah memberi kotak Tungro,
  // sedangkan CNN membaca daun tungro sebagai HDB. Rancangan berbasis uji terbatas (4 foto); perlu divalidasi.
  final bool cnnOnlyBlightAsTungro;
  final int sevPatchMid, sevPatchHigh; // 2 / 4 area
  final double sevPatchAreaMid, sevPatchAreaHigh; // 10 / 30 (% bidang gambar)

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
    this.clockSkew = const Duration(minutes: 5),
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
    this.cnnDiseaseStrictMin = 0.95,
    this.cnnAltMin = 0.20,
    this.blockCnnOnlyBlight = true,
    this.cnnOnlyBlightAsTungro = true,
    this.sevSpotAreaMid = 5,
    this.sevSpotAreaHigh = 20,
    this.sevPatchMid = 2,
    this.sevPatchHigh = 4,
    this.sevPatchAreaMid = 10,
    this.sevPatchAreaHigh = 30,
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
  final String factor; // airHumidity | airTemp | soilMoisture | soilPh | phase | sensor
  final String relation; // mendukung | tidak_mendukung | tidak_berkaitan | tidak_dapat_dinilai | perlu_diperhatikan
  final String? ruleId; // aturan di matriks relasi
  final String message; // kalimat untuk petani
  final List<String> sensors; // sensor yang dipakai aturan ini (temp/hum/ph/soil)
  PhmLink(this.factor, this.relation, this.ruleId, this.message, [this.sensors = const []]);
  bool get supports => relation == 'mendukung';
}

class PhmAction {
  final String category; // pemeriksaan_lanjutan | air | lingkungan | pemupukan | pengendalian | pemantauan
  final String text;
  final List<String> sources; // kode sumber matriks relasi, mis. ['S3']
  const PhmAction(this.category, this.text, [this.sources = const []]);
}

/// Hasil validasi masukan SC (tahap 1).
class ScCheck {
  final String plant; // padi | bukan_padi | tidak_diketahui
  final double? plantCoverage;
  final int boxesAccepted;
  final int boxesRejected; // kelas tidak didukung, skor tidak wajar, atau kotak tidak valid
  final bool cnnValid;
  final List<String> issues;
  const ScCheck({
    required this.plant,
    required this.plantCoverage,
    required this.boxesAccepted,
    required this.boxesRejected,
    required this.cnnValid,
    required this.issues,
  });
}

/// Ringkasan gejala yang ditandai SC (tahap 3).
class VisualEvidence {
  final int boxes; // kotak kelas terpilih (>= detConfMin)
  final double areaPct; // perkiraan luas gabungan kotak kelas terpilih terhadap bidang gambar (0..100)
  final String pattern; // per_bercak | per_area | tanpa_kotak
  final String description; // kalimat ringkas untuk pengguna
  final DiseaseKnowledge? knowledge; // ciri khas penyakit dari basis pengetahuan
  const VisualEvidence({
    required this.boxes,
    required this.areaPct,
    required this.pattern,
    required this.description,
    required this.knowledge,
  });
}

/// Interpretasi satu parameter IoT untuk pengguna (tahap 4–6).
class EnvReading {
  final String key; // temp | hum | soil | ph
  final double? value;
  final String quality;
  final bool used; // dipakai dalam analisis gabungan
  final String reading; // nilai dan keadaannya, mis. "27,0 °C; rata-rata 24 jam 26,1 °C"
  final String meaning; // kaitannya dengan temuan SC, atau alasan tidak dipakai
  final String? relation; // relasi terkuat dari aturan yang memakai sensor ini
  const EnvReading(this.key, this.value, this.quality, this.used, this.reading, this.meaning, this.relation);
}

class PlantHealthResult {
  /// Status lama (dipakai validator, Riwayat, NLP): 'terindikasi' (indikasi) | 'waspada' (dugaan) |
  /// 'sehat' (tampak sehat) | 'tidak_pasti' (belum dapat dipastikan).
  final String status;

  /// 'indikasi' | 'dugaan' | 'tampak sehat' | 'belum dapat dipastikan'
  final String term;

  /// Kelas YOLO (Blast, Blight, Brown Spot, Healthy, Tungro) atau null bila belum dapat dipastikan.
  final String? label;
  final double score; // skor model kelas terpilih (0..1), BUKAN peluang tanaman sakit
  final String level; // tingkat skor: tinggi | sedang | rendah
  final String caseId; // K1..K7
  final String confidenceSource; // yolo | cnn | -
  final bool modelsAgree;
  final String? cnnTop;
  final double cnnConf;
  final double yoloTop; // skor kotak tertinggi kelas terpilih (0 bila tanpa kotak)
  final List<String> alsoDetected; // SC-03: penyakit lain dari kotak YOLO atau peluang CNN
  final Map<String, double> alsoDetectedScores; // skor tiap penyakit di [alsoDetected] (maks YOLO / CNN)
  final int lesionCount;
  final String? lesionLevel; // sedikit | sedang | banyak (Blas / Bercak Cokelat)

  /// Keparahan gejala yang ditandai SC: ringan | sedang | berat | tidak_diketahui (tanpa kotak / bukan penyakit).
  final String severity;
  final double? plantCoverage;
  final ScCheck scCheck;
  final VisualEvidence visual;

  // ---- IoT ----
  final SensorReading? sensor;
  final String freshness; // terkini | terlambat | usang | tidak_valid | tidak_tersedia
  final Map<String, SensorField> fields;
  final bool historyUsed; // ringkasan 24 jam cukup & dipakai
  final List<EnvReading> envReadings;

  // ---- konteks tanaman ----
  final CropContext crop;

  // ---- hasil penggabungan ----
  final PhmRelevance relevance;
  final List<PhmLink> links;
  final String risk; // rendah | sedang | tinggi | tidak_dapat_dinilai
  final int riskScore;
  final List<String> riskReasons;
  final List<String> evidence; // alasan diagnosis (rantai bukti)
  final List<PhmAction> actions;
  final List<String> notes; // catatan (SC-01, SC-03, data terlambat, dst.)
  final List<String> limitations; // keterbatasan hasil

  /// Bukti per kelas yang dipakai keputusan (YOLO bila ada kotak, selain itu CNN).
  final Map<String, double> fused;

  final List<String> visualNotes; // menunggu_cnn | hanya_cnn | bukan_tanaman | masukan_tidak_valid | model_bertentangan | dikuatkan_cnn

  String get scene => confidenceSource == 'yolo' ? 'closeup' : (confidenceSource == 'cnn' ? 'kanopi' : 'tidak_ada');
  String get envState => freshness == 'terlambat' ? 'kedaluwarsa' : freshness;
  bool get envUsable => freshness == 'terkini' || freshness == 'terlambat';

  /// Faktor lingkungan yang perlu diperhatikan (relasi mendukung/perlu_diperhatikan atau data sensor bermasalah).
  List<String> get envFactors => [
        for (final l in links)
          if (l.relation == 'mendukung' || l.relation == 'perlu_diperhatikan') l.message,
        for (final f in fields.values)
          if (f.quality == 'di_luar_rentang' || f.quality == 'macet') _qualityMessage(f),
      ];

  /// Pesan untuk data sensor bermasalah (di luar rentang / macet).
  static String qualityText(SensorField f) => _qualityMessage(f);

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
    required this.yoloTop,
    required this.alsoDetected,
    this.alsoDetectedScores = const {},
    required this.lesionCount,
    required this.lesionLevel,
    this.severity = 'tidak_diketahui',
    required this.plantCoverage,
    required this.scCheck,
    required this.visual,
    required this.sensor,
    required this.freshness,
    required this.fields,
    required this.historyUsed,
    required this.envReadings,
    required this.crop,
    required this.relevance,
    required this.links,
    required this.risk,
    required this.riskScore,
    required this.riskReasons,
    required this.evidence,
    required this.actions,
    required this.notes,
    required this.limitations,
    required this.fused,
    required this.visualNotes,
  });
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
  // ================= 1. validasi masukan SC
  final issues = <String>[];
  final accepted = <Detection>[];
  var rejected = 0;
  for (final d in dets) {
    if (!kYoloLabels.contains(d.label)) {
      rejected++;
      continue;
    }
    if (!d.conf.isFinite || d.conf < 0 || d.conf > 1) {
      rejected++;
      continue;
    }
    final finite = d.x1.isFinite && d.y1.isFinite && d.x2.isFinite && d.y2.isFinite;
    if (!finite || d.x2 <= d.x1 || d.y2 <= d.y1 || d.x1 < -0.01 || d.y1 < -0.01 || d.x2 > 1.01 || d.y2 > 1.01) {
      rejected++;
      continue;
    }
    accepted.add(d);
  }
  if (rejected > 0) {
    issues.add(tr('$rejected hasil deteksi diabaikan karena kelas, skor, atau kotaknya tidak valid.',
        '$rejected detection result(s) were ignored because the class, score, or box was invalid.'));
  }
  var cnnValid = true;
  final cnn = <String, double>{};
  if (cnnProbs != null) {
    for (final e in cnnProbs.entries) {
      if (!kYoloLabels.contains(e.key)) continue;
      if (!e.value.isFinite || e.value < 0 || e.value > 1) {
        cnnValid = false;
        break;
      }
      cnn[e.key] = e.value;
    }
    if (!cnnValid) {
      cnn.clear();
      issues.add(tr('Hasil klasifikasi CNN tidak valid sehingga tidak dipakai.',
          'The CNN classification result was invalid and is not used.'));
    }
  }

  // ================= 2. kondisi visual (K1–K7)
  final yolo = {for (final n in kYoloLabels) n: 0.0};
  final counts = {for (final n in kYoloLabels) n: 0};
  Detection? top;
  for (final d in accepted) {
    if (!kDiseases.contains(d.label) || d.conf < cfg.detConfMin) continue;
    if (d.conf > yolo[d.label]!) yolo[d.label] = d.conf;
    counts[d.label] = counts[d.label]! + 1;
    if (top == null || d.conf > top.conf) top = d;
  }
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
  if (rejected > 0 || !cnnValid) visualNotes.add('masukan_tidak_valid');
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
  // Kotak YOLO yang lemah tidak boleh membungkam CNN yang yakin (tanpa kotak sama sekali, CNN itu diterima):
  // - kotak < 0,35 + CNN penyakit >= 0,85 = K5; + CNN sehat >= 0,95 = K4.
  // - kotak 0,35–0,50 (paling banyak 2) + CNN >= 0,95 pada penyakit LAIN = K5 penyakit CNN; kotaknya tetap
  //   disebut sebagai "juga terdeteksi".
  final covered = plantCoverage == null || plantCoverage >= cfg.minPlantCoverage;
  final weakBox = top != null && top.conf < cfg.uncertainBelow;
  // CNN saja (tanpa kotak kelasnya) untuk Blas / Bercak Cokelat / HDB harus hampir pasti; Tungro cukup 0,85.
  final cnnOnlyMin = cnnTop == 'Tungro' ? cfg.cnnDiseaseMin : cfg.cnnDiseaseStrictMin;
  final cnnDecides = hasCnn && covered && (cnnTop == 'Healthy' ? cnnConf >= cfg.cnnHealthyVeto : cnnConf >= cnnOnlyMin);
  // Kotak lemah (< 0,50) kalah dari CNN >= 0,95 pada penyakit lain bila kotaknya paling banyak 2. Untuk pasangan
  // bercak Blas <-> Bercak Cokelat batas jumlah kotak tidak berlaku: YOLO sering menukar keduanya (foto Bercak
  // Cokelat -> 4 kotak Blas 0,25–0,47 sedangkan CNN Bercak Cokelat 0,99).
  final lesionSwap = top != null && kLesionClasses.contains(top.label) && kLesionClasses.contains(cnnTop);
  final cnnOverrides = top != null &&
      !weakBox &&
      top.conf < cfg.confMid &&
      (counts[top.label]! <= cfg.vetoMaxBoxes || lesionSwap) &&
      cnnDecides &&
      cnnTop != 'Healthy' &&
      cnnTop != top.label &&
      cnnConf >= cfg.cnnConfirm;
  if (vetoed) {
    term = 'belum dapat dipastikan';
    caseId = 'K7';
    visualNotes.add('model_bertentangan');
  } else if (top != null && !weakBox && !cnnOverrides) {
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
  } else if (weakBox && !cnnDecides) {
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
  } else if (cnnTop == 'Blight' && cnnConf >= cnnOnlyMin && cfg.blockCnnOnlyBlight) {
    // HDB hanya dari CNN (tanpa kotak HDB): pada uji lapangan ternyata daun tungro (menguning dari ujung)
    visualNotes.add('hdb_tanpa_kotak');
    if (cfg.cnnOnlyBlightAsTungro) {
      label = 'Tungro';
      score = cfg.confMid; // skor CNN milik kelas HDB, jadi keyakinan tungro dibatasi sedang (50 %)
      source = 'cnn';
      term = 'dugaan';
      caseId = 'K5';
      visualNotes.add('hanya_cnn');
    } else {
      term = 'belum dapat dipastikan';
      caseId = 'K6';
    }
  } else if (cnnTop != 'Healthy' && cnnConf >= cnnOnlyMin) {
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
  final plant = top != null || (plantCoverage != null && plantCoverage >= cfg.minPlantCoverage)
      ? 'padi'
      : (plantCoverage != null ? 'bukan_padi' : 'tidak_diketahui');

  // SC-03: kelas penyakit lain yang juga terdeteksi: kotak YOLO >= 0,35 atau peluang CNN >= 0,20
  // (mis. Tungro yang mirip Hawar Daun Bakteri tetap disebut sebagai kemungkinan lain).
  // Peluang CNN hanya dipakai bila ada diagnosis; tanpa diagnosis hanya kotak YOLO yang disebut (seperti v5.1).
  final withCnnAlt = label != null && term != 'belum dapat dipastikan';
  final otherScore = <String, double>{};
  for (final n in kDiseases) {
    if (n == label) continue;
    final y = yolo[n]!, c = withCnnAlt ? (cnn[n] ?? 0.0) : 0.0;
    if (y >= cfg.uncertainBelow || c >= cfg.cnnAltMin) otherScore[n] = y > c ? y : c;
  }
  final others = otherScore.keys.toList()..sort((a, b) => otherScore[b]!.compareTo(otherScore[a]!));

  final lesions = label == null ? 0 : (counts[label] ?? 0);
  String? lesionLevel;
  if (label != null && kLesionClasses.contains(label) && source == 'yolo') {
    lesionLevel = lesions >= cfg.lesionHigh ? 'banyak' : (lesions >= cfg.lesionMid ? 'sedang' : 'sedikit');
  }
  // Tingkat keyakinan dinilai dari persen bulat yang DITAMPILKAN (bukan skor mentah), agar layar tidak pernah
  // menulis "70% (sedang)" untuk skor 0,695: >= 70 % tinggi, 50–69 % sedang, < 50 % rendah.
  final pct = (score.clamp(0.0, 1.0) * 100).round();
  final level = term == 'belum dapat dipastikan'
      ? 'rendah'
      : (pct >= (cfg.confHigh * 100).round() ? 'tinggi' : (pct >= (cfg.confMid * 100).round() ? 'sedang' : 'rendah'));
  final agree = hasCnn && label != null && cnnTop == label;
  final fused = source == 'yolo' || !hasCnn
      ? Map<String, double>.of(yolo)
      : {for (final n in kYoloLabels) n: cnn[n] ?? 0.0};

  // ================= 3. analisis gejala visual + basis pengetahuan
  var visual = _visualEvidence(accepted, label, source, cfg);
  if (label == 'Tungro' && visualNotes.contains('hdb_tanpa_kotak')) {
    visual = VisualEvidence(
      boxes: 0,
      areaPct: 0,
      pattern: 'tanpa_kotak',
      description: tr('Daun tampak menguning tanpa garis gejala HDB di tepi daun; pola ini lebih sesuai dengan tungro.',
          'The leaves look yellowed without blight streaks on the leaf edges; this pattern fits tungro better.'),
      knowledge: visual.knowledge,
    );
  }

  // ================= 4. validasi data IoT
  String freshness;
  if (sensor == null) {
    freshness = 'tidak_tersedia';
  } else {
    final age = now.difference(sensor.timestamp);
    if (age.isNegative && -age > cfg.clockSkew) {
      freshness = 'tidak_valid'; // waktu sensor lebih maju dari waktu pemindaian
    } else {
      freshness = age <= cfg.freshMax ? 'terkini' : (age <= cfg.lateMax ? 'terlambat' : 'usang');
    }
  }
  final stuck = sensor?.history?.stuck ?? const <String>{};
  final fields = <String, SensorField>{};
  for (final k in kValidRange.keys) {
    final v = sensor?.valueOf(k);
    String q;
    if (v == null || !v.isFinite) {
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

  // ================= 5. relevansi: apakah temuan SC dan data IoT layak dianalisis bersama?
  final relevance = assessRelevance(
    term: term,
    label: label,
    caseId: caseId,
    score: score,
    freshness: freshness,
    quality: {for (final e in fields.entries) e.key: e.value.quality},
    values: {for (final e in fields.entries) e.key: e.value.value},
    historyUsed: hist != null,
    historyHours: h?.coverageHours,
    crop: crop,
  );

  // ================= 6. relasi SC–IoT per penyakit (matriks relasi bagian 5)
  final links = <PhmLink>[];
  final ctx = _Ctx(cfg, hist, cur, crop, fields, envUsable);
  if (isDisease && term != 'belum dapat dipastikan') {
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
  final envSupport = relevance.combined ? links.where((l) => l.supports && l.factor != 'phase').toList() : <PhmLink>[];
  final phaseLink = links.where((l) => l.factor == 'phase' && l.supports).firstOrNull;

  // ================= 7. risiko (matriks bagian 6, PHM v5.3)
  // Risiko dasar = yang LEBIH TINGGI antara:
  //   a. tingkat keyakinan hasil kamera: indikasi = tingkat keyakinan; dugaan = tingkat keyakinan, paling tinggi sedang
  //   b. keparahan gejala yang ditandai SC (jumlah & luas kotak): ringan / sedang / berat
  // Keparahan ditambahkan karena serangan yang sudah parah (banyak bercak / area luas) sering mendapat skor model
  // per kotak yang hanya sedang, sehingga risikonya terbaca "sedang/rendah" padahal kondisi lahan sudah berat.
  // Faktor pendukung: lingkungan (1 faktor = 1 poin, >= 2 faktor = 2 poin) dan fase rentan 1.
  // Skor = dasar (rendah 0 / sedang 2 / tinggi 4) + min(poin pendukung, 2); >= 4 tinggi, >= 2 sedang, lainnya
  // rendah. Faktor pendukung menaikkan risiko paling banyak satu tingkat (perlu >= 2 poin) dan risiko tidak pernah
  // lebih rendah daripada dasar visualnya. Berlaku sama untuk keempat penyakit.
  final severity = isDisease && term != 'belum dapat dipastikan' ? _severity(visual, cfg) : 'tidak_diketahui';
  var riskScore = 0;
  final reasons = <String>[];
  String risk;
  if (term == 'belum dapat dipastikan') {
    risk = 'tidak_dapat_dinilai';
    reasons.add(tr('bukti visual belum cukup', 'visual evidence is not sufficient'));
  } else if (term == 'tampak sehat') {
    risk = 'rendah';
    reasons.add(tr('tidak ditemukan gejala penyakit pada bagian yang dipindai', 'no disease symptoms were found in the scanned part'));
  } else {
    final capped = term == 'dugaan' && level == 'tinggi';
    final confBase = capped ? 'sedang' : level;
    const rankOf = {'rendah': 0, 'sedang': 2, 'tinggi': 4};
    final sevBase = switch (severity) { 'berat' => 'tinggi', 'sedang' => 'sedang', _ => 'rendah' };
    final base = rankOf[sevBase]! > rankOf[confBase]! ? sevBase : confBase;
    riskScore = rankOf[base]!;
    reasons.add(term == 'indikasi'
        ? tr('indikasi (kedua model sepakat) dengan keyakinan ${levelName(level)}',
            'an indication (both models agree) with ${levelName(level)} confidence')
        : capped
            ? tr('hasil masih dugaan (belum dikonfirmasi kedua model), sehingga risiko dasar dibatasi sedang walau keyakinan tinggi',
                'the result is still only suspected (not confirmed by both models), so the base risk is capped at medium despite high confidence')
            : tr('hasil masih dugaan dengan keyakinan ${levelName(level)}', 'the result is still only suspected, with ${levelName(level)} confidence'));
    if (severity == 'sedang' || severity == 'berat') {
      final n = visual.boxes, area = visual.areaPct.toStringAsFixed(0);
      final unit = visual.pattern == 'per_bercak' ? tr('bercak', 'spots') : tr('area daun', 'leaf areas');
      reasons.add(tr('gejala ${severityName(severity)} ($n $unit, ±$area % bidang gambar)',
          '${severityName(severity)} symptoms ($n $unit, ±$area % of the image)'));
      if (rankOf[sevBase]! > rankOf[confBase]!) {
        reasons.add(tr('keparahan gejala menjadi dasar risiko ${riskName(base)}', 'symptom severity sets the base risk to ${riskName(base)}'));
      }
    }
    var support = 0;
    if (envSupport.isNotEmpty) {
      support += envSupport.length >= 2 ? 2 : 1;
      reasons.add(envSupport.length >= 2
          ? tr('${envSupport.length} faktor lingkungan mendukung', '${envSupport.length} environmental factors are favorable')
          : tr('1 faktor lingkungan mendukung', '1 environmental factor is favorable'));
    }
    if (phaseLink != null) {
      support += 1;
      reasons.add(tr('fase ${phaseName(crop.phase)} rentan', 'the ${phaseName(crop.phase)} stage is susceptible'));
    }
    riskScore += support > 2 ? 2 : support;
    risk = riskScore >= 4 ? 'tinggi' : (riskScore >= 2 ? 'sedang' : 'rendah');
    // Satu poin pendukung tidak mengubah tingkat. Tanpa keterangan ini, "Risiko sedang karena ..., fase vegetatif
    // rentan" terbaca seolah fase itu yang membuat risikonya sedang (terutama tungro, yang hanya punya faktor fase).
    if (base != 'tinggi' && support == 1) {
      reasons.add(tr('1 faktor pendukung belum cukup untuk menaikkan tingkat risiko (perlu 2)',
          '1 supporting factor is not enough to raise the risk level (2 are needed)'));
    } else if (base != 'tinggi' && support >= 2) {
      reasons.add(tr('sehingga risiko naik satu tingkat dari ${riskName(base)}', 'so the risk is raised one level from ${riskName(base)}'));
    }
  }

  // ================= 8. alasan diagnosis (rantai bukti)
  final name = label == null ? '' : (kNamaPenyakit[label] ?? label).toLowerCase();
  final evidence = <String>[];
  if (isDisease && term != 'belum dapat dipastikan') {
    evidence.add(visual.description);
    if (visualNotes.contains('hdb_tanpa_kotak')) {
      evidence.add(tr(
          'Model klasifikasi menilai gambar mirip hawar daun bakteri (skor ${(cnnConf * 100).round()} %), tetapi model deteksi tidak menandai garis gejala HDB, padahal HDB asli selalu ditandai. Karena itu hasil dibaca sebagai dugaan tungro dan perlu dipastikan di lahan.',
          'The classification model rates the image as resembling bacterial leaf blight (score ${(cnnConf * 100).round()} %), but the detection model marked no blight streaks, which real blight always gets. The result is therefore read as suspected tungro and needs field confirmation.'));
    }
    if (source == 'yolo') {
      evidence.add(!hasCnn
          ? tr('Hasil klasifikasi CNN belum tersedia untuk pembanding.', 'The CNN classification is not yet available for comparison.')
          : agree
              ? tr('Model klasifikasi (CNN) memberi kelas yang sama, sehingga kedua model sepakat.',
                  'The classification model (CNN) gives the same class, so both models agree.')
              : tr('Model klasifikasi (CNN) memberi kelas ${kNamaPenyakit[cnnTop] ?? cnnTop}, sehingga hasil masih perlu dipastikan.',
                  'The classification model (CNN) gives ${kNamaPenyakit[cnnTop] ?? cnnTop}, so the result still needs confirmation.'));
    }
    if (relevance.combined) {
      for (final l in envSupport) {
        evidence.add(l.message);
      }
      if (envSupport.isEmpty) {
        evidence.add(tr('Kondisi lingkungan yang terukur tidak menunjukkan faktor yang mendukung $name; diagnosis tetap bertumpu pada gejala visual.',
            'The measured conditions show no factor favoring $name; the diagnosis still rests on the visual symptoms.'));
      }
    } else {
      evidence.add(relevance.reasons.first);
    }
    if (phaseLink != null) evidence.add(phaseLink.message);
    evidence.add(tr('Data lingkungan hanya dipakai sebagai faktor pendukung, bukan untuk menentukan nama penyakit.',
        'Environmental data is only a supporting factor, not used to determine the disease name.'));
  } else if (term == 'tampak sehat') {
    evidence.add(tr('Model deteksi tidak menandai gejala penyakit${weakBox ? ' dengan skor yang cukup' : ''}, dan model klasifikasi menilai daun normal (skor ${(score * 100).round()} %).',
        'The detection model marked no disease symptoms${weakBox ? ' with a sufficient score' : ''}, and the classification model rated the leaves as normal (score ${(score * 100).round()} %).'));
  } else {
    evidence.add(switch (caseId) {
      _ when vetoed => tr('Model deteksi menandai gejala ${kNamaPenyakit[top.label]} (skor ${(top.conf * 100).round()} %), tetapi model klasifikasi sangat yakin tanaman sehat (skor ${(cnnConf * 100).round()} %).',
          'The detection model marked ${kNamaPenyakit[top.label]} symptoms (score ${(top.conf * 100).round()} %), but the classification model is very confident the plant is healthy (score ${(cnnConf * 100).round()} %).'),
      'K7' => tr('Gejala yang ditandai memiliki skor model terlalu rendah (< ${(cfg.uncertainBelow * 100).round()} %).',
          'The marked symptoms have model scores that are too low (< ${(cfg.uncertainBelow * 100).round()} %).'),
      _ when visualNotes.contains('hdb_tanpa_kotak') => tr(
          'Model klasifikasi menilai gambar mirip hawar daun bakteri (skor ${(cnnConf * 100).round()} %), tetapi model deteksi tidak menandai garis gejala HDB di tepi daun. Daun menguning seperti ini juga dapat berasal dari tungro, sehingga belum dipastikan.',
          'The classification model rates the image as resembling bacterial leaf blight (score ${(cnnConf * 100).round()} %), but the detection model marked no blight streaks on the leaf edges. Yellowing like this can also come from tungro, so it is not yet conclusive.'),
      _ when visualNotes.contains('bukan_tanaman') => tr('Gambar belum memuat cukup bagian tanaman padi.', 'The image does not contain enough of the rice plant.'),
      _ when visualNotes.contains('menunggu_cnn') => tr('Analisis model belum selesai.', 'Model analysis is not finished yet.'),
      _ => cnnTop != null && cnnTop != 'Healthy'
          ? tr('Tidak ada gejala yang ditandai model deteksi, dan skor klasifikasi CNN (${kNamaPenyakit[cnnTop]} ${(cnnConf * 100).round()} %) belum cukup tinggi untuk diagnosis tanpa bukti lokasi gejala.',
              'No symptom was marked by the detection model, and the CNN score (${kNamaPenyakit[cnnTop]} ${(cnnConf * 100).round()} %) is not high enough for a diagnosis without symptom locations.')
          : tr('Tidak ada gejala yang ditandai, dan skor klasifikasi belum cukup tinggi.', 'No symptoms were marked, and the classification score is not high enough.'),
    });
  }

  // ================= 9. catatan & keterbatasan
  final notes = <String>[];
  if (term == 'tampak sehat') {
    notes.add(tr('Satu kali pindai belum memastikan tanaman bebas penyakit; periksa beberapa rumpun.',
        'A single scan does not confirm the plant is disease-free; check several clumps.')); // SC-01
    final fungal = hist != null &&
        (((hist.rhHours90 ?? 0) >= 6 && _between(hist.tempMean, 22, 28)) ||
            ((hist.rhHours85 ?? 0) >= 8 && _between(hist.tempMean, 20, 34)));
    if (fungal) {
      notes.add(tr('Kondisi lingkungan 24 jam terakhir mendukung penyakit jamur/bakteri daun; lanjutkan pemantauan.',
          'Conditions over the last 24 hours favor fungal/bacterial leaf diseases; keep monitoring.')); // matriks 5.5
    }
  }
  if (vetoed) {
    final marked = '${kNamaPenyakit[top.label] ?? top.label} ${(top.conf * 100).round()}%';
    final healthy = '${(cnnConf * 100).round()}%';
    notes.add(tr('Model deteksi menandai $marked, tetapi model klasifikasi menilai tanaman sehat ($healthy). '
            'Dekatkan kamera ke bagian yang ditandai untuk memastikan.',
        'The detection model marked $marked, but the classification model rates the plant as healthy ($healthy). '
            'Move the camera closer to the marked part to confirm.'));
  }
  // Kemungkinan penyakit lain (alsoDetected) tetap dihitung untuk log & pengujian, tetapi tidak lagi ditampilkan
  // kepada pengguna (revisi Des 2026): diagnosis yang ditampilkan hanya hasil utama.
  if (freshness == 'terlambat') {
    notes.add(tr('Data sensor dibaca ${_when(sensor!.timestamp)} (bukan data terkini).',
        'Sensor data was read at ${_when(sensor.timestamp)} (not current).'));
  }
  if (crop.approx && crop.phase != 'tidak_diketahui') {
    notes.add(tr('Varietas lahan belum diisi; fase dihitung dari acuan umur panen $kDefaultHarvestHst HST (perkiraan).',
        'The field variety is not set; the stage is estimated from a reference harvest age of $kDefaultHarvestHst DAP.'));
  }

  final limitations = <String>[
    if (term != 'belum dapat dipastikan')
      tr('Skor model menunjukkan seberapa mirip gambar dengan data latih, bukan peluang tanaman benar-benar sakit.',
          'The model score shows how similar the image is to training data, not the probability that the plant is truly diseased.'),
    if (caseId == 'K5')
      tr('Lokasi gejala tidak ditandai model deteksi; hasil berasal dari klasifikasi seluruh gambar.',
          'The detection model did not locate any symptom; the result comes from classifying the whole image.'),
    if (freshness == 'tidak_tersedia')
      tr('Data sensor tidak tersedia; analisis hanya berdasarkan gambar.', 'No sensor data is available; the analysis is based on the image only.'),
    if (freshness == 'usang')
      tr('Data sensor terakhir dibaca ${_when(sensor!.timestamp)}, lebih dari 3 jam lalu, sehingga tidak dipakai.',
          'The latest sensor data was read at ${_when(sensor.timestamp)}, more than 3 hours ago, so it is not used.'),
    if (freshness == 'tidak_valid')
      tr('Waktu data sensor lebih maju dari waktu pemindaian; periksa jam perangkat IoT. Data tidak dipakai.',
          'The sensor data time is ahead of the scan time; check the IoT device clock. Data not used.'),
    if (envUsable && hist == null && isDisease && label != 'Tungro')
      tr('Riwayat sensor 24 jam belum cukup (${h?.coverageHours ?? 0} dari $kMinHistoryHours jam), sehingga lama kelembapan udara belum dapat dinilai.',
          'The 24-hour sensor history is insufficient (${h?.coverageHours ?? 0} of $kMinHistoryHours hours), so humidity duration cannot be assessed.'),
    for (final f in fields.values)
      if (envUsable && (f.quality == 'di_luar_rentang' || f.quality == 'macet')) _qualityMessage(f),
    if (crop.phase == 'tidak_diketahui')
      tr('Tanggal tanam lahan belum diisi, sehingga saran yang bergantung pada fase pertumbuhan tidak ditampilkan.',
          'The field planting date is not set, so stage-dependent suggestions are not shown.'),
    ...issues,
  ];

  // ================= 10. saran tindakan (matriks bagian 7)
  final actions = _actions(term, label, crop.phase, links, risk, visualNotes, cfg.maxActions);

  // ================= 11. interpretasi IoT untuk pengguna
  final envReadings = _envReadings(fields, freshness, hist, relevance, links, label, cfg);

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
    yoloTop: label == null ? 0.0 : (yolo[label] ?? 0.0),
    alsoDetected: others,
    alsoDetectedScores: otherScore,
    lesionCount: lesions,
    lesionLevel: lesionLevel,
    severity: severity,
    plantCoverage: plantCoverage,
    scCheck: ScCheck(
      plant: plant,
      plantCoverage: plantCoverage,
      boxesAccepted: accepted.length,
      boxesRejected: rejected,
      cnnValid: cnnValid,
      issues: issues,
    ),
    visual: visual,
    sensor: sensor,
    freshness: freshness,
    fields: fields,
    historyUsed: hist != null,
    envReadings: envReadings,
    crop: crop,
    relevance: relevance,
    links: links,
    risk: risk,
    riskScore: riskScore,
    riskReasons: reasons,
    evidence: evidence,
    actions: actions,
    notes: notes,
    limitations: limitations,
    fused: fused,
    visualNotes: visualNotes,
  );
}

// ------------------------------------------------------------------ analisis gejala visual

VisualEvidence _visualEvidence(List<Detection> dets, String? label, String source, PlantHealthConfig cfg) {
  final kb = diseaseKnowledge(label);
  final boxes = [
    for (final d in dets)
      if (d.label == label && d.conf >= cfg.detConfMin) d,
  ];
  // luas gabungan kira-kira: jumlah luas kotak (dibatasi 100 %); kotak dapat bertumpuk
  var area = 0.0;
  for (final d in boxes) {
    area += (d.x2.clamp(0.0, 1.0) - d.x1.clamp(0.0, 1.0)) * (d.y2.clamp(0.0, 1.0) - d.y1.clamp(0.0, 1.0));
  }
  final areaPct = (area * 100).clamp(0.0, 100.0).toDouble();
  final pattern = boxes.isEmpty ? 'tanpa_kotak' : (kScPattern[label] ?? 'per_area');
  final name = label == null ? '' : (kNamaPenyakit[label] ?? label).toLowerCase();
  final n = boxes.length;
  String description;
  if (label == null) {
    description = tr('Belum ada gejala yang dapat dipastikan dari gambar.', 'No symptom could be confirmed from the image.');
  } else if (label == 'Healthy') {
    description = tr('Tidak ada bagian daun yang ditandai bergejala.', 'No part of the leaves was marked as symptomatic.');
  } else if (source == 'cnn' || boxes.isEmpty) {
    description = tr('Gambar secara keseluruhan diklasifikasikan mirip $name, tetapi letak gejalanya tidak ditandai.',
        'The whole image was classified as resembling $name, but the symptom location was not marked.');
  } else if (pattern == 'per_bercak') {
    description = tr('SC menandai $n bercak yang dikenali sebagai $name, menutupi sekitar ${areaPct.toStringAsFixed(0)} % bidang gambar.',
        'The camera marked $n spot${n == 1 ? '' : 's'} recognized as $name, covering about ${areaPct.toStringAsFixed(0)} % of the image.');
  } else {
    description = tr('SC menandai $n area daun bergejala $name, menutupi sekitar ${areaPct.toStringAsFixed(0)} % bidang gambar.',
        'The camera marked $n leaf area${n == 1 ? '' : 's'} with $name symptoms, covering about ${areaPct.toStringAsFixed(0)} % of the image.');
  }
  return VisualEvidence(boxes: n, areaPct: areaPct, pattern: pattern, description: description, knowledge: kb);
}

/// Keparahan gejala dari kotak YOLO kelas terpilih (revisi v5.3). Tanpa kotak (hasil hanya dari CNN) keparahan
/// tidak dapat diukur sehingga tidak ikut menentukan risiko.
String _severity(VisualEvidence v, PlantHealthConfig cfg) {
  if (v.boxes == 0 || v.pattern == 'tanpa_kotak') return 'tidak_diketahui';
  final n = v.boxes, a = v.areaPct;
  if (v.pattern == 'per_bercak') {
    if (n >= cfg.lesionHigh || a >= cfg.sevSpotAreaHigh) return 'berat';
    if (n >= cfg.lesionMid || a >= cfg.sevSpotAreaMid) return 'sedang';
    return 'ringan';
  }
  if (n >= cfg.sevPatchHigh || a >= cfg.sevPatchAreaHigh) return 'berat';
  if (n >= cfg.sevPatchMid || a >= cfg.sevPatchAreaMid) return 'sedang';
  return 'ringan';
}

/// Nama tingkat keparahan untuk pengguna.
String severityName(String s) => switch (s) {
      'berat' => tr('berat', 'severe'),
      'sedang' => tr('sedang', 'moderate'),
      'ringan' => tr('ringan', 'mild'),
      _ => tr('tidak diketahui', 'unknown'),
    };

// ------------------------------------------------------------------ interpretasi IoT

List<EnvReading> _envReadings(Map<String, SensorField> fields, String freshness, EnvSummary? hist, PhmRelevance rel,
    List<PhmLink> links, String? label, PlantHealthConfig cfg) {
  const order = ['temp', 'hum', 'soil', 'ph'];
  const rank = {'mendukung': 4, 'perlu_diperhatikan': 3, 'tidak_mendukung': 2, 'tidak_dapat_dinilai': 1, 'tidak_berkaitan': 0};
  final usable = freshness == 'terkini' || freshness == 'terlambat';
  final out = <EnvReading>[];
  for (final k in order) {
    final f = fields[k]!;
    final v = f.value;
    // ---- nilai dan keadaannya (tanpa menyimpulkan penyakit)
    String reading;
    if (v == null || f.quality == 'tidak_tersedia') {
      reading = tr('tidak terbaca', 'not read');
    } else if (f.quality != 'ok') {
      reading = '${_val(k, v)} · ${f.quality == 'macet' ? tr('nilai tidak berubah', 'value not changing') : tr('di luar rentang wajar', 'outside normal range')}';
    } else {
      final parts = <String>[_val(k, v)];
      switch (k) {
        case 'temp':
          if (hist?.tempMean != null) parts.add(tr('rata-rata 24 jam ${_fmt(hist!.tempMean)} °C', '24-hour average ${_fmt(hist.tempMean)} °C'));
          break;
        case 'hum':
          if (hist != null && hist.rhHours90 != null) {
            parts.add(tr('≥ 90 % selama ${hist.rhHours90} jam, ≥ 85 % selama ${hist.rhHours85} jam (24 jam)',
                '≥ 90 % for ${hist.rhHours90} h, ≥ 85 % for ${hist.rhHours85} h (24 h)'));
          } else {
            parts.add(tr('riwayat 24 jam belum cukup', 'not enough 24-hour history'));
          }
          break;
        case 'soil':
          parts.add(v < cfg.soilDry
              ? tr('tanah mulai mengering', 'soil is drying')
              : (v >= cfg.soilSaturated ? tr('tanah jenuh air', 'soil is saturated') : tr('tanah lembap', 'soil is moist')));
          if (hist?.soilMin != null) parts.add(tr('terendah 24 jam ${_fmt(hist!.soilMin, 0)} %', '24-hour low ${_fmt(hist.soilMin, 0)} %'));
          break;
        case 'ph':
          parts.add(v < cfg.phLow
              ? tr('masam (di bawah 5,5)', 'acidic (below 5.5)')
              : (v > cfg.phHigh ? tr('basa (di atas 7,0)', 'alkaline (above 7.0)') : tr('dalam rentang umum padi 5,5–7,0', 'within the usual rice range 5.5–7.0')));
          break;
      }
      reading = parts.join(' · ');
    }
    // ---- kaitannya dengan temuan SC
    final used = rel.combined && rel.usedFactors.contains(k);
    final touching = links.where((l) => l.sensors.contains(k)).toList()
      ..sort((a, b) => (rank[b.relation] ?? 0).compareTo(rank[a.relation] ?? 0));
    String meaning;
    String? relation;
    if (!usable) {
      meaning = freshness == 'tidak_tersedia' ? tr('tidak ada data', 'no data') : tr('tidak dipakai: data tidak sesuai waktu pemindaian', 'not used: data does not match scan time');
    } else if (used && touching.isNotEmpty) {
      relation = touching.first.relation;
      meaning = touching.first.message;
    } else if (rel.excluded.containsKey(k)) {
      meaning = tr('tidak dipakai: ${rel.excluded[k]}', 'not used: ${rel.excluded[k]}');
    } else if (!rel.combined) {
      meaning = label == null || label == 'Healthy'
          ? phmSensorMeaning(k)
          : tr('tidak dianalisis bersama temuan visual', 'not analyzed together with the visual finding');
    } else {
      meaning = phmSensorMeaning(k);
    }
    out.add(EnvReading(k, v, f.quality, used, reading, meaning, relation));
  }
  return out;
}

String _val(String k, double v) => switch (k) {
      'temp' => '${_fmt(v)} °C',
      'ph' => _fmt(v),
      _ => '${_fmt(v, 0)} %',
    };

// ------------------------------------------------------------------ aturan relasi (matriks bagian 5)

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

List<PhmLink> _blastLinks(_Ctx c) {
  final out = <PhmLink>[];
  final h = c.hist;
  // BL-01: RH >= 90 % >= 6 jam DAN suhu rata-rata 22–28 °C [S1][S5][S6]
  if (h != null && h.rhHours90 != null) {
    final rh = h.rhHours90!, t = h.tempMean;
    if (rh >= 6 && _between(t, 22, 28)) {
      out.add(PhmLink('airHumidity', 'mendukung', 'BL-01',
          tr('Kelembapan udara ≥ 90 % selama $rh jam dalam 24 jam terakhir dengan suhu rata-rata ${_fmt(t)} °C, '
                  'kondisi yang mendukung perkembangan jamur blas.',
              'Air humidity ≥ 90 % for $rh hours in the last 24 hours with an average temperature of ${_fmt(t)} °C, '
                  'conditions that favor the blast fungus.'),
          const ['hum', 'temp']));
    } else if (rh < 2) {
      out.add(PhmLink('airHumidity', 'tidak_mendukung', 'BL-01b',
          tr('Kelembapan udara ≥ 90 % hanya $rh jam dalam 24 jam terakhir; kondisi ini tidak mendukung penyebaran blas.',
              'Air humidity was ≥ 90 % for only $rh hours in the last 24 hours; this does not favor the spread of blast.'),
          const ['hum', 'temp']));
    } else {
      out.add(PhmLink('airHumidity', 'tidak_mendukung', 'BL-01',
          tr('Kelembapan udara ≥ 90 % selama $rh jam dengan suhu rata-rata ${_fmt(t)} °C belum memenuhi kondisi '
                  'yang mendukung blas (≥ 6 jam pada 22–28 °C).',
              'Air humidity ≥ 90 % for $rh hours with an average temperature of ${_fmt(t)} °C does not yet meet the '
                  'conditions that favor blast (≥ 6 hours at 22–28 °C).'),
          const ['hum', 'temp']));
    }
  } else {
    final t = c.cur('temp');
    out.add(PhmLink('airHumidity', 'tidak_dapat_dinilai', 'BL-01c',
        tr('Kaitan suhu${t == null ? '' : ' ${_fmt(t)} °C'} dan kelembapan udara dengan blas tidak dapat dinilai '
                '(${_noEnv(c)}); suhu saja tidak cukup.',
            'The link between temperature${t == null ? '' : ' ${_fmt(t)} °C'}, air humidity, and blast cannot be assessed '
                '(${_noEnv(c)}); temperature alone is not enough.'),
        const ['hum', 'temp']));
  }
  // BL-02: tanah mengering (< 70 %, rancangan) [S3][S4]
  final s = c.soil;
  if (s != null) {
    final (v, isMin) = s;
    final what = isMin
        ? tr('Kelembapan tanah terendah 24 jam terakhir', 'Lowest soil moisture in the last 24 hours')
        : tr('Kelembapan tanah', 'Soil moisture');
    if (v < c.cfg.soilDry) {
      out.add(PhmLink('soilMoisture', 'mendukung', 'BL-02',
          tr('$what ${_fmt(v, 0)} %: tanah mulai mengering. Kekurangan air termasuk kondisi yang memperparah blas.',
              '$what ${_fmt(v, 0)} %: the soil is drying out. Water shortage is one of the conditions that worsen blast.'),
          const ['soil']));
    } else {
      out.add(PhmLink('soilMoisture', 'tidak_mendukung', 'BL-02',
          tr('$what ${_fmt(v, 0)} % tidak menunjukkan kekurangan air.', '$what ${_fmt(v, 0)} % shows no water shortage.'),
          const ['soil']));
    }
  } else {
    out.add(PhmLink('soilMoisture', 'tidak_dapat_dinilai', 'BL-02',
        tr('Kelembapan tanah tidak dapat dinilai (${_soilWhy(c)}).', 'Soil moisture cannot be assessed (${_soilWhy(c)}).'),
        const ['soil']));
  }
  // BL-03: fase reproduktif [S3]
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
  // HD-01: suhu rata-rata 25–34 °C dan RH >= 85 % >= 8 jam [S7][S8]
  if (h != null && h.tempMean != null && h.rhHours85 != null) {
    final t = h.tempMean!, rh = h.rhHours85!;
    if (_between(t, 25, 34) && rh >= 8) {
      out.add(PhmLink('airHumidity', 'mendukung', 'HD-01',
          tr('Suhu rata-rata ${_fmt(t)} °C dengan kelembapan udara ≥ 85 % selama $rh jam dalam 24 jam terakhir, '
                  'kondisi yang mendukung perkembangan bakteri hawar daun.',
              'Average temperature ${_fmt(t)} °C with air humidity ≥ 85 % for $rh hours in the last 24 hours, '
                  'conditions that favor the leaf blight bacteria.'),
          const ['hum', 'temp']));
    } else if (t < 25) {
      out.add(PhmLink('airTemp', 'tidak_mendukung', 'HD-01b',
          tr('Suhu rata-rata 24 jam ${_fmt(t)} °C di bawah rentang yang disukai bakteri hawar daun (25–34 °C).',
              'The 24-hour average temperature of ${_fmt(t)} °C is below the range favored by leaf blight bacteria (25–34 °C).'),
          const ['temp']));
    } else {
      out.add(PhmLink('airHumidity', 'tidak_mendukung', 'HD-01',
          tr('Suhu rata-rata ${_fmt(t)} °C dan kelembapan udara ≥ 85 % selama $rh jam belum memenuhi kondisi '
                  'yang mendukung hawar daun bakteri.',
              'An average temperature of ${_fmt(t)} °C and air humidity ≥ 85 % for $rh hours do not yet meet the '
                  'conditions that favor bacterial leaf blight.'),
          const ['hum', 'temp']));
    }
  } else {
    out.add(PhmLink('airHumidity', 'tidak_dapat_dinilai', 'HD-01',
        tr('Kaitan suhu dan kelembapan udara dengan hawar daun bakteri tidak dapat dinilai (${_noEnv(c)}).',
            'The link between temperature, air humidity, and bacterial leaf blight cannot be assessed (${_noEnv(c)}).'),
        const ['hum', 'temp']));
  }
  // HD-02: tanah jenuh. Literatur menyebut genangan/banjir menyebarkan bakteri [S8][S10], tetapi
  // kelembapan tanah tidak menunjukkan genangan, sehingga hanya "tidak dapat dinilai".
  final s = c.cur('soil');
  if (s != null && s >= c.cfg.soilSaturated) {
    out.add(PhmLink('soilMoisture', 'tidak_dapat_dinilai', 'HD-02',
        tr('Tanah jenuh air (${_fmt(s, 0)} %). Air berlebih dapat membantu penyebaran bakteri, tetapi kelembapan tanah saja tidak cukup untuk menilainya.',
            'The soil is saturated (${_fmt(s, 0)} %). Excess water can help the bacteria spread, but soil moisture alone is not enough to judge it.'),
        const ['soil']));
  }
  // HD-03: fase vegetatif/reproduktif [S3]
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
  // BC-01: RH >= 85 % >= 8 jam dan suhu rata-rata 20–30 °C [S9][S12]
  if (h != null && h.rhHours85 != null) {
    final rh = h.rhHours85!, t = h.tempMean;
    if (rh >= 8 && _between(t, 20, 30)) {
      out.add(PhmLink('airHumidity', 'mendukung', 'BC-01',
          tr('Kelembapan udara ≥ 85 % selama $rh jam dengan suhu rata-rata ${_fmt(t)} °C, '
                  'kondisi yang mendukung perkembangan bercak cokelat.',
              'Air humidity ≥ 85 % for $rh hours with an average temperature of ${_fmt(t)} °C, '
                  'conditions that favor brown spot.'),
          const ['hum', 'temp']));
    } else {
      out.add(PhmLink('airHumidity', 'tidak_mendukung', 'BC-01',
          tr('Kelembapan udara ≥ 85 % selama $rh jam dengan suhu rata-rata ${_fmt(t)} °C belum memenuhi kondisi '
                  'yang mendukung bercak cokelat.',
              'Air humidity ≥ 85 % for $rh hours with an average temperature of ${_fmt(t)} °C does not yet meet the '
                  'conditions that favor brown spot.'),
          const ['hum', 'temp']));
    }
  } else {
    out.add(PhmLink('airHumidity', 'tidak_dapat_dinilai', 'BC-01',
        tr('Kaitan kelembapan udara dengan bercak cokelat tidak dapat dinilai (${_noEnv(c)}).',
            'The link between air humidity and brown spot cannot be assessed (${_noEnv(c)}).'),
        const ['hum', 'temp']));
  }
  // BC-02: tanah mengering (< 70 %, rancangan) [S11][S13]
  final s = c.soil;
  if (s != null) {
    final (v, isMin) = s;
    final what = isMin
        ? tr('Kelembapan tanah terendah 24 jam terakhir', 'Lowest soil moisture in the last 24 hours')
        : tr('Kelembapan tanah', 'Soil moisture');
    out.add(v < c.cfg.soilDry
        ? PhmLink('soilMoisture', 'mendukung', 'BC-02',
            tr('$what ${_fmt(v, 0)} %: tanaman berisiko kekurangan air, kondisi yang mendukung bercak cokelat.',
                '$what ${_fmt(v, 0)} %: the plant risks water shortage, a condition that favors brown spot.'),
            const ['soil'])
        : PhmLink('soilMoisture', 'tidak_mendukung', 'BC-02',
            tr('$what ${_fmt(v, 0)} % tidak menunjukkan kekurangan air.', '$what ${_fmt(v, 0)} % shows no water shortage.'),
            const ['soil']));
  }
  // BC-03 / BC-04: pH [S14][S15][S16][S17][S21][S22]
  final ph = c.cur('ph');
  if (ph != null) {
    if (ph < c.cfg.phLow || ph > c.cfg.phHigh) {
      out.add(PhmLink('soilPh', 'perlu_diperhatikan', 'BC-03',
          tr('pH tanah ${_fmt(ph)} di luar 5,5–7,0. Ini penanda kemungkinan masalah hara, bukan penyebab bercak.',
              'Soil pH ${_fmt(ph)} is outside 5.5–7.0. This hints at a possible nutrient problem, not the cause of the spots.'),
          const ['ph']));
    } else {
      out.add(PhmLink('soilPh', 'tidak_mendukung', 'BC-03',
          tr('pH tanah ${_fmt(ph)} dalam rentang 5,5–7,0; tidak ada tanda masalah keasaman tanah.',
              'Soil pH ${_fmt(ph)} is within 5.5–7.0; no sign of a soil acidity problem.'),
          const ['ph']));
    }
    final soilNow = c.cur('soil');
    if (ph < c.cfg.phLow && soilNow != null && soilNow >= c.cfg.soilSaturated) {
      out.add(PhmLink('soilPh', 'perlu_diperhatikan', 'BC-04',
          tr('Tanah masam dan jenuh air: bintik cokelat bisa juga berasal dari keracunan besi, bukan penyakit.',
              'Acidic, saturated soil: brown specks may also come from iron toxicity, not disease.'),
          const ['ph', 'soil']));
    }
  } else if (c.fields['ph']!.quality != 'ok' && c.envUsable) {
    out.add(PhmLink('soilPh', 'tidak_dapat_dinilai', 'BC-03',
        tr('pH tanah tidak dapat dinilai (data pH bermasalah).', 'Soil pH cannot be assessed (problematic pH data).'), const ['ph']));
  }
  // BC-05: fase pemasakan [S9]
  if (c.crop.phase == 'pemasakan') {
    out.add(PhmLink('phase', 'perlu_diperhatikan', 'BC-05',
        tr('Fase pemasakan: bercak cokelat juga dapat menyerang gabah.', 'Ripening stage: brown spot can also attack the grains.')));
  }
  return out;
}

List<PhmLink> _tungroLinks(_Ctx c) => [
      // TG-01 [S2][S3][S18]
      PhmLink('sensor', 'tidak_berkaitan', 'TG-01', _tungroSensorText),
      // TG-02 [S2][S19]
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

// ------------------------------------------------------------------ saran tindakan (matriks bagian 7)

class _A {
  final String cat, text;
  final Set<String>? phases; // null = semua fase
  final bool triggered; // dipicu aturan lingkungan
  final List<String> sources;
  _A(this.cat, this.text, {this.phases, this.triggered = false, this.sources = const []});
}

const _vegRep = {'vegetatif', 'reproduktif'};

/// Pembeda HDB dan tungro di lahan (keduanya membuat daun menguning).
String get _blightTungroText => tr(
    'Bedakan HDB dan tungro: HDB = garis kebasahan kuning-oranye bergelombang dari tepi daun; tungro = daun menguning-oranye dari ujung, tanaman kerdil, anakan sedikit.',
    'Tell blight and tungro apart: blight = wavy yellow-orange water-soaked streaks from the leaf edge; tungro = leaves yellow-orange from the tip, stunted plants, few tillers.');

List<PhmAction> _actions(String term, String? label, String phase, List<PhmLink> links, String risk,
    List<String> visualNotes, int max) {
  bool rule(String id) => links.any((l) => l.ruleId == id && (l.supports || l.relation == 'perlu_diperhatikan'));
  final list = <_A>[];
  if (term == 'belum dapat dipastikan' && visualNotes.contains('hdb_tanpa_kotak')) {
    list.addAll([
      _A('pemeriksaan_lanjutan', _blightTungroText, sources: const ['S2', 'S3']),
      _A('pemeriksaan_lanjutan',
          tr('Dekatkan kamera (±20–30 cm) ke tepi daun yang bergejala, lalu pindai ulang.',
              'Bring the camera close (±20–30 cm) to the symptomatic leaf edge, then scan again.')),
      _A('pemantauan', tr('Periksa keberadaan wereng hijau (penular tungro) di sekitar rumpun.', 'Check for green leafhoppers (tungro carriers) around the clumps.'),
          sources: const ['S3', 'S18']),
    ]);
  } else if (term == 'belum dapat dipastikan') {
    list.add(visualNotes.contains('bukan_tanaman')
        ? _A('pemeriksaan_lanjutan', tr('Arahkan kamera ke daun atau rumpun padi.', 'Point the camera at rice leaves or clumps.'))
        : _A('pemeriksaan_lanjutan',
            tr('Dekatkan kamera ke daun (±20–30 cm), pastikan cahaya cukup, dan tahan kamera tetap stabil.',
                'Bring the camera close to the leaves (±20–30 cm), make sure there is enough light, and hold it steady.')));
    list.add(_A('pemeriksaan_lanjutan',
        tr('Bila terlihat gejala, periksa langsung daun dan rumpun di sekitarnya.', 'If symptoms are visible, inspect the leaves and nearby clumps directly.')));
  } else if (term == 'tampak sehat') {
    list.add(_A('pemantauan', tr('Lanjutkan pemantauan rutin dan pindai beberapa rumpun lain.', 'Continue routine monitoring and scan a few other clumps.')));
    if (phase == 'lewat_umur') {
      list.add(_A('pemantauan', tr('Periksa kesiapan panen (gabah menguning ±90 %).', 'Check harvest readiness (±90 % of grains yellow).')));
    }
  } else {
    switch (label) {
      case 'Blast':
        list.addAll([
          _A('pemeriksaan_lanjutan', tr('Periksa bercak serupa pada daun dan rumpun lain.', 'Look for similar spots on other leaves and clumps.')),
          _A('pemeriksaan_lanjutan', tr('Periksa leher malai dan buku batang (menghitam atau patah).', 'Check the panicle neck and stem nodes (blackened or broken).'),
              phases: {'reproduktif', 'pemasakan', 'lewat_umur'}, sources: const ['S3', 'S4']),
          if (rule('BL-02'))
            _A('air', tr('Bila memungkinkan, genangi lahan; kekurangan air memperparah blas.', 'If possible, flood the field; water shortage worsens blast.'),
                phases: _vegRep, triggered: true, sources: const ['S3', 'S4']),
          if (rule('BL-01'))
            _A('lingkungan',
                tr('Hindari kegiatan di lahan saat tanaman basah agar spora tidak menyebar.', 'Avoid working in the field while plants are wet so spores do not spread.'),
                triggered: true, sources: const ['S3']),
          _A('pemupukan', tr('Hindari nitrogen berlebih; berikan N bertahap (2–3 kali), bukan sekaligus.', 'Avoid excess nitrogen; apply N in 2–3 splits, not all at once.'),
              phases: _vegRep, sources: const ['S1', 'S2']),
          if (risk == 'tinggi')
            _A('pengendalian', tr('Konsultasikan fungisida yang sesuai dengan penyuluh pertanian.', 'Consult an agricultural extension officer about a suitable fungicide.'),
                sources: const ['S1']),
        ]);
        break;
      case 'Blight':
        list.addAll([
          _A('pemeriksaan_lanjutan',
              tr('Periksa tepi daun: garis kebasahan yang berubah kuning-oranye memanjang, kadang ada tetesan bakteri.',
                  'Check the leaf edges: water-soaked streaks turning long and yellow-orange, sometimes with bacterial droplets.'),
              sources: const ['S3']),
          _A('pemeriksaan_lanjutan', _blightTungroText, sources: const ['S2', 'S3']),
          _A('air', tr('Jaga drainase; air genangan atau banjir menyebarkan bakteri antartanaman.', 'Keep drainage working; standing water or floods spread the bacteria between plants.'),
              sources: const ['S10']),
          _A('pemupukan', tr('Berikan N secukupnya; tunda pemupukan N tambahan.', 'Apply only enough N; postpone extra N fertilizer.'),
              phases: _vegRep, sources: const ['S3', 'S10']),
          _A('lingkungan', tr('Kurangi pelukaan tanaman; jangan memotong ujung bibit saat tanam.', 'Reduce plant injuries; do not cut seedling tips when transplanting.'),
              phases: {'vegetatif'}, sources: const ['S20']),
          _A('pengendalian', tr('Setelah panen, keringkan lahan dan benamkan atau bajak tunggul jerami.', 'After harvest, dry the field and plow under or bury the stubble.'),
              phases: {'pemasakan', 'lewat_umur'}, sources: const ['S3', 'S10']),
        ]);
        break;
      case 'Brown Spot':
        list.addAll([
          _A('pemeriksaan_lanjutan', tr('Periksa bercak oval cokelat berpusat abu-abu pada daun dan gabah.', 'Look for oval brown spots with gray centers on leaves and grains.'),
              sources: const ['S9']),
          if (rule('BC-04'))
            _A('pemeriksaan_lanjutan',
                tr('Periksa tanda keracunan besi: daun kecokelatan merata dari ujung daun bawah dan akar berlapis oranye-cokelat.',
                    'Check for iron toxicity: lower leaves evenly browning from the tip and roots coated orange-brown.'),
                triggered: true, sources: const ['S17', 'S21', 'S22']),
          if (rule('BC-03'))
            _A('pemeriksaan_lanjutan', tr('Uji hara tanah (K, Si) dan pH.', 'Test soil nutrients (K, Si) and pH.'),
                triggered: true, sources: const ['S14', 'S15']),
          if (rule('BC-02'))
            _A('air', tr('Hindari tanaman kekurangan air.', 'Do not let the plants run short of water.'),
                phases: _vegRep, triggered: true, sources: const ['S12', 'S13']),
          _A('pemupukan',
              tr('Pupuk berimbang: urea sesuai dosis atau bagan warna daun, dan cukupi kalium.', 'Balanced fertilizer: urea at the right dose or by leaf color chart, with enough potassium.'),
              phases: _vegRep, sources: const ['S12', 'S13']),
        ]);
        break;
      case 'Tungro':
        list.addAll([
          if (visualNotes.contains('hdb_tanpa_kotak')) _A('pemeriksaan_lanjutan', _blightTungroText, sources: const ['S2', 'S3']),
          if (term == 'dugaan')
            _A('pemeriksaan_lanjutan',
                tr('Periksa rumpun lain: daun menguning-oranye dari ujung, tanaman kerdil, dan anakan sedikit.',
                    'Check other clumps: leaves yellow-orange from the tip, stunted plants, and few tillers.'),
                sources: const ['S2', 'S19']),
          _A('pengendalian', tr('Cabut dan musnahkan tanaman bergejala sedini mungkin.', 'Uproot and destroy symptomatic plants as early as possible.'),
              sources: const ['S3']),
          _A('pemantauan', tr('Pantau populasi wereng hijau di lahan secara rutin.', 'Monitor the green leafhopper population in the field regularly.'),
              sources: const ['S3', 'S18']),
          _A('lingkungan',
              tr('Musim berikutnya: tanam serempak dengan lahan sekitar, beri masa bera, dan gunakan varietas tahan.',
                  'Next season: plant at the same time as nearby fields, leave a fallow period, and use resistant varieties.'),
              sources: const ['S3', 'S18']),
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
    out.add(PhmAction(a.cat, a.text, a.sources));
  }
  return out;
}

// ------------------------------------------------------------------ teks untuk pengguna (NFR-05)

/// Nama penyakit untuk pengguna, mengikuti bahasa aktif.
Map<String, String> get kNamaPenyakit => isEn
    ? const {
        'Blast': 'Blast',
        'Blight': 'Bacterial Leaf Blight',
        'Brown Spot': 'Brown Spot',
        'Tungro': 'Tungro',
        'Healthy': 'Healthy',
      }
    : const {
        'Blast': 'Blas',
        'Blight': 'Hawar Daun Bakteri',
        'Brown Spot': 'Bercak Cokelat',
        'Tungro': 'Tungro',
        'Healthy': 'Sehat',
      };

/// Nama sensor untuk pengguna, mengikuti bahasa aktif.
Map<String, String> get kNamaSensor => isEn
    ? const {'temp': 'Air temperature', 'hum': 'Air humidity', 'ph': 'Soil pH', 'soil': 'Soil moisture'}
    : const {'temp': 'Suhu udara', 'hum': 'Kelembapan udara', 'ph': 'pH tanah', 'soil': 'Kelembapan tanah'};

/// Tingkat risiko untuk pengguna, mengikuti bahasa aktif.
Map<String, String> get kNamaRisiko => isEn
    ? const {'rendah': 'Low', 'sedang': 'Medium', 'tinggi': 'High', 'tidak_dapat_dinilai': 'Cannot be assessed yet'}
    : const {'rendah': 'Rendah', 'sedang': 'Sedang', 'tinggi': 'Tinggi', 'tidak_dapat_dinilai': 'Belum dapat dinilai'};

/// Disclaimer NFR-20, mengikuti bahasa aktif.
String get kDisclaimer => tr('Hasil ini adalah informasi pendukung, bukan pengganti pemeriksaan oleh ahli/penyuluh pertanian.',
    'This result is supporting information and does not replace an examination by an agricultural expert or extension officer.');

String _fmt(double? v, [int digits = 1]) => v == null ? '-' : decStr(v, digits);

/// Waktu pembacaan sensor, mis. "08.05, 2/11".
String _when(DateTime t) => '${t.hour.toString().padLeft(2, '0')}.${t.minute.toString().padLeft(2, '0')}, ${t.day}/${t.month}';

String _unit(String k) => switch (k) { 'temp' => ' °C', 'ph' => '', _ => ' %' };

String _qualityMessage(SensorField f) => switch (f.quality) {
      'di_luar_rentang' => tr(
          '${kNamaSensor[f.key]} ${_fmt(f.value, f.key == 'ph' ? 1 : 0)}${_unit(f.key)} di luar rentang wajar; periksa sensor (data tidak dipakai).',
          '${kNamaSensor[f.key]} ${_fmt(f.value, f.key == 'ph' ? 1 : 0)}${_unit(f.key)} is outside the normal range; check the sensor (data not used).'),
      'macet' => tr('${kNamaSensor[f.key]} tidak berubah sama sekali selama ${kStuckFor[f.key]!.inHours} jam terakhir; periksa sensor (data tidak dipakai).',
          '${kNamaSensor[f.key]} has not changed at all over the last ${kStuckFor[f.key]!.inHours} hours; check the sensor (data not used).'),
      _ => '',
    };

/// Status hasil diagnosis untuk pengguna.
String phmStatusName(PlantHealthResult r) => switch (r.term) {
      'indikasi' => tr('Indikasi awal', 'Initial indication'),
      'dugaan' => tr('Perlu pemeriksaan lebih lanjut', 'Needs further inspection'),
      'tampak sehat' => tr('Tidak ditemukan gejala', 'No symptoms found'),
      _ => tr('Hasil belum meyakinkan', 'Result not conclusive'),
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

/// Skor model untuk pengguna, mis. "YOLO 92 % · CNN Blas 80 %". Bukan peluang tanaman sakit.
String phmScoreText(PlantHealthResult r) {
  final parts = <String>[];
  if (r.yoloTop > 0) parts.add('YOLO ${(r.yoloTop * 100).round()} %');
  if (r.cnnTop != null) parts.add('CNN ${kNamaPenyakit[r.cnnTop] ?? r.cnnTop} ${(r.cnnConf * 100).round()} %');
  return parts.isEmpty ? tr('belum ada skor', 'no score yet') : parts.join(' · ');
}

/// Ringkasan nilai sensor yang layak, mis. "suhu udara 27,0 °C, kelembapan udara 88 %, kelembapan tanah 80 %".
String sensorSummaryText(PlantHealthResult r) {
  final parts = <String>[];
  for (final f in r.fields.values) {
    if (!f.usable) continue;
    parts.add('${kNamaSensor[f.key]!.toLowerCase()} ${_fmt(f.value, f.key == 'ph' || f.key == 'temp' ? 1 : 0)}${_unit(f.key)}');
  }
  return parts.join(', ');
}

/// Ringkasan hasil analisis (2–4 kalimat), disusun dari bukti SC, relasi IoT, fase, dan risiko.
String healthNarrative(PlantHealthResult r) {
  final name = r.label == null ? '' : (kNamaPenyakit[r.label] ?? r.label!).toLowerCase();
  final pct = '${(r.score * 100).round()} %';
  final s = <String>[];

  // 1. temuan visual
  switch (r.term) {
    case 'indikasi':
      s.add(tr('Kamera menemukan gejala yang mengarah pada penyakit $name (skor model $pct, kedua model sepakat); ini indikasi awal yang perlu dicocokkan dengan ciri di lahan.',
          'The camera found symptoms pointing to $name (model score $pct, both models agree); this is an initial indication to be matched with field signs.'));
      break;
    case 'dugaan':
      final why = switch (r.caseId) {
        'K2' => tr('model deteksi dan klasifikasi belum sepakat', 'the detection and classification models do not agree yet'),
        'K5' => tr('letak gejala tidak ditandai, hanya dikenali model klasifikasi', 'symptom locations were not marked, only the classification model recognized them'),
        _ => tr('skor model masih sedang', 'the model score is only moderate'),
      };
      s.add(tr('Hasil pindaian mengarah pada dugaan penyakit $name (skor model $pct; $why), sehingga perlu dipastikan dengan pemeriksaan langsung.',
          'The scan suggests suspected $name (model score $pct; $why), so it should be confirmed by direct inspection.'));
      break;
    case 'tampak sehat':
      s.add(tr('Tidak ditemukan gejala penyakit pada bagian yang dipindai; tanaman tampak sehat (skor model $pct).',
          'No disease symptoms were found in the scanned part; the plant looks healthy (model score $pct).'));
      break;
    default:
      s.add(r.visualNotes.contains('hdb_tanpa_kotak')
          ? tr('Daun tampak menguning, tetapi belum dapat dibedakan antara hawar daun bakteri dan tungro dari pindaian ini.',
              'The leaves look yellowed, but bacterial leaf blight and tungro cannot be told apart from this scan.')
          : r.visualNotes.contains('bukan_tanaman')
          ? tr('Kamera belum mengarah ke tanaman padi, sehingga kondisi tanaman belum dapat dinilai.',
              'The camera is not pointing at rice plants yet, so the plant condition cannot be assessed.')
          : r.visualNotes.contains('model_bertentangan')
          ? tr('Model deteksi dan model klasifikasi memberi hasil yang bertentangan, sehingga kondisi tanaman belum dapat dipastikan.',
              'The detection and classification models disagree, so the plant condition cannot be determined yet.')
          : (r.visualNotes.contains('menunggu_cnn')
              ? tr('Pindaian sedang dianalisis; kondisi tanaman belum dapat dipastikan.', 'The scan is being analyzed; the plant condition is not yet conclusive.')
              : tr('Bukti visual belum cukup, sehingga sistem tidak memaksakan diagnosis dari pindaian ini.',
                  'The visual evidence is not sufficient, so the system does not force a diagnosis from this scan.')));
  }

  // 2. hubungan dengan lingkungan (hanya bila ada temuan penyakit)
  final disease = r.label != null && kDiseases.contains(r.label) && r.term != 'belum dapat dipastikan';
  if (disease) {
    if (!r.relevance.combined) {
      s.add(r.relevance.reasons.first);
    } else {
      final vals = [
        for (final k in r.relevance.usedFactors)
          '${kNamaSensor[k]!.toLowerCase()} ${_fmt(r.fields[k]!.value, k == 'ph' || k == 'temp' ? 1 : 0)}${_unit(k)}',
      ].join(', ');
      final sup = r.links.where((l) => l.supports && l.factor != 'phase').toList();
      final prefix = vals.isEmpty ? '' : tr('Data sensor menunjukkan $vals. ', 'Sensor data shows $vals. ');
      if (sup.isNotEmpty) {
        final f = sup.map(_factorName).join(', ');
        s.add(prefix +
            tr('Kondisi ini mendukung perkembangan $name ($f), tetapi tidak menjadi bukti tunggal penyakit.',
                'These conditions favor $name ($f), but are not proof of the disease on their own.'));
      } else if (r.links.any((l) => l.relation == 'tidak_mendukung')) {
        s.add(prefix +
            tr('Kondisi lingkungan yang terukur tidak menunjukkan faktor yang mendukung perkembangan $name; gejala yang sudah tampak tetap perlu diperiksa.',
                'The measured conditions show no factor favoring $name; visible symptoms still need checking.'));
      } else {
        s.add(prefix +
            tr('Data lingkungan belum cukup untuk menilai kaitannya dengan $name.', 'There is not enough environmental data to assess its link with $name.'));
      }
    }
  }

  // 3. fase
  final c = r.crop;
  if (disease && c.hst != null && c.phase != 'tidak_diketahui') {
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

/// Alasan tingkat risiko dalam satu kalimat untuk kartu/lembar detail, mis. "Karena indikasi (kedua model
/// sepakat) dengan keyakinan tinggi, 1 faktor lingkungan mendukung." null bila tidak ada temuan penyakit.
String? riskWhyText(PlantHealthResult r) => (r.term != 'indikasi' && r.term != 'dugaan') || r.riskReasons.isEmpty
    ? null
    : tr('Karena ${r.riskReasons.join(', ')}.', 'Because ${r.riskReasons.join(', ')}.');

class HealthDescription {
  final String title;
  final String subtitle;
  final List<String> notes;
  final List<String> recommendations;
  const HealthDescription(this.title, this.subtitle, this.notes, this.recommendations);
}

/// Teks lengkap untuk tampilan ringkas (live scan, Riwayat, Unity).
HealthDescription describeHealth(PlantHealthResult r, {PlantHealthConfig cfg = const PlantHealthConfig()}) {
  final subtitle = r.term == 'belum dapat dipastikan'
      ? (r.visualNotes.contains('menunggu_cnn')
          ? tr('Menganalisis…', 'Analyzing…')
          : tr('${phmStatusName(r)} · arahkan kamera lebih dekat ke daun', '${phmStatusName(r)} · move the camera closer to the leaves'))
      : tr('${phmStatusName(r)} · skor model ${phmScoreText(r)} · risiko ${kNamaRisiko[r.risk]!.toLowerCase()}',
          '${phmStatusName(r)} · model score ${phmScoreText(r)} · ${kNamaRisiko[r.risk]} risk');
  final notes = <String>[
    healthNarrative(r),
    ...r.evidence.where((e) => !healthNarrative(r).contains(e)),
    ...r.notes,
    ...r.limitations,
  ];
  return HealthDescription(healthTitle(r), subtitle, notes, [for (final a in r.actions) a.text]);
}
