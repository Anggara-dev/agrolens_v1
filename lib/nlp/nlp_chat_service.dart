// Ask AgroLens berbasis NLP on-device (menggantikan MockChatService).
//
// Input  : pertanyaan pengguna + pertanyaan sebelumnya di thread yang sama.
// Proses : NlpEngine (preprocessing -> entitas -> Naive Bayes -> konteks dialog)
//          + NlpResponder (jawaban dari hasil scan, sensor IoT Firebase, dan Riwayat yang nyata).
// Output : teks jawaban; thread tetap disimpan oleh app.saveThread (SharedPreferences + users/{uid}/threads).
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;

import '../l10n.dart';
import '../data.dart';
import '../ml/detection.dart';
import '../state.dart';
import 'nlp_context.dart';
import 'nlp_engine.dart';
import 'nlp_response.dart';

class NlpChatService implements ChatService {
  static const String assetDir = 'assets/nlp/';
  Future<(NlpEngine, NlpResponder)>? _loading;

  /// Memuat aset & melatih model sekali (lazy). Bila gagal, dicoba lagi pada pertanyaan berikutnya.
  Future<(NlpEngine, NlpResponder)> load() => _loading ??= _create();

  Future<(NlpEngine, NlpResponder)> _create() async {
    final sw = Stopwatch()..start();
    final lex = await rootBundle.loadString('${assetDir}nlp_lexicon.json');
    final corpus = await rootBundle.loadString('${assetDir}nlp_corpus.json');
    final kb = await rootBundle.loadString('${assetDir}nlp_knowledge.json');
    final engine = NlpEngine.fromJson(lex, corpus, kb);
    debugPrint('AgroLens NLP siap: ${engine.nb.classes.length} intent, ${engine.nb.vocab.length} fitur, '
        '${sw.elapsedMilliseconds} ms');
    return (engine, NlpResponder(engine.knowledge, engine.corpus));
  }

  @override
  Future<String> ask(String q, ScanResult ctx, SensorData env, {List<(bool, String)> history = const []}) async {
    try {
      final (engine, responder) = await load();
      // pertanyaan pengguna sebelumnya (tanpa pertanyaan yang sedang dijawab)
      final prev = [for (final m in history) if (m.$1) m.$2];
      if (prev.isNotEmpty && prev.last.trim() == q.trim()) prev.removeLast();
      final nlu = engine.analyze(q, prev);
      // Model & jawaban NLP berbahasa Indonesia: fakta (fase, label sensor, dst.) juga dibuat dalam Indonesia.
      final answer = inLang(AppLang.id, () => responder.generate(nlu, buildContext(ctx, env)));
      debugPrint('AgroLens NLP: intent=${nlu.intent ?? '-'} (${nlu.source}, '
          '${(nlu.confidence * 100).toStringAsFixed(0)}%) entitas=${nlu.entities.toJson()} token=${nlu.tokens}');
      return answer;
    } catch (e, st) {
      _loading = null;
      debugPrint('AgroLens NLP ERROR: $e\n$st');
      return tr('Maaf, Ask AgroLens belum dapat memproses pertanyaan karena modul NLP gagal dimuat. Silakan coba lagi.',
          'Sorry, Ask AgroLens cannot process the question because the NLP module failed to load. Please try again.');
    }
  }

  /// Fakta untuk NLG dari data aplikasi: hasil scan yang dibuka (atau scan terakhir di Riwayat),
  /// sensor yang aktif, riwayat pemeriksaan, dan umur tanaman.
  static NlpContext buildContext(ScanResult ctx, SensorData env) {
    final rec = app.latest;
    ScanFacts scan;
    if (ctx.label != null || ctx.phmStatus != null) {
      // hasil scan ML yang sedang dibuka (layar Scan)
      scan = ScanFacts(
        available: true, status: ctx.phmStatus, label: ctx.label, title: ctx.headline, level: ctx.level,
        health: ctx.health, maturity: ctx.maturity, phase: ctx.phase, harvest: ctx.harvest, note: ctx.note,
        advice: ctx.advice, detections: ctx.detections.length, topConf: _maxConf(ctx.detections),
        time: rec?.time, model: activeModelVersion, risk: ctx.risk,
      );
    } else if (rec != null) {
      // dibuka dari Utama/Notifikasi: pakai pemeriksaan terakhir yang tersimpan
      final r = ScanResult(rec.score, rec.maturity, rec.pest, rec.note, spot: rec.spot);
      scan = ScanFacts(
        available: true, status: _statusOf(rec), label: rec.label, title: rec.title, health: rec.score,
        maturity: rec.maturity, phase: r.phase, harvest: r.harvest, note: rec.note, advice: rec.advice, level: rec.level,
        detections: rec.dets.length, topConf: _maxConf(rec.dets), time: rec.time, model: rec.model, risk: rec.risk,
      );
    } else {
      scan = ScanFacts.none; // belum pernah scan: jangan memakai nilai bawaan app.lastResult
    }
    final avail = app.availableSensors;
    final params = <SensorParamFact>[
      for (final sp in sensorSpecs)
        if (avail.contains(sp.key)) SensorParamFact(sp.key, sp.label, sp.ideal, sp.lo, sp.hi, env.of(sp.key)),
    ];
    return NlpContext(
      scan: scan,
      sensor: SensorFacts(params: params, fresh: app.sensorFresh, time: sensorTime.value, metric: app.metric),
      history: [for (final r in app.records) HistoryFact(r.time, r.title, r.score, r.label)],
      now: DateTime.now(),
      daysSincePlanting: app.daysSincePlanting,
      variety: app.land?.variety,
      landName: app.land?.name,
      cropPhase: app.land == null ? null : app.cropContext(DateTime.now()).phase,
    );
  }

  static double? _maxConf(List<Detection> dets) {
    double? m;
    for (final d in dets) {
      if (m == null || d.conf > m) m = d.conf;
    }
    return m;
  }

  /// Status Plant Health Model dari rekaman Riwayat (ScanRecord tidak menyimpan phmStatus).
  static String? _statusOf(ScanRecord r) {
    // PHM v5: istilah kondisi tersimpan langsung.
    switch (r.term) {
      case 'indikasi':
        return 'terindikasi';
      case 'dugaan':
        return 'waspada';
      case 'tampak sehat':
        return 'sehat';
      case 'belum dapat dipastikan':
        return 'tidak_pasti';
    }
    if (r.label == null) return null; // mode simulasi/heuristik
    if (r.label == 'Healthy') return r.status == 'pantau' ? 'waspada' : 'sehat';
    return 'terindikasi';
  }
}
