import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:agrolens_v1/features/ar/ar_scan_page.dart';
import 'package:agrolens_v1/features/scan_live/detection_painter.dart';

void main() {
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
              ),
            ),
          ),
        );
        expect(t.takeException(), isNull);
        expect(find.text('Hawar Daun Bakteri'), findsOneWidget);
        expect(find.text('85%'), findsOneWidget);
        // Kartu penuh punya cincin keyakinan; penanda ringkas tidak.
        expect(find.byType(CircularProgressIndicator), compact ? findsNothing : findsOneWidget);
      });
    }
  }
}
