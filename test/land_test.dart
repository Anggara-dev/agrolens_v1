// Entitas Lahan (SRS ERD): penyimpanan, validasi formulir, HST, dan sisa hari panen.
import 'package:agrolens_v1/land.dart';
import 'package:agrolens_v1/ml/crop_context.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('JSON bolak-balik sama dengan yang disimpan di users/{uid}/lands/{id}', () {
    final l = Land(id: '1730000000000', name: 'Sawah Utara', area: 2, location: 'Wajo, Sulawesi Selatan', desc: 'Ciherang', plant: DateTime(2026, 8, 14));
    final j = l.toJson();
    expect(j, {'name': 'Sawah Utara', 'area': 2.0, 'location': 'Wajo, Sulawesi Selatan', 'desc': 'Ciherang', 'plant': '2026-08-14'});
    final back = Land.fromJson('1730000000000', j);
    expect(back.name, 'Sawah Utara');
    expect(back.area, 2);
    expect(back.plant, DateTime(2026, 8, 14));
    // kolom opsional kosong tidak dikirim (sesuai database.rules.json)
    expect(const Land(id: 'x', name: 'A', area: 1).toJson().keys, ['name', 'area']);
  });

  test('PHM v5: varietas, umur varietas (HSS), cara tanam, dan umur bibit', () {
    final l = Land(id: '1', name: 'A', area: 1, plant: DateTime(2026, 8, 14), variety: 'Inpari 32', durationHss: 120, seedlingAge: 21);
    final j = l.toJson();
    expect(j['variety'], 'Inpari 32');
    expect(j['durHss'], 120);
    expect(j.containsKey('method'), isFalse); // bawaan 'pindah' tidak dikirim
    final back = Land.fromJson('1', {...j, 'method': 'tabela'});
    expect(back.durationHss, 120);
    expect(back.method, 'tabela');
    expect(back.effectiveSeedlingAge, 0);
    expect(validateLand(name: 'A', area: '1', durationHss: '120', seedlingAge: '21'), isNull);
    expect(validateLand(name: 'A', area: '1', durationHss: '12'), contains('70–200'));
    expect(validateLand(name: 'A', area: '1', seedlingAge: '60'), contains('0–45'));
  });

  test('luas ditampilkan dengan koma desimal', () {
    expect(const Land(id: 'a', name: 'A', area: 2).areaText, '2 ha');
    expect(const Land(id: 'a', name: 'A', area: 0.5).areaText, '0,5 ha');
    expect(const Land(id: 'a', name: 'A', area: 1.25).areaText, '1,25 ha');
  });

  test('HST dan sisa hari menuju panen dari tanggal tanam', () {
    final l = Land(id: 'a', name: 'A', area: 1, plant: DateTime(2026, 8, 1));
    expect(l.daysSincePlanting(DateTime(2026, 8, 1, 9)), 0);
    expect(l.daysSincePlanting(DateTime(2026, 10, 31, 17)), 91);
    expect(l.daysToHarvest(DateTime(2026, 10, 31)), kHarvestDays - 91);
    expect(l.daysSincePlanting(DateTime(2027, 3, 1)), 212); // umur sebenarnya, walau lewat masa panen
    expect(l.daysToHarvest(DateTime(2027, 3, 1)), 0);
    expect(const Land(id: 'b', name: 'B', area: 1).daysSincePlanting(DateTime(2026, 10, 31)), isNull);
  });

  test('umur panen mengikuti umur varietas, sama dengan PHM', () {
    final p = DateTime(2026, 8, 1), now = DateTime(2026, 10, 31);
    final pindah = Land(id: 'a', name: 'A', area: 1, plant: p, durationHss: 120, seedlingAge: 21);
    final tabela = Land(id: 'b', name: 'B', area: 1, plant: p, durationHss: 120, method: 'tabela');
    expect(pindah.harvestDays, 99);
    expect(tabela.harvestDays, 120);
    expect(Land(id: 'c', name: 'C', area: 1, plant: p).harvestDays, kHarvestDays);
    expect(pindah.daysToHarvest(now), 8);
    for (final l in [pindah, tabela]) {
      final c = CropContext.fromPlanting(p, now, durationHss: l.durationHss, method: l.method, seedlingAge: l.seedlingAge);
      expect(c.harvestHst, l.harvestDays);
    }
  });

  test('validasi formulir lahan memberi pesan yang jelas', () {
    expect(validateLand(name: 'Sawah', area: '2'), isNull);
    expect(validateLand(name: 'Sawah', area: '0,5'), isNull);
    expect(validateLand(name: ' ', area: '2'), 'Nama lahan wajib diisi.');
    expect(validateLand(name: 'Sawah', area: 'dua'), contains('harus berupa angka'));
    expect(validateLand(name: 'Sawah', area: '0'), contains('lebih dari 0'));
    expect(validateLand(name: 'Sawah', area: '2', location: 'x' * 121), 'Lokasi maksimal 120 karakter.');
    expect(parseArea('1,25'), 1.25);
    expect(parseArea('abc'), isNull);
  });
}
