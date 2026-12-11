// Kartu sensor di Utama: label tidak terpotong di tengah kata, dan status berubah dari Offline saat alat online.
import 'package:agrolens_v1/cloud.dart' show serverTimeOffsetMs;
import 'package:agrolens_v1/data.dart';
import 'package:agrolens_v1/screens/home.dart';
import 'package:agrolens_v1/state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _pumpHome(WidgetTester tester, {double width = 360, double textScale = 1}) async {
  tester.view.physicalSize = Size(width * 3, 800 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(size: Size(width, 800), textScaler: TextScaler.linear(textScale)),
      child: const Scaffold(body: HomePage()),
    ),
  ));
  await tester.pump();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    sensorNotifier.value = const SensorData(32, 98, 12.1, 0); // suhu, kelembapan udara, pH, kelembapan tanah
    sensorTime.value = DateTime.now();
  });
  tearDown(() {
    app.deviceOnline = true;
    sensorTime.value = null;
  });

  test('jam HP maju 90 detik: data 30 detik lalu (jam server) tetap terkini', () {
    app.deviceOnline = true;
    final serverTime = DateTime.now().subtract(const Duration(seconds: 90)); // jam HP 90 detik lebih maju
    sensorTime.value = serverTime.subtract(const Duration(seconds: 30));
    serverTimeOffsetMs = 0; // tanpa koreksi: umur data terbaca 120 detik -> dianggap tidak terkini
    expect(app.sensorFresh, isFalse);
    serverTimeOffsetMs = -90000; // koreksi dari .info/serverTimeOffset
    expect(app.sensorFresh, isTrue);
    serverTimeOffsetMs = 0;
  });

  test('nama sensor dipecah per kata, bukan di tengah kata', () {
    expect(sensorTileLabel('Kelembapan tanah'), 'Kelembapan\ntanah');
    expect(sensorTileLabel('Suhu udara'), 'Suhu\nudara');
    expect(sensorTileLabel('Air temperature'), 'Air\ntemperature');
  });

  testWidgets('alat offline: keempat kartu menampilkan Offline', (tester) async {
    app.deviceOnline = false;
    await _pumpHome(tester);
    expect(find.text('Offline'), findsNWidgets(4));
    expect(find.text('Kelembapan\ntanah'), findsOneWidget);
    expect(find.text('Kelembapan\nudara'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('alat online: Offline berganti status nilai (Optimal / Perlu cek)', (tester) async {
    app.deviceOnline = false;
    await _pumpHome(tester);
    expect(find.text('Offline'), findsNWidgets(4));

    app.deviceOnline = true;
    app.refresh();
    await tester.pump();
    expect(find.text('Offline'), findsNothing);
    expect(find.text('Optimal'), findsOneWidget); // suhu 32 °C masih dalam 24–32
    expect(find.text('Perlu cek'), findsNWidgets(3)); // pH 12,1, tanah 0 %, udara 98 %
  });

  // Huruf diperbesar tidak diuji di sini: font tes Flutter (setiap huruf kotak penuh) jauh lebih lebar dari Roboto,
  // sehingga baris lain ikut "overflow" palsu. Ukuran huruf besar dicek lewat pratinjau dengan font asli.
  for (final w in [320.0, 360.0, 411.0]) {
    testWidgets('tanpa overflow di layar ${w.toInt()} dp', (tester) async {
      await _pumpHome(tester, width: w);
      expect(tester.takeException(), isNull);
      expect(find.text('Kelembapan\ntanah'), findsOneWidget);
    });
  }
}
