// Plant Health Model: validasi SC & IoT, kasus K1–K7, gerbang relevansi, aturan matriks relasi, risiko,
// saran per fase, dan format keluaran. Contoh A–D sama dengan PHM_v5_matriks_relasi.md bagian 8.
// Impor lewat package: agar memakai appLang yang sama dengan lib (bahasa bawaan Indonesia).
import 'package:agrolens_v1/ml/crop_context.dart';
import 'package:agrolens_v1/ml/detection.dart';
import 'package:agrolens_v1/ml/plant_health_model.dart';
import 'package:agrolens_v1/ml/sensor_reading.dart';
import 'package:flutter_test/flutter_test.dart';

final _now = DateTime(2026, 11, 22, 9, 0);

Detection _box(String label, double conf, [double x = 0.3]) => Detection(label, conf, x, 0.3, x + 0.1, 0.4);

Map<String, double> _cnn(String top, double p) {
  final rest = (1 - p) / 4;
  return {for (final n in kYoloLabels) n: n == top ? p : rest};
}

EnvSummary _hist({int rh90 = 7, int rh85 = 10, double t = 26, double soilMin = 80, int hours = 24, Set<String> stuck = const {}}) =>
    EnvSummary(until: _now, coverageHours: hours, rhHours90: rh90, rhHours85: rh85, tempMean: t, soilMin: soilMin, stuck: stuck);

SensorReading _sensor({
  double? temp = 27,
  double? hum = 88,
  double? ph = 6.2,
  double? soil = 80,
  Duration age = const Duration(seconds: 20),
  EnvSummary? hist,
}) =>
    SensorReading(
      temperatureC: temp,
      airHumidityPct: hum,
      soilPh: ph,
      soilMoisturePct: soil,
      timestamp: _now.subtract(age),
      history: hist,
    );

CropContext _inpari32(int hst) =>
    CropContext.fromPlanting(_now.subtract(Duration(days: hst)), _now, variety: 'Inpari 32', durationHss: 120, seedlingAge: 21);

void main() {
  group('konteks tanaman (fase dari HSS)', () {
    test('Inpari 32 tanam pindah: 100 HST = 121 HSS = lewat umur', () {
      final c = _inpari32(100);
      expect(c.hst, 100);
      expect(c.hss, 121);
      expect(c.phase, 'lewat_umur');
      expect(c.harvestHst, 99);
    });
    test('batas fase Inpari 32 (34 / 69 / 99 HST)', () {
      expect(_inpari32(30).phase, 'vegetatif');
      expect(_inpari32(40).phase, 'reproduktif');
      expect(_inpari32(75).phase, 'pemasakan');
    });
    test('tanpa varietas = perkiraan 110 HST; tanpa tanggal tanam = tidak diketahui', () {
      final c = CropContext.fromPlanting(_now.subtract(const Duration(days: 30)), _now);
      expect(c.approx, isTrue);
      expect(c.phase, 'vegetatif');
      expect(CropContext.fromPlanting(null, _now).phase, 'tidak_diketahui');
    });
    test('tabela: umur bibit 0', () {
      final c = CropContext.fromPlanting(_now.subtract(const Duration(days: 50)), _now, durationHss: 110, method: 'tabela');
      expect(c.hss, 50);
    });
  });

  group('kondisi dari SC (K1–K7)', () {
    test('K1: YOLO >= 0,70 dan CNN sama = indikasi', () {
      final r = evaluatePlantHealth([_box('Blast', 0.92)], _cnn('Blast', 0.8), null, _now);
      expect(r.caseId, 'K1');
      expect(r.term, 'indikasi');
      expect(r.status, 'terindikasi');
      expect(healthTitle(r), 'Indikasi Penyakit Blas');
    });
    test('K2: YOLO >= 0,70 tetapi CNN berbeda = dugaan', () {
      final r = evaluatePlantHealth([_box('Blast', 0.85)], _cnn('Healthy', 0.7), null, _now);
      expect(r.caseId, 'K2');
      expect(r.term, 'dugaan');
      expect(r.status, 'waspada');
    });
    test('K3: YOLO 0,35–0,70 = dugaan', () {
      final r = evaluatePlantHealth([_box('Tungro', 0.62)], _cnn('Tungro', 0.9), null, _now);
      expect(r.caseId, 'K3');
      expect(r.term, 'dugaan');
    });
    test('K4: tanpa kotak + CNN normal >= 0,60 = tampak sehat, dengan catatan SC-01', () {
      final r = evaluatePlantHealth([], _cnn('Healthy', 0.81), null, _now, plantCoverage: 0.6);
      expect(r.caseId, 'K4');
      expect(r.term, 'tampak sehat');
      expect(r.risk, 'rendah');
      expect(r.notes.first, contains('periksa beberapa rumpun'));
    });
    test('K5: tanpa kotak + CNN penyakit >= 0,60 = dugaan; HDB: saran pertama periksa tepi daun (SC-02)', () {
      final r = evaluatePlantHealth([], _cnn('Blight', 0.90), null, _now, plantCoverage: 0.5);
      expect(r.caseId, 'K5');
      expect(r.term, 'dugaan');
      expect(r.label, 'Blight');
      expect(r.actions.first.category, 'pemeriksaan_lanjutan');
      expect(r.actions.first.text, contains('tepi daun'));
    });
    test('K5 ketat: CNN penyakit 0,68 tanpa kotak = belum dapat dipastikan', () {
      final r = evaluatePlantHealth([], _cnn('Blight', 0.68), null, _now, plantCoverage: 0.5);
      expect(r.term, 'belum dapat dipastikan');
    });
    test('K6: tanpa kotak + CNN < 0,60 = belum dapat dipastikan', () {
      final r = evaluatePlantHealth([], _cnn('Blast', 0.45), null, _now, plantCoverage: 0.5);
      expect(r.caseId, 'K6');
      expect(r.term, 'belum dapat dipastikan');
      expect(r.risk, 'tidak_dapat_dinilai');
      expect(r.actions.where((a) => a.category == 'pemeriksaan_lanjutan'), isNotEmpty);
    });
    test('gerbang padi: tanpa kotak dan porsi tanaman < 0,15 = belum dapat dipastikan', () {
      final r = evaluatePlantHealth([], _cnn('Healthy', 0.95), null, _now, plantCoverage: 0.05);
      expect(r.term, 'belum dapat dipastikan');
      expect(r.visualNotes, contains('bukan_tanaman'));
    });
    test('K7: hanya kotak < 0,35 = belum dapat dipastikan', () {
      final r = evaluatePlantHealth([_box('Blast', 0.30)], _cnn('Blast', 0.9), null, _now);
      expect(r.caseId, 'K7');
      expect(r.term, 'belum dapat dipastikan');
    });
    test('SC-03: kelas lain disebut "juga terdeteksi"', () {
      final r = evaluatePlantHealth([_box('Blast', 0.9), _box('Brown Spot', 0.5, 0.6)], _cnn('Blast', 0.8), null, _now);
      expect(r.label, 'Blast');
      expect(r.alsoDetected, ['Brown Spot']);
      expect(r.notes.join(' '), contains('Juga terdeteksi: Bercak Cokelat'));
    });
    // Fusi YOLO–CNN v5.1: kasus nyata dari sampel golden model v3 (assets/golden/golden.json).
    test('veto CNN: golden 08 daun sehat, kotak Tungro 0,71 + CNN sehat 0,99 = belum dapat dipastikan', () {
      final r = evaluatePlantHealth([_box('Tungro', 0.71)], _cnn('Healthy', 0.99), null, _now);
      expect(r.caseId, 'K7');
      expect(r.term, 'belum dapat dipastikan');
      expect(r.status, 'tidak_pasti');
      expect(r.label, isNull);
      expect(r.visualNotes, contains('model_bertentangan'));
      expect(r.evidence.join(' '), contains('model klasifikasi sangat yakin tanaman sehat'));
      expect(r.evidence.join(' '), isNot(contains('terlalu rendah')));
      expect(r.notes.join(' '), contains('model klasifikasi menilai tanaman sehat'));
      expect(r.notes.join(' '), isNot(contains('Juga terdeteksi')));
    });
    test('veto tidak berlaku untuk kotak yakin (>= 0,80) atau bercak banyak', () {
      expect(evaluatePlantHealth([_box('Blast', 0.85)], _cnn('Healthy', 0.99), null, _now).caseId, 'K2');
      final many = [for (var i = 0; i < 3; i++) _box('Blast', 0.6, 0.1 + i * 0.2)];
      expect(evaluatePlantHealth(many, _cnn('Healthy', 0.99), null, _now).caseId, 'K3');
      // CNN sehat < 0,95: tetap dugaan
      expect(evaluatePlantHealth([_box('Tungro', 0.71)], _cnn('Healthy', 0.9), null, _now).caseId, 'K2');
    });
    test('dikuatkan CNN: golden 00 blas YOLO 0,39 + CNN 1,00 = indikasi, keyakinan rata-rata', () {
      final r = evaluatePlantHealth([_box('Blast', 0.39)], _cnn('Blast', 0.996), null, _now);
      expect(r.caseId, 'K1');
      expect(r.term, 'indikasi');
      expect(r.label, 'Blast');
      expect(r.score, closeTo((0.39 + 0.996) / 2, 1e-9));
      expect(r.visualNotes, contains('dikuatkan_cnn'));
    });
    test('dikuatkan CNN hanya bila CNN >= 0,95 dan kelasnya sama', () {
      expect(evaluatePlantHealth([_box('Blight', 0.65)], _cnn('Blight', 0.9), null, _now).caseId, 'K3');
      expect(evaluatePlantHealth([_box('Blight', 0.65)], _cnn('Blast', 0.99), null, _now).caseId, 'K3');
      expect(evaluatePlantHealth([_box('Blight', 0.65)], _cnn('Blight', 0.9999), null, _now).caseId, 'K1');
    });
    test('kotak Healthy (model lama) tidak dianggap penyakit', () {
      final r = evaluatePlantHealth([const Detection('Healthy', 0.9, 0, 0, 1, 1)], _cnn('Healthy', 0.9), null, _now);
      expect(r.term, 'tampak sehat');
    });
  });

  group('contoh matriks relasi bagian 8', () {
    test('Contoh A: blas, RH>=90% 7 jam, 26 °C, tanah 80 %, lewat umur -> risiko sedang', () {
      final r = evaluatePlantHealth([_box('Blast', 0.92)], _cnn('Blast', 0.8), _sensor(hist: _hist()), _now, crop: _inpari32(100));
      final bl01 = r.links.firstWhere((l) => l.factor == 'airHumidity');
      expect(bl01.ruleId, 'BL-01');
      expect(bl01.relation, 'mendukung');
      final soil = r.links.firstWhere((l) => l.factor == 'soilMoisture');
      expect(soil.relation, 'tidak_mendukung');
      expect(r.links.where((l) => l.factor == 'waterLevel'), isEmpty); // sensor tinggi air tidak dipakai
      expect(r.riskScore, 3);
      expect(r.risk, 'sedang');
      final texts = r.actions.map((a) => a.text).join(' | ');
      expect(texts, contains('leher malai'));
      expect(texts, contains('tanaman basah'));
      expect(r.actions.where((a) => a.category == 'pemupukan'), isEmpty); // fase lewat umur
      expect(r.actions.length, lessThanOrEqualTo(4));
      expect(r.actions.first.category, 'pemeriksaan_lanjutan');
      final n = healthNarrative(r);
      expect(n, contains('penyakit blas'));
      expect(n, contains('indikasi awal'));
      expect(n, contains('mendukung'));
      expect(n, isNot(contains('menyebabkan')));
    });
    test('Contoh B: RH>=90% hanya 1 jam -> BL-01b tidak mendukung, risiko sedang', () {
      final r = evaluatePlantHealth([_box('Blast', 0.92)], _cnn('Blast', 0.8), _sensor(hist: _hist(rh90: 1)), _now, crop: _inpari32(100));
      expect(r.links.firstWhere((l) => l.factor == 'airHumidity').ruleId, 'BL-01b');
      expect(r.riskScore, 2);
      expect(r.risk, 'sedang');
    });
    test('Contoh C: tungro dugaan di fase vegetatif -> sensor tidak berkaitan, risiko sedang', () {
      final r = evaluatePlantHealth([_box('Tungro', 0.62)], _cnn('Tungro', 0.9), _sensor(hist: _hist()), _now, crop: _inpari32(30));
      expect(r.links.firstWhere((l) => l.factor == 'sensor').relation, 'tidak_berkaitan');
      expect(r.links.firstWhere((l) => l.factor == 'phase').ruleId, 'TG-02');
      expect(r.risk, 'sedang');
      expect(healthNarrative(r), contains('wereng hijau'));
      expect(r.actions.first.category, 'pemeriksaan_lanjutan'); // dugaan wajib pemeriksaan
    });
    test('Contoh D: tanpa kotak, CNN normal 0,81 -> tampak sehat, risiko rendah', () {
      final r = evaluatePlantHealth([], _cnn('Healthy', 0.81), _sensor(hist: _hist()), _now, plantCoverage: 0.4);
      expect(r.term, 'tampak sehat');
      expect(r.risk, 'rendah');
      expect(r.links, isEmpty);
      // kondisi lingkungan mendukung penyakit jamur -> catatan pencegahan, risiko tetap rendah
      expect(r.notes.join(' '), contains('lanjutkan pemantauan'));
    });
  });

  group('kualitas & kesegaran data sensor', () {
    test('pH 14 dan tanah 0 = di luar rentang, tidak dipakai, ditampilkan sebagai faktor perlu dicek', () {
      final r = evaluatePlantHealth([_box('Brown Spot', 0.8)], _cnn('Brown Spot', 0.8), _sensor(ph: 14, soil: 0), _now);
      expect(r.fields['ph']!.quality, 'di_luar_rentang');
      expect(r.fields['soil']!.quality, 'di_luar_rentang');
      // pH tidak dipakai untuk penalaran: BC-03 hanya "tidak dapat dinilai", bukan "perlu diperhatikan"
      expect(r.links.where((l) => l.ruleId == 'BC-03' && l.relation == 'perlu_diperhatikan'), isEmpty);
      expect(r.envFactors.join(' '), contains('periksa sensor'));
    });
    test('sensor macet ditandai', () {
      final r = evaluatePlantHealth([_box('Blast', 0.8)], null, _sensor(hist: _hist(stuck: {'temp'})), _now);
      expect(r.fields['temp']!.quality, 'macet');
    });
    test('data > 3 jam = usang, tidak dipakai; narasi menyebut tanpa data lingkungan', () {
      final r = evaluatePlantHealth([_box('Blast', 0.92)], _cnn('Blast', 0.8), _sensor(age: const Duration(hours: 5), hist: _hist()),
          _now);
      expect(r.freshness, 'usang');
      expect(r.links.any((l) => l.supports), isFalse);
      expect(r.riskScore, 2);
      expect(healthNarrative(r), contains('tanpa data lingkungan'));
    });
    test('data 10 menit = terlambat, tetap dipakai dengan keterangan waktu baca', () {
      final r = evaluatePlantHealth([_box('Blast', 0.92)], _cnn('Blast', 0.8), _sensor(age: const Duration(minutes: 10), hist: _hist()),
          _now);
      expect(r.freshness, 'terlambat');
      expect(r.links.firstWhere((l) => l.factor == 'airHumidity').supports, isTrue);
      expect(r.notes.join(' '), contains('bukan data terkini'));
    });
    test('riwayat < 18 jam -> BL-01c tidak dapat dinilai (suhu saja tidak cukup)', () {
      final r = evaluatePlantHealth([_box('Blast', 0.92)], _cnn('Blast', 0.8), _sensor(hist: _hist(hours: 10)), _now);
      final l = r.links.firstWhere((l) => l.factor == 'airHumidity');
      expect(l.ruleId, 'BL-01c');
      expect(l.relation, 'tidak_dapat_dinilai');
    });
    test('tanpa sensor: diagnosis hanya visual', () {
      final r = evaluatePlantHealth([_box('Blast', 0.92)], _cnn('Blast', 0.8), null, _now);
      expect(r.freshness, 'tidak_tersedia');
      expect(healthNarrative(r), contains('tanpa data lingkungan'));
    });
  });

  group('aturan per penyakit lainnya', () {
    test('BL-02: tanah mengering mendukung blas, dan menambah saran pengairan pada fase vegetatif', () {
      final r = evaluatePlantHealth([_box('Blast', 0.92)], _cnn('Blast', 0.8), _sensor(hist: _hist(soilMin: 55)), _now, crop: _inpari32(20));
      expect(r.links.firstWhere((l) => l.factor == 'soilMoisture').supports, isTrue);
      expect(r.riskScore, 4); // indikasi 2 + 2 faktor lingkungan
      expect(r.risk, 'tinggi');
      expect(r.actions.map((a) => a.category), contains('air'));
    });
    test('HD-01b: suhu < 25 °C tidak mendukung hawar daun bakteri', () {
      final r = evaluatePlantHealth([_box('Blight', 0.8)], _cnn('Blight', 0.8), _sensor(hist: _hist(t: 23)), _now);
      expect(r.links.firstWhere((l) => l.ruleId == 'HD-01b').relation, 'tidak_mendukung');
    });
    test('BC-03/BC-04: pH masam + tanah jenuh = perlu diperhatikan (tidak menambah risiko)', () {
      final r = evaluatePlantHealth([_box('Brown Spot', 0.8)], _cnn('Brown Spot', 0.8), _sensor(ph: 4.8, soil: 100, hist: _hist(rh85: 2)), _now);
      expect(r.links.where((l) => l.ruleId == 'BC-03' && l.relation == 'perlu_diperhatikan'), isNotEmpty);
      expect(r.links.where((l) => l.ruleId == 'BC-04'), isNotEmpty);
      expect(r.riskScore, 2);
      expect(r.actions.map((a) => a.text).join(' '), contains('keracunan besi'));
    });
    test('bercak banyak menambah risiko', () {
      final dets = [for (var i = 0; i < 10; i++) _box('Brown Spot', 0.8, i * 0.08)];
      final r = evaluatePlantHealth(dets, _cnn('Brown Spot', 0.8), null, _now);
      expect(r.lesionLevel, 'banyak');
      expect(r.riskScore, 3);
    });
  });

  group('teks untuk pengguna', () {
    test('describeHealth tetap tersedia untuk tampilan lama', () {
      final r = evaluatePlantHealth([_box('Blast', 0.92)], _cnn('Blast', 0.8), _sensor(hist: _hist()), _now, crop: _inpari32(100));
      final d = describeHealth(r);
      expect(d.title, 'Indikasi Penyakit Blas');
      expect(d.subtitle, contains('risiko sedang'));
      expect(d.subtitle, contains('Indikasi awal'));
      expect(d.recommendations, isNotEmpty);
    });
    test('istilah "positif"/"pasti terkena" tidak pernah dipakai', () {
      for (final top in kDiseases) {
        final r = evaluatePlantHealth([_box(top, 0.95)], _cnn(top, 0.9), _sensor(hist: _hist()), _now, crop: _inpari32(40));
        final all = [healthNarrative(r), ...r.links.map((l) => l.message), ...r.actions.map((a) => a.text)].join(' ').toLowerCase();
        expect(all, isNot(contains('positif')));
        expect(all, isNot(contains('pasti terkena')));
        expect(all, isNot(contains('menyebabkan')));
      }
    });
  });

  group('gerbang relevansi SC–IoT', () {
    test('blas + sensor segar + riwayat cukup = dianalisis bersama; pH tidak dipakai karena tidak berkaitan', () {
      final r = evaluatePlantHealth([_box('Blast', 0.92)], _cnn('Blast', 0.8), _sensor(hist: _hist()), _now, crop: _inpari32(100));
      expect(r.relevance.combined, isTrue);
      expect(r.relevance.usedFactors, containsAll(['hum', 'temp', 'soil']));
      expect(r.relevance.usedFactors, isNot(contains('ph')));
      expect(r.relevance.excluded['ph'], contains('tidak berkaitan'));
      expect(r.relevance.visualFinding, contains('Indikasi blas'));
      expect(healthNarrative(r), isNot(contains('pH')));
    });
    test('R1: tampak sehat tidak dikaitkan dengan lingkungan', () {
      final r = evaluatePlantHealth([], _cnn('Healthy', 0.9), _sensor(hist: _hist()), _now, plantCoverage: 0.5);
      expect(r.relevance.combined, isFalse);
      expect(r.relevance.gate, 'R1');
    });
    test('R1: belum dapat dipastikan tidak dikaitkan dengan lingkungan', () {
      final r = evaluatePlantHealth([_box('Blast', 0.30)], _cnn('Blast', 0.9), _sensor(hist: _hist()), _now);
      expect(r.relevance.combined, isFalse);
      expect(r.relevance.gate, 'R1');
      expect(r.risk, 'tidak_dapat_dinilai');
    });
    test('R2: tungro tidak dianalisis bersama sensor', () {
      final r = evaluatePlantHealth([_box('Tungro', 0.9)], _cnn('Tungro', 0.9), _sensor(hist: _hist()), _now);
      expect(r.relevance.combined, isFalse);
      expect(r.relevance.gate, 'R2');
      expect(r.relevance.reasons.first, contains('wereng hijau'));
    });
    test('R3: data usang tidak dipakai dan tidak menambah risiko', () {
      final r = evaluatePlantHealth([_box('Blast', 0.92)], _cnn('Blast', 0.8),
          _sensor(age: const Duration(hours: 5), hist: _hist(soilMin: 40)), _now);
      expect(r.relevance.gate, 'R3');
      expect(r.riskScore, 2);
    });
    test('R4: semua faktor relevan bermasalah = hanya temuan visual', () {
      final r = evaluatePlantHealth([_box('Blast', 0.92)], _cnn('Blast', 0.8), _sensor(temp: 60, hum: null, soil: 0), _now);
      expect(r.relevance.combined, isFalse);
      expect(r.relevance.gate, 'R4');
      expect(r.relevance.excluded['temp'], contains('di luar rentang'));
    });
    test('R5: kelembapan udara sesaat tanpa riwayat 24 jam tidak dipakai, faktor lain tetap dipakai', () {
      final r = evaluatePlantHealth([_box('Blast', 0.92)], _cnn('Blast', 0.8), _sensor(), _now);
      expect(r.relevance.combined, isTrue);
      expect(r.relevance.usedFactors, isNot(contains('hum')));
      expect(r.relevance.excluded['hum'], contains('riwayat 24 jam'));
    });
  });

  group('validasi masukan SC dan IoT', () {
    test('kotak dengan kelas/skor/koordinat tidak valid diabaikan dan dicatat', () {
      final r = evaluatePlantHealth([
        _box('Blast', 0.92),
        const Detection('Wereng', 0.9, 0.1, 0.1, 0.2, 0.2), // kelas tidak didukung
        const Detection('Blast', 1.5, 0.1, 0.1, 0.2, 0.2), // skor > 1
        const Detection('Blast', 0.9, 0.5, 0.5, 0.4, 0.6), // x2 < x1
      ], _cnn('Blast', 0.8), null, _now);
      expect(r.scCheck.boxesRejected, 3);
      expect(r.scCheck.boxesAccepted, 1);
      expect(r.term, 'indikasi');
      expect(r.limitations.join(' '), contains('diabaikan'));
    });
    test('probabilitas CNN tidak valid tidak dipakai', () {
      final r = evaluatePlantHealth([], {'Healthy': double.nan}, null, _now, plantCoverage: 0.5);
      expect(r.scCheck.cnnValid, isFalse);
      expect(r.term, 'belum dapat dipastikan');
    });
    test('waktu sensor lebih maju dari waktu pemindaian = tidak valid, tidak dipakai', () {
      final r = evaluatePlantHealth([_box('Blast', 0.92)], _cnn('Blast', 0.8), _sensor(age: const Duration(hours: -1), hist: _hist()), _now);
      expect(r.freshness, 'tidak_valid');
      expect(r.relevance.gate, 'R3');
      expect(r.riskScore, 2);
      expect(r.limitations.join(' '), contains('jam perangkat'));
    });
    test('tanaman padi dikenali dari kotak atau porsi warna tanaman', () {
      expect(evaluatePlantHealth([_box('Blast', 0.9)], null, null, _now).scCheck.plant, 'padi');
      expect(evaluatePlantHealth([], _cnn('Healthy', 0.9), null, _now, plantCoverage: 0.05).scCheck.plant, 'bukan_padi');
    });
  });

  group('format keluaran', () {
    test('status hasil: indikasi awal / perlu pemeriksaan lebih lanjut / belum meyakinkan / tidak ditemukan gejala', () {
      expect(phmStatusName(evaluatePlantHealth([_box('Blast', 0.92)], _cnn('Blast', 0.8), null, _now)), 'Indikasi awal');
      expect(phmStatusName(evaluatePlantHealth([_box('Blast', 0.5)], _cnn('Blast', 0.8), null, _now)), 'Perlu pemeriksaan lebih lanjut');
      expect(phmStatusName(evaluatePlantHealth([_box('Blast', 0.3)], null, null, _now)), 'Hasil belum meyakinkan');
      expect(phmStatusName(evaluatePlantHealth([], _cnn('Healthy', 0.9), null, _now, plantCoverage: 0.5)), 'Tidak ditemukan gejala');
    });
    test('gejala visual disusun dari kotak SC dan dicocokkan dengan basis pengetahuan', () {
      final r = evaluatePlantHealth([_box('Blast', 0.92), _box('Blast', 0.8, 0.6)], _cnn('Blast', 0.8), null, _now);
      expect(r.visual.boxes, 2);
      expect(r.visual.pattern, 'per_bercak');
      expect(r.visual.description, contains('2 bercak'));
      expect(r.visual.knowledge!.pathogen, 'Pyricularia oryzae');
      expect(r.visual.knowledge!.signs, isNotEmpty);
    });
    test('skor model ditampilkan sebagai skor, bukan peluang', () {
      final r = evaluatePlantHealth([_box('Blast', 0.92)], _cnn('Blast', 0.8), null, _now);
      expect(phmScoreText(r), contains('YOLO 92 %'));
      expect(phmScoreText(r), contains('CNN Blas 80 %'));
      expect(r.limitations.join(' '), contains('bukan peluang'));
    });
    test('interpretasi IoT: empat parameter selalu ditampilkan, faktor tak berkaitan diberi alasan', () {
      final r = evaluatePlantHealth([_box('Blast', 0.92)], _cnn('Blast', 0.8), _sensor(hist: _hist()), _now, crop: _inpari32(100));
      expect(r.envReadings.map((e) => e.key), ['temp', 'hum', 'soil', 'ph']);
      final hum = r.envReadings.firstWhere((e) => e.key == 'hum');
      expect(hum.used, isTrue);
      expect(hum.relation, 'mendukung');
      expect(hum.reading, contains('7 jam'));
      final ph = r.envReadings.firstWhere((e) => e.key == 'ph');
      expect(ph.used, isFalse);
      expect(ph.meaning, contains('tidak berkaitan'));
    });
    test('alasan diagnosis memisahkan bukti visual, faktor lingkungan pendukung, dan peran data IoT', () {
      final r = evaluatePlantHealth([_box('Blast', 0.92)], _cnn('Blast', 0.8), _sensor(hist: _hist()), _now, crop: _inpari32(100));
      final e = r.evidence.join(' | ');
      expect(e, contains('SC menandai 1 bercak'));
      expect(e, contains('kedua model sepakat'));
      expect(e, contains('mendukung perkembangan jamur blas'));
      expect(e, contains('bukan untuk menentukan nama penyakit'));
    });
    test('CNN penyakit tanpa kotak dan skor sedang: tidak dipaksakan menjadi diagnosis', () {
      final r = evaluatePlantHealth([], _cnn('Blight', 0.68), _sensor(hist: _hist()), _now, plantCoverage: 0.5);
      expect(r.term, 'belum dapat dipastikan');
      expect(r.label, isNull);
      expect(r.links, isEmpty);
      expect(r.evidence.join(' '), contains('belum cukup tinggi'));
    });
    test('saran disertai kode sumber basis pengetahuan', () {
      final r = evaluatePlantHealth([_box('Blast', 0.92)], _cnn('Blast', 0.8), null, _now, crop: _inpari32(40));
      final neck = r.actions.firstWhere((a) => a.text.contains('leher malai'));
      expect(neck.sources, containsAll(['S3', 'S4']));
    });
  });

  group('ringkasan riwayat 24 jam', () {
    test('summarize24 menghitung jam RH >= 90 % dan suhu rata-rata', () {
      final samples = <EnvSample>[
        for (var m = 0; m < 24 * 60; m += 10)
          EnvSample(_now.subtract(Duration(minutes: m)), temp: 26, hum: m < 7 * 60 ? 95 : 70, ph: 6.0 + (m % 3) * 0.1, soil: 80 + (m % 2)),
      ];
      final s = summarize24(samples, _now);
      expect(s.coverageHours, 24);
      expect(s.rhHours90, 7);
      expect(s.tempMean, closeTo(26, 1e-9));
      expect(s.enough, isTrue);
      expect(s.stuck, contains('temp')); // suhu persis sama selama 24 jam
      expect(s.stuck, isNot(contains('ph')));
    });
    test('nilai bulat yang berulang beberapa jam (tanah, pH) atau menit (udara) tidak dianggap macet', () {
      final samples = [
        for (var m = 0; m < 24 * 60; m++)
          EnvSample(_now.subtract(Duration(minutes: m)),
              temp: m < 60 ? 27.1 : 26.0, hum: m < 60 ? 80 : 75, ph: m < 12 * 60 ? 6.2 : 6.3, soil: m < 12 * 60 ? 78 : 79),
      ];
      expect(summarize24(samples, _now).stuck, isEmpty);
    });
    test('tanah dan pH yang sama persis seharian dianggap macet', () {
      final samples = [
        for (var m = 0; m < 24 * 60; m += 5) EnvSample(_now.subtract(Duration(minutes: m)), temp: 26 + (m % 3) * 0.1, ph: 7.0, soil: 60),
      ];
      expect(summarize24(samples, _now).stuck, {'ph', 'soil'});
    });
    test('nilai jenuh (RH/tanah 100 %) berulang tidak dianggap macet', () {
      final samples = [for (var m = 0; m < 30; m++) EnvSample(_now.subtract(Duration(minutes: m)), hum: 100, soil: 100)];
      expect(summarize24(samples, _now).stuck, isEmpty);
    });
  });
}
