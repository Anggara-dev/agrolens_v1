// Respons server pemulihan kata sandi (FR-05 s.d. FR-08) -> pesan yang ditampilkan aplikasi.
import 'package:agrolens_v1/password_reset_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('kode terkirim: jeda kirim ulang dari server', () {
    final r = ResetReply.fromHttp(200, '{"ok":true,"message":"Kode verifikasi dikirim ke email Anda.","retryAfter":60,"expiresIn":600}');
    expect(r.ok, isTrue);
    expect(r.retryAfter, 60);
    expect(r.unavailable, isFalse);
  });

  test('email belum terdaftar -> pesan jelas (FR-08)', () {
    final r = ResetReply.fromHttp(404, '{"ok":false,"error":"not_found","message":"Email belum terdaftar."}');
    expect(r.ok, isFalse);
    expect(r.error, 'not_found');
    expect(r.message, 'Email belum terdaftar.');
    expect(r.unavailable, isFalse);
  });

  test('kode salah: sisa percobaan; kode benar: token', () {
    final w = ResetReply.fromHttp(400, '{"ok":false,"error":"wrong","message":"Kode salah, coba lagi.","remaining":3}');
    expect(w.remaining, 3);
    final ok = ResetReply.fromHttp(200, '{"ok":true,"token":"abc","message":"Kode terverifikasi."}');
    expect(ok.token, 'abc');
  });

  test('fungsi belum di-deploy (halaman 404 bukan JSON) -> layanan tidak tersedia', () {
    final r = ResetReply.fromHttp(404, '<html><body>Error: Page not found</body></html>');
    expect(r.ok, isFalse);
    expect(r.unavailable, isTrue);
  });

  test('galat server -> layanan dianggap tidak tersedia, aplikasi menawarkan tautan cadangan', () {
    final r = ResetReply.fromHttp(500, '{"ok":false,"error":"server","message":"Terjadi kesalahan pada server. Coba lagi."}');
    expect(r.unavailable, isTrue);
  });
}
