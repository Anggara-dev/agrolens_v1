// Klien pemulihan kata sandi dengan kode verifikasi 6 digit (SRS FR-05, FR-06, FR-07, FR-08, NFR-11).
// Server: firmware/functions/index.js (Cloud Functions `passwordReset`). Kode dibuat, di-hash, dikirim lewat
// email, dan diperiksa di server; aplikasi hanya meneruskan email, kode, dan kata sandi baru.
import 'dart:async';
import 'dart:convert';

import 'package:firebase_core/firebase_core.dart';

import 'l10n.dart';
import 'reset_http_stub.dart' if (dart.library.io) 'reset_http_io.dart';

/// Region Cloud Functions (sama dengan firmware/functions/index.js).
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
      return ResetReply(ok: false, error: 'unavailable', message: _unavailable, unavailable: true);
    }
    return ResetReply(
      ok: m['ok'] as bool,
      error: m['error'] as String?,
      // Server mengirim pesan Bahasa Indonesia; mode English memakai terjemahan per kode error.
      message: (isEn ? _enMessage(m['ok'] == true, m['error'] as String?) : null) ??
          (m['message'] as String?) ??
          (m['ok'] == true ? tr('Berhasil.', 'Success.') : tr('Terjadi kesalahan. Coba lagi.', 'Something went wrong. Try again.')),
      retryAfter: (m['retryAfter'] as num?)?.toInt(),
      remaining: (m['remaining'] as num?)?.toInt(),
      token: m['token'] as String?,
      unavailable: status >= 500 && m['error'] == 'server',
    );
  }
}

String get _unavailable => tr('Layanan kode verifikasi belum tersedia.', 'The verification code service is not available yet.');

/// Pesan English untuk kode error fungsi passwordReset (firmware/functions/reset_logic.js MESSAGES).
String? _enMessage(bool ok, String? error) {
  if (ok) return null; // pesan sukses ditulis oleh layar (kode dikirim / terverifikasi / sandi diubah)
  return switch (error) {
    'invalid_email' => 'Invalid email format.',
    'not_found' => 'Email is not registered.',
    'google_account' => 'This account is registered with Google. Please sign in with the "Sign in with Google" button.',
    'cooldown' => 'A new code can be sent after the waiting period ends.',
    'daily_limit' => "Today's code request limit has been reached. Try again tomorrow.",
    'no_request' => 'No code has been requested for this email. Send a verification code first.',
    'used' => 'This code has already been used. Request a new code.',
    'expired' => 'The code has expired. Request a new code.',
    'too_many' => 'Too many wrong code attempts. Request a new code.',
    'format' => 'Enter the 6-digit code.',
    'wrong' => 'Wrong code, try again.',
    'invalid_token' => 'Invalid recovery session. Start over.',
    'token_expired' => 'The recovery session has ended. Start over.',
    'weak_password' => 'The password does not meet the requirements.',
    'send_failed' => 'The verification code email failed to send. Try again in a moment.',
    'bad_request' => 'Invalid request.',
    'server' => 'A server error occurred. Try again.',
    _ => null,
  };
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
      return ResetReply(
          ok: false, error: 'network', message: tr('Server tidak merespons. Periksa koneksi internet lalu coba lagi.', 'The server is not responding. Check your internet connection and try again.'));
    } on UnsupportedError {
      return ResetReply(ok: false, error: 'unavailable', message: _unavailable, unavailable: true);
    } catch (_) {
      return ResetReply(ok: false, error: 'network', message: tr('Tidak ada koneksi internet.', 'No internet connection.'));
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
