// Entitas Lahan (SRS 4.3 ERD no. 2): ID_Lahan, Nama_Lahan, Luas, Lokasi, Deskripsi.
// Tanggal tanam disimpan bersama lahan karena dipakai untuk hari setelah tanam (HST) dan jadwal panen.
// Disimpan di perangkat dan di Realtime Database `users/{uid}/lands/{id}` (database.rules.json).

/// Umur panen yang dipakai aplikasi (hari setelah tanam), sama dengan bar "hari menuju panen" di Monitor.
const kHarvestDays = 110;

class Land {
  final String id;
  final String name, location, desc;
  final double area; // hektare
  final DateTime? plant; // tanggal tanam (opsional)
  const Land({required this.id, required this.name, required this.area, this.location = '', this.desc = '', this.plant});

  Map<String, dynamic> toJson() => {
        'name': name,
        'area': area,
        if (location.isNotEmpty) 'location': location,
        if (desc.isNotEmpty) 'desc': desc,
        if (plant != null) 'plant': dateKey(plant!),
      };

  factory Land.fromJson(String id, Map<String, dynamic> j) => Land(
        id: id,
        name: (j['name'] as String?) ?? 'Lahan',
        area: (j['area'] as num?)?.toDouble() ?? 0,
        location: (j['location'] as String?) ?? '',
        desc: (j['desc'] as String?) ?? '',
        plant: j['plant'] is String ? DateTime.tryParse(j['plant'] as String) : null,
      );

  /// "2 ha", "0,5 ha", "1,25 ha".
  String get areaText {
    final s = area == area.roundToDouble() ? area.toStringAsFixed(0) : area.toStringAsFixed(2).replaceFirst(RegExp(r'0+$'), '');
    return '${s.replaceAll('.', ',')} ha';
  }

  /// Hari setelah tanam (0..kHarvestDays); null bila tanggal tanam belum diisi.
  int? daysSincePlanting(DateTime now) {
    final p = plant;
    if (p == null) return null;
    final d = DateTime(now.year, now.month, now.day).difference(DateTime(p.year, p.month, p.day)).inDays;
    return d < 0 ? 0 : (d > kHarvestDays ? kHarvestDays : d);
  }

  /// Sisa hari menuju perkiraan panen; null bila tanggal tanam belum diisi.
  int? daysToHarvest(DateTime now) {
    final d = daysSincePlanting(now);
    return d == null ? null : kHarvestDays - d;
  }
}

/// "2026-08-14" (tanggal saja, tanpa jam/zona).
String dateKey(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Validasi formulir lahan. null = valid; selain itu pesan kesalahan (FR-08: pesan jelas).
String? validateLand({required String name, required String area, String location = '', String desc = ''}) {
  if (name.trim().isEmpty) return 'Nama lahan wajib diisi.';
  if (name.trim().length > 80) return 'Nama lahan maksimal 80 karakter.';
  final a = parseArea(area);
  if (a == null) return 'Luas lahan harus berupa angka (hektare), mis. 2 atau 0,5.';
  if (a <= 0 || a > 10000) return 'Luas lahan harus lebih dari 0 dan paling besar 10.000 ha.';
  if (location.trim().length > 120) return 'Lokasi maksimal 120 karakter.';
  if (desc.trim().length > 300) return 'Deskripsi maksimal 300 karakter.';
  return null;
}

/// "2", "0,5", "1.25" -> double; null bila bukan angka.
double? parseArea(String s) => double.tryParse(s.trim().replaceAll(',', '.'));
