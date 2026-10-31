// Klien pemulihan kata sandi dengan kode verifikasi 6 digit (SRS FR-05, FR-06, FR-07, FR-08, NFR-11).
// Server: functions/index.js (Cloud Functions `passwordReset`). Kode dibuat, di-hash, dikirim lewat
// email, dan diperiksa di server; aplikasi hanya meneruskan email, kode, dan kata sandi baru.
import 'dart:async';
import 'dart:convert';

import 'package:firebase_core/firebase_core.dart';

import 'reset_http_stub.dart' if (dart.library.io) 'reset_http_io.dart';

/// Region Cloud Functions (sama dengan functions/index.js).
const resetFunctionRegion = 'asia-southeast2';

class ResetReply {
  final bool ok;
  final String? error; // kode error server (not_found, wrong, expired, cooldown, ...)
  final String message;
  final int? retryAfter; // detik sampai boleh kirim ulang
  final int? remaining; // sisa percobaan kode
  final String? token; // sesi ganti kata sandi (setelah kode benar)
  /// true = layanan belum di-deploy / tidak bisa dihubungi (bukan kesalahan pengguna).
  final bool unavailable;
  const ResetReply({required this.ok, this.error, required this.message, this.retryAfter, this.remaining, this.token, this.unavailable = false});

  /// Mengubah respons HTTP menjadi [ResetReply]. Dipisah agar bisa diuji tanpa jaringan.
  factory ResetReply.fromHttp(int status, String text) {
    Map<String, dynamic>? m;
    try {
      final j = jsonDecode(text);
      if (j is Map<String, dynamic>) m = j;
    } catch (_) {}
    if (m == null || (m['ok'] is! bool)) {
      // Bukan respons fungsi AgroLens (mis. 404 halaman Google = fungsi belum di-deploy).
      return const ResetReply(ok: false, error: 'unavailable', message: 'Layanan kode verifikasi belum tersedia.', unavailable: true);
    }
    return ResetReply(
      ok: m['ok'] as bool,
      error: m['error'] as String?,
      message: (m['message'] as String?) ?? (m['ok'] == true ? 'Berhasil.' : 'Terjadi kesalahan. Coba lagi.'),
      retryAfter: (m['retryAfter'] as num?)?.toInt(),
      remaining: (m['remaining'] as num?)?.toInt(),
      token: m['token'] as String?,
      unavailable: status >= 500 && m['error'] == 'server',
    );
  }
}

class PasswordResetService {
  final Duration timeout;
  const PasswordResetService({this.timeout = const Duration(seconds: 20)});

  Uri get _url => Uri.parse('https://$resetFunctionRegion-${Firebase.app().options.projectId}.cloudfunctions.net/passwordReset');

  Future<ResetReply> _call(Map<String, Object?> body) async {
    try {
      final (status, text) = await postJson(_url, body, timeout);
      return ResetReply.fromHttp(status, text);
    } on TimeoutException {
      return const ResetReply(ok: false, error: 'network', message: 'Server tidak merespons. Periksa koneksi internet lalu coba lagi.');
    } on UnsupportedError {
      return const ResetReply(ok: false, error: 'unavailable', message: 'Layanan kode verifikasi belum tersedia.', unavailable: true);
    } catch (_) {
      return const ResetReply(ok: false, error: 'network', message: 'Tidak ada koneksi internet.');
    }
  }

  /// FR-05: kirim kode 6 digit ke email terdaftar.
  Future<ResetReply> requestCode(String email) => _call({'action': 'request', 'email': email.trim().toLowerCase()});

  /// FR-06: verifikasi kode -> token sesi ganti kata sandi.
  Future<ResetReply> verifyCode(String email, String code) => _call({'action': 'verify', 'email': email.trim().toLowerCase(), 'code': code});

  /// FR-07: simpan kata sandi baru.
  Future<ResetReply> resetPassword(String email, String token, String password) =>
      _call({'action': 'reset', 'email': email.trim().toLowerCase(), 'token': token, 'password': password});
}

const passwordResetService = PasswordResetService();
