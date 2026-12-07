// Hapus notifikasi: satu per satu, terpilih (checklist), dan semua; tetap terhapus setelah data cloud dimuat.
import 'package:agrolens_v1/screens/notifications.dart';
import 'package:agrolens_v1/state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

NotifItem _n(int id) => NotifItem(id, 'Notif $id', 'isi $id', 'ok', 'plant', DateTime(2026, 12, 1, id));

Map<String, dynamic> _remote(List<NotifItem> ns) => {
      'profile': {'name': 'Petani', 'email': 'a@b.c'},
      'notifs': {for (final n in ns) '${n.id}': n.toJson()},
    };

List<String> _titles(AppState a) => [for (final n in a.notifs) n.title];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({'records': '[]', 'notifs': '[]', 'threads': '[]'}));

  test('deleteNotifs menghapus id yang dipilih saja', () async {
    final a = AppState();
    await a.load(cloud: false);
    a.notifs = [_n(3), _n(2), _n(1)];
    a.deleteNotifs({1, 3, 99});
    expect(_titles(a), ['Notif 2']);
    a.deleteNotifs({for (final n in a.notifs) n.id});
    expect(a.notifs, isEmpty);
  });

  test('notifikasi yang dihapus (offline) tidak muncul lagi saat data cloud dimuat', () async {
    final a = AppState();
    await a.load(cloud: false);
    a.applyRemote(_remote([_n(1), _n(2), _n(3)]), uid: 'u1');
    a.deleteNotifs({1, 2});
    await Future<void>.delayed(const Duration(milliseconds: 20));
    final b = AppState(); // aplikasi dibuka lagi, server belum menerima penghapusan
    await b.load(cloud: false);
    b.applyRemote(_remote([_n(1), _n(2), _n(3), _n(4)]), uid: 'u1');
    expect(_titles(b), ['Notif 4', 'Notif 3']);
  });

  test('percakapan yang dihapus (offline) tidak muncul lagi saat data cloud dimuat', () async {
    final a = AppState();
    await a.load(cloud: false);
    Map<String, dynamic> remote(List<int> ids) => {
          'profile': {'name': 'Petani', 'email': 'a@b.c'},
          'threads': {for (final i in ids) 'c$i': _t(i).toJson()},
        };
    a.applyRemote(remote([1, 2]), uid: 'u1');
    a.deleteThreads({'c1'});
    await Future<void>.delayed(const Duration(milliseconds: 20));
    final b = AppState();
    await b.load(cloud: false);
    b.applyRemote(remote([1, 2]), uid: 'u1');
    expect([for (final c in b.threads) c.id], ['c2']);
  });

  group('halaman Notifikasi', () {
    Future<void> open(WidgetTester t, int count) async {
      await t.runAsync(() => app.load(cloud: false));
      app.notifs = [for (var i = count; i >= 1; i--) _n(i)];
      await t.binding.setSurfaceSize(const Size(420, 900));
      await t.pumpWidget(const MaterialApp(home: NotificationsPage()));
      await t.pump();
    }

    Future<void> confirm(WidgetTester t) async {
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(TextButton, 'Hapus'));
      await t.pumpAndSettle();
    }

    testWidgets('Hapus semua', (t) async {
      await open(t, 3);
      await t.tap(find.byKey(const Key('sel_delete_all')));
      await confirm(t);
      expect(app.notifs, isEmpty);
      expect(find.text('Belum ada notifikasi.'), findsOneWidget);
    });

    testWidgets('Pilih lalu centang beberapa lalu Hapus', (t) async {
      await open(t, 3);
      await t.tap(find.byKey(const Key('sel_select')));
      await t.pump();
      expect((t.widget<Material>(find.byKey(const Key('sel_delete'))).child as InkWell).onTap, isNull); // belum ada yang dicentang
      await t.tap(find.text('Notif 1'));
      await t.tap(find.text('Notif 3'));
      await t.pump();
      expect(find.text('2 dipilih'), findsOneWidget);
      await t.tap(find.byKey(const Key('sel_delete')));
      await confirm(t);
      expect(_titles(app), ['Notif 2']);
      expect(find.byKey(const Key('sel_cancel')), findsNothing); // keluar dari mode pilih
    });

    testWidgets('Pilih semua lalu Hapus; Batal tidak menghapus', (t) async {
      await open(t, 4);
      await t.longPress(find.text('Notif 2')); // tekan lama juga masuk mode pilih
      await t.pump();
      expect(find.text('1 dipilih'), findsOneWidget);
      await t.tap(find.byKey(const Key('sel_select_all')));
      await t.pump();
      expect(find.text('4 dipilih'), findsOneWidget);
      await t.tap(find.byKey(const Key('sel_delete')));
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(TextButton, 'Batal'));
      await t.pumpAndSettle();
      expect(app.notifs, hasLength(4));
      await t.tap(find.byKey(const Key('sel_delete')));
      await confirm(t);
      expect(app.notifs, isEmpty);
    });

    testWidgets('tab Chat: centang lalu Hapus, Hapus semua, notifikasi tidak tersentuh', (t) async {
      await open(t, 2);
      app.threads = [for (var i = 3; i >= 1; i--) _t(i)];
      await t.tap(find.text('Chat'));
      await t.pump();
      await t.tap(find.byKey(const Key('sel_select')));
      await t.pump();
      await t.tap(find.text('Chat 2'));
      await t.pump();
      expect(find.text('1 dipilih'), findsOneWidget);
      await t.tap(find.byKey(const Key('sel_delete')));
      await t.pumpAndSettle();
      expect(find.text('Hapus 1 percakapan?'), findsOneWidget);
      await confirm(t);
      expect([for (final c in app.threads) c.title], ['Chat 3', 'Chat 1']);
      await t.tap(find.byKey(const Key('sel_delete_all')));
      await confirm(t);
      expect(app.threads, isEmpty);
      expect(find.text('Belum ada percakapan.'), findsOneWidget);
      expect(app.notifs, hasLength(2));
    });

    testWidgets('pindah tab keluar dari mode pilih', (t) async {
      await open(t, 2);
      app.threads = [_t(1)];
      await t.tap(find.byKey(const Key('sel_select')));
      await t.tap(find.text('Notif 1'));
      await t.pump();
      await t.tap(find.text('Chat'));
      await t.pump();
      expect(find.byKey(const Key('sel_cancel')), findsNothing);
      expect(find.byKey(const Key('sel_select')), findsOneWidget);
    });
  });
}

ChatThread _t(int i) => ChatThread('c$i', 'Chat $i', DateTime(2026, 12, 1, i), [(true, 'tanya $i'), (false, 'jawab $i')]);
