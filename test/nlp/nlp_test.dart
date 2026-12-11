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

  test('model dilatih dari korpus (14 intent) dalam waktu wajar', () {
    // ignore: avoid_print
    print('NLP: ${engine.nb.classes.length} intent, ${engine.nb.vocab.length} fitur, dibangun $buildMs ms');
    expect(engine.nb.classes.length, 14);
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

  group('percakapan lengkap (NLU + konteks dialog + jawaban) = referensi Python', () {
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
          expect(responder.generate(r, ctx), t['answer']);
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

  test('jadwal panen: tanpa tanggal tanam tidak menyebut umur karangan', () {
    NlpContext ctx(int? hst) => NlpContext(
          scan: ScanFacts.none,
          sensor: SensorFacts(params: const [], fresh: false, time: null),
          history: const [],
          now: DateTime(2026, 1, 1, 9),
          daysSincePlanting: hst,
        );
    final r = engine.analyze('kapan waktu panen?', const []);
    expect(r.intent, 'panen');
    expect(responder.generate(r, ctx(null)), allOf(contains('Tanggal tanam belum diisi'), isNot(contains('hari setelah tanam'))));
    expect(responder.generate(r, ctx(30)), contains('±30 hari setelah tanam'));
  });

  test('jawaban risiko menyebut tingkat risiko hasil scan, dan dugaan tidak disebut terindikasi', () {
    NlpContext ctx(String status, String? risk) => NlpContext(
          scan: ScanFacts(available: true, status: status, label: 'Blight', title: 'Dugaan Hawar Daun Bakteri', level: 'tinggi', risk: risk),
          sensor: SensorFacts(params: const [], fresh: false, time: null),
          history: const [],
          now: DateTime(2026, 1, 1, 9),
          daysSincePlanting: 30,
        );
    final r = engine.analyze('ada risiko penyakit?', const []);
    expect(r.intent, 'risiko');
    final dugaan = responder.generate(r, ctx('waspada', 'sedang'));
    expect(dugaan, contains('Scan terakhir menunjukkan dugaan hawar daun bakteri (keyakinan tinggi)'));
    expect(dugaan, contains('Tingkat risiko pada hasil scan itu: sedang.'));
    final indikasi = responder.generate(r, ctx('terindikasi', 'tinggi'));
    expect(indikasi, contains('Scan terakhir terindikasi hawar daun bakteri'));
    expect(indikasi, contains('Tingkat risiko pada hasil scan itu: tinggi.'));
    // tanpa tingkat risiko (rekaman lama) atau belum dapat dinilai: kalimat risiko tidak ditambahkan
    expect(responder.generate(r, ctx('terindikasi', null)), isNot(contains('Tingkat risiko pada hasil scan')));
    expect(responder.generate(r, ctx('terindikasi', 'tidak_dapat_dinilai')), isNot(contains('Tingkat risiko pada hasil scan')));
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
}
