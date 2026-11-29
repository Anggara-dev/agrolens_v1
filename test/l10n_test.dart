// Bahasa aplikasi (Indonesia / English): helper tr(), teks diagnosis, validasi sensor, pesan Unity,
// dan penyimpanan pilihan bahasa. Semua impor lewat package: agar memakai appLang yang sama dengan lib.
import 'package:agrolens_v1/features/ar/unity_protocol.dart';
import 'package:agrolens_v1/l10n.dart';
import 'package:agrolens_v1/ml/detection.dart';
import 'package:agrolens_v1/ml/plant_health_model.dart';
import 'package:agrolens_v1/ml/sensor_validation.dart';
import 'package:agrolens_v1/screens/account.dart';
import 'package:agrolens_v1/screens/common.dart';
import 'package:agrolens_v1/state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  tearDown(() => appLang.value = AppLang.id);

  group('helper bahasa', () {
    test('bawaan Indonesia, tr() mengikuti appLang', () {
      expect(appLang.value, AppLang.id);
      expect(tr('Simpan', 'Save'), 'Simpan');
      expect(langCode, 'id');
      appLang.value = AppLang.en;
      expect(isEn, isTrue);
      expect(tr('Simpan', 'Save'), 'Save');
      expect(langCode, 'en');
    });

    test('inLang memaksa bahasa sementara lalu kembali', () {
      appLang.value = AppLang.en;
      expect(inLang(AppLang.id, () => tr('Sehat', 'Healthy')), 'Sehat');
      expect(tr('Sehat', 'Healthy'), 'Healthy');
    });

    test('langFromName menerima nama tampilan maupun kode', () {
      expect(langFromName(kLangEn), AppLang.en);
      expect(langFromName('en'), AppLang.en);
      expect(langFromName(kLangId), AppLang.id);
      expect(langFromName(null), AppLang.id);
      expect(langFromName('xx'), AppLang.id);
    });

    test('desimal: koma untuk Indonesia, titik untuk English', () {
      expect(decStr(6.25, 1), '6,3');
      appLang.value = AppLang.en;
      expect(decStr(6.25, 1), '6.3');
      expect(levelName('tinggi'), 'high');
    });
  });

  group('teks diagnosis', () {
    test('nama penyakit dan disclaimer mengikuti bahasa', () {
      expect(kNamaPenyakit['Blight'], 'Hawar Daun Bakteri');
      appLang.value = AppLang.en;
      expect(kNamaPenyakit['Blight'], 'Bacterial Leaf Blight');
      expect(kNamaPenyakit['Brown Spot'], 'Brown Spot');
      expect(kDisclaimer, isNot(contains('bukan pengganti')));
    });

    test('describeHealth berbahasa Inggris saat English dipilih', () {
      final r = evaluatePlantHealth([Detection('Brown Spot', 0.9, 0.2, 0.2, 0.3, 0.3)], null, null, DateTime(2026, 11, 2));
      final id = describeHealth(r);
      appLang.value = AppLang.en;
      final en = describeHealth(r);
      expect(en.title, isNot(id.title));
      expect(en.title, contains('Brown Spot'));
      expect(en.recommendations, isNotEmpty);
      expect(en.recommendations.join(' '), isNot(contains('pupuk')));
    });

    test('validasi sensor berbahasa Inggris saat English dipilih', () {
      final env = EnvSnapshot(temp: 27, hum: 92, soil: 60, ph: 6.2, time: DateTime(2026, 11, 25, 12));
      final id = validateWithSensors(label: 'Blight', status: 'terindikasi', yellowPct: 10, env: env);
      expect(id.headline, 'Didukung sensor');
      appLang.value = AppLang.en;
      final en = validateWithSensors(label: 'Blight', status: 'terindikasi', yellowPct: 10, env: env);
      expect(en.verdict, id.verdict); // hanya teks yang berubah, bukan hasil
      expect(en.headline, 'Supported by sensors');
      expect(validateWithSensors(label: 'Blast', status: 'terindikasi', yellowPct: 0, env: null).headline, 'Sensors unavailable');
    });
  });

  test('pesan bahasa ke Unity', () {
    expect(langMsg('en'), {'type': 'lang', 'lang': 'en'});
    expect(langMsg('id'), {'type': 'lang', 'lang': 'id'});
    expect(langMsg('fr'), {'type': 'lang', 'lang': 'id'});
  });

  group('preferensi bahasa', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('setLang langsung berlaku dan tersimpan; load membacanya kembali', () async {
      final a = AppState();
      await a.load(cloud: false);
      expect(a.lang, kLangId);
      a.setLang(kLangEn);
      expect(appLang.value, AppLang.en);
      expect(a.lang, kLangEn);
      final p = await SharedPreferences.getInstance();
      expect(p.getString('lang'), kLangEn);

      appLang.value = AppLang.id;
      final b = AppState();
      await b.load(cloud: false);
      expect(b.lang, kLangEn);
      expect(appLang.value, AppLang.en);
    });

    testWidgets('tombol ID | EN mengganti teks tanpa restart', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ValueListenableBuilder<AppLang>(
            valueListenable: appLang,
            builder: (_, _, _) => Column(children: [const LangToggle(), Text(tr('Pengaturan', 'Settings'))]),
          ),
        ),
      ));
      expect(find.text('Pengaturan'), findsOneWidget);
      await tester.tap(find.text('EN'));
      await tester.pump();
      expect(find.text('Settings'), findsOneWidget);
      expect(app.lang, kLangEn);
      await tester.tap(find.text('ID'));
      await tester.pump();
      expect(find.text('Pengaturan'), findsOneWidget);
    });
  });

  testWidgets('halaman Akun berbahasa Inggris', (tester) async {
    app.setLang(kLangEn);
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: AccountPage())));
    await tester.pump();
    expect(find.text(kLangEn), findsWidgets);
    expect(find.textContaining('Bahasa'), findsNothing);
  });
}
