// Bahasa aplikasi (Indonesia / English).
//
// Pendekatan: teks ditulis berpasangan di tempat dipakai, `tr('Simpan', 'Save')`, bukan ARB/gen-l10n.
// Alasannya: banyak teks dibuat di luar widget (AppState, notifikasi sensor, Plant Health Model,
// validasi sensor, pesan ke Unity) yang tidak punya BuildContext, dan teks Indonesia tetap terbaca
// di kode. Bahasa default Indonesia. Saat bahasa diganti, AgroLensApp membangun ulang seluruh pohon
// widget (lihat main.dart) sehingga tampilan langsung berganti tanpa restart.
import 'package:flutter/foundation.dart';

enum AppLang { id, en }

/// Bahasa aktif. Diubah lewat [AppState.setLang] (disimpan di SharedPreferences).
final ValueNotifier<AppLang> appLang = ValueNotifier(AppLang.id);

AppLang? _force;

bool get isEn => (_force ?? appLang.value) == AppLang.en;

/// Menjalankan [f] dengan bahasa [l] tanpa mengganti bahasa aplikasi. Dipakai Ask AgroLens: model NLP
/// berbahasa Indonesia, jadi fakta yang diberikan ke NLP selalu dibuat dalam Bahasa Indonesia.
T inLang<T>(AppLang l, T Function() f) {
  final old = _force;
  _force = l;
  try {
    return f();
  } finally {
    _force = old;
  }
}

/// Kode bahasa untuk Locale/Unity: 'id' | 'en'.
String get langCode => isEn ? 'en' : 'id';

/// Pilih teks sesuai bahasa aktif.
String tr(String id, String en) => isEn ? en : id;

/// Nama bahasa yang disimpan di preferensi `lang` (nilai lama 'Bahasa Indonesia' tetap dipakai).
const kLangId = 'Bahasa Indonesia', kLangEn = 'English';
AppLang langFromName(String? v) => v == kLangEn || v == 'en' ? AppLang.en : AppLang.id;

/// Angka desimal: koma untuk Indonesia (6,4), titik untuk English (6.4).
String decStr(double v, [int digits = 1]) {
  final s = v.toStringAsFixed(digits);
  return isEn ? s : s.replaceAll('.', ',');
}

/// Tingkat keyakinan Plant Health Model ('tinggi' | 'sedang' | 'rendah').
String levelName(String? l) => switch (l) {
      'tinggi' => tr('tinggi', 'high'),
      'sedang' => tr('sedang', 'medium'),
      'rendah' => tr('rendah', 'low'),
      _ => l ?? '',
    };

/// Istilah kondisi PHM v5 ('indikasi' | 'dugaan' | 'tampak sehat' | 'belum dapat dipastikan').
String termName(String? t) => switch (t) {
      'indikasi' => tr('indikasi', 'indication'),
      'dugaan' => tr('dugaan', 'suspected'),
      'tampak sehat' => tr('tampak sehat', 'looks healthy'),
      'belum dapat dipastikan' => tr('belum dapat dipastikan', 'not yet conclusive'),
      _ => t ?? '',
    };

/// Tingkat risiko PHM v5 ('rendah' | 'sedang' | 'tinggi' | 'tidak_dapat_dinilai').
String riskName(String? r) => switch (r) {
      'rendah' => tr('rendah', 'low'),
      'sedang' => tr('sedang', 'medium'),
      'tinggi' => tr('tinggi', 'high'),
      'tidak_dapat_dinilai' => tr('belum dapat dinilai', 'cannot be assessed yet'),
      _ => r?.replaceAll('_', ' ') ?? '',
    };

/// Fase pertumbuhan padi (lib/ml/crop_context.dart).
String phaseName(String? p) => switch (p) {
      'vegetatif' => tr('vegetatif', 'vegetative'),
      'reproduktif' => tr('reproduktif (bunting–berbunga)', 'reproductive (booting–flowering)'),
      'pemasakan' => tr('pemasakan', 'ripening'),
      'lewat_umur' => tr('melewati perkiraan umur panen', 'past the estimated harvest age'),
      'tidak_diketahui' => tr('belum diketahui', 'unknown'),
      _ => p?.replaceAll('_', ' ') ?? '',
    };
