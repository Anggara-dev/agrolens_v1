// Hasil Scan yang dibuat saat offline tidak boleh hilang saat data cloud dimuat kembali.
import 'package:agrolens_v1/data.dart';
import 'package:agrolens_v1/land.dart';
import 'package:agrolens_v1/ml/plant_health_model.dart' show PlantHealthConfig;
import 'package:agrolens_v1/state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

ScanRecord _rec(int day) => ScanRecord(time: DateTime(2026, 11, day, 8), title: 'Scan $day', status: 'normal', note: '', score: 90, maturity: 50, pest: false, spot: 90);

Map<String, dynamic> _remote(List<ScanRecord> rs) => {
      'profile': {'name': 'Petani', 'email': 'a@b.c'},
      'records': {for (final r in rs) '${r.time.millisecondsSinceEpoch}': r.toJson()},
    };

Future<AppState> _open() async {
  final a = AppState();
  await a.load(cloud: false);
  return a;
}

Future<void> _settle() => Future<void>.delayed(const Duration(milliseconds: 20));

List<String> _titles(AppState a) => [for (final r in a.records) r.title];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({'records': '[]', 'notifs': '[]', 'threads': '[]'}));

  test('scan offline setelah aplikasi dibuka ulang digabung dengan data cloud', () async {
    final a = await _open();
    a.applyRemote(_remote([_rec(1)]), uid: 'u1');
    await _settle();
    final b = await _open(); // dibuka lagi tanpa internet
    b.update(() => b.records.insert(0, _rec(2)));
    await _settle();
    final c = await _open(); // ditutup, dibuka lagi, lalu internet kembali; perangkat lain menambah scan 3
    c.applyRemote(_remote([_rec(1), _rec(3)]), uid: 'u1');
    expect(_titles(c), ['Scan 3', 'Scan 2', 'Scan 1']);
  });

  test('riwayat yang dihapus saat offline tetap terhapus; yang dihapus di perangkat lain ikut hilang', () async {
    final a = await _open();
    a.applyRemote(_remote([_rec(1), _rec(2), _rec(3)]), uid: 'u1');
    a.update(() => a.records.removeWhere((r) => r.title == 'Scan 1'));
    await _settle();
    final b = await _open();
    b.applyRemote(_remote([_rec(1), _rec(3)]), uid: 'u1'); // Scan 2 dihapus di perangkat lain
    expect(_titles(b), ['Scan 3']);
  });

  test('data lahan yang ditambah saat offline tidak hilang', () async {
    final a = await _open();
    a.applyRemote(_remote([]), uid: 'u1');
    a.saveLand(const Land(id: 'L1', name: 'Sawah', area: 1));
    a.applyRemote(_remote([]), uid: 'u1');
    expect(a.land?.name, 'Sawah');
  });

  test('data akun lain di perangkat tidak terbawa', () async {
    final a = await _open();
    a.applyRemote(_remote([_rec(1)]), uid: 'u1');
    a.update(() => a.records.insert(0, _rec(2)));
    a.applyRemote(_remote([_rec(5)]), uid: 'u2');
    expect(_titles(a), ['Scan 5']);
  });

  test('tanpa tanggal tanam, umur tanaman tidak dikarang', () async {
    final a = await _open();
    expect(a.daysSincePlanting, isNull);
    a.saveLand(const Land(id: 'L1', name: 'Sawah', area: 1));
    expect(a.daysSincePlanting, isNull);
  });

  test('batas kelembapan tanah Monitor sama dengan PHM', () {
    expect(specOf('soil').lo, const PlantHealthConfig().soilDry);
    expect(specOf('soil').hi, const PlantHealthConfig().soilSaturated);
  });
}
