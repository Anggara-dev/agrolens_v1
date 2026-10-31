// Natural Language Understanding Ask AgroLens: preprocessing -> ekstraksi entitas -> klasifikasi intent
// -> konteks percakapan (pertanyaan lanjutan & rujukan "-nya"). Dart murni; kembaran Engine di nlp_reference.py.
import 'dart:convert';

import 'nlp_classifier.dart';
import 'nlp_text.dart';

const List<String> kNlpDiseases = ['Blast', 'Blight', 'Brown Spot', 'Tungro'];
const Map<String, String> _masked = {'penyakit': 'ent_penyakit', 'parameter': 'ent_parameter'};

/// Ambang keputusan (dikalibrasi dengan evaluate.py; lihat docs/nlp.md).
class NlpConfig {
  static const double alpha = 0.1;
  static const double minConf = 0.45; // di bawah ini: tidak dipahami
  static const double minCoverage = 0.5; // minimal porsi kata isi yang dikenal
  static const double carryConf = 0.75; // kalimat berpenanda lanjutan ("kalau ...") di bawah ini memakai intent sebelumnya
  static const int maxHistoryTurns = 6;
  static const Set<String> carryIntents = {
    'info_penyakit', 'penanganan', 'pencegahan', 'lingkungan', 'risiko', 'pemupukan', 'riwayat',
  };
  static const Set<String> diseaseIntents = {'info_penyakit', 'penanganan', 'pencegahan', 'pemupukan', 'risiko'};
}

class NlpEntities {
  final List<String> diseases = [], params = [], aspects = [];
  int? number;
  final Set<int> covered = {};
  final Map<int, (String, int)> spans = {}; // indeks awal -> (tipe, panjang)

  Map<String, Object?> toJson() => {'penyakit': diseases, 'parameter': params, 'aspek': aspects, 'jumlah': number};
}

/// Status percakapan yang dibawa antar-giliran.
class DialogState {
  final String? intent;
  final List<String> diseases, params;
  const DialogState({this.intent, this.diseases = const [], this.params = const []});
}

/// Hasil NLU untuk satu pertanyaan.
class NluResult {
  final String text;
  final List<String> tokens, stems, features;
  final String? intent; // null = tidak dipahami
  final String source; // model | konteks | tidak_dipahami
  final double confidence, coverage;
  final List<String> ranking; // 3 teratas
  final Map<String, double> probs;
  final NlpEntities entities;
  final List<String> diseases; // penyakit yang dibahas (pertanyaan / percakapan)
  final String? diseaseSource; // pertanyaan | percakapan
  final List<String> params;

  const NluResult({
    required this.text, required this.tokens, required this.stems, required this.features,
    required this.intent, required this.source, required this.confidence, required this.coverage,
    required this.ranking, required this.probs, required this.entities, required this.diseases,
    required this.diseaseSource, required this.params,
  });
}

class _Pattern {
  final String type, canon, synonym;
  final List<String> stems;
  const _Pattern(this.type, this.canon, this.stems, this.synonym);
}

class NlpEngine {
  final Map<String, dynamic> lexicon, corpus, knowledge;
  late final TextPreprocessor pre;
  late final NaiveBayesClassifier nb;
  late final List<_Pattern> _patterns;
  late final List<List<String>> _follow;

  NlpEngine(this.lexicon, this.corpus, this.knowledge) {
    final intents = (corpus['intents'] as Map).cast<String, dynamic>();
    final texts = <String>[for (final ex in intents.values) ...(ex as List).cast<String>()];
    final ent = (lexicon['entitas'] as Map).cast<String, dynamic>();
    final synonyms = <String>[];
    for (final typ in kEntityTypes) {
      for (final syns in (ent[typ] as Map).values) {
        synonyms.addAll((syns as List).cast<String>());
      }
    }
    pre = TextPreprocessor(
      norm: (lexicon['normalisasi'] as Map).cast<String, String>(),
      stopwords: (lexicon['stopwords'] as List).cast<String>(),
      genericWords: (lexicon['kata_umum'] as List).cast<String>(),
      rootWords: (lexicon['kata_dasar'] as List).cast<String>(),
      entitySynonyms: synonyms,
      corpusTexts: texts,
    );
    // pola entitas: urutan kata dasar tiap sinonim, terpanjang lebih dulu
    final pats = <_Pattern>[];
    for (final typ in kEntityTypes) {
      final m = (ent[typ] as Map).cast<String, dynamic>();
      for (final canon in m.keys) {
        for (final syn in (m[canon] as List).cast<String>()) {
          final p = pre.process(syn, fuzzy: false);
          if (p.stems.isNotEmpty) pats.add(_Pattern(typ, canon, p.stems, syn));
        }
      }
    }
    pats.sort((a, b) {
      var d = b.stems.length.compareTo(a.stems.length);
      if (d != 0) return d;
      d = kEntityTypes.indexOf(a.type).compareTo(kEntityTypes.indexOf(b.type));
      if (d != 0) return d;
      d = a.canon.compareTo(b.canon);
      return d != 0 ? d : a.synonym.compareTo(b.synonym);
    });
    _patterns = pats;
    _follow = [
      for (final k in (lexicon['kata_lanjutan'] as List).cast<String>()) pre.process(k, fuzzy: false).stems,
    ];
    final names = intents.keys.toList()..sort();
    final docs = <(String, List<String>)>[];
    for (final intent in names) {
      for (final t in (intents[intent] as List).cast<String>()) {
        final p = pre.process(t, fuzzy: false);
        docs.add((intent, features(p, extract(p))));
      }
    }
    nb = NaiveBayesClassifier(docs, alpha: NlpConfig.alpha);
  }

  /// Membuat engine dari isi tiga file JSON di assets/nlp/.
  factory NlpEngine.fromJson(String lexiconJson, String corpusJson, String knowledgeJson) => NlpEngine(
        (jsonDecode(lexiconJson) as Map).cast<String, dynamic>(),
        (jsonDecode(corpusJson) as Map).cast<String, dynamic>(),
        (jsonDecode(knowledgeJson) as Map).cast<String, dynamic>(),
      );

  // ------------------------------------------------------------------ ekstraksi entitas (gazetteer)
  NlpEntities extract(ProcessedText p) {
    final e = NlpEntities();
    final stems = p.stems;
    var i = 0;
    while (i < stems.length) {
      _Pattern? hit;
      for (final pat in _patterns) {
        if (i + pat.stems.length > stems.length) continue;
        var ok = true;
        for (var k = 0; k < pat.stems.length; k++) {
          if (stems[i + k] != pat.stems[k]) {
            ok = false;
            break;
          }
        }
        if (ok) {
          hit = pat;
          break;
        }
      }
      if (hit == null) {
        i++;
        continue;
      }
      final list = hit.type == 'penyakit' ? e.diseases : (hit.type == 'parameter' ? e.params : e.aspects);
      if (!list.contains(hit.canon)) list.add(hit.canon);
      final n = hit.stems.length;
      for (var k = i; k < i + n; k++) {
        e.covered.add(k);
      }
      e.spans[i] = (hit.type, n);
      i += n;
    }
    for (final t in p.tokens) {
      if (RegExp(r'^[0-9]+$').hasMatch(t)) {
        final v = int.parse(t);
        if (v >= 1 && v <= 50) {
          e.number = v;
          break;
        }
      }
    }
    return e;
  }

  /// Kata isi; entitas penyakit/parameter diganti penanda (delexicalization) agar model tidak bias nama penyakit.
  List<String> maskedContent(ProcessedText p, NlpEntities e) {
    final out = <String>[];
    final content = p.contentIdx.toSet();
    var i = 0;
    while (i < p.tokens.length) {
      final span = e.spans[i];
      if (span != null && _masked.containsKey(span.$1)) {
        out.add(_masked[span.$1]!);
        i += span.$2;
        continue;
      }
      if (content.contains(i)) out.add(p.stems[i]);
      i++;
    }
    return out;
  }

  /// Fitur: unigram + bigram kata dasar.
  List<String> features(ProcessedText p, NlpEntities e) {
    final c = maskedContent(p, e);
    return [...c, for (var i = 0; i < c.length - 1; i++) '${c[i]}_${c[i + 1]}'];
  }

  /// Porsi kata isi (selain kata umum) yang dikenal model; rendah = di luar topik.
  double coverage(ProcessedText p) {
    final words = <String>{
      for (final i in p.contentIdx)
        if (!pre.generic.contains(p.stems[i]) && !pre.generic.contains(p.tokens[i])) p.stems[i],
    };
    if (words.isEmpty) return 1.0;
    var known = 0;
    for (final w in words) {
      if (nb.vocab.contains(w) || pre.roots.contains(w)) known++;
    }
    return known / words.length;
  }

  bool _startsWithFollow(ProcessedText p) {
    for (final pat in _follow) {
      if (pat.isEmpty || pat.length > p.stems.length) continue;
      var ok = true;
      for (var k = 0; k < pat.length; k++) {
        if (p.stems[k] != pat[k]) {
          ok = false;
          break;
        }
      }
      if (ok) return true;
    }
    return false;
  }

  /// Satu giliran pengguna: NLU + konteks dialog.
  (NluResult, DialogState) step(String text, DialogState state) {
    final p = pre.process(text);
    final ents = extract(p);
    final feats = features(p, ents);
    final cov = coverage(p);
    final pred = feats.isEmpty ? const IntentPrediction([], {}, []) : nb.predict(feats);
    final conf = pred.confidence;
    final accepted =
        pred.top != null && pred.known.isNotEmpty && conf >= NlpConfig.minConf && cov >= NlpConfig.minCoverage;
    String? intent = accepted ? pred.top : null;
    var source = intent != null ? 'model' : 'tidak_dipahami';
    final nonEntity = [for (final i in p.contentIdx) if (!ents.covered.contains(i)) i];
    final prev = state.intent;
    final hasEnt = ents.diseases.isNotEmpty || ents.params.isNotEmpty || ents.aspects.isNotEmpty;
    // pertanyaan lanjutan pendek ("kalau tungro?", "penyebarannya?") memakai intent sebelumnya,
    // kecuali model sudah yakin pada intent lain dan kalimatnya punya kata isi sendiri
    if (prev != null &&
        NlpConfig.carryIntents.contains(prev) &&
        hasEnt &&
        nonEntity.length <= 2 &&
        (intent == null || nonEntity.isEmpty || (_startsWithFollow(p) && conf < NlpConfig.carryConf))) {
      if (intent != prev) {
        intent = prev;
        source = 'konteks';
      }
    }
    var diseases = [...ents.diseases];
    String? dsrc = ents.diseases.isNotEmpty ? 'pertanyaan' : null;
    if (diseases.isEmpty && NlpConfig.diseaseIntents.contains(intent) && state.diseases.isNotEmpty) {
      diseases = [...state.diseases];
      dsrc = 'percakapan';
    }
    var params = [...ents.params];
    if (params.isEmpty && intent == 'lingkungan' && source == 'konteks' && state.params.isNotEmpty) {
      params = [...state.params];
    }
    final next = DialogState(
      intent: intent ?? state.intent,
      diseases: ents.diseases.isNotEmpty ? [...ents.diseases] : state.diseases,
      params: ents.params.isNotEmpty ? [...ents.params] : state.params,
    );
    final res = NluResult(
      text: text, tokens: p.tokens, stems: p.stems, features: feats, intent: intent, source: source,
      confidence: conf, coverage: cov, ranking: pred.ranking.take(3).toList(), probs: pred.probs, entities: ents,
      diseases: diseases, diseaseSource: dsrc, params: params,
    );
    return (res, next);
  }

  /// Analisis pertanyaan [text] dengan konteks pertanyaan-pertanyaan pengguna sebelumnya.
  NluResult analyze(String text, List<String> previousUserMessages) {
    var state = const DialogState();
    final start = previousUserMessages.length > NlpConfig.maxHistoryTurns
        ? previousUserMessages.length - NlpConfig.maxHistoryTurns
        : 0;
    for (final m in previousUserMessages.sublist(start)) {
      state = step(m, state).$2;
    }
    return step(text, state).$1;
  }
}
