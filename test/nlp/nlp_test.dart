// Uji NLP Ask AgroLens. Vektor dibuat oleh tools/nlp/make_nlp_vectors.py dari nlp_reference.py.
import 'dart:convert';
import 'dart:io';

import 'package:agrolens_v1/data.dart';
import 'package:agrolens_v1/nlp/nlp_chat_service.dart';
import 'package:agrolens_v1/nlp/nlp_context.dart';
import 'package:agrolens_v1/nlp/nlp_engine.dart';
import 'package:agrolens_v1/nlp/nlp_response.dart';
import 'package:flutter_test/flutter_test.dart';

final Map<String, dynamic> _v =
    jsonDecode(File('test/vectors/nlp_vectors.json').readAsStringSync()) as Map<String, dynamic>;

NlpEngine _load() => NlpEngine.fromJson(
      File('assets/nlp/nlp_lexicon.json').readAsStringSync(),
      File('assets/nlp/nlp_corpus.json').readAsStringSync(),
      File('assets/nlp/nlp_knowledge.json').readAsStringSync(),
    );

List<Map<String, dynamic>> _cases(String key) => (_v[key] as List).cast<Map<String, dynamic>>();
List<String> _strs(Object? v) => (v as List).cast<String>();

DateTime? _t(Object? s) => s == null ? null : DateTime.parse(s as String);

NlpContext _ctx(Map<String, dynamic> c) {
  final s = (c['scan'] as Map).cast<String, dynamic>();
  final scan = s['available'] == true
      ? ScanFacts(
          available: true, status: s['status'] as String?, label: s['label'] as String?, title: s['title'] as String,
          level: s['level'] as String?, health: s['health'] as int, maturity: s['maturity'] as int,
          phase: s['phase'] as String, harvest: s['harvest'] as String, note: s['note'] as String,
          advice: s['advice'] as String?, detections: s['detections'] as int,
          topConf: (s['top_conf'] as num?)?.toDouble(), time: _t(s['time']), model: s['model'] as String,
        )
      : ScanFacts.none;
  final sn = (c['sensor'] as Map).cast<String, dynamic>();
  final params = [
    for (final p in (sn['params'] as List).cast<Map<String, dynamic>>())
      SensorParamFact(p['key'] as String, p['label'] as String, p['ideal'] as String, (p['lo'] as num).toDouble(),
          (p['hi'] as num).toDouble(), (p['value'] as num).toDouble()),
  ];
  return NlpContext(
    scan: scan,
    sensor: SensorFacts(params: params, fresh: sn['fresh'] as bool, time: _t(sn['time']), metric: sn['metric'] as bool),
    history: [
      for (final h in (c['history'] as List).cast<Map<String, dynamic>>())
        HistoryFact(DateTime.parse(h['time'] as String), h['title'] as String, h['score'] as int, h['label'] as String?),
    ],
    now: DateTime.parse(c['now'] as String),
    daysSincePlanting: c['hst'] as int,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final sw = Stopwatch()..start();
  final engine = _load();
  final buildMs = sw.elapsedMilliseconds;
  final responder = NlpResponder(engine.knowledge, engine.corpus);

  test('model dilatih dari korpus (17 intent) dalam waktu wajar', () {
    // ignore: avoid_print
    print('NLP: ${engine.nb.classes.length} intent, ${engine.nb.vocab.length} fitur, dibangun $buildMs ms');
    expect(engine.nb.classes.length, 17);
    expect(buildMs, lessThan(5000));
  });

  group('stemmer = referensi Python', () {
    for (final c in _cases('stem')) {
      test('${c['w']} -> ${c['stem']}', () => expect(engine.pre.stemmer.stem(c['w'] as String), c['stem']));
    }
  });

  group('preprocessing + entitas = referensi Python', () {
    for (final c in _cases('preprocess')) {
      test('"${c['text']}"', () {
        final p = engine.pre.process(c['text'] as String);
        final e = engine.extract(p);
        expect(p.tokens, _strs(c['tokens']));
        expect(p.stems, _strs(c['stems']));
        expect(p.contentIdx, (c['content_idx'] as List).cast<int>());
        expect(engine.features(p, e), _strs(c['features']));
        expect(engine.coverage(p), closeTo((c['coverage'] as num).toDouble(), 1e-12));
        expect(e.toJson(), c['entities']);
      });
    }
  });

  group('klasifikasi intent = referensi Python', () {
    for (final c in _cases('nlu')) {
      test('"${c['text']}" -> ${c['intent']}', () {
        final r = engine.analyze(c['text'] as String, const []);
        expect(r.intent, c['intent']);
        expect(r.source, c['source']);
        expect(r.confidence, closeTo((c['conf'] as num).toDouble(), 1e-9));
        expect(r.entities.toJson(), c['entities']);
        expect(r.diseases, _strs(c['diseases']));
        expect(r.params, _strs(c['params']));
      });
    }
  });

  test('akurasi held-out >= 95% dan pertanyaan di luar topik ditolak >= 90% (dihitung di Dart)', () {
    final held = _cases('heldout');
    var ok = 0;
    for (final h in held) {
      if (engine.analyze(h['text'] as String, const []).intent == h['intent']) ok++;
    }
    final ood = _strs(_v['ood']);
    var rejected = 0;
    for (final q in ood) {
      if (engine.analyze(q, const []).intent == null) rejected++;
    }
    final acc = ok / held.length, rej = rejected / ood.length;
    // ignore: avoid_print
    print('NLP held-out: ${(acc * 100).toStringAsFixed(1)}% (${held.length} kalimat), '
        'di luar topik ditolak: ${(rej * 100).toStringAsFixed(1)}% (${ood.length} kalimat)');
    expect(acc, greaterThanOrEqualTo(0.95));
    expect(rej, greaterThanOrEqualTo(0.9));
  });

  group('percakapan lengkap (NLU + konteks dialog = referensi Python, jawaban ringkas)', () {
    for (final conv in _cases('conversations')) {
      final ctx = _ctx((conv['context'] as Map).cast<String, dynamic>());
      final turns = (conv['turns'] as List).cast<Map<String, dynamic>>();
      for (var i = 0; i < turns.length; i++) {
        final t = turns[i];
        test('${conv['name']} #$i "${t['q']}"', () {
          final hist = [for (var j = 0; j < i; j++) turns[j]['q'] as String];
          final r = engine.analyze(t['q'] as String, hist);
          final nlu = (t['nlu'] as Map).cast<String, dynamic>();
          expect(r.intent, nlu['intent']);
          expect(r.source, nlu['source']);
          expect(r.diseases, _strs(nlu['diseases']));
          expect(r.diseaseSource, nlu['disease_source']);
          // Jawaban sengaja dibuat ringkas (tidak lagi sama persis dengan referensi Python):
          // cukup dicek tidak kosong, tanpa disclaimer, dan paling banyak 10 baris.
          final a = responder.generate(r, ctx);
          expect(a.trim(), isNotEmpty);
          expect(a, isNot(contains('bukan pengganti pemeriksaan')));
          expect(a.split('\n').length, lessThanOrEqualTo(10));
        });
      }
    }
  });

  test('jawaban mengikuti data sensor yang sebenarnya (bukan teks statis)', () {
    NlpContext withPh(double ph) => NlpContext(
          scan: ScanFacts.none,
          sensor: SensorFacts(params: [SensorParamFact('ph', 'pH tanah', '5,5–7,0', 5.5, 7.0, ph)], fresh: true, time: DateTime(2026, 1, 1, 8)),
          history: const [],
          now: DateTime(2026, 1, 1, 9),
          daysSincePlanting: 30,
        );
    final r = engine.analyze('berapa ph tanah?', const []);
    final a = responder.generate(r, withPh(5.1)), b = responder.generate(r, withPh(6.3));
    expect(a, contains('5,1'));
    expect(a, contains('di bawah ideal'));
    expect(b, contains('6,3'));
    expect(b, contains('(ideal)'));
    expect(a, isNot(b));
  });

  test('pertanyaan lanjutan memakai konteks percakapan', () {
    final r = engine.analyze('cara mengatasinya', ['apa itu tungro?']);
    expect(r.intent, 'penanganan');
    expect(r.diseases, ['Tungro']);
    expect(r.diseaseSource, 'percakapan');
  });

  test('NlpChatService: memuat aset lewat rootBundle & tidak memakai nilai bawaan saat belum ada scan', () async {
    final svc = NlpChatService();
    final a = await svc.ask('bagaimana kondisi padi saya?', const ScanResult(87, 90, false, 'bawaan'), const SensorData(28, 74, 6.4, 62),
        history: const [(true, 'bagaimana kondisi padi saya?')]);
    expect(a, startsWith('Belum ada hasil scan'));
    final b = await svc.ask('berapa suhu sekarang', const ScanResult(87, 90, false, 'bawaan'), const SensorData(28, 74, 6.4, 62));
    expect(b, startsWith('Data sensor belum tersedia'));
  });
  group('relevansi jawaban per intent (revisi Des 2026)', () {
    NlpContext ctx({double soil = 40, String? variety}) => NlpContext(
          scan: ScanFacts(
              available: true, status: 'sehat', label: 'Healthy', title: 'Tanaman Tampak Sehat', health: 100,
              harvest: 'Panen >1 bulan', time: DateTime(2026, 1, 1, 8)),
          sensor: SensorFacts(params: [SensorParamFact('soil', 'Kelembapan tanah', '50–80 %', 50, 80, soil)], fresh: true,
              time: DateTime(2026, 1, 1, 8)),
          history: const [],
          now: DateTime(2026, 1, 1, 9),
          daysSincePlanting: 30,
          variety: variety,
          landName: 'Sawah 1',
          cropPhase: 'vegetatif',
        );
    String ask(String q, [NlpContext? c]) => responder.generate(engine.analyze(q, const []), c ?? ctx());

    test('A: jumlah/daftar penyakit -> daftar dari basis pengetahuan, bukan skor kesehatan', () {
      for (final q in ['berapa jenis penyakit padi?', 'apa saja penyakit pada padi', 'apa jenis penyakit padi?']) {
        expect(engine.analyze(q, const []).intent, 'daftar_penyakit', reason: q);
        final a = ask(q);
        expect(a, contains('4 penyakit'));
        expect(a, contains(responder.name('Blast')));
        expect(a, isNot(contains('skor kesehatan')));
      }
    });

    test('B: varietas -> dari data lahan; bila kosong sebut belum dapat diidentifikasi', () {
      expect(engine.analyze('apa jenis padi?', const []).intent, 'varietas');
      expect(ask('apa jenis padi?'), contains('belum diisi'));
      expect(ask('apa jenis padi?', ctx(variety: 'Inpari 32')), contains('Inpari 32'));
      expect(ask('apa jenis padi?'), isNot(contains('skor kesehatan')));
    });

    test('C: pengairan -> memakai kelembapan tanah, bukan skor kesehatan', () {
      expect(engine.analyze('perlu pengairan?', const []).intent, 'pengairan');
      expect(ask('perlu pengairan?', ctx(soil: 40)), startsWith('Perlu pengairan'));
      expect(ask('perlu pengairan?', ctx(soil: 65)), startsWith('Belum perlu'));
      expect(ask('perlu pengairan?'), isNot(contains('skor kesehatan')));
      final tanpaSensor = NlpContext(
          scan: ScanFacts.none, sensor: const SensorFacts(), history: const [], now: DateTime(2026), daysSincePlanting: 30);
      expect(ask('perlu pengairan?', tanpaSensor), contains('belum bisa dinilai'));
    });

    test('D: kondisi tanaman -> skor kesehatan + indikasi', () {
      final a = ask('bagaimana kondisi tanaman saya?');
      expect(a, contains('100%'));
      expect(a, contains('Tidak ditemukan gejala'));
    });

    test('diagnosis -> hasil scan/PHM, tanpa skor kesehatan', () {
      expect(engine.analyze('apa penyakit yang menyerang tanaman saya?', const []).intent, 'diagnosis');
      final a = ask('apa penyakit yang menyerang tanaman saya?');
      expect(a, contains('Tidak ditemukan gejala'));
      expect(a, isNot(contains('skor kesehatan')));
    });

    test('pertanyaan dengan maksud berbeda menghasilkan jawaban berbeda', () {
      final qs = ['berapa jenis penyakit padi?', 'apa jenis padi?', 'perlu pengairan?', 'bagaimana kondisi tanaman saya?',
          'apa penyakit yang menyerang tanaman saya?', 'ada risiko hama?'];
      final answers = {for (final q in qs) ask(q)};
      expect(answers.length, qs.length);
    });
  });
}
