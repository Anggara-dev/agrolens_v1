import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:agrolens_v1/features/ar/ar_scan_page.dart';
import 'package:agrolens_v1/features/scan_live/detection_painter.dart';
import 'package:agrolens_v1/ml/sensor_validation.dart';

void main() {
  final check = validateWithSensors(
    label: 'Blight',
    status: 'terindikasi',
    yellowPct: 10,
    env: EnvSnapshot(temp: 27, hum: 92, soil: 60, time: DateTime(2026, 11, 25)),
  );
  for (final glass in [false, true]) {
    for (final (yaw, compact) in [(0.0, false), (0.8, false), (-0.8, false), (0.0, true)]) {
      testWidgets('Label AR ${glass ? 'transparan' : 'putih'} yaw=$yaw${compact ? ' ringkas' : ''} tidak overflow', (t) async {
        await t.pumpWidget(
          MaterialApp(
            home: Center(
              child: arLabelPreview(
                title: 'Hawar Daun Bakteri',
                status: 'terindikasi',
                score: 0.85,
                color: kWarnaKelas['Blight']!,
                yaw: yaw,
                glass: glass,
                compact: compact,
                advice: const ['Kurangi genangan (±2–3 cm) dan hindari pupuk nitrogen berlebih saat gejala muncul.'],
                check: check,
              ),
            ),
          ),
        );
        expect(t.takeException(), isNull);
        expect(find.text('Hawar Daun Bakteri'), findsOneWidget);
        expect(find.text('85%'), findsOneWidget);
        // Kartu penuh punya cincin keyakinan; penanda ringkas tidak.
        expect(find.byType(CircularProgressIndicator), compact ? findsNothing : findsOneWidget);
        // Kartu penuh menampilkan saran pertama, hasil validasi sensor, dan petunjuk ketuk.
        expect(find.textContaining('Kurangi genangan', findRichText: true), compact ? findsNothing : findsOneWidget);
        expect(find.text('Didukung sensor'), compact ? findsNothing : findsOneWidget);
        expect(find.text('Ketuk detail ›'), compact ? findsNothing : findsOneWidget);
      });
    }
  }
}
