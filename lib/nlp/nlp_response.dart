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
        'diagnosis' => _diagnosis(n, c),
        'daftar_penyakit' => _daftarPenyakit(),
        'varietas' => _varietas(c),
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

  // Prinsip jawaban: langsung ke inti yang DITANYAKAN, hanya memakai data yang relevan dengan intent,
  // tidak mengarang (varietas, angka sensor, diagnosis), dan menyebut keterbatasan bila data tidak ada.
  static const int _maxItems = 3;
  List<String> _top(Object? v) => _list(v).take(_maxItems).toList();

  static const Map<String, String> _phaseText = {
    'vegetatif': 'vegetatif',
    'reproduktif': 'reproduktif (bunting–berbunga)',
    'pemasakan': 'pemasakan',
    'lewat_umur': 'melewati perkiraan umur panen',
  };

  String? _riskText(String? r) => switch (r) {
        'rendah' || 'sedang' || 'tinggi' => 'tingkat risiko $r',
        _ => null,
      };

  /// Kalimat diagnosis dari hasil scan + Plant Health Model (null = belum ada scan).
  String? _diagnosisLine(NlpContext c) {
    final s = c.scan;
    if (!s.available) return null;
    final risk = _riskText(s.risk);
    final tail = risk == null ? '' : ', $risk';
    switch (s.status) {
      case 'terindikasi':
        return 'Terindikasi ${_lower(s.label!)} (indikasi awal$tail).';
      case 'waspada':
        return s.label != null && kNlpDiseases.contains(s.label)
            ? 'Dugaan ${_lower(s.label!)}; perlu pemeriksaan lebih lanjut di lahan$tail.'
            : 'Ada gejala yang perlu diperiksa lebih lanjut di lahan.';
      case 'sehat':
        return 'Tidak ditemukan gejala penyakit pada scan terakhir.';
      case 'tidak_pasti':
        return 'Hasil scan terakhir belum meyakinkan, jadi penyakit belum dapat dipastikan.';
      default:
        return 'Hasil scan terakhir berasal dari mode simulasi (tanpa model AI), jadi penyakit belum dapat ditentukan.';
    }
  }

  String _fallback(NluResult n) {
    final sug = [
      for (final i in n.ranking.take(2))
        if ((n.probs[i] ?? 0.0) >= 0.15 && contoh.containsKey(i)) i,
    ];
    if (sug.isNotEmpty && n.coverage > 0) {
      return 'Maaf, pertanyaannya belum jelas. Apakah maksud Anda:\n${_bullets([for (final i in sug) '"${contoh[i]}"'])}';
    }
    return 'Maaf, saya belum memahami pertanyaan itu. Saya bisa menjawab seputar hasil scan, penyakit padi, '
        'data sensor, pengairan, pemupukan, panen, dan riwayat.';
  }

  String _sapaan(NlpContext c) => 'Halo! Ada yang bisa saya bantu tentang padi Anda?';

  String _terimaKasih(NlpContext c) => 'Sama-sama!';

  String _bantuan() => 'Saya bisa menjawab:\n${_bullets([
            'Kondisi dan diagnosis padi dari hasil scan',
            'Informasi, penanganan, dan pencegahan penyakit',
            'Data sensor dan kebutuhan pengairan',
            'Pemupukan, waktu panen, varietas, dan riwayat scan',
          ])}';

  // Pertanyaan umum soal kesehatan tanaman: skor + indikasi + fase.
  String _kondisi(NluResult n, NlpContext c) {
    final s = c.scan;
    if (!s.available) return 'Belum ada hasil scan. Silakan lakukan scan terlebih dahulu.';
    final out = ['Skor kesehatan padi ${s.health}% (scan ${_whenScan(c)}).'];
    final diag = _diagnosisLine(c);
    if (diag != null) out.add(diag);
    final ph = _phaseText[c.cropPhase];
    if (ph != null) out.add('Fase tanaman: $ph.');
    return out.join('\n');
  }

  String _whenScan(NlpContext c) => c.scan.time == null ? 'terbaru' : fmtWhen(c.scan.time!, c.now);

  // "Penyakit apa yang menyerang padi saya?" -> hanya diagnosis (tanpa skor), plus saran PHM bila ada.
  String _diagnosis(NluResult n, NlpContext c) {
    final s = c.scan;
    if (!s.available) return 'Belum ada hasil scan, jadi penyakit belum bisa diketahui. Silakan lakukan scan terlebih dahulu.';
    final asked = n.entities.diseases;
    final found = (s.status == 'terindikasi' || s.status == 'waspada') && kNlpDiseases.contains(s.label) ? s.label : null;
    final out = <String>[];
    if (asked.isNotEmpty) {
      final d = asked.first;
      if (found == d) {
        out.add(_diagnosisLine(c)!);
      } else if (found != null) {
        out.add('Scan terakhir tidak menunjukkan ${_lower(d)}, melainkan ${s.status == 'terindikasi' ? 'indikasi' : 'dugaan'} ${_lower(found)}.');
      } else {
        out.add('Scan terakhir tidak menunjukkan ${_lower(d)}. ${_diagnosisLine(c)!}');
      }
    } else {
      out.add(_diagnosisLine(c)!);
    }
    if (found != null && s.advice != null && s.advice!.trim().isNotEmpty) {
      final first = s.advice!.trim().split(RegExp(r'(?<=[.!?])\s+')).first;
      out.add('Saran: $first');
    }
    return out.join('\n');
  }

  // Jumlah & daftar penyakit dari basis pengetahuan (tidak mengklaim seluruh penyakit padi).
  String _daftarPenyakit() => 'AgroLens saat ini mengenali ${kNlpDiseases.length} penyakit padi: ${namesList()}.\n'
      'Penyakit padi lain di luar daftar ini belum dapat dideteksi.';

  // Varietas hanya dari data lahan yang diisi pengguna; model scan tidak mengenali varietas.
  String _varietas(NlpContext c) {
    final v = c.variety?.trim() ?? '';
    final lahan = (c.landName?.trim() ?? '').isEmpty ? '' : ' di lahan ${c.landName!.trim()}';
    if (v.isNotEmpty) return 'Varietas padi$lahan: $v (sesuai data lahan yang Anda isi).';
    return 'Varietas padi$lahan belum diisi, dan AgroLens tidak dapat mengenali varietas dari foto. '
        'Isi varietas di menu Lahan agar fase tanam lebih akurat.';
  }

  String _infoPenyakit(NluResult n, NlpContext c) {
    final (ds, _) = _resolveDiseases(n, c);
    if (ds.isEmpty) return _daftarPenyakit();
    final aspects = n.entities.aspects;
    final out = <String>[];
    for (final d in ds.take(2)) {
      final k = _d(d);
      final nama = k['nama'] as String;
      if (aspects.contains('gejala')) {
        out.add('Gejala $nama:\n${_bullets(_top(k['gejala']))}');
      } else if (aspects.contains('penyebaran')) {
        out.add('Penyebaran $nama: ${k['penyebaran']}');
      } else if (aspects.contains('penyebab')) {
        out.add('$nama disebabkan oleh ${k['patogen']}.');
      } else {
        out.add('$nama adalah penyakit padi yang disebabkan oleh ${k['patogen']}.');
      }
    }
    return out.join('\n');
  }

  String _penanganan(NluResult n, NlpContext c) {
    final (ds, _) = _resolveDiseases(n, c);
    final s = c.scan;
    if (ds.isEmpty) {
      if (s.available && s.status == 'sehat') return 'Scan terakhir tidak menunjukkan penyakit, jadi belum perlu penanganan.';
      if (s.available && s.status == 'tidak_pasti') return 'Hasil scan belum pasti. Lakukan scan ulang lebih dekat ke daun sebelum menentukan penanganan.';
      return 'Penyakit apa yang ingin ditangani? (${namesList()})';
    }
    return [
      for (final d in ds.take(2))
        'Penanganan ${_lower(d)}:\n${_bullets(_top(_d(d)['pengendalian']))}',
    ].join('\n');
  }

  String _pencegahan(NluResult n, NlpContext c) {
    final (ds, _) = _resolveDiseases(n, c);
    if (ds.isEmpty) return 'Pencegahan penyakit padi:\n${_bullets(_top(_umum['pencegahan']))}';
    return [
      for (final d in ds.take(2)) 'Pencegahan ${_lower(d)}:\n${_bullets(_top(_d(d)['pencegahan']))}',
    ].join('\n');
  }

  String _pemupukan(NluResult n, NlpContext c) {
    final (ds, _) = _resolveDiseases(n, c);
    final out = <String>[
      if (ds.isEmpty) 'Pemupukan padi:\n${_bullets(_top(_umum['pemupukan']))}'
      else
        for (final d in ds.take(2)) 'Pemupukan terkait ${_lower(d)}:\n${_bullets(_top(_d(d)['pemupukan']))}',
    ];
    // pH relevan untuk pemupukan: hanya disebut bila di luar ideal
    final ph = _sensor(c, 'ph');
    if (ph != null && _statusOf(ph) != 'ideal') {
      out.add('pH tanah ${_fixed1(ph.value)} (${_statusOf(ph) == 'rendah' ? 'di bawah' : 'di atas'} ideal). '
          '${_umum[_statusOf(ph) == 'rendah' ? 'ph_asam' : 'ph_basa']}');
    }
    return out.join('\n');
  }

  String _lingkungan(NluResult n, NlpContext c) {
    if (c.sensor.params.isEmpty) return 'Data sensor belum tersedia. Pastikan perangkat IoT aktif dan terhubung.';
    final req = <String>[];
    for (final p in n.params) {
      for (final k in (p == 'lembap' ? const ['soil', 'hum'] : [p])) {
        if (!req.contains(k)) req.add(k);
      }
    }
    final keys = [for (final k in _paramOrder) if (req.isEmpty || req.contains(k)) k];
    final lines = <String>[];
    for (final k in keys) {
      final p = _sensor(c, k);
      if (p == null) {
        if (req.isNotEmpty) lines.add('${_labels[k]}: sensor tidak aktif');
        continue;
      }
      final st = _statusOf(p);
      final val = fmtSensorValue(p, c.sensor.metric);
      lines.add(st == 'ideal' ? '${p.label}: $val (ideal)' : '${p.label}: $val (${st == 'rendah' ? 'di bawah' : 'di atas'} ideal ${p.ideal})');
    }
    final body = lines.length == 1 ? lines.first : _bullets(lines);
    return c.sensor.fresh ? body : '$body\nCatatan: data sensor belum diperbarui, nilainya mungkin sudah berubah.';
  }

  // Pengairan: berdasar kelembapan tanah (ketinggian air tidak diukur alat AgroLens).
  String _pengairan(NluResult n, NlpContext c) {
    final s = c.scan;
    final soil = _sensor(c, 'soil');
    if (s.available && s.maturity >= 85) return 'Padi mendekati panen: hentikan pengairan agar gabah kering merata.';
    if (soil == null) {
      return 'Data kelembapan tanah belum tersedia, jadi kebutuhan air belum bisa dinilai. '
          'Periksa langsung genangan di lahan (ketinggian air tidak diukur sensor AgroLens).';
    }
    final val = fmtSensorValue(soil, true);
    final out = <String>[
      switch (_statusOf(soil)) {
        'rendah' => 'Perlu pengairan. Kelembapan tanah $val, di bawah ideal ${soil.ideal}; alirkan air hingga genangan ±3–5 cm.',
        'tinggi' => 'Belum perlu pengairan. Kelembapan tanah $val, di atas ideal ${soil.ideal}; kurangi genangan dan periksa drainase.',
        _ => 'Belum perlu menambah air. Kelembapan tanah $val, masih ideal (${soil.ideal}).',
      },
    ];
    if (!c.sensor.fresh) out.add('Catatan: data sensor belum diperbarui.');
    final sd = _scanDisease(c);
    if (sd == 'Blight') out.add('Karena hasil scan mengarah ke hawar daun bakteri, hindari genangan terus-menerus.');
    if (sd == 'Blast') out.add('Karena hasil scan mengarah ke blas, jangan biarkan tanah kekeringan.');
    return out.join('\n');
  }

  String _panen(NlpContext c) {
    final s = c.scan;
    final ph = _phaseText[c.cropPhase];
        final hst = c.daysSincePlanting;
    final umur = hst == null ? null : '±$hst HST${ph == null ? '' : ', fase $ph'}';
    if (!s.available) {
      return umur == null
          ? 'Tanggal tanam belum diisi dan belum ada hasil scan, jadi waktu panen belum bisa diperkirakan.'
          : 'Umur padi $umur. Lakukan scan untuk perkiraan waktu panen.';
    }
    return umur == null ? '${s.harvest} (tanggal tanam belum diisi di menu Lahan).' : '${s.harvest} (umur $umur).';
  }

  String _keyakinan(NlpContext c) {
    final s = c.scan;
    if (!s.available) return 'Belum ada hasil scan.';
    if (s.status == null) return 'Hasil berasal dari mode simulasi, bukan model AI.';
    final conf = s.topConf != null ? ' (skor deteksi tertinggi ${(s.topConf! * 100).round()}%)' : '';
    return s.level != null ? 'Keyakinan hasil "${s.title}": ${s.level}$conf.' : 'Tingkat keyakinan tampil di layar Scan saat pemeriksaan.';
  }

  String _riwayat(NluResult n, NlpContext c) {
    final h = c.history;
    if (h.isEmpty) return 'Belum ada riwayat pemeriksaan.';
    if (n.diseases.isNotEmpty) {
      return [
        for (final d in n.diseases) '${name(d)}: terdeteksi ${h.where((r) => r.label == d).length} kali dari ${h.length} pemeriksaan.',
      ].join('\n');
    }
    final want = n.entities.number ?? 5;
    final k = want < h.length ? want : h.length;
    return '$k pemeriksaan terakhir:\n${_bullets([for (final r in h.take(k)) '${fmtWhen(r.time, c.now)}: ${r.title}'])}';
  }

  // Risiko: hama tidak dideteksi langsung; risiko penyakit dari kecocokan sensor dengan faktor pendukung.
  String _risiko(NluResult n, NlpContext c) {
    final out = <String>[];
    if (n.stems.contains('hama') || n.stems.contains('wereng')) {
      out.add('AgroLens belum mendeteksi hama secara langsung; pantau wereng hijau (penular tungro) di lahan.');
    }
    final diag = _scanDisease(c) != null ? _diagnosisLine(c) : null;
    if (diag != null) out.add(diag);
    if (c.sensor.params.isEmpty) {
      out.add('Data sensor tidak tersedia, jadi risiko penyakit dari kondisi lingkungan belum bisa dinilai.');
      return out.join('\n');
    }
    final explicit = n.entities.diseases;
    final targets = explicit.isNotEmpty ? explicit : kNlpDiseases;
    final support = <String>[], notSupport = <String>[];
    for (final d in targets) {
      if ((_d(d)['faktor_sensor'] as List).isEmpty) {
        if (explicit.isNotEmpty) out.add('${name(d)}: risikonya tidak dapat dinilai dari sensor.');
        continue;
      }
      (metFactors(c, d).isNotEmpty ? support : notSupport).add(_lower(d));
    }
    if (support.isNotEmpty) out.add('Kondisi lingkungan saat ini mendukung ${support.join(', ')}.');
    if (support.isEmpty && notSupport.isNotEmpty) out.add('Kondisi lingkungan saat ini tidak mendukung ${notSupport.join(', ')}.');
    if (!c.sensor.fresh) out.add('Catatan: data sensor belum diperbarui.');
    return out.join('\n');
  }
}
