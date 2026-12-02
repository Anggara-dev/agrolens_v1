// Bahasa aplikasi (Indonesia / English): helper tr(), teks diagnosis, ringkasan sensor PHM untuk Unity,
// dan penyimpanan pilihan bahasa. Semua impor lewat package: agar memakai appLang yang sama dengan lib.
import 'package:agrolens_v1/features/ar/unity_protocol.dart';
import 'package:agrolens_v1/l10n.dart';
import 'package:agrolens_v1/ml/crop_context.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:agrolens_v1/ml/detection.dart';
import 'package:agrolens_v1/ml/golden_compare.dart';
import 'package:agrolens_v1/ml/plant_health_model.dart';
import 'package:agrolens_v1/ml/sensor_reading.dart';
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
      PlantHealthResult eval() => evaluatePlantHealth([Detection('Brown Spot', 0.9, 0.2, 0.2, 0.3, 0.3)], null, null, DateTime(2026, 11, 2));
      final id = describeHealth(eval());
      appLang.value = AppLang.en;
      final en = describeHealth(eval());
      expect(en.title, isNot(id.title));
      expect(en.title, contains('Brown Spot'));
      expect(en.recommendations, isNotEmpty);
      expect(en.recommendations.join(' '), isNot(contains('upuk')));
    });

    test('PHM v5 (narasi, faktor lingkungan, saran, catatan, kartu) berbahasa Inggris saat English dipilih', () {
      final t = DateTime(2026, 11, 25, 12);
      final sensor = SensorReading(
        temperatureC: 25,
        airHumidityPct: 93,
        soilPh: 5.0,
        soilMoisturePct: 60,
        timestamp: t,
        history: EnvSummary(until: t, coverageHours: 24, rhHours90: 8, rhHours85: 10, tempMean: 25, soilMin: 60),
      );
      final crop = CropContext.fromPlanting(DateTime(2026, 10, 6), t, variety: 'Inpari 32', durationHss: 120);
      PlantHealthResult eval(String label) => evaluatePlantHealth(
          [Detection(label, 0.9, 0.2, 0.2, 0.4, 0.4), Detection('Brown Spot', 0.5, 0.6, 0.6, 0.7, 0.7)], {label: 0.9}, sensor, t,
          crop: crop);
      String all(PlantHealthResult r) {
        final d = describeHealth(r);
        return [d.title, d.subtitle, ...d.notes, ...d.recommendations, healthNarrative(r), sensorSummaryText(r)].join(' | ');
      }

      for (final label in ['Blast', 'Blight', 'Brown Spot', 'Tungro']) {
        appLang.value = AppLang.id;
        final r = eval(label);
        final idText = all(r);
        expect(idText, contains('Tanaman'));
        appLang.value = AppLang.en;
        final en = eval(label);
        expect(en.term, r.term); // hanya teks yang berubah, bukan hasil
        expect(en.risk, r.risk);
        final enText = all(en);
        for (final w in [' yang ', ' dan ', 'Tanaman', 'kelembapan', 'Periksa', 'Keyakinan', 'Risiko', 'fase ']) {
          expect(enText, isNot(contains(w)), reason: '$label: "$w" masih ada di: $enText');
        }
      }
      expect(kNamaRisiko['tinggi'], 'High');
      expect(kNamaSensor['soil'], 'Soil moisture');
    });

    test('ringkasan sensor PHM untuk Unity berbahasa Inggris saat English dipilih', () {
      final t = DateTime(2026, 11, 25, 12);
      final sensor = SensorReading(temperatureC: 27, airHumidityPct: 92, soilPh: 6.2, soilMoisturePct: 60, timestamp: t);
      final r = evaluatePlantHealth([Detection('Blight', 0.9, 0.2, 0.2, 0.4, 0.4)], {'Blight': 0.9}, sensor, t);
      final id = phmCheckJson(r);
      expect(id['h'], startsWith('Risiko '));
      appLang.value = AppLang.en;
      final en = phmCheckJson(r);
      expect(en['v'], id['v']); // hanya teks yang berubah, bukan hasil
      expect(en['h'], startsWith('Risk: '));
      expect([for (final c in en['c'] as List) c['s']], contains('Air humidity'));
      expect([for (final c in en['c'] as List) c['s']], isNot(contains('Water level'))); // sensor tinggi air tidak dipakai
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
    await tester.scrollUntilVisible(find.text('AI Model Benchmark'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('AI Model Test'), findsOneWidget); // menu Model AI (Uji Model & Benchmark)
    expect(find.text('AI Model Benchmark'), findsOneWidget);
  });

  test('pesan Uji Model AI mengikuti bahasa', () {
    final golden = jsonDecode(File('assets/golden/golden.json').readAsStringSync()) as Map<String, dynamic>;
    final s = (golden['samples'] as List).first as Map<String, dynamic>;
    GoldenCheck check() => compareGolden(
          name: s['name'] as String,
          expected: s,
          yoloChecksum: (s['yolo_checksum'] as Map).cast<String, Object>(),
          cnnChecksum: (s['cnn_checksum'] as Map).cast<String, Object>(),
          detections: [
            for (final d in (s['yolo_dets'] as List).cast<Map<String, dynamic>>())
              Detection(d['label'] as String, (d['conf'] as num).toDouble(), (d['box'] as List)[0] as double,
                  (d['box'] as List)[1] as double, (d['box'] as List)[2] as double, ((d['box'] as List)[3] as num).toDouble()),
          ],
          cnnProbs: Float32List.fromList([for (final v in s['cnn_probs'] as List) (v as num).toDouble()]),
        );
    final id = check(), en = inLang(AppLang.en, check);
    expect(id.pass, isTrue);
    expect(en.pass, isTrue);
    expect(id.messages.first, contains('identik dengan Colab'));
    expect(en.messages.join(' '), allOf(contains('identical to Colab'), contains('detections match'), contains('class same')));
    expect(en.messages.join(' '), isNot(anyOf(contains('identik'), contains('deteksi cocok'), contains('kelas'))));
  });
}
