// Plant Health Model (rule-based). Dart murni. Kembaran plant_health() di agrolens_reference.py.
//
// Menggabungkan: (1) deteksi YOLO, (2) probabilitas CNN, (3) data sensor IoT (bila ada & terkini).
// Hasil adalah INFORMASI PENDUKUNG, bukan pengganti pemeriksaan ahli (SRS NFR-20).
// Faktor lingkungan per penyakit mengacu pada: PhilRice, "Major diseases of the rice plant in the
// Philippines" (blas: kondisi tanah kering/aerobik; hawar daun bakteri: lahan tergenang terus-menerus;
// tungro: ditularkan wereng hijau). Ambang pH & kelembapan = NILAI AWAL, wajib dikalibrasi.
import '../l10n.dart';
import 'detection.dart';
import 'sensor_reading.dart';

const List<String> kYoloLabels = ['Blast', 'Blight', 'Brown Spot', 'Healthy', 'Tungro'];
const List<String> kDiseases = ['Blast', 'Blight', 'Brown Spot', 'Tungro'];
const List<String> kLesionClasses = ['Blast', 'Brown Spot']; // dianotasi per bercak
/// v4: kelas yang di dataset YOLO v2 juga dianotasi satu-gambar-penuh (foto kanopi sawah Paddy Doctor).
const List<String> kCanopyClasses = ['Healthy', 'Tungro'];

class PlantHealthConfig {
  final double wYolo, wCnn;
  final double detConfMin;
  final double uncertainBelow;
  final double healthyConflictDet;
  final double confHigh, confMid;
  final int lesionMid, lesionHigh;
  final Duration sensorMaxAge;
  final double phLow, phHigh;
  final double moistureDry, moistureWet;
  final double canopyArea; // v4: kotak Healthy/Tungro teratas seluas >= ini (0..1) = foto kanopi
  final double canopyCnnMin; // v4: peluang CNN minimal untuk memutuskan kelas kanopi

  const PlantHealthConfig({
    this.wYolo = 0.6,
    this.wCnn = 0.4,
    this.detConfMin = 0.25,
    this.uncertainBelow = 0.35,
    this.healthyConflictDet = 0.5,
    this.confHigh = 0.70,
    this.confMid = 0.50,
    this.lesionMid = 3,
    this.lesionHigh = 10,
    this.sensorMaxAge = const Duration(minutes: 15),
    this.phLow = 5.5,
    this.phHigh = 7.0,
    this.moistureDry = 40.0,
    this.moistureWet = 85.0,
    this.canopyArea = 0.90,
    this.canopyCnnMin = 0.35,
  });
}

class PlantHealthResult {
  /// 'terindikasi' | 'sehat' | 'waspada' | 'tidak_pasti'
  final String status;

  /// Nama kelas YOLO (Blast, Blight, Brown Spot, Healthy, Tungro) atau null bila tidak pasti.
  final String? label;
  final double score; // v4: kanopi = peluang CNN, close-up = confidence YOLO (0..1)
  final String level; // 'tinggi' | 'sedang' | 'rendah'
  final bool modelsAgree;
  final String? cnnTop;
  final int lesionCount;
  final String? lesionLevel; // 'sedikit' | 'sedang' | 'banyak' (hanya Blast/Brown Spot)
  final String envState; // 'terkini' | 'kedaluwarsa' | 'tidak_tersedia'
  final String envRisk; // 'normal' | 'perhatian' | 'tidak_diketahui'
  final List<String> envNotes;
  final List<String> visualNotes; // 'hanya_cnn' | 'menunggu_cnn'

  /// v4: 'kanopi' (kelas dari CNN) | 'closeup' (kelas & skor dari YOLO) | 'tidak_ada' (tanpa kotak YOLO)
  final String scene;
  final Map<String, double> fused;
  final SensorReading? sensor;

  const PlantHealthResult({
    required this.status,
    required this.label,
    required this.score,
    required this.level,
    required this.modelsAgree,
    required this.cnnTop,
    required this.lesionCount,
    required this.lesionLevel,
    required this.envState,
    required this.envRisk,
    required this.envNotes,
    required this.visualNotes,
    this.scene = 'closeup',
    required this.fused,
    required this.sensor,
  });
}

PlantHealthResult evaluatePlantHealth(
  List<Detection> dets,
  Map<String, double>? cnnProbs,
  SensorReading? sensor,
  DateTime now, {
  PlantHealthConfig cfg = const PlantHealthConfig(),
}) {
  const names = kYoloLabels;
  final yolo = {for (final n in names) n: 0.0};
  for (final d in dets) {
    final cur = yolo[d.label];
    if (cur == null) continue;
    if (d.conf >= cfg.detConfMin && d.conf > cur) yolo[d.label] = d.conf;
  }
  final hasCnn = cnnProbs != null;
  final cnn = <String, double>{
    for (final n in names) n: cnnProbs != null ? (cnnProbs[n] ?? 0.0) : 0.0,
  };
  // v4 (dipilih dari evaluasi lapangan, notebook 06 + eval_cache): YOLO selalu memastikan ADA objek padi.
  //  - kotak teratas Healthy/Tungro seluas >= canopyArea -> foto KANOPI: kelas dari CNN (dilatih pada foto
  //    sawah Paddy Doctor), skor = peluang CNN.
  //  - selain itu -> CLOSE-UP: kelas = kotak YOLO teratas, skor = confidence YOLO (sama dengan label kotak).
  //  - tanpa kotak YOLO -> tidak pasti (CNN saja tidak cukup, mis. kasus belalang).
  Detection? topDet;
  for (final d in dets) {
    if (d.conf < cfg.detConfMin || !yolo.containsKey(d.label)) continue;
    if (topDet == null || d.conf > topDet.conf) topDet = d;
  }
  String? cnnTop;
  if (hasCnn) {
    cnnTop = names.first;
    for (final n in names) {
      if (cnn[n]! > cnn[cnnTop]!) cnnTop = n;
    }
  }
  final lesions = dets.where((d) => kLesionClasses.contains(d.label) && d.conf >= cfg.detConfMin).length;
  var maxDiseaseDet = 0.0;
  for (final n in kDiseases) {
    if (yolo[n]! > maxDiseaseDet) maxDiseaseDet = yolo[n]!;
  }

  final visualNotes = <String>[];
  String scene;
  String? label;
  var score = 0.0;
  Map<String, double> evidence;
  if (topDet == null) {
    scene = 'tidak_ada';
    if (hasCnn) visualNotes.add('hanya_cnn');
    evidence = {for (final n in names) n: 0.0};
  } else if (kCanopyClasses.contains(topDet.label) && topDet.width * topDet.height >= cfg.canopyArea) {
    scene = 'kanopi';
    evidence = Map.of(cnn);
    if (!hasCnn) {
      visualNotes.add('menunggu_cnn');
    } else {
      label = cnnTop;
      score = cnn[cnnTop]!;
      if (score < cfg.canopyCnnMin) label = null;
    }
  } else {
    scene = 'closeup';
    evidence = Map.of(yolo);
    label = topDet.label;
    score = topDet.conf;
  }
  if (label != null && score < cfg.uncertainBelow) label = null;
  String status;
  if (label == null) {
    status = 'tidak_pasti';
  } else if (label == 'Healthy') {
    status = maxDiseaseDet >= cfg.healthyConflictDet && scene == 'closeup' ? 'waspada' : 'sehat';
  } else {
    status = 'terindikasi';
  }
  final agree = hasCnn && label != null && cnnTop == label && yolo[label]! >= cfg.detConfMin;

  String level;
  if (status == 'tidak_pasti') {
    level = 'rendah';
  } else if (score >= cfg.confHigh) {
    level = 'tinggi';
  } else if (score >= cfg.confMid) {
    level = 'sedang';
  } else {
    level = 'rendah';
  }
  final topScore = score;
  final fused = evidence; // v4: bukti per kelas yang dipakai keputusan (CNN untuk kanopi, YOLO untuk close-up)

  String? lesionLevel;
  if (label != null && kLesionClasses.contains(label)) {
    lesionLevel = lesions >= cfg.lesionHigh ? 'banyak' : (lesions >= cfg.lesionMid ? 'sedang' : 'sedikit');
  }

  final notes = <String>[];
  var envFlag = false;
  String envState;
  if (sensor == null) {
    envState = 'tidak_tersedia';
    notes.add('sensor_tidak_tersedia');
  } else {
    // FR-32: data lama (mis. saat offline) tetap dipakai sebagai data terakhir yang tersimpan,
    // tetapi ditandai 'kedaluwarsa' agar tidak tampil seolah data terkini (NFR-09).
    final stale = now.difference(sensor.timestamp).inMilliseconds / 1000.0 > cfg.sensorMaxAge.inSeconds;
    envState = stale ? 'kedaluwarsa' : 'terkini';
    if (stale) notes.add('sensor_kedaluwarsa');
    final ph = sensor.soilPh, mo = sensor.soilMoisturePct;
    if (ph != null && ph < cfg.phLow) {
      notes.add('ph_rendah');
      envFlag = true;
    }
    if (ph != null && ph > cfg.phHigh) {
      notes.add('ph_tinggi');
      envFlag = true;
    }
    if (label == 'Blast' && mo != null && mo < cfg.moistureDry) {
      notes.add('blast_tanah_kering');
      envFlag = true;
    }
    if (label == 'Blight' && mo != null && mo >= cfg.moistureWet) {
      notes.add('blight_tergenang');
      envFlag = true;
    }
  }
  if (label == 'Tungro') notes.add('tungro_vektor');
  final envRisk = sensor == null ? 'tidak_diketahui' : (envFlag ? 'perhatian' : 'normal');

  return PlantHealthResult(
    status: status,
    label: label,
    score: topScore,
    level: level,
    modelsAgree: agree,
    cnnTop: cnnTop,
    lesionCount: lesions,
    lesionLevel: lesionLevel,
    envState: envState,
    envRisk: envRisk,
    envNotes: notes,
    visualNotes: visualNotes,
    scene: scene,
    fused: fused,
    sensor: sensor,
  );
}

/// ------------------------------------------------------------------ teks untuk pengguna (NFR-05)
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

/// Nama penyakit untuk pengguna, mengikuti bahasa aktif.
Map<String, String> get kNamaPenyakit => isEn ? _namaEn : _namaId;

String get kDisclaimer => tr('Hasil ini adalah informasi pendukung, bukan pengganti pemeriksaan oleh ahli/penyuluh pertanian.',
    'This result is supporting information, not a substitute for an examination by an agricultural expert/extension officer.');

class HealthDescription {
  final String title;
  final String subtitle;
  final List<String> notes;
  final List<String> recommendations;
  const HealthDescription(this.title, this.subtitle, this.notes, this.recommendations);
}

String _fmt(double? v, [int digits = 1]) => v == null ? '-' : decStr(v, digits);

/// Waktu pembacaan sensor untuk keterangan FR-32, mis. "08.05, 2/11".
String _when(DateTime t) => '${t.hour.toString().padLeft(2, '0')}.${t.minute.toString().padLeft(2, '0')}, ${t.day}/${t.month}';

/// Jumlah bercak ('sedikit' | 'sedang' | 'banyak').
String _lesionName(String l) => switch (l) {
      'sedikit' => tr('sedikit', 'few'),
      'sedang' => tr('sedang', 'moderate'),
      'banyak' => tr('banyak', 'many'),
      _ => l,
    };

HealthDescription describeHealth(PlantHealthResult r, {PlantHealthConfig cfg = const PlantHealthConfig()}) {
  final name = r.label == null ? null : kNamaPenyakit[r.label] ?? r.label!;
  final pct = '${(r.score * 100).round()}%';
  String title;
  switch (r.status) {
    case 'terindikasi':
      title = tr('Terindikasi $name', '$name indicated');
      break;
    case 'sehat':
      title = tr('Tanaman tampak sehat', 'Plant looks healthy');
      break;
    case 'waspada':
      title = tr('Perlu diperiksa lebih lanjut', 'Needs further inspection');
      break;
    default:
      title = tr('Belum dapat dipastikan', 'Not yet conclusive');
  }
  // v4: sebutkan sumber angka agar sama dengan yang terlihat (label kotak = confidence YOLO)
  final src = r.scene == 'kanopi' ? tr('klasifikasi kanopi oleh CNN', 'CNN canopy classification') : tr('deteksi YOLO', 'YOLO detection');
  final subtitle = r.status == 'tidak_pasti'
      ? (r.visualNotes.contains('menunggu_cnn')
          ? tr('Menganalisis kondisi kanopi…', 'Analyzing canopy condition…')
          : tr('Arahkan kamera lebih dekat ke daun', 'Move the camera closer to the leaves'))
      : tr('Keyakinan ${levelName(r.level)} ($pct dari $src)', '${levelName(r.level)} confidence ($pct from $src)');

  final s = r.sensor;
  final notes = <String>[];
  if (r.status == 'waspada') {
    notes.add(tr('Sebagian besar daun tampak sehat, tetapi terdeteksi gejala penyakit pada sebagian area.',
        'Most leaves look healthy, but disease symptoms were detected in some areas.'));
  }
  if (r.visualNotes.contains('hanya_cnn')) {
    notes.add(tr('Model deteksi belum menemukan gejala pada daun; hasil klasifikasi saja belum cukup.',
        'The detection model has not found symptoms on the leaves; classification alone is not enough.'));
  }
  if (r.scene == 'kanopi' && r.status != 'tidak_pasti') {
    notes.add(tr(
        'Foto sawah (kanopi): YOLO memastikan ada tanaman padi, jenis kondisinya ditentukan CNN '
            'yang dilatih pada foto sawah.',
        'Field photo (canopy): YOLO confirms rice plants are present; the condition is determined by a CNN '
            'trained on field photos.'));
  }
  if (r.lesionLevel != null && r.lesionCount > 0) {
    notes.add(tr('Terdeteksi ${r.lesionCount} bercak pada tampilan kamera (${_lesionName(r.lesionLevel!)}).',
        '${r.lesionCount} lesions detected in the camera view (${_lesionName(r.lesionLevel!)}).'));
  }
  for (final n in r.envNotes) {
    switch (n) {
      case 'sensor_tidak_tersedia':
        notes.add(tr('Data sensor IoT tidak tersedia — penilaian hanya berdasarkan analisis visual.',
            'IoT sensor data unavailable — assessment is based on visual analysis only.'));
        break;
      case 'sensor_kedaluwarsa':
        notes.add(tr(
            'Data sensor bukan data terkini${s == null ? '' : ' (dibaca ${_when(s.timestamp)})'}; '
                'dipakai sebagai data terakhir yang tersimpan.',
            'Sensor data is not current${s == null ? '' : ' (read ${_when(s.timestamp)})'}; '
                'used as the last stored data.'));
        break;
      case 'ph_rendah':
        notes.add(tr('pH tanah ${_fmt(s?.soilPh)} di bawah nilai acuan ${_fmt(cfg.phLow)}.',
            'Soil pH ${_fmt(s?.soilPh)} is below the reference value ${_fmt(cfg.phLow)}.'));
        break;
      case 'ph_tinggi':
        notes.add(tr('pH tanah ${_fmt(s?.soilPh)} di atas nilai acuan ${_fmt(cfg.phHigh)}.',
            'Soil pH ${_fmt(s?.soilPh)} is above the reference value ${_fmt(cfg.phHigh)}.'));
        break;
      case 'blast_tanah_kering':
        notes.add(tr(
            'Kelembapan tanah rendah (${_fmt(s?.soilMoisturePct, 0)}%). Tanah kering/aerobik termasuk '
                'kondisi yang mendukung penyakit blas.',
            'Low soil moisture (${_fmt(s?.soilMoisturePct, 0)}%). Dry/aerobic soil is a condition '
                'that favors blast disease.'));
        break;
      case 'blight_tergenang':
        notes.add(tr(
            'Kelembapan tanah sangat tinggi (${_fmt(s?.soilMoisturePct, 0)}%). Lahan yang terus-menerus '
                'tergenang mendukung hawar daun bakteri.',
            'Very high soil moisture (${_fmt(s?.soilMoisturePct, 0)}%). Continuously flooded fields '
                'favor bacterial leaf blight.'));
        break;
      case 'tungro_vektor':
        notes.add(tr('Tungro ditularkan oleh wereng hijau; data sensor tidak menentukan risiko tungro.',
            'Tungro is transmitted by green leafhoppers; sensor data does not determine tungro risk.'));
        break;
    }
  }

  final rec = <String>[];
  switch (r.status == 'tidak_pasti' ? null : r.label) {
    case 'Blast':
      rec.addAll([
        tr('Hindari pemupukan nitrogen berlebih.', 'Avoid excessive nitrogen fertilization.'),
        tr('Atur pengairan dan hindari jarak tanam terlalu rapat.', 'Manage irrigation and avoid planting too densely.'),
        tr('Musnahkan sisa tanaman yang terinfeksi.', 'Destroy infected plant residues.'),
        tr('Konsultasikan penggunaan fungisida dan varietas tahan dengan penyuluh.',
            'Consult an extension officer about fungicide use and resistant varieties.'),
      ]);
      break;
    case 'Blight':
      rec.addAll([
        tr('Hindari genangan terus-menerus; pertahankan tinggi air sekitar 2–3 cm.',
            'Avoid continuous flooding; keep the water level around 2–3 cm.'),
        tr('Gunakan pupuk sesuai dosis (hindari nitrogen berlebih).', 'Apply fertilizer at the recommended dose (avoid excess nitrogen).'),
        tr('Kurangi pelukaan tanaman dan bersihkan gulma secara rutin.', 'Minimize plant injury and remove weeds regularly.'),
        tr('Gunakan benih sehat atau varietas tahan pada musim berikutnya.', 'Use healthy seed or resistant varieties next season.'),
      ]);
      break;
    case 'Tungro':
      rec.addAll([
        tr('Cabut dan musnahkan tanaman bergejala sedini mungkin.', 'Uproot and destroy symptomatic plants as early as possible.'),
        tr('Waspadai populasi wereng hijau sebagai penular.', 'Watch green leafhopper populations, the disease vector.'),
        tr('Terapkan tanam serempak dan masa bera di area terdampak.', 'Practice synchronized planting and a fallow period in affected areas.'),
        tr('Gunakan varietas tahan pada musim berikutnya.', 'Use resistant varieties next season.'),
      ]);
      break;
    case 'Brown Spot':
      rec.addAll([
        tr('Lakukan uji kondisi hara tanah.', 'Test the soil nutrient status.'),
        tr('Konsultasikan langkah pengendalian bercak cokelat dengan penyuluh pertanian.',
            'Consult an agricultural extension officer about brown spot control.'),
      ]);
      break;
    case 'Healthy':
      rec.add(r.status == 'waspada'
          ? tr('Periksa daun di sekitar area yang terdeteksi bergejala.', 'Inspect leaves around the area where symptoms were detected.')
          : tr('Lanjutkan pemantauan rutin.', 'Continue routine monitoring.'));
      break;
    default:
      rec.add(tr('Dekatkan kamera ke daun (±20–30 cm), pastikan cahaya cukup, dan tahan kamera tetap stabil.',
          'Bring the camera close to the leaves (±20–30 cm), make sure there is enough light, and hold the camera steady.'));
  }
  return HealthDescription(title, subtitle, notes, rec);
}
