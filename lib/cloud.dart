// Integrasi Firebase (Auth + Realtime Database). Versi web tetap memakai data lokal/simulasi.
//
// Struktur Realtime Database:
//   devices/{deviceId}/latest          {temp, hum, ph, soil, ts}   <- ditulis ESP32
//   devices/{deviceId}/history/{push}  {temp, hum, ph, soil, ts}   <- ditulis ESP32
//   devices/{deviceId}/status          {online, lastSeen}          <- ditulis ESP32
//   users/{uid}/profile                {name, email, phone}
//   users/{uid}/records/{key}          sesi pemeriksaan + snapshot sensor
//   users/{uid}/notifs/{id}            notifikasi
//   users/{uid}/threads/{id}           percakapan Ask AgroLens
import 'dart:async';
import 'dart:convert';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'data.dart';

/// Android memakai Firebase; web (pratinjau) memakai akun & data lokal.
const bool useFirebase = !kIsWeb;

/// ID perangkat ESP32 yang dibaca aplikasi.
const deviceId = 'agrolens-01';

/// Perangkat dianggap terputus bila tidak mengirim data selama ini (FR-42, NFR-09).
const offlineAfter = Duration(seconds: 60);

FirebaseAuth get fbAuth => FirebaseAuth.instance;
DatabaseReference get fbDb => FirebaseDatabase.instance.ref();

/// Nilai Realtime Database (`Map<Object?, Object?>` / List) -> JSON biasa.
dynamic plain(Object? v) => v == null ? null : jsonDecode(jsonEncode(v));

/// ts dari ESP32 boleh detik (NTP) atau milidetik (ServerValue.timestamp); kosong = waktu terima.
DateTime parseTs(Object? ts) {
  if (ts is! num || ts <= 0) return DateTime.now();
  return DateTime.fromMillisecondsSinceEpoch((ts < 1e12 ? ts * 1000 : ts).toInt());
}

SensorReading? parseReading(Object? v) {
  final m = plain(v);
  if (m is! Map) return null;
  double n(String k, double def) => (m[k] is num) ? (m[k] as num).toDouble() : def;
  if (m['temp'] is! num && m['ph'] is! num && m['soil'] is! num) return null;
  return (SensorData(n('temp', 0), n('hum', 0), n('ph', 0), n('soil', 0)), parseTs(m['ts']));
}

class FirebaseSensorService extends SensorService {
  DatabaseReference get _dev => fbDb.child('devices/$deviceId');

  @override
  Stream<SensorReading> watch() => _dev.child('latest').onValue.map((e) => parseReading(e.snapshot.value)).where((r) => r != null).cast<SensorReading>();

  /// Online bila pembacaan/lastSeen terakhir masih dalam [offlineAfter]; dicek ulang tiap 10 detik.
  @override
  Stream<bool> online() {
    DateTime? last;
    bool? flag;
    late StreamController<bool> c;
    final subs = <StreamSubscription>[];
    Timer? timer;
    void emit() {
      final fresh = last != null && DateTime.now().difference(last!) < offlineAfter;
      c.add(flag != false && fresh);
    }

    void seen(DateTime t) {
      if (last == null || t.isAfter(last!)) last = t;
      emit();
    }

    c = StreamController<bool>(
      onListen: () {
        subs.add(_dev.child('latest').onValue.listen((e) {
          final r = parseReading(e.snapshot.value);
          if (r != null) seen(r.$2);
        }, onError: (_) => c.add(false)));
        subs.add(_dev.child('status').onValue.listen((e) {
          final m = plain(e.snapshot.value);
          if (m is! Map) return;
          flag = m['online'] is bool ? m['online'] as bool : null;
          if (m['lastSeen'] != null) seen(parseTs(m['lastSeen']));
        }, onError: (_) {}));
        timer = Timer.periodic(const Duration(seconds: 10), (_) => emit());
        emit();
      },
      onCancel: () {
        timer?.cancel();
        for (final s in subs) {
          s.cancel();
        }
      },
    );
    return c.stream;
  }

  @override
  Future<List<SensorReading>> history() async {
    try {
      final snap = await _dev.child('history').orderByChild('ts').limitToLast(40).get().timeout(const Duration(seconds: 8));
      final m = plain(snap.value);
      final list = (m is Map ? m.values : (m is List ? m : const [])).map(parseReading).whereType<SensorReading>().toList();
      list.sort((a, b) => a.$2.compareTo(b.$2));
      return list;
    } catch (_) {
      return [];
    }
  }
}

/// Pesan error Firebase Auth dalam Bahasa Indonesia.
String authMessage(Object e) {
  if (e is GoogleSignInException) {
    // Dicatat ke logcat (tag "flutter") agar penyebab aslinya terlihat, juga di build release.
    debugPrint('AgroLens GoogleSignIn ERROR: code=${e.code} description=${e.description}');
    final d = (e.description ?? '').toLowerCase();
    // "[16] Account reauth failed" / "[10]" / DEVELOPER_ERROR: Google menolak aplikasi karena
    // SHA-1 kunci penanda tangan APK belum terdaftar di Firebase (bukan dibatalkan pengguna).
    if (d.contains('[16]') || d.contains('reauth') || d.contains('[10]') || d.contains('developer_error')) {
      return 'Masuk dengan Google ditolak: sidik jari SHA-1 aplikasi ini belum terdaftar di Firebase. '
          'Tambahkan SHA-1 di Firebase Console lalu perbarui google-services.json.';
    }
    final userCancel = d.isEmpty || d.contains('cancel') || d.contains('user');
    return switch (e.code) {
      GoogleSignInExceptionCode.canceled || GoogleSignInExceptionCode.interrupted =>
        userCancel ? 'Masuk dengan Google dibatalkan.' : 'Masuk dengan Google gagal: ${e.description}',
      GoogleSignInExceptionCode.clientConfigurationError || GoogleSignInExceptionCode.providerConfigurationError =>
        'Masuk dengan Google belum dikonfigurasi: tambahkan SHA-1 di Firebase lalu perbarui google-services.json.',
      GoogleSignInExceptionCode.uiUnavailable => 'Akun Google tidak bisa dipilih di perangkat ini. Pastikan ada akun Google di HP.',
      _ => 'Masuk dengan Google gagal (${e.code.name}). Coba lagi.',
    };
  }
  debugPrint('AgroLens AUTH ERROR: $e');
  if (e is! FirebaseAuthException) return 'Terjadi kesalahan. Periksa koneksi internet lalu coba lagi.';
  return switch (e.code) {
    'invalid-email' => 'Format email tidak valid.',
    'user-not-found' || 'wrong-password' || 'invalid-credential' => 'Email atau kata sandi salah.',
    'user-disabled' => 'Akun ini dinonaktifkan.',
    'email-already-in-use' => 'Email sudah terdaftar.',
    'weak-password' => 'Kata sandi terlalu lemah (minimal 8 karakter).',
    'too-many-requests' => 'Terlalu banyak percobaan. Coba lagi beberapa saat lagi.',
    'network-request-failed' => 'Tidak ada koneksi internet.',
    'requires-recent-login' => 'Silakan keluar lalu masuk lagi untuk mengubah data ini.',
    'operation-not-allowed' => 'Metode masuk ini belum diaktifkan di Firebase Console (Authentication → Sign-in method).',
    'account-exists-with-different-credential' => 'Email ini sudah terdaftar dengan metode lain. Masuk memakai email dan kata sandi.',
    _ => 'Gagal (${e.code}). Coba lagi.',
  };
}

bool _googleReady = false;

/// Masuk dengan Google lalu menukar idToken menjadi sesi Firebase.
/// Client ID dibaca otomatis dari google-services.json (default_web_client_id).
Future<void> _initGoogle() async {
  if (_googleReady) return;
  await GoogleSignIn.instance.initialize();
  _googleReady = true;
}

Future<UserCredential> signInWithGoogle() async {
  final g = GoogleSignIn.instance;
  await _initGoogle();
  // Lupakan akun Google sebelumnya agar pengguna selalu bisa memilih akun.
  await g.signOut().catchError((_) {});
  final acc = await g.authenticate();
  final idToken = acc.authentication.idToken;
  if (idToken == null) {
    throw const GoogleSignInException(code: GoogleSignInExceptionCode.clientConfigurationError, description: 'idToken kosong');
  }
  return fbAuth.signInWithCredential(GoogleAuthProvider.credential(idToken: idToken));
}

/// Keluar juga dari akun Google agar saat masuk lagi pengguna bisa memilih akun.
/// Tetap dijalankan walau aplikasi sudah dibuka ulang sejak login Google.
Future<void> signOutGoogle() async {
  try {
    await _initGoogle();
    await GoogleSignIn.instance.signOut();
  } catch (_) {}
}

/// Data milik pengguna di users/{uid}.
class UserStore {
  final String uid;
  UserStore(this.uid);
  DatabaseReference get _ref => fbDb.child('users/$uid');

  Future<Map<String, dynamic>?> load() async {
    final snap = await _ref.get().timeout(const Duration(seconds: 10));
    final m = plain(snap.value);
    return m is Map ? Map<String, dynamic>.from(m) : null;
  }

  /// Menulis ulang profil, riwayat, notifikasi, dan chat (satu penulis per pengguna).
  Future<void> save({required Map<String, Object?> profile, required Map<String, Object?> records, required Map<String, Object?> notifs, required Map<String, Object?> threads}) =>
      _ref.update({'profile': profile, 'records': records, 'notifs': notifs, 'threads': threads});
}

/// Mengubah node map/list Realtime Database menjadi daftar JSON.
List<Map<String, dynamic>> nodeList(Object? v) {
  final m = plain(v);
  final items = m is Map ? m.values : (m is List ? m : const []);
  return [for (final e in items) if (e is Map) Map<String, dynamic>.from(e)];
}
