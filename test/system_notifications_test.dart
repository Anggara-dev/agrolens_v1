import 'package:agrolens_v1/land.dart';
import 'package:agrolens_v1/push_service.dart';
import 'package:agrolens_v1/system_notifications.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('pengingat scan harian terjadwal', () {
    test('sebelum pukul 07.00 tanpa scan: mulai hari ini, 7 hari', () {
      final t = scanReminderTimes(DateTime(2026, 11, 29, 6, 30), scannedToday: false);
      expect(t.length, 7);
      expect(t.first, DateTime(2026, 11, 29, 7));
      expect(t.last, DateTime(2026, 12, 5, 7));
    });

    test('sudah scan hari ini atau sudah lewat pukul 07.00: mulai besok', () {
      expect(scanReminderTimes(DateTime(2026, 11, 29, 6), scannedToday: true).first, DateTime(2026, 11, 30, 7));
      final t = scanReminderTimes(DateTime(2026, 11, 29, 9), scannedToday: false);
      expect(t.first, DateTime(2026, 11, 30, 7));
      expect(t.length, 6);
    });

    test('id notifikasi unik untuk 7 hari berturut-turut', () {
      final ids = {for (var i = 0; i < 7; i++) scanReminderKey(DateTime(2026, 12, 30 + i)).id};
      expect(ids.length, 7);
      expect(scanReminderKey(DateTime(2026, 12, 1, 7)), scanReminderKey(DateTime(2026, 12, 1, 22)));
    });
  });

  group('pengingat panen terjadwal', () {
    test('H-14, H-7, dan hari panen dihitung dari tanggal tanam', () {
      final plant = DateTime(2026, 9, 1);
      final t = harvestReminderTimes(plant, DateTime(2026, 9, 2));
      expect(t.map((e) => e.$1), [14, 7, 0]);
      expect(t.last.$2, DateTime(2026, 9, 1 + kHarvestDays, kReminderHour));
      // Cocok dengan Land.daysToHarvest pada hari itu.
      final land = Land(id: 'l1', name: 'Sawah', area: 1, plant: plant);
      for (final (m, at) in t) {
        expect(land.daysToHarvest(at), m);
      }
    });

    test('tanggal yang sudah lewat tidak dijadwalkan', () {
      final plant = DateTime(2026, 9, 1);
      final afterH7 = DateTime(2026, 9, 1 + kHarvestDays - 7, 8);
      expect(harvestReminderTimes(plant, afterH7).map((e) => e.$1), [0]);
    });
  });

  test('tag notifikasi sensor dan alat sama dengan pesan FCM dari server', () {
    expect(sensorKey('ph'), (tag: 'sensor_ph', id: 0));
    expect(deviceKey, (tag: 'device', id: 0));
    expect(harvestKey(7).id, isNot(harvestKey(0).id));
  });

  test('saluran notifikasi: pengingat, peringatan, informasi', () {
    expect(SystemNotifier.channelFor('warn', scanReminderKey(DateTime(2026))), 'reminders');
    expect(SystemNotifier.channelFor('ok', harvestKey(14)), 'reminders');
    expect(SystemNotifier.channelFor('warn', sensorKey('ph')), 'alerts');
    expect(SystemNotifier.channelFor('alert', null), 'alerts');
    expect(SystemNotifier.channelFor('ok', deviceKey), 'info');
    expect(SystemNotifier.channels.map((c) => c.id), containsAll(['alerts', 'reminders', 'info']));
  });

  test('token FCM: kunci database aman dan isi sesuai aturan database', () {
    expect(tokenKey('abc:DEF-1_x.y#z\$a[b]c/d'), 'abc:DEF-1_x_y_z_a_b_c_d');
    final e = tokenEntry('tok', lang: 'en', sensorAlerts: false, sensors: const ['temp', 'ph']);
    expect(e['token'], 'tok');
    expect(e['lang'], 'en');
    expect(e['sensor'], isFalse);
    expect(e['sensors'], 'temp,ph');
    expect(e['device'], 'agrolens-01');
    expect(e.keys.toSet(), {'token', 'lang', 'sensor', 'sensors', 'device', 't'});
  });
}
