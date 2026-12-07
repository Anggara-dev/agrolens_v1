// Sinkron per item ke Realtime Database (NFR-15): hanya data yang berubah yang dikirim.
import 'package:agrolens_v1/sync_diff.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final rec = {'t': '2026-10-31T09:00:00.000', 'score': 87, 'temp': 28.0};

  test('tidak ada perubahan -> tidak ada yang dikirim', () {
    final s = {'profile': {'name': 'A', 'email': 'a@b.c'}, 'records/1': rec};
    expect(diffUpdates(s, Map.of(s)), isEmpty);
  });

  test('riwayat baru hanya mengirim item itu, bukan seluruh riwayat', () {
    final before = {'records/1': rec};
    final after = {'records/1': rec, 'records/2': {'t': 'x', 'score': 90}};
    expect(diffUpdates(before, after), {'records/2': {'t': 'x', 'score': 90}});
  });

  test('item yang dihapus dikirim sebagai null', () {
    expect(diffUpdates({'notifs/5': {'id': 5}, 'activeLand': 'L1'}, {'activeLand': null}), {'notifs/5': null, 'activeLand': null});
  });

  test('urutan kunci & 28.0 vs 28 dari server dianggap sama', () {
    final fromServer = flattenUserNode({
      'profile': {'email': 'a@b.c', 'name': 'A'},
      'records': {'1': {'temp': 28, 'score': 87, 't': '2026-10-31T09:00:00.000'}},
    });
    expect(diffUpdates(fromServer, {'profile': {'name': 'A', 'email': 'a@b.c'}, 'records/1': rec}), isEmpty);
  });

  test('pendingUpdates: hanya koleksi dan lahan aktif; base tidak diketahui = tidak ada', () {
    final local = {'profile': {'name': 'B'}, 'records/2': rec, 'activeLand': 'L1'};
    expect(pendingUpdates(null, local), isEmpty);
    expect(pendingUpdates({'profile': {'name': 'A'}, 'records/1': rec}, local), {'records/1': null, 'records/2': rec});
    expect(pendingUpdates({'activeLand': 'L0'}, {'activeLand': 'L1'}), {'activeLand': 'L1'});
  });

  test('applyUpdates: menambah, mengganti, menghapus', () {
    expect(applyUpdates({'a': 1, 'b': 2}, {'a': null, 'b': 3, 'c': 4}), {'b': 3, 'c': 4});
  });

  test('flattenUserNode memecah node koleksi per item', () {
    final f = flattenUserNode({'records': {'1': 1, '2': 2}, 'lands': {'L1': {'name': 'A'}}, 'activeLand': 'L1'});
    expect(f.keys.toSet(), {'records/1', 'records/2', 'lands/L1', 'activeLand'});
    expect(flattenUserNode(null), isEmpty);
  });
}
