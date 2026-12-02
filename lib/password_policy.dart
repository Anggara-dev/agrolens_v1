// Syarat kata sandi AgroLens (SRS FR-07), dipakai di registrasi dan pembuatan kata sandi baru.
// Aturan yang sama ada di server: firmware/functions/reset_logic.js (passwordPolicyError).

import 'l10n.dart';

/// Minimal 8 karakter.
bool pwLengthOk(String p) => p.length >= 8;

/// Kombinasi angka DAN simbol.
bool pwComboOk(String p) => RegExp(r'\d').hasMatch(p) && RegExp(r'[^A-Za-z0-9]').hasMatch(p);

/// null = memenuhi syarat; selain itu pesan kesalahan yang jelas (FR-08).
String? passwordPolicyError(String p) {
  if (!pwLengthOk(p)) return tr('Kata sandi minimal 8 karakter.', 'Password must be at least 8 characters.');
  if (p.length > 128) return tr('Kata sandi maksimal 128 karakter.', 'Password can be at most 128 characters.');
  if (!pwComboOk(p)) return tr('Kata sandi harus mengandung angka dan simbol.', 'Password must contain numbers and symbols.');
  return null;
}
