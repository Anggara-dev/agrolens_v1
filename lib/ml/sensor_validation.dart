// Validasi sensor IoT terhadap hasil kamera. Dart murni (bisa diuji tanpa Flutter).
//
// Alur: kamera + Plant Health Model mendiagnosis dari GAMBAR (YOLO + MobileNetV3 yang dilatih dataset
// gambar). Sensor TIDAK mengubah diagnosis. Sensor dipakai sebagai validator:
//   1. Apakah kondisi lahan (suhu, kelembapan udara, tanah, pH) mendukung penyakit yang dideteksi kamera?
//   2. Bila daun tampak menguning: penyebab lingkungan apa yang paling mungkin?
//   3. Penyakit lain yang juga terdeteksi kamera (keyakinan lebih rendah) ikut divalidasi, sebagai
//      "kemungkinan penyakit lain". Diagnosis utama tetap pilihan Plant Health Model.
//
// Acuan:
// - Faktor suhu per penyakit dan ambang basah RH >= 90 %: model EPIRICE, Savary dkk. (2012),
//   Crop Protection 34:6-17 (tabel suhu dibaca dari paket R epirice).
// - Tanah kering mendukung blas; lahan tergenang terus mendukung hawar daun bakteri: PhilRice
//   (aturan yang sama dengan Plant Health Model).
// - Bercak cokelat terkait tanah kurang hara dan kekeringan: Barnwal dkk. (2013), Eur J Plant Pathol 136.
// - Tungro ditularkan wereng hijau: Azzam & Chancellor (2002), Plant Disease 86.
// - Suhu >= 35 C: cekaman panas (Satake & Yoshida 1978): gabah hampa saat berbunga, daun cepat menua.
// - Sawah asam tergenang: keracunan besi; tanah basa: kekurangan seng (IRRI, hara tanah sawah).
// - Kekurangan nitrogen dicek dengan Bagan Warna Daun (Leaf Color Chart, IRRI).
// Semua ambang ada di [SensorValidationConfig]: NILAI AWAL dari literatur, perlu dikalibrasi data lapangan.
import 'dart:math' as math;

import 'plant_health_model.dart' show kNamaPenyakit;

class SensorValidationConfig {
  final double rhWet; // % kelembapan udara: daun dianggap basah (EPIRICE)
  final double tempSupport; // faktor suhu EPIRICE minimal agar suhu "mendukung"
  final double heatC; // suhu cekaman panas
  final double soilDry, soilFlooded; // % kelembapan tanah
  final double phLow, phHigh; // rentang pH acuan SRS AgroLens
  final double phValidMin, phValidMax; // di luar ini bacaan pH dianggap tidak valid (probe tidak tertancap)
  final double minHours; // riwayat minimal (jam) untuk memakai rata-rata 24 jam
  final double maxGapHours; // jeda antar bacaan yang lebih panjang dari ini tidak dihitung
  final int yellowMin; // % piksel tanaman berwarna kuning (analisis warna) untuk dianggap menguning
  final int ripeDap; // HST: menguning wajar karena pemasakan
  final int youngDap; // HST: tanaman muda paling rentan tungro (faktor umur EPIRICE)
  final double altMin; // skor kamera minimal (0..1) agar penyakit lain ditampilkan sebagai kemungkinan
  final int altMax; // jumlah maksimal kemungkinan penyakit lain

  const SensorValidationConfig({
    this.rhWet = 90,
    this.tempSupport = 0.5,
    this.heatC = 35,
    this.soilDry = 40,
    this.soilFlooded = 85,
    this.phLow = 5.5,
    this.phHigh = 7.0,
    this.phValidMin = 3,
    this.phValidMax = 10,
    this.minHours = 12,
    this.maxGapHours = 0.5,
    this.yellowMin = 40,
    this.ripeDap = 90,
    this.youngDap = 45,
    this.altMin = 0.35,
    this.altMax = 2,
  });
}

/// Faktor suhu EPIRICE (suhu °C -> 0..1), interpolasi linear, 0 di luar tabel.
const Map<String, List<(double, double)>> kTempFactor = {
  'Blast': [(10, 0), (15, .5), (20, 1), (25, .6), (30, .2), (35, .05), (40, .01), (45, 0)],
  'Blight': [(16, 0), (19, .29), (22, .44), (25, .9), (28, .9), (31, 1), (34, .88), (37, .01), (40, 0)],
  'Brown Spot': [(15, 0), (20, .06), (25, 1), (30, .85), (35, .16), (40, 0)],
  'Tungro': [(9, 0), (10, .13), (13.11, .65), (16.22, .75), (19.33, .83), (22.44, .89), (25.56, .93), (28.67, .97), (31.78, 1), (34.89, .96), (38, .93), (40, 0)],
};

double tempFactor(String disease, double t) {
  final tab = kTempFactor[disease];
  if (tab == null || t < tab.first.$1 || t > tab.last.$1) return 0;
  for (var i = 1; i < tab.length; i++) {
    final (x0, y0) = tab[i - 1];
    final (x1, y1) = tab[i];
    if (t == x1) return y1;
    if (t < x1) return y0 + (y1 - y0) * (t - x0) / (x1 - x0);
  }
  return tab.last.$2;
}

/// Suhu optimum (faktor 1) per penyakit, untuk teks.
double optimumTemp(String disease) => kTempFactor[disease]!.reduce((a, b) => b.$2 > a.$2 ? b : a).$1;

class EnvReading {
  final DateTime time;
  final double? temp, hum;
  const EnvReading(this.time, this.temp, this.hum);
}

/// Data sensor saat scan + riwayat 24 jam. Nilai null = sensor tidak aktif.
class EnvSnapshot {
  final double? temp, hum, ph, soil;
  final DateTime time; // waktu bacaan terakhir
  final bool stale; // bukan data terkini (FR-32)
  final List<EnvReading> history;
  const EnvSnapshot({this.temp, this.hum, this.ph, this.soil, required this.time, this.stale = false, this.history = const []});
}

/// Ringkasan cuaca: rata-rata 24 jam bila riwayat cukup, selain itu bacaan saat ini.
class EnvSummary {
  final double? temp, hum, tempMax;
  final double hours, wetHours; // hours = 0 -> memakai bacaan saat ini
  const EnvSummary(this.temp, this.hum, this.tempMax, this.hours, this.wetHours);
  bool get daily => hours > 0;
}

EnvSummary summarizeEnv(EnvSnapshot e, [SensorValidationConfig cfg = const SensorValidationConfig()]) {
  final from = e.time.subtract(const Duration(hours: 24));
  final pts = e.history.where((r) => !r.time.isBefore(from) && !r.time.isAfter(e.time)).toList()..sort((a, b) => a.time.compareTo(b.time));
  var tw = 0.0, ts = 0.0, hw = 0.0, hs = 0.0, wet = 0.0;
  double? tmax = e.temp;
  for (var i = 0; i < pts.length; i++) {
    final end = i + 1 < pts.length ? pts[i + 1].time : e.time;
    var dt = end.difference(pts[i].time).inSeconds / 3600.0;
    if (dt > cfg.maxGapHours) dt = 0; // alat mati / tidak ada data: jangan diisi nilai lama
    final t = pts[i].temp, h = pts[i].hum;
    if (t != null) {
      ts += t * dt;
      tw += dt;
      tmax = tmax == null ? t : math.max(tmax, t);
    }
    if (h != null) {
      hs += h * dt;
      hw += dt;
      if (h >= cfg.rhWet) wet += dt;
    }
  }
  final hours = math.max(tw, hw);
  if (hours < cfg.minHours) return EnvSummary(e.temp, e.hum, e.temp, 0, 0);
  return EnvSummary(tw > 0 ? ts / tw : e.temp, hw > 0 ? hs / hw : e.hum, tmax, hours, wet);
}

enum CheckState { mendukung, tidakMendukung, normal, catatan, tidakAda }

class SensorCheck {
  final String sensor; // mis. "Suhu udara"
  final String value; // mis. "27,0 °C (rata-rata 24 jam)"
  final CheckState state;
  final String text; // penjelasan satu kalimat
  const SensorCheck(this.sensor, this.value, this.state, this.text);

  Map<String, dynamic> toJson() => {'s': sensor, 'v': value, 'k': state.name, 't': text};
  static SensorCheck? fromJson(Object? j) {
    if (j is! Map) return null;
    final k = CheckState.values.where((e) => e.name == j['k']).firstOrNull ?? CheckState.catatan;
    return SensorCheck('${j['s'] ?? ''}', '${j['v'] ?? ''}', k, '${j['t'] ?? ''}');
  }
}

/// Penyakit lain yang juga terdeteksi kamera, beserta hasil validasi sensornya.
class AltDiagnosis {
  final String label; // Blast | Blight | Brown Spot | Tungro
  final double score; // skor kamera 0..1 (YOLO untuk close-up, CNN untuk kanopi)
  final String verdict, headline, summary;
  const AltDiagnosis({required this.label, required this.score, required this.verdict, required this.headline, required this.summary});

  bool get supports => verdict == 'didukung';

  Map<String, dynamic> toJson() => {'l': label, 'sc': double.parse(score.toStringAsFixed(3)), 'v': verdict, 'h': headline, 's': summary};

  static AltDiagnosis? fromJson(Object? j) {
    if (j is! Map || j['l'] == null) return null;
    return AltDiagnosis(
      label: '${j['l']}',
      score: (j['sc'] as num?)?.toDouble() ?? 0,
      verdict: '${j['v'] ?? 'tidak_dicek'}',
      headline: '${j['h'] ?? ''}',
      summary: '${j['s'] ?? ''}',
    );
  }
}

class SensorValidation {
  /// didukung | sebagian | tidak_didukung | tidak_dicek | sesuai | waspada
  final String verdict;
  final String headline;
  final String summary;
  final List<SensorCheck> checks;
  final bool yellowing;
  final int yellowPct;
  final List<String> causes; // kemungkinan penyebab daun menguning
  final List<String> actions; // saran tindakan dari data sensor
  final List<AltDiagnosis> others; // kemungkinan penyakit lain dari kamera, urut skor tertinggi
  const SensorValidation({
    required this.verdict,
    required this.headline,
    required this.summary,
    this.checks = const [],
    this.yellowing = false,
    this.yellowPct = 0,
    this.causes = const [],
    this.actions = const [],
    this.others = const [],
  });

  SensorValidation withOthers(List<AltDiagnosis> o) => SensorValidation(
        verdict: verdict,
        headline: headline,
        summary: summary,
        checks: checks,
        yellowing: yellowing,
        yellowPct: yellowPct,
        causes: causes,
        actions: actions,
        others: o,
      );

  /// true = sensor menguatkan hasil kamera.
  bool get supports => verdict == 'didukung' || verdict == 'sesuai';

  Map<String, dynamic> toJson() => {
        'v': verdict,
        'h': headline,
        's': summary,
        'c': [for (final c in checks) c.toJson()],
        if (yellowing) 'y': yellowPct,
        if (causes.isNotEmpty) 'p': causes,
        if (actions.isNotEmpty) 'a': actions,
        if (others.isNotEmpty) 'o': [for (final o in others) o.toJson()],
      };

  static SensorValidation? fromJson(Object? j) {
    if (j is! Map) return null;
    List<String> strs(Object? o) => o is List ? [for (final e in o) '$e'] : const [];
    return SensorValidation(
      verdict: '${j['v'] ?? 'tidak_dicek'}',
      headline: '${j['h'] ?? ''}',
      summary: '${j['s'] ?? ''}',
      checks: [for (final c in (j['c'] is List ? j['c'] as List : const [])) ?SensorCheck.fromJson(c)],
      yellowing: j['y'] != null,
      yellowPct: (j['y'] as num?)?.toInt() ?? 0,
      causes: strs(j['p']),
      actions: strs(j['a']),
      others: [for (final o in (j['o'] is List ? j['o'] as List : const [])) ?AltDiagnosis.fromJson(o)],
    );
  }
}

String _n(double v, [int d = 1]) => v.toStringAsFixed(d).replaceAll('.', ',');
String _list(List<String> xs) => xs.length <= 1 ? xs.join() : '${xs.sublist(0, xs.length - 1).join(', ')} dan ${xs.last}';

/// Validasi hasil kamera dengan data sensor.
/// [label] / [status] = keluaran Plant Health Model, [yellowPct] = % piksel tanaman berwarna kuning
/// (analisis warna), [dap] = umur tanaman (HST) dari Data Lahan, null bila tanggal tanam belum diisi.
SensorValidation validateWithSensors({
  required String? label,
  required String status,
  required int yellowPct,
  required EnvSnapshot? env,
  int? dap,
  SensorValidationConfig cfg = const SensorValidationConfig(),
}) {
  final yellowing = yellowPct >= cfg.yellowMin || label == 'Tungro';
  final s = env == null ? null : summarizeEnv(env, cfg);
  final ph = env?.ph, soil = env?.soil;
  final phValid = ph != null && ph >= cfg.phValidMin && ph <= cfg.phValidMax;
  final phOut = phValid && (ph < cfg.phLow || ph > cfg.phHigh);
  final src = s == null ? '' : (s.daily ? 'rata-rata 24 jam' : 'saat scan');

  final checks = <SensorCheck>[];
  final actions = <String>[];
  String verdict, headline, summary;

  SensorCheck tempCheck(String d) {
    final t = s?.temp;
    final name = kNamaPenyakit[d] ?? d;
    if (t == null) return const SensorCheck('Suhu udara', 'tidak tersedia', CheckState.tidakAda, 'Sensor suhu tidak aktif.');
    final f = tempFactor(d, t);
    final ok = f >= cfg.tempSupport;
    return SensorCheck(
      'Suhu udara',
      '${_n(t)} °C ($src)',
      ok ? CheckState.mendukung : CheckState.tidakMendukung,
      ok
          ? 'Suhu sesuai untuk $name (faktor suhu ${_n(f, 2)}; optimum ±${_n(optimumTemp(d), 0)} °C).'
          : 'Suhu kurang sesuai untuk $name (faktor suhu ${_n(f, 2)}; optimum ±${_n(optimumTemp(d), 0)} °C).',
    );
  }

  SensorCheck humCheck() {
    final h = s?.hum;
    if (h == null) return const SensorCheck('Kelembapan udara', 'tidak tersedia', CheckState.tidakAda, 'Sensor kelembapan udara tidak aktif.');
    final wet = h >= cfg.rhWet;
    final hours = s!.daily ? ', ${_n(s.wetHours)} jam ≥ ${_n(cfg.rhWet, 0)} %' : '';
    return SensorCheck(
      'Kelembapan udara',
      '${_n(h, 0)} % ($src$hours)',
      wet ? CheckState.mendukung : CheckState.tidakMendukung,
      wet
          ? 'Udara sangat lembap (≥ ${_n(cfg.rhWet, 0)} %): daun lama basah, jamur dan bakteri mudah menginfeksi.'
          : 'Kelembapan di bawah ${_n(cfg.rhWet, 0)} %: daun jarang basah, kurang mendukung infeksi.',
    );
  }

  SensorCheck? phCheck({required bool brownSpot}) {
    if (ph == null) return null;
    if (!phValid) {
      return SensorCheck('pH tanah', _n(ph), CheckState.tidakAda, 'Bacaan pH tidak valid; pastikan probe tertancap di tanah lembap.');
    }
    if (!phOut) return SensorCheck('pH tanah', _n(ph), CheckState.normal, 'pH dalam rentang acuan ${_n(cfg.phLow)}–${_n(cfg.phHigh)}.');
    return SensorCheck(
      'pH tanah',
      _n(ph),
      brownSpot ? CheckState.mendukung : CheckState.catatan,
      brownSpot
          ? 'pH di luar ${_n(cfg.phLow)}–${_n(cfg.phHigh)}: hara sulit diserap, tanah kurang hara mendukung bercak cokelat.'
          : 'pH di luar rentang acuan ${_n(cfg.phLow)}–${_n(cfg.phHigh)}.',
    );
  }

  final name = label == null ? null : (kNamaPenyakit[label] ?? label);
  if (label == null || status == 'tidak_pasti') {
    verdict = 'tidak_dicek';
    headline = 'Belum divalidasi sensor';
    summary = 'Hasil kamera belum pasti, jadi belum bisa dicocokkan dengan data sensor.';
  } else if (env == null) {
    verdict = 'tidak_dicek';
    headline = 'Sensor tidak tersedia';
    summary = 'Data sensor IoT tidak ada, jadi hasil hanya berdasarkan kamera.';
  } else if (label == 'Tungro') {
    verdict = 'tidak_dicek';
    headline = 'Sensor tidak dapat memastikan tungro';
    summary = 'Tungro disebabkan virus yang ditularkan wereng hijau. Suhu, kelembapan, dan tanah tidak menentukannya, '
        'jadi pastikan dengan memeriksa keberadaan wereng hijau.';
    checks.add(tempCheck('Tungro'));
    if (dap != null && dap <= cfg.youngDap) {
      checks.add(SensorCheck('Umur tanaman', '$dap HST', CheckState.catatan, 'Tanaman muda (≤ ${cfg.youngDap} HST) paling rentan tungro.'));
    }
    actions.add('Periksa wereng hijau di sekitar rumpun bergejala.');
  } else if (label == 'Healthy') {
    final hc = humCheck();
    checks.add(hc);
    final t = s!.temp;
    if (t != null) checks.add(SensorCheck('Suhu udara', '${_n(t)} °C ($src)', CheckState.normal, 'Dipakai untuk menilai penyakit yang cocok dengan suhu ini.'));
    final p = phCheck(brownSpot: false);
    if (p != null) checks.add(p);
    if (s.hum == null) {
      verdict = 'tidak_dicek';
      headline = 'Belum divalidasi sensor';
      summary = 'Sensor kelembapan udara tidak aktif.';
    } else if (hc.state == CheckState.mendukung && t != null) {
      final risky = [for (final d in kTempFactor.keys) if (d != 'Tungro' && tempFactor(d, t) >= cfg.tempSupport) kNamaPenyakit[d]!];
      if (risky.isEmpty) {
        verdict = 'sesuai';
        headline = 'Sesuai data sensor';
        summary = 'Udara lembap, tetapi suhu ${_n(t)} °C kurang sesuai untuk penyakit utama padi.';
      } else {
        verdict = 'waspada';
        headline = 'Sehat, tetapi cuaca mendukung penyakit';
        summary = 'Udara sangat lembap dan suhu ${_n(t)} °C cocok untuk ${_list(risky)}. '
            'Gejala biasanya baru terlihat 5–6 hari setelah infeksi.';
        actions.add('Periksa ulang tanaman dengan Scan 3–5 hari lagi selama cuaca lembap.');
      }
    } else {
      verdict = 'sesuai';
      headline = 'Sesuai data sensor';
      summary = 'Kondisi lahan tidak mendukung penyakit, sesuai hasil kamera yang menunjukkan tanaman sehat.';
    }
  } else {
    final tc = tempCheck(label), hc = humCheck();
    checks
      ..add(tc)
      ..add(hc);
    if (soil != null) {
      final dry = soil < cfg.soilDry, flooded = soil >= cfg.soilFlooded;
      final (state, text) = switch (label) {
        'Blast' when dry => (CheckState.mendukung, 'Tanah kering mendukung penyakit blas.'),
        'Brown Spot' when dry => (CheckState.mendukung, 'Tanah kering: tanaman yang kekurangan air lebih rentan bercak cokelat.'),
        'Blight' when flooded => (CheckState.mendukung, 'Lahan tergenang terus-menerus mendukung hawar daun bakteri.'),
        _ => (CheckState.normal, 'Kelembapan tanah tidak menjadi faktor pendukung $name.'),
      };
      checks.add(SensorCheck('Kelembapan tanah', '${_n(soil, 0)} %', state, text));
      if (state == CheckState.mendukung) {
        actions.add(label == 'Blight' ? 'Kurangi genangan (±2–3 cm) dan perbaiki saluran pembuangan air.' : 'Airi lahan sampai tergenang dangkal (±3–5 cm).');
      }
    }
    final p = phCheck(brownSpot: label == 'Brown Spot');
    if (p != null) checks.add(p);
    final hasMain = tc.state != CheckState.tidakAda || hc.state != CheckState.tidakAda;
    final sup = checks.where((c) => c.state == CheckState.mendukung).length;
    if (!hasMain) {
      verdict = 'tidak_dicek';
      headline = 'Belum divalidasi sensor';
      summary = 'Sensor suhu dan kelembapan udara tidak aktif.';
    } else if (sup >= 2) {
      verdict = 'didukung';
      headline = 'Didukung sensor';
      summary = 'Kondisi lahan mendukung $name, sesuai hasil kamera.';
    } else if (sup == 1) {
      verdict = 'sebagian';
      headline = 'Sebagian didukung sensor';
      summary = 'Sebagian kondisi lahan mendukung $name.';
    } else {
      verdict = 'tidak_didukung';
      headline = 'Tidak didukung sensor';
      summary = 'Kondisi lahan saat ini kurang mendukung $name. Gejala bisa berasal dari infeksi beberapa hari '
          'sebelumnya; pastikan dengan memeriksa daun lain atau bertanya ke penyuluh.';
    }
    if (hc.state == CheckState.mendukung) actions.add('Periksa rumpun di sekitarnya selama cuaca lembap; penyakit mudah menyebar.');
  }
  if (env != null && env.stale && verdict != 'tidak_dicek') summary = '$summary Data sensor bukan data terkini.';

  // ---- daun menguning: cari penyebab lingkungan
  final causes = <String>[];
  if (yellowing) {
    var found = false;
    if (label == 'Tungro') {
      causes.add('Virus tungro (terdeteksi kamera) membuat daun kuning-oranye.');
      found = true;
    }
    if (dap != null && dap >= cfg.ripeDap) {
      causes.add('Umur $dap HST: daun menguning wajar karena fase pemasakan.');
      found = true;
    }
    final tmax = s?.tempMax;
    if (tmax != null && tmax >= cfg.heatC) {
      causes.add('Suhu tinggi ${_n(tmax)} °C (≥ ${_n(cfg.heatC, 0)} °C): cekaman panas mempercepat daun menua; '
          'saat berbunga dapat membuat gabah hampa.');
      actions.add('Jaga lahan tetap tergenang dangkal agar tanaman tidak kekurangan air saat cuaca panas.');
      found = true;
    }
    if (soil != null && soil < cfg.soilDry) {
      causes.add('Tanah kering (${_n(soil, 0)} %): kekurangan air membuat daun menguning dan menggulung.');
      actions.add('Airi lahan sampai tergenang dangkal (±3–5 cm).');
      found = true;
    }
    if (phValid && ph < cfg.phLow) {
      causes.add('pH rendah (${_n(ph)}): pada sawah tergenang yang asam, keracunan besi membuat daun kuning-oranye hingga cokelat.');
      actions.add('Perbaiki drainase dan konsultasikan pengapuran dengan penyuluh.');
      found = true;
    } else if (phValid && ph > cfg.phHigh) {
      causes.add('pH tinggi (${_n(ph)}): seng (Zn) sulit diserap; kekurangan seng membuat daun pucat dengan bercak cokelat.');
      actions.add('Konsultasikan pemupukan seng (ZnSO₄) dengan penyuluh.');
      found = true;
    }
    if (!found) {
      causes.add('Sensor tidak menemukan penyebab lingkungan. Kemungkinan kekurangan nitrogen.');
      actions.add('Bandingkan warna daun dengan Bagan Warna Daun (BWD); bila lebih pucat dari batas, tambahkan pupuk N sesuai anjuran.');
    }
    if (dap == null) causes.add('Isi tanggal tanam di Data Lahan agar daun menguning karena pemasakan bisa dibedakan.');
  }

  return SensorValidation(
    verdict: verdict,
    headline: headline,
    summary: summary,
    checks: checks,
    yellowing: yellowing,
    yellowPct: yellowPct,
    causes: causes,
    actions: [...{...actions}],
  );
}

/// Saran tindakan gabungan: dari Plant Health Model (penyakit), lalu dari sensor. Tanpa duplikat.
List<String> combinedAdvice(List<String> fromModel, SensorValidation? v) => [...{...fromModel, ...?v?.actions}];

/// Penyakit lain dari bukti kamera per kelas ([evidence] = PlantHealthResult.fused): selain diagnosis utama
/// dan selain Healthy, skor >= [SensorValidationConfig.altMin], urut skor tertinggi, maks. altMax.
/// Hasil tidak pasti (label null) tidak diberi kemungkinan lain.
List<(String, double)> otherCandidates(String? label, Map<String, double> evidence,
    [SensorValidationConfig cfg = const SensorValidationConfig()]) {
  if (label == null) return const [];
  final out = [
    for (final e in evidence.entries)
      if (e.key != label && e.key != 'Healthy' && kTempFactor.containsKey(e.key) && e.value >= cfg.altMin) (e.key, e.value),
  ]..sort((a, b) => b.$2.compareTo(a.$2));
  return out.take(cfg.altMax).toList();
}

/// Validasi diagnosis utama + kemungkinan penyakit lain yang juga terdeteksi kamera.
/// Saran tindakan tetap hanya untuk diagnosis utama; penyakit lain hanya diberi hasil validasi.
SensorValidation validateWithAlternatives({
  required String? label,
  required String status,
  required int yellowPct,
  required EnvSnapshot? env,
  required Map<String, double> evidence,
  int? dap,
  SensorValidationConfig cfg = const SensorValidationConfig(),
}) {
  final main = validateWithSensors(label: label, status: status, yellowPct: yellowPct, env: env, dap: dap, cfg: cfg);
  final others = [
    for (final (l, sc) in otherCandidates(label, evidence, cfg))
      () {
        final v = validateWithSensors(label: l, status: 'terindikasi', yellowPct: 0, env: env, dap: dap, cfg: cfg);
        return AltDiagnosis(label: l, score: sc, verdict: v.verdict, headline: v.headline, summary: v.summary);
      }(),
  ];
  return others.isEmpty ? main : main.withOthers(others);
}
