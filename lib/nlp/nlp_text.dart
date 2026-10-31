// Preprocessing teks bahasa Indonesia untuk Ask AgroLens (Dart murni, tanpa Flutter).
// Kembaran Preprocessor/Stemmer di nlp_reference.py; keluaran dicocokkan oleh test/nlp/nlp_test.dart.
//
// Alur: case folding -> rapikan huruf berulang -> tokenisasi -> normalisasi kata tidak baku
//       -> koreksi ejaan (jarak OSA) -> stemming (kamus kata dasar) -> penanda stopword.

final RegExp kTokenRe = RegExp(r'[a-z]+|[0-9]+(?:[.,][0-9]+)?');
final RegExp kAlphaRe = RegExp(r'^[a-z]+$');
final RegExp _repeatRe = RegExp(r'([a-z])\1{2,}'); // "halooo" -> "halo"

const List<String> kEntityTypes = ['penyakit', 'parameter', 'aspek'];

/// Jarak optimal string alignment (Damerau-Levenshtein terbatas).
int osaDistance(String a, String b) {
  final la = a.length, lb = b.length;
  final d = List.generate(la + 1, (_) => List<int>.filled(lb + 1, 0));
  for (var i = 0; i <= la; i++) {
    d[i][0] = i;
  }
  for (var j = 0; j <= lb; j++) {
    d[0][j] = j;
  }
  for (var i = 1; i <= la; i++) {
    for (var j = 1; j <= lb; j++) {
      final cost = a[i - 1] == b[j - 1] ? 0 : 1;
      var v = d[i - 1][j] + 1;
      if (d[i][j - 1] + 1 < v) v = d[i][j - 1] + 1;
      if (d[i - 1][j - 1] + cost < v) v = d[i - 1][j - 1] + cost;
      if (i > 1 && j > 1 && a[i - 1] == b[j - 2] && a[i - 2] == b[j - 1] && d[i - 2][j - 2] + 1 < v) {
        v = d[i - 2][j - 2] + 1;
      }
      d[i][j] = v;
    }
  }
  return d[la][lb];
}

/// Stemmer berbasis kamus kata dasar (penyederhanaan Nazief-Adriani) + bentuk lisan (ng-, ny-, -in).
class IndonesianStemmer {
  static const List<String> _particles = ['lah', 'kah', 'tah', 'pun'];
  static const List<String> _possessives = ['nya', 'ku', 'mu'];
  static const List<String> _derivational = ['kan', 'an', 'i', 'in'];
  static const List<(String, List<String>)> _prefixRules = [
    ('memper', ['']), ('meng', ['', 'k']), ('meny', ['s']), ('mem', ['p', '']), ('men', ['', 't']), ('me', ['']),
    ('peng', ['', 'k']), ('peny', ['s']), ('pem', ['p', '']), ('pen', ['', 't']), ('per', ['']), ('pe', ['']),
    ('ber', ['']), ('be', ['']), ('ter', ['']), ('di', ['']), ('ke', ['']), ('se', ['']),
    ('nge', ['']), ('ng', ['', 'k']), ('ny', ['s', 'c']),
  ];

  final Set<String> roots;
  final Map<String, String> _cache = {};
  IndonesianStemmer(this.roots);

  String stem(String w) => _cache.putIfAbsent(w, () => _stem(w));

  String _stem(String w) {
    if (w.length <= 3 || roots.contains(w) || !kAlphaRe.hasMatch(w)) return w;
    var s = w;
    for (final suf in _particles) {
      if (s.endsWith(suf) && s.length - suf.length >= 3) {
        s = s.substring(0, s.length - suf.length);
        break;
      }
    }
    if (roots.contains(s)) return s;
    for (final suf in _possessives) {
      if (s.endsWith(suf) && s.length - suf.length >= 3) {
        s = s.substring(0, s.length - suf.length);
        break;
      }
    }
    if (roots.contains(s)) return s;
    final bases = <String>[s];
    for (final suf in _derivational) {
      if (s.endsWith(suf) && s.length - suf.length >= 3) bases.add(s.substring(0, s.length - suf.length));
    }
    for (final b in bases) {
      if (roots.contains(b)) return b;
    }
    for (final b in bases) {
      final r = _stripPrefix(b, 0);
      if (r != null) return r;
    }
    return s;
  }

  String? _stripPrefix(String b, int depth) {
    for (final (p, recodes) in _prefixRules) {
      if (!b.startsWith(p) || b.length - p.length < 2) continue;
      final rest = b.substring(p.length);
      for (final rc in recodes) {
        final c = rc + rest;
        if (c.length < 3) continue;
        if (roots.contains(c)) return c;
        if (depth < 1) {
          final r = _stripPrefix(c, depth + 1);
          if (r != null) return r;
        }
      }
    }
    return null;
  }
}

/// Hasil preprocessing satu kalimat.
class ProcessedText {
  final List<String> tokens; // token ternormalisasi
  final List<String> stems; // kata dasar per token
  final List<int> contentIdx; // indeks token isi (bukan stopword/angka)
  const ProcessedText(this.tokens, this.stems, this.contentIdx);
}

class TextPreprocessor {
  final Map<String, String> norm;
  final Set<String> stop;
  final Set<String> generic;
  late final IndonesianStemmer stemmer;
  late final Set<String> vocab;
  late final List<String> _vocabSorted;
  final Map<String, int> freq = {};
  final Map<String, String> _fuzzyCache = {};

  /// [entitySynonyms]: semua frasa sinonim entitas (kata-katanya ikut menjadi kata dasar).
  TextPreprocessor({
    required this.norm,
    required List<String> stopwords,
    required List<String> genericWords,
    required List<String> rootWords,
    required List<String> entitySynonyms,
    required List<String> corpusTexts,
  })  : stop = stopwords.toSet(),
        generic = genericWords.toSet() {
    final base = rootWords.toSet();
    final baseStemmer = IndonesianStemmer(base);
    final roots = <String>{...base};
    for (final syn in entitySynonyms) {
      for (final m in kTokenRe.allMatches(syn.toLowerCase())) {
        final t = m.group(0)!;
        if (!kAlphaRe.hasMatch(t)) continue;
        final r = baseStemmer.stem(t);
        roots.add(base.contains(r) ? r : t);
      }
    }
    stemmer = IndonesianStemmer(roots);
    for (final text in corpusTexts) {
      for (final t in normalizeTokens(text)) {
        freq[t] = (freq[t] ?? 0) + 1;
      }
    }
    final v = <String>{...freq.keys, ...roots, ...stop};
    for (final rep in norm.values) {
      v.addAll(rep.split(' '));
    }
    vocab = v;
    _vocabSorted = v.where((w) => w.length >= 3 && kAlphaRe.hasMatch(w)).toList()..sort();
  }

  Set<String> get roots => stemmer.roots;

  List<String> normalizeTokens(String text) {
    final lower = text.toLowerCase().replaceAllMapped(_repeatRe, (m) => m.group(1)!);
    final out = <String>[];
    for (final m in kTokenRe.allMatches(lower)) {
      final t = m.group(0)!;
      final rep = norm[t];
      if (rep != null) {
        out.addAll(rep.split(' '));
      } else {
        out.add(t);
      }
    }
    return out;
  }

  /// Koreksi salah ketik ke kata terdekat di kosakata (huruf awal sama, jarak 1, atau 2 untuk kata >8 huruf).
  String correct(String t) => _fuzzyCache.putIfAbsent(t, () {
        if (t.length < 6 || !kAlphaRe.hasMatch(t) || vocab.contains(t) || roots.contains(stemmer.stem(t))) return t;
        final maxd = t.length <= 8 ? 1 : 2;
        String? best;
        int? bestD, bestF;
        for (final w in _vocabSorted) {
          if (w[0] != t[0] || (w.length - t.length).abs() > maxd) continue;
          final d = osaDistance(t, w);
          if (d > maxd) continue;
          final f = freq[w] ?? 0;
          // kunci urut: jarak terkecil, frekuensi terbesar, lalu abjad (daftar sudah urut abjad)
          if (best == null || d < bestD! || (d == bestD && f > bestF!)) {
            best = w;
            bestD = d;
            bestF = f;
          }
        }
        return best ?? t;
      });

  ProcessedText process(String text, {bool fuzzy = true}) {
    var tokens = normalizeTokens(text);
    if (fuzzy) tokens = [for (final t in tokens) correct(t)];
    final stems = [for (final t in tokens) stemmer.stem(t)];
    final content = <int>[
      for (var i = 0; i < tokens.length; i++)
        if (!stop.contains(tokens[i]) && kAlphaRe.hasMatch(tokens[i])) i,
    ];
    return ProcessedText(tokens, stems, content);
  }
}
