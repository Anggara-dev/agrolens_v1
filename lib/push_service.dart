// Push notification (Firebase Cloud Messaging): peringatan sensor dan status alat IoT tetap sampai
// walaupun aplikasi ditutup. Pengirimnya Cloud Function `sensorAlert` / `deviceWatch`
// (functions/index.js) yang memantau devices/{deviceId}.
//
// Token perangkat disimpan di pushTokens/{uid}/{key} = {token, lang, sensor, sensors, device, t}
// supaya server tahu bahasa pengguna, preferensi "Sensor di luar batas ideal", dan sensor yang aktif.
import 'dart:async';

import 'package:firebase_database/firebase_database.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import 'cloud.dart';
import 'l10n.dart';
import 'state.dart';

/// Kunci Realtime Database dari token FCM (karakter . # $ [ ] / tidak boleh dipakai).
String tokenKey(String token) => token.replaceAll(RegExp(r'[.#$\[\]/]'), '_');

/// Isi pushTokens/{uid}/{key} untuk token ini.
Map<String, Object?> tokenEntry(String token, {required String lang, required bool sensorAlerts, required Iterable<String> sensors, String device = deviceId}) => {
      'token': token,
      'lang': lang,
      'sensor': sensorAlerts,
      'sensors': sensors.join(','),
      'device': device,
      't': ServerValue.timestamp,
    };

class PushService {
  String? _uid, _token, _sig;
  bool _listening = false;
  final List<StreamSubscription> _subs = [];

  /// Dipanggil saat notifikasi FCM diketuk; [action] dari data pesan (mis. 'monitor').
  void Function(String action)? onOpen;

  /// Aksi dari notifikasi FCM yang membuka aplikasi saat aplikasi belum berjalan.
  String? launchAction;

  bool get supported => useFirebase && defaultTargetPlatform == TargetPlatform.android;

  /// Dipanggil sekali saat aplikasi dibuka.
  Future<void> init() async {
    if (!supported) return;
    try {
      final first = await FirebaseMessaging.instance.getInitialMessage();
      if (first != null) launchAction = '${first.data['action'] ?? ''}';
      _subs.add(FirebaseMessaging.onMessageOpenedApp.listen((m) => onOpen?.call('${m.data['action'] ?? ''}')));
      // Saat aplikasi dibuka, pesan FCM tidak ditampilkan Android; aplikasi sudah membuat notifikasi
      // yang sama sendiri dari data sensor (AppState.checkSensors), jadi pesan ini cukup diabaikan.
      _subs.add(FirebaseMessaging.onMessage.listen((_) {}));
    } catch (e) {
      debugPrint('AgroLens FCM gagal disiapkan: $e');
    }
  }

  /// Mendaftarkan token perangkat untuk pengguna [uid] (dipanggil setiap kali masuk).
  Future<void> register(String uid) async {
    if (!supported) return;
    _uid = uid;
    _sig = null;
    try {
      // Token FCM (bukan FID dari register()): didukung firebase-admin sendEachForMulticast di server.
      // ignore: deprecated_member_use
      _token = await FirebaseMessaging.instance.getToken();
      if (!_listening) {
        _listening = true;
        // ignore: deprecated_member_use
        _subs.add(FirebaseMessaging.instance.onTokenRefresh.listen((t) async {
          final old = _token;
          _token = t;
          if (old != null && old != t) await _ref(old)?.remove().catchError((_) {});
          _sig = null;
          await _save();
        }));
        app.addListener(_onApp);
      }
      await _save();
    } catch (e) {
      debugPrint('AgroLens token FCM gagal didaftarkan: $e');
    }
  }

  DatabaseReference? _ref(String token) => _uid == null ? null : fbDb.child('pushTokens/$_uid/${tokenKey(token)}');

  /// Bahasa atau preferensi notifikasi berubah: perbarui data token di server.
  void _onApp() => unawaited(_save());

  Future<void> _save() async {
    final t = _token, ref = t == null ? null : _ref(t);
    if (t == null || ref == null || !app.loggedIn) return;
    final sensorAlerts = app.notif['Sensor di luar batas ideal'] != false;
    final sensors = [for (final d in app.devices) if (d.on) d.key];
    final sig = '$langCode|$sensorAlerts|${sensors.join(',')}';
    if (sig == _sig) return;
    _sig = sig;
    try {
      await ref.set(tokenEntry(t, lang: langCode, sensorAlerts: sensorAlerts, sensors: sensors));
    } catch (e) {
      _sig = null;
      debugPrint('AgroLens token FCM gagal disimpan: $e');
    }
  }

  /// Keluar akun: HP ini tidak lagi menerima peringatan untuk akun tersebut.
  Future<void> unregister() async {
    final t = _token, ref = t == null ? null : _ref(t);
    _uid = null;
    _sig = null;
    if (ref != null) await ref.remove().catchError((_) {});
  }
}

final PushService pushService = PushService();
