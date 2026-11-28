import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:agrolens_v1/features/scan_live/scan_detail_sheet.dart';
import 'package:agrolens_v1/ml/sensor_validation.dart';

void main() {
  testWidgets('detail menampilkan validasi sensor, penyebab menguning, dan saran bernomor', (t) async {
    final v = validateWithSensors(
      label: 'Healthy',
      status: 'sehat',
      yellowPct: 60,
      env: EnvSnapshot(temp: 36, hum: 60, soil: 30, ph: 6.0, time: DateTime(2026, 11, 25, 12)),
      dap: 50,
    );
    // layar tinggi agar seluruh isi ListView dibangun
    t.view.physicalSize = const Size(1080, 4000);
    t.view.devicePixelRatio = 2.5;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ScanDetailBody(
          title: 'Padi Sehat',
          status: 'sehat',
          conf: 88,
          level: 'tinggi',
          advice: combinedAdvice(const ['Lanjutkan pemantauan rutin.'], v),
          check: v,
        ),
      ),
    ));
    expect(t.takeException(), isNull);
    expect(find.text('Padi Sehat'), findsOneWidget);
    expect(find.text('Sehat · keyakinan 88% (tinggi)'), findsOneWidget);
    expect(find.text('VALIDASI SENSOR IoT'), findsOneWidget);
    expect(find.textContaining('Daun menguning'), findsOneWidget);
    expect(find.textContaining('Suhu tinggi 36,0 °C'), findsOneWidget);
    expect(find.text('SARAN TINDAKAN'), findsOneWidget);
    expect(find.text('1.'), findsOneWidget);
    expect(find.text('Lanjutkan pemantauan rutin.'), findsOneWidget);
    expect(find.text('Airi lahan sampai tergenang dangkal (±3–5 cm).'), findsOneWidget);
  });

  testWidgets('kemungkinan penyakit lain tampil beserta validasi sensornya', (t) async {
    final v = validateWithAlternatives(
      label: 'Blight',
      status: 'terindikasi',
      yellowPct: 10,
      env: EnvSnapshot(temp: 22, hum: 93, soil: 30, time: DateTime(2026, 11, 25, 12)),
      evidence: const {'Blight': 0.8, 'Blast': 0.45},
    );
    t.view.physicalSize = const Size(1080, 4000);
    t.view.devicePixelRatio = 2.5;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      home: Scaffold(body: ScanDetailBody(title: 'Hawar Daun Bakteri', status: 'terindikasi', advice: const ['Kurangi pupuk N.'], check: v)),
    ));
    expect(t.takeException(), isNull);
    expect(find.text('Kemungkinan penyakit lain'), findsOneWidget);
    expect(find.text('Blas · 45%'), findsOneWidget);
    expect(othersText(v), 'Blas 45%');
  });

  testWidgets('tanpa data sensor tetap tampil', (t) async {
    await t.pumpWidget(const MaterialApp(
      home: Scaffold(body: ScanDetailBody(title: 'Blas Daun', status: 'terindikasi', advice: ['Semprot fungisida.'])),
    ));
    expect(t.takeException(), isNull);
    expect(find.text('Belum ada validasi sensor untuk hasil ini.'), findsOneWidget);
    expect(find.byType(VerdictPill), findsNothing);
  });

  testWidgets('showScanDetail membuka lembar detail', (t) async {
    await t.pumpWidget(MaterialApp(
      home: Builder(
        builder: (c) => Scaffold(
          body: TextButton(
            onPressed: () => showScanDetail(c, title: 'Tungro', status: 'terindikasi', advice: const ['Periksa wereng hijau.']),
            child: const Text('buka'),
          ),
        ),
      ),
    ));
    await t.tap(find.text('buka'));
    await t.pumpAndSettle();
    expect(find.text('Tungro'), findsOneWidget);
    expect(find.text('Periksa wereng hijau.'), findsOneWidget);
  });
}
