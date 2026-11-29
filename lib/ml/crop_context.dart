// Konteks tanaman untuk Plant Health Model v5 (kontrak data bagian 4). Dart murni.
//
// Umur varietas resmi ditulis dalam HARI SETELAH SEBAR (HSS). Untuk tanam pindah, HSS = HST + umur bibit.
// Fase (D = umur varietas dalam HSS; fase reproduktif ±35 hari, pemasakan ±30 hari di daerah tropis):
//   vegetatif   0 .. D-65
//   reproduktif D-65 .. D-30
//   pemasakan   D-30 .. D
//   lewat_umur  > D
// Tanpa varietas: acuan lama 110 HST (kHarvestDays) dipakai dan fase ditandai "perkiraan".

/// Acuan umur panen lama aplikasi (HST), sama dengan kHarvestDays di land.dart.
const int kDefaultHarvestHst = 110;

/// Umur bibit bawaan saat tanam pindah (hari).
const int kDefaultSeedlingAge = 21;

const Map<String, String> kNamaFase = {
  'vegetatif': 'vegetatif',
  'reproduktif': 'reproduktif (bunting–berbunga)',
  'pemasakan': 'pemasakan',
  'lewat_umur': 'melewati perkiraan umur panen',
  'tidak_diketahui': 'belum diketahui',
};

class CropContext {
  final int? hst; // hari setelah tanam; null = tanggal tanam kosong
  final int? hss; // hari setelah sebar
  final int? durationHss; // umur varietas (HSS) yang dipakai
  final String phase; // vegetatif | reproduktif | pemasakan | lewat_umur | tidak_diketahui
  final bool approx; // true = varietas belum diisi, fase memakai acuan 110 HST
  final String? variety;
  final String method; // pindah | tabela
  final String? landName;

  const CropContext({
    this.hst,
    this.hss,
    this.durationHss,
    this.phase = 'tidak_diketahui',
    this.approx = false,
    this.variety,
    this.method = 'pindah',
    this.landName,
  });

  static const unknown = CropContext();

  /// Perkiraan HST panen = D − umur bibit (mis. Inpari 32, 120 HSS, bibit 21 hari -> ±99 HST).
  int? get harvestHst => durationHss == null ? null : durationHss! - (hss != null && hst != null ? hss! - hst! : 0);

  factory CropContext.fromPlanting(
    DateTime? plantingDate,
    DateTime now, {
    String? variety,
    int? durationHss,
    String method = 'pindah',
    int? seedlingAge,
    String? landName,
  }) {
    if (plantingDate == null) {
      return CropContext(variety: variety, method: method, landName: landName);
    }
    final today = DateTime(now.year, now.month, now.day);
    final p = DateTime(plantingDate.year, plantingDate.month, plantingDate.day);
    var hst = today.difference(p).inDays;
    if (hst < 0) hst = 0;
    final seed = method == 'tabela' ? 0 : (seedlingAge ?? kDefaultSeedlingAge);
    final hss = hst + seed;
    final approx = durationHss == null || durationHss <= 0;
    final d = approx ? kDefaultHarvestHst + seed : durationHss;
    return CropContext(
      hst: hst,
      hss: hss,
      durationHss: d,
      phase: phaseOf(hss, d),
      approx: approx,
      variety: variety,
      method: method,
      landName: landName,
    );
  }
}

/// Fase dari HSS dan umur varietas D (HSS).
String phaseOf(int hss, int d) {
  if (hss > d) return 'lewat_umur';
  if (hss >= d - 30) return 'pemasakan';
  if (hss >= d - 65) return 'reproduktif';
  return 'vegetatif';
}

/// Sumber konteks tanaman (lahan aktif).
abstract class CropSource {
  CropContext current(DateTime now);
}

class NoCropSource implements CropSource {
  const NoCropSource();

  @override
  CropContext current(DateTime now) => CropContext.unknown;
}

class FixedCropSource implements CropSource {
  final CropContext ctx;
  const FixedCropSource(this.ctx);

  @override
  CropContext current(DateTime now) => ctx;
}
