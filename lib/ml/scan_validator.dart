// Validasi kestabilan hasil Scan (SRS: hasil dinyatakan valid bila stabil ±1–2 detik).
// Dart murni. Kembaran class ScanValidator di agrolens_reference.py.

class ValidationEvent {
  final String key; // "status:label" frame yang memicu validasi
  final int startMs; // Waktu_Mulai_Deteksi
  final int validatedMs; // Waktu_Validasi
  final int frames;
  final double meanScore;

  const ValidationEvent(this.key, this.startMs, this.validatedMs, this.frames, this.meanScore);
}

class _Entry {
  final int t;
  final String key; // kelompok: indikasi dan dugaan penyakit yang sama dihitung satu hasil
  final String status;
  final double score;
  const _Entry(this.t, this.key, this.status, this.score);
}

class ScanValidator {
  final int stableMs;
  final int minFrames;
  final double agreeRatio;
  final double minMeanScore;

  final List<_Entry> _window = [];
  String? _dominantKey;
  int? _sinceMs;
  String? _validatedKey;
  int _streakFrames = 0; // v3: frame kandidat sejak mulai dominan (tidak dipangkas jendela)

  ScanValidator({
    this.stableMs = 1500,
    this.minFrames = 3,
    this.agreeRatio = 0.8,
    this.minMeanScore = 0.45,
  });

  /// Progres menuju valid (0..1), untuk indikator di UI.
  double progress(int nowMs) {
    if (_dominantKey == null || _sinceMs == null) return 0;
    if (_validatedKey == _dominantKey) return 1;
    final p = (nowMs - _sinceMs!) / stableMs;
    return p < 0 ? 0 : (p > 1 ? 1 : p);
  }

  bool get isValidated => _validatedKey != null && _validatedKey == _dominantKey;

  void reset() {
    _window.clear();
    _dominantKey = null;
    _sinceMs = null;
    _validatedKey = null;
    _streakFrames = 0;
  }

  /// Tambahkan hasil satu frame. Mengembalikan event tepat sekali saat hasil menjadi valid.
  ValidationEvent? add(int tMs, String status, String? label, double score) {
    // Skor yang naik-turun di sekitar ambang membuat status berganti indikasi <-> dugaan, padahal penyakitnya
    // sama. Kestabilan dinilai dari penyakitnya.
    final group = status == 'terindikasi' || status == 'waspada' ? 'penyakit' : status;
    final key = '$group:${label ?? 'None'}';
    _window.add(_Entry(tMs, key, status, score));
    _window.removeWhere((e) => tMs - e.t > stableMs);

    final counts = <String, int>{};
    for (final e in _window) {
      counts[e.key] = (counts[e.key] ?? 0) + 1;
    }
    var best = 0;
    for (final c in counts.values) {
      if (c > best) best = c;
    }
    final cand = counts[key] == best ? key : counts.entries.firstWhere((e) => e.value == best).key;
    final ratio = counts[cand]! / _window.length;
    if (cand.startsWith('tidak_pasti') || ratio < agreeRatio) {
      _dominantKey = null;
      _sinceMs = null;
      _validatedKey = null;
      _streakFrames = 0;
      return null;
    }
    if (cand != _dominantKey) {
      _dominantKey = cand;
      _sinceMs = tMs;
      _validatedKey = null;
      _streakFrames = 0;
    }
    if (key == cand) _streakFrames++;
    if (_validatedKey == cand) return null;
    // Hanya frame yang sesuai hasil stabil yang boleh memicu: hasil frame inilah yang ditampilkan dan disimpan.
    if (key != cand) return null;
    final same = _window.where((e) => e.key == cand).toList();
    final own = same.where((e) => e.status == status).length;
    if (own * 2 < same.length) return null; // status frame ini minoritas: tunggu frame berikutnya
    final mean = same.fold<double>(0, (a, e) => a + e.score) / same.length;
    if (tMs - _sinceMs! >= stableMs && _streakFrames >= minFrames && mean >= minMeanScore) {
      _validatedKey = cand;
      return ValidationEvent('$status:${label ?? 'None'}', _sinceMs!, tMs, _streakFrames, mean);
    }
    return null;
  }
}
