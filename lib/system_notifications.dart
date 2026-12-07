// Notifikasi sistem Android (status bar & layar kunci) untuk notifikasi AgroLens.
//
// - Notifikasi yang dibuat aplikasi (AppState.notify) juga ditampilkan di status bar bila aplikasi
//   sedang di latar belakang. Saat aplikasi dibuka, cukup daftar Notifikasi di dalam aplikasi.
// - Pengingat scan harian dan jadwal panen dijadwalkan ke Android, jadi tetap muncul walaupun
//   aplikasi sudah ditutup (dijadwalkan ulang tiap kali data berubah, dan setelah HP restart).
// - Peringatan sensor dan status alat IoT memakai tag tetap ([sensorKey]/[deviceKey]), sehingga
//   notifikasi baru untuk sensor yang sama menggantikan yang lama, tidak menumpuk.
// Tanpa server (paket Firebase Spark gratis): peringatan sensor hanya muncul selama aplikasi masih
// hidup (dibuka atau di latar belakang).
import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

import 'l10n.dart';
import 'land.dart';

/// Identitas notifikasi sistem. Android mengganti notifikasi dengan tag + id yang sama.
typedef NotifKey = ({String tag, int id});

/// Peringatan sensor (satu notifikasi per sensor; yang baru menggantikan yang lama).
NotifKey sensorKey(String sensor) => (tag: 'sensor_$sensor', id: 0);

/// Status perangkat IoT (terputus / terhubung kembali).
const NotifKey deviceKey = (tag: 'device', id: 0);

/// Pengingat scan harian untuk tanggal [day]. Unik untuk 7 hari berturut-turut.
NotifKey scanReminderKey(DateTime day) => (tag: 'remind_scan', id: 1000 + epochDay(day) % 7);

/// Pengingat panen H-[mark] (14, 7, 0).
NotifKey harvestKey(int mark) => (tag: 'harvest', id: 2000 + mark);

int epochDay(DateTime d) => DateTime.utc(d.year, d.month, d.day).millisecondsSinceEpoch ~/ Duration.millisecondsPerDay;

/// Jam pengingat terjadwal (sama dengan checkReminders: mulai pukul 07.00).
const kReminderHour = 7;

/// Waktu pengingat scan harian untuk [days] hari ke depan. Hari ini dilewati bila sudah ada scan
/// atau pukul 07.00 sudah lewat (pengingat hari ini sudah ditangani checkReminders).
List<DateTime> scanReminderTimes(DateTime now, {required bool scannedToday, int days = 7, int hour = kReminderHour}) => [
      for (var i = 0; i < days; i++)
        if (!(i == 0 && scannedToday)) DateTime(now.year, now.month, now.day + i, hour),
    ].where((t) => t.isAfter(now)).toList();

/// Pengingat panen yang masih akan datang: (H-mark, waktu) untuk tanggal tanam [plant].
/// Hari ke-([harvestDays] - mark) setelah tanam, pukul 07.00 (sama dengan Land.daysToHarvest).
List<(int, DateTime)> harvestReminderTimes(DateTime plant, DateTime now, {int harvestDays = kHarvestDays, List<int> marks = const [14, 7, 0], int hour = kReminderHour}) => [
      for (final m in marks) (m, DateTime(plant.year, plant.month, plant.day + harvestDays - m, hour)),
    ].where((e) => e.$2.isAfter(now)).toList();

/// Satu notifikasi yang dijadwalkan.
class PlannedNotif {
  final NotifKey key;
  final DateTime at;
  final String title, body, action;
  const PlannedNotif(this.key, this.at, this.title, this.body, this.action);
  String get sig => '${key.tag}/${key.id}@${at.millisecondsSinceEpoch}|$title|$body';
}

class SystemNotifier {
  final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;
  int _next = 0;
  String _plannedSig = '';
  final Set<int> _plannedIds = {};

  /// Dipanggil saat notifikasi diketuk. [action] = NotifItem.action.
  void Function(String action)? onOpen;

  /// Aksi dari notifikasi yang membuka aplikasi saat aplikasi belum berjalan.
  String? launchAction;

  static const _green = Color(0xFF2E6B34);
  static const _icon = 'ic_stat_agrolens';

  /// Saluran notifikasi Android (bisa diatur pengguna di Pengaturan HP → Aplikasi → AgroLens).
  static List<AndroidNotificationChannel> get channels => [
        AndroidNotificationChannel('alerts', tr('Peringatan lahan', 'Field alerts'),
            description: tr('Sensor di luar batas ideal, perangkat IoT terputus, dan hasil Scan yang perlu perhatian',
                'Sensors out of ideal range, IoT device disconnected, and Scan results that need attention'),
            importance: Importance.high),
        AndroidNotificationChannel('reminders', tr('Pengingat', 'Reminders'),
            description: tr('Pengingat scan harian dan jadwal panen', 'Daily scan reminder and harvest schedule')),
        AndroidNotificationChannel('info', tr('Informasi', 'Information'),
            description: tr('Informasi akun dan perangkat', 'Account and device information'), importance: Importance.defaultImportance),
      ];

  bool get supported => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<void> init() async {
    if (!supported || _ready) return;
    try {
      await _plugin.initialize(
        settings: const InitializationSettings(android: AndroidInitializationSettings(_icon)),
        onDidReceiveNotificationResponse: (r) => onOpen?.call(r.payload ?? ''),
      );
      final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      for (final c in channels) {
        await android?.createNotificationChannel(c);
      }
      final launch = await _plugin.getNotificationAppLaunchDetails();
      if (launch?.didNotificationLaunchApp == true) launchAction = launch!.notificationResponse?.payload ?? '';
      _ready = true;
    } catch (e) {
      debugPrint('AgroLens notifikasi sistem gagal disiapkan: $e');
    }
  }

  /// Android 13+: minta izin notifikasi (sekali; Android tidak menampilkan dialog lagi bila ditolak).
  Future<void> requestPermission() async {
    if (!_ready) return;
    try {
      await _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()?.requestNotificationsPermission();
    } catch (_) {}
  }

  static bool get _foreground {
    try {
      // null = aplikasi baru dibuka dan belum menerima status dari Android: dianggap sedang dibuka,
      // jadi notifikasi saat startup (pengingat, bacaan sensor pertama) tidak muncul di status bar.
      final s = WidgetsBinding.instance.lifecycleState;
      return s == null || s == AppLifecycleState.resumed;
    } catch (_) {
      return true;
    }
  }

  NotificationDetails _details(String channel, String tag, {String? group}) {
    final c = channels.firstWhere((x) => x.id == channel);
    return NotificationDetails(
      android: AndroidNotificationDetails(c.id, c.name,
          channelDescription: c.description,
          importance: c.importance,
          priority: c.importance == Importance.high ? Priority.high : Priority.defaultPriority,
          icon: _icon,
          color: _green,
          tag: tag,
          groupKey: group,
          category: channel == 'reminders' ? AndroidNotificationCategory.reminder : AndroidNotificationCategory.status),
    );
  }

  static String channelFor(String level, NotifKey? key) {
    if (key != null && (key.tag == 'remind_scan' || key.tag == 'harvest')) return 'reminders';
    return level == 'ok' ? 'info' : 'alerts';
  }

  /// Menampilkan notifikasi di status bar bila aplikasi tidak sedang dibuka.
  Future<void> show(String title, String body, {required String level, String action = '', NotifKey? key}) async {
    if (!_ready || _foreground) return;
    final k = key ?? (tag: 'app', id: 10000 + (_next++ % 50000));
    try {
      // Pengingat yang sudah dijadwalkan untuk tag+id ini dibatalkan agar tidak berbunyi dua kali.
      if (_plannedIds.contains(k.id)) await _plugin.cancel(id: k.id, tag: k.tag);
      await _plugin.show(id: k.id, title: title, body: body, notificationDetails: _details(channelFor(level, key), k.tag), payload: action);
    } catch (e) {
      debugPrint('AgroLens notifikasi sistem gagal: $e');
    }
  }

  /// Menyamakan jadwal pengingat di Android dengan [plan]. Tidak berbuat apa-apa bila tidak berubah.
  Future<void> schedule(List<PlannedNotif> plan) async {
    if (!_ready) return;
    final sig = plan.map((p) => p.sig).join(';');
    if (sig == _plannedSig) return;
    _plannedSig = sig;
    try {
      final keep = {for (final p in plan) p.key.id};
      for (final r in await _plugin.pendingNotificationRequests()) {
        if (!keep.contains(r.id)) await _plugin.cancel(id: r.id);
      }
      _plannedIds
        ..clear()
        ..addAll(keep);
      for (final p in plan) {
        await _plugin.zonedSchedule(
          id: p.key.id,
          scheduledDate: tz.TZDateTime.from(p.at, tz.UTC),
          notificationDetails: _details('reminders', p.key.tag),
          // Tidak butuh izin alarm tepat waktu; Android boleh menggeser beberapa menit.
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          title: p.title,
          body: p.body,
          payload: p.action,
        );
      }
    } catch (e) {
      _plannedSig = '';
      debugPrint('AgroLens jadwal notifikasi gagal: $e');
    }
  }

  /// Keluar akun: hapus semua jadwal dan notifikasi di status bar.
  Future<void> clear() async {
    _plannedSig = '';
    _plannedIds.clear();
    if (!_ready) return;
    try {
      await _plugin.cancelAll();
    } catch (_) {}
  }
}

final SystemNotifier systemNotifier = SystemNotifier();
