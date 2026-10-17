import 'package:flutter_test/flutter_test.dart';
import 'package:agrolens_v1/main.dart';

void main() {
  testWidgets('AgroLens menampilkan aplikasi', (WidgetTester tester) async {
    await tester.pumpWidget(const AgroLensApp());

    expect(find.byType(AgroLensApp), findsOneWidget);
  });
}