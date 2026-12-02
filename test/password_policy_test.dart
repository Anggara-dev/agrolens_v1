// Syarat kata sandi (SRS FR-07) yang dipakai registrasi & kata sandi baru; sama dengan server
// (firmware/functions/reset_logic.js -> passwordPolicyError, diuji di firmware/functions/test).
import 'package:agrolens_v1/password_policy.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('minimal 8 karakter, kombinasi angka dan simbol', () {
    expect(passwordPolicyError('Padi2026!'), isNull);
    expect(passwordPolicyError('Pa1!'), 'Kata sandi minimal 8 karakter.');
    expect(passwordPolicyError('padisawah'), 'Kata sandi harus mengandung angka dan simbol.');
    expect(passwordPolicyError('padisawah1'), 'Kata sandi harus mengandung angka dan simbol.');
    expect(passwordPolicyError('padi!sawah'), 'Kata sandi harus mengandung angka dan simbol.');
    expect(passwordPolicyError('a' * 129 + '1!'), 'Kata sandi maksimal 128 karakter.');
  });

  test('indikator syarat di halaman Kata Sandi Baru', () {
    expect(pwLengthOk('12345678'), isTrue);
    expect(pwLengthOk('1234567'), isFalse);
    expect(pwComboOk('abc1!'), isTrue);
    expect(pwComboOk('abc1'), isFalse);
    expect(pwComboOk('abc!'), isFalse);
  });
}
