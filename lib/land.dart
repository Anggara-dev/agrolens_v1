// Entitas Lahan (SRS 4.3 ERD no. 2): ID_Lahan, Nama_Lahan, Luas, Lokasi, Deskripsi.
// Tanggal tanam disimpan bersama lahan karena dipakai untuk hari setelah tanam (HST) dan jadwal panen.
// Disimpan di perangkat dan di Realtime Database `users/{uid}/lands/{id}` (database.rules.json).

import 'l10n.dart';

/// Umur panen acuan (hari setelah tanam) bila umur varietas lahan belum diisi. Lihat [Land.harvestDays].
const kHarvestDays = 110;

class Land {
  final String id;
  final String name, location, desc;
  final double area; // hektare
  final DateTime? plant; // tanggal tanam (opsional)
  // ---- PHM v5: konteks tanaman (kontrak data bagian 4) ----
  final String variety; // nama varietas, mis. "Inpari 32" ('' = belum diisi)
  final int? durationHss; // umur varietas dalam hari setelah sebar (HSS)
  final String method; // 'pindah' (tanam pindah) | 'tabela' (tanam benih langsung)
  final int? seedlingAge; // umur bibit saat tanam pindah (hari); null = bawaan 21
  const Land({
    required this.id,
    required this.name,
    required this.area,
    this.location = '',
    this.desc = '',
    this.plant,
    this.variety = '',
    this.durationHss,
    this.method = 'pindah',
    this.seedlingAge,
  });

  /// Umur bibit efektif (0 untuk tabela).
  int get effectiveSeedlingAge => method == 'tabela' ? 0 : (seedlingAge ?? 21);

  /// Umur panen lahan ini dalam HST: umur varietas (HSS) dikurangi umur bibit, sama dengan PHM
  /// (`CropContext.harvestHst`); tanpa umur varietas memakai acuan [kHarvestDays].
  int get harvestDays => durationHss == null || durationHss! <= 0 ? kHarvestDays : durationHss! - effectiveSeedlingAge;

  Map<String, dynamic> toJson() => {
        'name': name,
        'area': area,
        if (location.isNotEmpty) 'location': location,
        if (desc.isNotEmpty) 'desc': desc,
        if (plant != null) 'plant': dateKey(plant!),
        if (variety.isNotEmpty) 'variety': variety,
        if (durationHss != null) 'durHss': durationHss,
        if (method != 'pindah') 'method': method,
        if (seedlingAge != null) 'seedAge': seedlingAge,
      };

  factory Land.fromJson(String id, Map<String, dynamic> j) => Land(
        id: id,
        name: (j['name'] as String?) ?? 'Lahan',
        area: (j['area'] as num?)?.toDouble() ?? 0,
        location: (j['location'] as String?) ?? '',
        desc: (j['desc'] as String?) ?? '',
        plant: j['plant'] is String ? DateTime.tryParse(j['plant'] as String) : null,
        variety: (j['variety'] as String?) ?? '',
        durationHss: (j['durHss'] as num?)?.toInt(),
        method: j['method'] == 'tabela' ? 'tabela' : 'pindah',
        seedlingAge: (j['seedAge'] as num?)?.toInt(),
      );

  /// "2 ha", "0,5 ha", "1,25 ha".
  String get areaText {
    final s = area == area.roundToDouble() ? area.toStringAsFixed(0) : area.toStringAsFixed(2).replaceFirst(RegExp(r'0+$'), '');
    return '${isEn ? s : s.replaceAll('.', ',')} ha';
  }

  /// Hari setelah tanam (tidak dibatasi umur panen); null bila tanggal tanam belum diisi.
  int? daysSincePlanting(DateTime now) {
    final p = plant;
    if (p == null) return null;
    final d = DateTime(now.year, now.month, now.day).difference(DateTime(p.year, p.month, p.day)).inDays;
    return d < 0 ? 0 : d;
  }

  /// Sisa hari menuju perkiraan panen (paling kecil 0); null bila tanggal tanam belum diisi.
  int? daysToHarvest(DateTime now) {
    final d = daysSincePlanting(now);
    return d == null ? null : (d > harvestDays ? 0 : harvestDays - d);
  }
}

/// "2026-08-14" (tanggal saja, tanpa jam/zona).
String dateKey(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Validasi formulir lahan. null = valid; selain itu pesan kesalahan (FR-08: pesan jelas).
String? validateLand({
  required String name,
  required String area,
  String location = '',
  String desc = '',
  String variety = '',
  String durationHss = '',
  String seedlingAge = '',
}) {
  if (name.trim().isEmpty) return tr('Nama lahan wajib diisi.', 'Field name is required.');
  if (name.trim().length > 80) return tr('Nama lahan maksimal 80 karakter.', 'Field name can be at most 80 characters.');
  final a = parseArea(area);
  if (a == null) return tr('Luas lahan harus berupa angka (hektare), mis. 2 atau 0,5.', 'Field area must be a number (hectares), e.g. 2 or 0.5.');
  if (a <= 0 || a > 10000) return tr('Luas lahan harus lebih dari 0 dan paling besar 10.000 ha.', 'Field area must be greater than 0 and at most 10,000 ha.');
  if (location.trim().length > 120) return tr('Lokasi maksimal 120 karakter.', 'Location can be at most 120 characters.');
  if (desc.trim().length > 300) return tr('Deskripsi maksimal 300 karakter.', 'Description can be at most 300 characters.');
  if (variety.trim().length > 60) return tr('Nama varietas maksimal 60 karakter.', 'Variety name can be at most 60 characters.');
  if (durationHss.trim().isNotEmpty) {
    final d = int.tryParse(durationHss.trim());
    if (d == null || d < 70 || d > 200) return tr('Umur varietas harus bilangan bulat 70–200 hari setelah sebar.', 'Variety duration must be a whole number of 70–200 days after sowing.');
  }
  if (seedlingAge.trim().isNotEmpty) {
    final d = int.tryParse(seedlingAge.trim());
    if (d == null || d < 0 || d > 45) return tr('Umur bibit harus bilangan bulat 0–45 hari.', 'Seedling age must be a whole number of 0–45 days.');
  }
  return null;
}

/// "2", "0,5", "1.25" -> double; null bila bukan angka.
double? parseArea(String s) => double.tryParse(s.trim().replaceAll(',', '.'));
