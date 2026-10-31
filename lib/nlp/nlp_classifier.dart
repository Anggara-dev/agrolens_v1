// Klasifikasi intent: Multinomial Naive Bayes + Lidstone smoothing. Dilatih saat aplikasi dibuka
// dari assets/nlp/nlp_corpus.json (±430 contoh, < 50 ms). Kembaran NaiveBayes di nlp_reference.py.
import 'dart:math' as math;

class IntentPrediction {
  final List<String> ranking; // intent urut dari peluang terbesar
  final Map<String, double> probs;
  final List<String> known; // fitur yang dikenal model
  const IntentPrediction(this.ranking, this.probs, this.known);

  String? get top => ranking.isEmpty ? null : ranking.first;
  double get confidence => top == null ? 0.0 : probs[top]!;
}

class NaiveBayesClassifier {
  final double alpha;
  late final List<String> classes;
  late final Set<String> vocab;
  final Map<String, double> _logPrior = {};
  final Map<String, Map<String, double>> _logLik = {};

  /// [docs]: pasangan (intent, fitur).
  NaiveBayesClassifier(List<(String, List<String>)> docs, {this.alpha = 0.1}) {
    classes = {for (final d in docs) d.$1}.toList()..sort();
    final counts = {for (final c in classes) c: <String, int>{}};
    final totals = {for (final c in classes) c: 0};
    final nDocs = {for (final c in classes) c: 0};
    final v = <String>{};
    for (final (c, feats) in docs) {
      nDocs[c] = nDocs[c]! + 1;
      for (final f in feats) {
        counts[c]![f] = (counts[c]![f] ?? 0) + 1;
        totals[c] = totals[c]! + 1;
        v.add(f);
      }
    }
    vocab = v;
    final n = docs.length;
    for (final c in classes) {
      _logPrior[c] = math.log(nDocs[c]! / n);
      final denom = totals[c]! + alpha * v.length;
      _logLik[c] = {for (final f in v) f: math.log(((counts[c]![f] ?? 0) + alpha) / denom)};
    }
  }

  IntentPrediction predict(List<String> feats) {
    final known = [for (final f in feats) if (vocab.contains(f)) f];
    final scores = <String, double>{};
    for (final c in classes) {
      var s = _logPrior[c]!;
      final ll = _logLik[c]!;
      for (final f in known) {
        s += ll[f]!;
      }
      scores[c] = s;
    }
    var m = double.negativeInfinity;
    for (final c in classes) {
      if (scores[c]! > m) m = scores[c]!;
    }
    final ex = {for (final c in classes) c: math.exp(scores[c]! - m)};
    var z = 0.0;
    for (final c in classes) {
      z += ex[c]!;
    }
    final probs = {for (final c in classes) c: ex[c]! / z};
    final ranking = [...classes]..sort((a, b) {
        final d = probs[b]!.compareTo(probs[a]!);
        return d != 0 ? d : a.compareTo(b);
      });
    return IntentPrediction(ranking, probs, known);
  }
}
