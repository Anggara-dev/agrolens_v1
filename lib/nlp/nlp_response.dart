// Natural Language Generation Ask AgroLens: menyusun jawaban dari intent + entitas (NLU) dan fakta
// nyata (hasil scan, sensor IoT, riwayat). Pengetahuan penyakit dibaca dari assets/nlp/nlp_knowledge.json
// (sumber: PhilRice & Pacific Pests/IRRI). Kembaran Generator di nlp_reference.py.
import 'nlp_context.dart';
import 'nlp_engine.dart';

const List<String> _paramOrder = ['temp', 'ph', 'soil', 'hum'];
const List<String> _mon = ['Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun', 'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des'];
const Map<String, String> _labels = {
  'temp': 'suhu udara', 'ph': 'pH tanah', 'soil': 'kelembapan tanah', 'hum': 'kelembapan udara',
};
const String kNlpDisclaimer =
    'Informasi ini bersifat pendukung, bukan pengganti pemeriksaan penyuluh atau ahli pertanian.';

String _two(int n) => n.toString().padLeft(2, '0');
String _fixed1(double v) => v.toStringAsFixed(1).replaceAll('.', ',');
String _bullets(List<String> items) => items.map((s) => '• $s').join('\n');

String fmtWhen(DateTime t, DateTime now) {
  final hm = '${_two(t.hour)}.${_two(t.minute)}';
  bool same(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;
  if (same(t, now)) return 'hari ini $hm';
  if (same(t, DateTime(now.year, now.month, now.day - 1))) return 'kemarin $hm';
  return '${t.day} ${_mon[t.month - 1]} ${t.year} $hm';
}

String fmtSensorValue(SensorParamFact p, bool metric) {
  final v = p.value;
  if (p.key == 'temp') return metric ? '${v.round()} °C' : '${(v * 9 / 5 + 32).round()} °F';
  if (p.key == 'ph') return _fixed1(v);
  return '${v.round()} %';
}

class NlpResponder {
  final Map<String, dynamic> kb;
  final Map<String, String> contoh;

  NlpResponder(Map<String, dynamic> knowledge, Map<String, dynamic> corpus)
      : kb = knowledge,
        contoh = ((corpus['contoh'] as Map?) ?? const {}).cast<String, String>();

  Map<String, dynamic> _d(String d) => ((kb['penyakit'] as Map)[d] as Map).cast<String, dynamic>();
  Map<String, dynamic> get _umum => (kb['umum'] as Map).cast<String, dynamic>();
  List<String> _list(Object? v) => (v as List).cast<String>();

  String name(String d) => (kb['penyakit'] as Map).containsKey(d) ? _d(d)['nama'] as String : d;
  String _lower(String d) => name(d).toLowerCase();

  String namesList() {
    final n = [for (final d in kNlpDiseases) name(d)];
    return '${n.sublist(0, n.length - 1).join(', ')}, dan ${n.last}';
  }

  SensorParamFact? _sensor(NlpContext c, String key) {
    for (final p in c.sensor.params) {
      if (p.key == key) return p;
    }
    return null;
  }

  String _statusOf(SensorParamFact p) => p.value < p.lo ? 'rendah' : (p.value > p.hi ? 'tinggi' : 'ideal');

  String? _scanDisease(NlpContext c) {
    final s = c.scan;
    if (s.available && kNlpDiseases.contains(s.label) && (s.status == 'terindikasi' || s.status == 'waspada')) {
      return s.label;
    }
    return null;
  }

  String _when(NlpContext c) => c.scan.time == null ? 'terbaru' : fmtWhen(c.scan.time!, c.now);

  String _freshNote(NlpContext c) {
    final when = c.sensor.time == null ? '-' : fmtWhen(c.sensor.time!, c.now);
    return c.sensor.fresh
        ? 'Data sensor terbaru ($when).'
        : 'Data sensor terakhir ($when) belum diperbarui, jadi nilainya mungkin sudah berubah.';
  }

  /// Faktor lingkungan pendukung penyakit [d] yang terpenuhi oleh data sensor saat ini.
  List<String> metFactors(NlpContext c, String d) {
    final met = <String>[];
    for (final raw in (_d(d)['faktor_sensor'] as List)) {
      final f = (raw as Map).cast<String, dynamic>();
      final p = _sensor(c, f['param'] as String);
      if (p == null) continue;
      var ok = true;
      if (f.containsKey('min') && p.value < (f['min'] as num)) ok = false;
      if (f.containsKey('max') && p.value > (f['max'] as num)) ok = false;
      if (ok) met.add('${f['teks']} (${fmtSensorValue(p, c.sensor.metric)})');
    }
    return met;
  }

  (List<String>, String?) _resolveDiseases(NluResult n, NlpContext c) {
    if (n.diseases.isNotEmpty) return (n.diseases, n.diseaseSource);
    final sd = _scanDisease(c);
    if (sd != null && NlpConfig.diseaseIntents.contains(n.intent)) return ([sd], 'hasil_scan');
    return (const <String>[], null);
  }

  // ------------------------------------------------------------------
  String generate(NluResult n, NlpContext c) => switch (n.intent) {
        'sapaan' => _sapaan(c),
        'terima_kasih' => _terimaKasih(c),
        'bantuan' => _bantuan(),
        'kondisi_tanaman' => _kondisi(n, c),
        'info_penyakit' => _infoPenyakit(n, c),
        'penanganan' => _penanganan(n, c),
        'pencegahan' => _pencegahan(n, c),
        'pemupukan' => _pemupukan(n, c),
        'lingkungan' => _lingkungan(n, c),
        'pengairan' => _pengairan(n, c),
        'panen' => _panen(c),
        'keyakinan' => _keyakinan(c),
        'riwayat' => _riwayat(n, c),
        'risiko' => _risiko(n, c),
        _ => _fallback(n),
      };

  String _fallback(NluResult n) {
    final out = ['Maaf, saya belum memahami pertanyaan itu.'];
    final sug = [
      for (final i in n.ranking.take(2))
        if ((n.probs[i] ?? 0.0) >= 0.15 && contoh.containsKey(i)) i,
    ];
    if (sug.isNotEmpty && n.coverage > 0) {
      out.add('Mungkin maksud Anda:\n${_bullets([for (final i in sug) '"${contoh[i]}"'])}');
    }
    out.add('Saya dapat menjawab seputar hasil scan, penyakit padi, data sensor, pengairan, pemupukan, waktu panen, dan riwayat pemeriksaan.');
    return out.join('\n');
  }

  String _sapaan(NlpContext c) {
    var out = 'Halo! Saya Ask AgroLens, asisten untuk memahami hasil scan dan kondisi lahan Anda.';
    if (c.scan.available) out += ' Scan terakhir (${_when(c)}): ${c.scan.title}.';
    return '$out Silakan tanyakan kondisi padi, penyakit, data sensor, pengairan, atau waktu panen.';
  }

  String _terimaKasih(NlpContext c) {
    final sd = _scanDisease(c);
    if (sd != null) return 'Sama-sama! Lakukan scan ulang 2–3 hari lagi untuk memantau perkembangan ${_lower(sd)}.';
    return 'Sama-sama! Lakukan scan rutin agar perubahan kondisi padi cepat terpantau.';
  }

  String _bantuan() => 'Saya dapat membantu menjelaskan:\n${_bullets([
            'Hasil scan, misalnya "bagaimana kondisi padi saya?"',
            'Penyakit ${namesList()}, misalnya "apa gejala blas?"',
            'Penanganan dan pencegahan, misalnya "cara mengatasi tungro?"',
            'Data sensor, misalnya "berapa pH tanah?"',
            'Pengairan, pemupukan, waktu panen, dan riwayat scan.',
          ])}\nJawaban disusun dari hasil scan, data sensor, dan riwayat Anda sebagai informasi pendukung.';

  String _kondisi(NluResult n, NlpContext c) {
    final s = c.scan;
    if (!s.available) {
      return 'Belum ada hasil scan yang bisa saya jelaskan. Buka menu Scan dan arahkan kamera ke daun padi; '
          'hasilnya tersimpan otomatis ke Riwayat dan dapat saya bahas di sini.';
    }
    final out = ['Hasil scan ${_when(c)}: ${s.title}.'];
    final st = s.status;
    if (st == null) {
      out.add('Skor kesehatan ${s.health}% dari analisis warna (mode simulasi, tanpa model AI).');
    } else if (st == 'terindikasi') {
      final lv = s.level != null ? ' dengan keyakinan ${s.level}' : '';
      out.add('Model mendeteksi gejala ${_lower(s.label!)}$lv (skor kesehatan ${s.health}%).');
    } else if (st == 'sehat') {
      out.add('Tidak terdeteksi gejala penyakit; daun tampak sehat (skor kesehatan ${s.health}%).');
    } else if (st == 'waspada') {
      out.add(s.label != null && s.label != 'Healthy'
          ? 'Hasilnya masih berupa dugaan ${_lower(s.label!)}; pastikan dengan memeriksa daun dan rumpun lain (skor kesehatan ${s.health}%).'
          : 'Sebagian besar daun tampak sehat, tetapi ada area dengan gejala penyakit (skor kesehatan ${s.health}%).');
    } else {
      out.add('Model belum yakin dengan objek di kamera, jadi hasilnya belum dapat dipastikan.');
    }
    if (s.detections > 0 && s.topConf != null) {
      out.add('Area terdeteksi: ${s.detections} (keyakinan tertinggi ${(s.topConf! * 100).round()}%).');
    }
    out.add('Perkiraan fase: ${s.phase.toLowerCase()} (warna kuning ±${s.maturity}%).');
    if (n.stems.contains('kuning') &&
        (s.label == 'Tungro' || s.label == 'Blight') &&
        (st == 'terindikasi' || st == 'waspada')) {
      out.add('Daun menguning juga merupakan gejala ${_lower(s.label!)}, jadi warna kuning belum tentu tanda padi matang.');
    }
    if (s.note.isNotEmpty) {
      final note = s.note.trim();
      out.add('Catatan: $note${note.endsWith('.') ? '' : '.'}');
    }
    if (s.advice != null && s.advice!.isNotEmpty) out.add('Saran: ${s.advice}');
    out.add(kNlpDisclaimer);
    return out.join('\n');
  }

  String _infoPenyakit(NluResult n, NlpContext c) {
    final (ds, src) = _resolveDiseases(n, c);
    if (ds.isEmpty) {
      return 'AgroLens saat ini mengenali 4 penyakit padi: ${namesList()}. '
          'Sebutkan salah satunya, misalnya "apa gejala blas?"';
    }
    final aspects = n.entities.aspects.isNotEmpty ? n.entities.aspects : const ['penyebab', 'gejala'];
    final out = <String>[];
    if (src == 'hasil_scan') out.add('Berdasarkan scan terakhir (${c.scan.title}):');
    for (final d in ds.take(2)) {
      final k = _d(d);
      out.add('${k['nama']} disebabkan oleh ${k['patogen']}.');
      if (aspects.contains('gejala')) out.add('Gejala:\n${_bullets(_list(k['gejala']))}');
      if (aspects.contains('penyebab')) out.add('Kondisi yang mendukung:\n${_bullets(_list(k['kondisi']))}');
      if (aspects.contains('penyebaran')) out.add('Penyebaran: ${k['penyebaran']}');
    }
    out.add('Sumber: PhilRice dan Pacific Pests (IRRI).');
    return out.join('\n');
  }

  String _penanganan(NluResult n, NlpContext c) {
    final (ds, src) = _resolveDiseases(n, c);
    final s = c.scan;
    if (ds.isEmpty) {
      if (s.available && s.status == 'sehat') {
        return 'Scan terakhir tidak menunjukkan gejala penyakit, jadi belum perlu tindakan pengendalian. Langkah pencegahan umum:\n'
            '${_bullets(_list(_umum['pencegahan']))}';
      }
      if (s.available && s.status == 'tidak_pasti') {
        return 'Hasil scan terakhir belum dapat dipastikan. Lakukan scan ulang lebih dekat ke daun dengan cahaya cukup '
            'sebelum menentukan tindakan pengendalian.';
      }
      return 'Penyakit apa yang ingin ditangani? AgroLens mengenali ${namesList()}.';
    }
    final out = <String>[];
    if (src == 'hasil_scan') out.add('Berdasarkan scan terakhir (${s.title}):');
    for (final d in ds.take(2)) {
      final k = _d(d);
      out.add('Penanganan ${(k['nama'] as String).toLowerCase()}:\n${_bullets(_list(k['pengendalian']))}');
      final met = metFactors(c, d);
      if (met.isNotEmpty) out.add('Data sensor saat ini yang mendukung penyakit ini: ${met.join('; ')}.');
    }
    out.add(kNlpDisclaimer);
    return out.join('\n');
  }

  String _pencegahan(NluResult n, NlpContext c) {
    final (ds, _) = _resolveDiseases(n, c);
    if (ds.isEmpty) return 'Langkah pencegahan umum penyakit padi:\n${_bullets(_list(_umum['pencegahan']))}';
    return [
      for (final d in ds.take(2))
        'Pencegahan ${(_d(d)['nama'] as String).toLowerCase()}:\n${_bullets(_list(_d(d)['pencegahan']))}',
    ].join('\n');
  }

  String _pemupukan(NluResult n, NlpContext c) {
    final (ds, _) = _resolveDiseases(n, c);
    final out = <String>[];
    if (ds.isNotEmpty) {
      for (final d in ds.take(2)) {
        out.add('Terkait ${(_d(d)['nama'] as String).toLowerCase()}:\n${_bullets(_list(_d(d)['pemupukan']))}');
      }
    } else {
      out.add('Panduan umum pemupukan:\n${_bullets(_list(_umum['pemupukan']))}');
    }
    final ph = _sensor(c, 'ph');
    if (ph == null) {
      out.add('Data pH tanah tidak tersedia, jadi kebutuhan pengapuran belum bisa dinilai.');
    } else {
      final v = _fixed1(ph.value);
      final st = _statusOf(ph);
      if (st == 'rendah') {
        out.add('pH tanah saat ini $v (di bawah ideal ${ph.ideal}). ${_umum['ph_asam']}');
      } else if (st == 'tinggi') {
        out.add('pH tanah saat ini $v (di atas ideal ${ph.ideal}). ${_umum['ph_basa']}');
      } else {
        out.add('pH tanah saat ini $v, masih dalam rentang ideal ${ph.ideal}.');
      }
    }
    out.add('Dosis pasti bergantung pada uji tanah dan varietas; konsultasikan dengan penyuluh.');
    return out.join('\n');
  }

  String? _envRec(String k, String st) {
    if (st == 'ideal') return null;
    switch (k) {
      case 'ph':
        return (st == 'rendah' ? _umum['ph_asam'] : _umum['ph_basa']) as String;
      case 'soil':
        return st == 'rendah' ? 'Tanah mulai kering; pertimbangkan menambah pengairan.' : 'Tanah sangat basah; periksa saluran drainase.';
      case 'temp':
        return st == 'tinggi' ? 'Suhu di atas ideal; pastikan tanaman tidak kekurangan air.' : 'Suhu di bawah ideal; pantau pertumbuhan tanaman.';
      case 'hum':
        return st == 'tinggi'
            ? 'Kelembapan udara tinggi dapat mendukung penyakit jamur; lakukan scan rutin.'
            : 'Kelembapan udara rendah; pantau kecukupan air.';
    }
    return null;
  }

  String _lingkungan(NluResult n, NlpContext c) {
    if (c.sensor.params.isEmpty) {
      return 'Data sensor belum tersedia. Pastikan perangkat IoT aktif dan terhubung, lalu coba lagi. '
          'Tanpa data sensor, penilaian hanya berdasarkan hasil scan.';
    }
    final req = <String>[];
    for (final p in n.params) {
      for (final k in (p == 'lembap' ? const ['soil', 'hum'] : [p])) {
        if (!req.contains(k)) req.add(k);
      }
    }
    final keys = [for (final k in _paramOrder) if (req.isEmpty || req.contains(k)) k];
    final out = [_freshNote(c)];
    final lines = <String>[], recs = <String>[], missing = <String>[];
    for (final k in keys) {
      final p = _sensor(c, k);
      if (p == null) {
        if (req.isNotEmpty) missing.add(k);
        continue;
      }
      final st = _statusOf(p);
      final val = fmtSensorValue(p, c.sensor.metric);
      lines.add(st == 'ideal'
          ? '${p.label}: $val (ideal)'
          : '${p.label}: $val (${st == 'rendah' ? 'di bawah' : 'di atas'} ideal ${p.ideal})');
      final rec = _envRec(k, st);
      if (rec != null) recs.add(rec);
    }
    if (lines.isNotEmpty) out.add(_bullets(lines));
    for (final k in missing) {
      out.add('Sensor ${_labels[k]} tidak aktif atau belum mengirim data.');
    }
    if (lines.isNotEmpty) {
      out.add(recs.isNotEmpty ? recs.join(' ') : 'Semua parameter yang ditanyakan berada dalam batas ideal.');
    }
    return out.join('\n');
  }

  String _pengairan(NluResult n, NlpContext c) {
    final s = c.scan;
    final soil = _sensor(c, 'soil');
    final out = <String>[];
    String? st;
    if (soil == null) {
      out.add('Sensor kelembapan tanah tidak tersedia, jadi saran berikut belum memakai data lapangan.');
    } else {
      st = _statusOf(soil);
      out.add('Kelembapan tanah saat ini ${fmtSensorValue(soil, true)} (ideal ${soil.ideal}). ${_freshNote(c)}');
    }
    if (s.available && s.maturity >= 85) {
      out.add('Padi mendekati panen: hentikan pengairan menjelang panen agar gabah kering merata.');
    } else if (st == 'rendah') {
      out.add('Tanah mulai kering: tambah pengairan hingga genangan dangkal (±3–5 cm).');
    } else if (st == 'tinggi') {
      out.add('Tanah sangat basah: kurangi genangan dan perbaiki saluran drainase.');
    } else {
      out.add('Jaga genangan dangkal (±3–5 cm) sesuai fase tanaman.');
    }
    final sd = _scanDisease(c);
    final ds = n.diseases.isNotEmpty ? n.diseases : (sd != null ? [sd] : const <String>[]);
    if (ds.contains('Blight')) {
      out.add('Karena terkait hawar daun bakteri, hindari genangan terus-menerus; pertahankan air sekitar 2–3 cm.');
    }
    if (ds.contains('Blast')) out.add('Karena terkait blas, jangan biarkan tanah kekeringan.');
    return out.join('\n');
  }

  String _panen(NlpContext c) {
    final s = c.scan;
    final hst = c.daysSincePlanting;
    const noDate = 'Tanggal tanam belum diisi, jadi umur tanaman belum diketahui. Isi di Akun → Data Lahan.';
    if (!s.available) {
      return '${hst == null ? noDate : 'Umur tanaman ±$hst hari setelah tanam (dari tanggal tanam di Akun).'} '
          'Lakukan scan agar fase dan kematangan bulir dapat diperkirakan.';
    }
    final out = [
      '${hst == null ? noDate : 'Umur tanaman ±$hst hari setelah tanam.'} Dari scan ${_when(c)}, fase ${s.phase.toLowerCase()} dengan warna kuning ±${s.maturity}%.',
      '${s.harvest}. Perkiraan ini dapat bergeser sesuai varietas dan cuaca.',
    ];
    if ((s.label == 'Tungro' || s.label == 'Blight') && (s.status == 'terindikasi' || s.status == 'waspada')) {
      out.add('Catatan: daun menguning pada ${_lower(s.label!)} bukan tanda matang; pastikan yang menguning adalah bulir.');
    }
    return out.join('\n');
  }

  String _keyakinan(NlpContext c) {
    final s = c.scan;
    if (!s.available) return 'Belum ada hasil scan yang dapat dinilai keyakinannya.';
    if (s.status == null) {
      return 'Hasil ini berasal dari mode simulasi (analisis warna), bukan model AI, sehingga hanya perkiraan kasar.\n$kNlpDisclaimer';
    }
    final out = [
      s.level != null
          ? 'Hasil "${s.title}" memiliki tingkat keyakinan ${s.level}.'
          : 'Hasil "${s.title}" diambil dari Riwayat; tingkat keyakinannya tampil di layar Scan saat pemeriksaan.',
    ];
    if (s.detections > 0 && s.topConf != null) {
      out.add('Keyakinan deteksi tertinggi ${(s.topConf! * 100).round()}% dari ${s.detections} area terdeteksi.');
    }
    out.add('Cara kerja: YOLO memastikan ada tanaman padi dan menandai bercak. Untuk foto sawah (kanopi), jenis kondisi '
        'ditentukan CNN yang dilatih pada foto sawah; untuk close-up daun dipakai hasil YOLO. Hasil disimpan setelah stabil sekitar 1,5 detik.');
    if (s.status == 'tidak_pasti') {
      out.add('Hasil belum pasti karena model deteksi belum menemukan gejala yang jelas. Scan ulang lebih dekat ke satu daun dengan cahaya cukup.');
    } else if (s.level == 'rendah' || s.level == 'sedang') {
      out.add('Untuk memastikan, lakukan scan ulang dari sudut lain.');
    }
    out.add('Model: ${s.model}.');
    out.add(kNlpDisclaimer);
    return out.join('\n');
  }

  String _riwayat(NluResult n, NlpContext c) {
    final h = c.history;
    if (h.isEmpty) return 'Belum ada riwayat pemeriksaan. Hasil scan yang tervalidasi akan tersimpan otomatis.';
    final want = n.entities.number ?? 5;
    final k = want < h.length ? want : h.length;
    final out = [
      'Ada ${h.length} pemeriksaan tersimpan. $k terakhir:',
      _bullets([for (final r in h.take(k)) '${fmtWhen(r.time, c.now)}: ${r.title} (skor ${r.score}%)']),
    ];
    if (h.length >= 2) {
      final cur = h[0].score, prev = h[1].score;
      final kata = cur > prev ? 'membaik' : (cur < prev ? 'menurun' : 'stabil');
      out.add('Dibanding pemeriksaan sebelumnya, skor kesehatan $kata ($prev% → $cur%).');
    }
    final counts = <String>[];
    for (final d in kNlpDiseases) {
      final cnt = h.where((r) => r.label == d).length;
      if (cnt > 0) counts.add('${name(d)} $cnt×');
    }
    if (n.diseases.isNotEmpty) {
      for (final d in n.diseases) {
        final cnt = h.where((r) => r.label == d).length;
        out.add('${name(d)} terdeteksi $cnt kali dari ${h.length} pemeriksaan.');
      }
    } else if (counts.isNotEmpty) {
      out.add('Penyakit di riwayat: ${counts.join(', ')}.');
    } else {
      out.add('Belum ada penyakit yang terdeteksi di riwayat.');
    }
    return out.join('\n');
  }

  String _risiko(NluResult n, NlpContext c) {
    final s = c.scan;
    final out = <String>[];
    if (n.stems.contains('hama') || n.stems.contains('wereng')) {
      out.add('Model AgroLens mendeteksi gejala 4 penyakit, belum mendeteksi serangga hama secara langsung. '
          'Wereng hijau (penular tungro) perlu dipantau langsung di lahan.');
    }
    final sd = _scanDisease(c);
    if (sd != null) {
      final lv = s.level != null ? ' (keyakinan ${s.level})' : '';
      // status 'waspada' = istilah PHM "dugaan": belum dikonfirmasi kedua model, jadi bukan "terindikasi"
      final what = s.status == 'waspada' ? 'menunjukkan dugaan' : 'terindikasi';
      out.add('Scan terakhir $what ${_lower(sd)}$lv. ${_d(sd)['penyebaran']}');
      // tingkat risiko yang sama dengan kartu hasil scan (PHM v5: keyakinan + faktor lingkungan dan fase)
      if (const {'rendah', 'sedang', 'tinggi'}.contains(s.risk)) {
        out.add('Tingkat risiko pada hasil scan itu: ${s.risk}.');
      }
    } else if (s.available && s.status == 'sehat') {
      out.add('Scan terakhir tidak menunjukkan gejala penyakit.');
    }
    if (c.sensor.params.isEmpty) {
      out.add('Data sensor tidak tersedia, jadi risiko dari kondisi lingkungan belum bisa dinilai.');
    } else {
      final explicit = n.entities.diseases;
      final targets = explicit.isNotEmpty ? explicit : kNlpDiseases;
      final lines = <String>[], evaluated = <String>[];
      var anyMet = false;
      for (final d in targets) {
        final facs = _d(d)['faktor_sensor'] as List;
        if (facs.isEmpty) {
          if (explicit.isNotEmpty) {
            lines.add('${name(d)}: risikonya tidak dapat dinilai dari sensor karena ditularkan wereng hijau.');
          }
          continue;
        }
        evaluated.add(_lower(d));
        final met = metFactors(c, d);
        if (met.isNotEmpty) {
          anyMet = true;
          lines.add('${name(d)}: kondisi mendukung, yaitu ${met.join('; ')}.');
        }
      }
      out.add(_freshNote(c));
      if (lines.isNotEmpty) out.add(_bullets(lines));
      if (!anyMet && evaluated.isNotEmpty) {
        out.add('Data sensor saat ini tidak menunjukkan kondisi yang mendukung ${evaluated.join(', ')}.');
      }
    }
    out.add('Penilaian ini adalah indikasi awal berdasarkan literatur, bukan kepastian.');
    return out.join('\n');
  }
}
