// Kolom kata sandi (Masuk, Daftar, Kata Sandi Baru) punya ikon mata untuk menampilkan/menyembunyikan isi.
import 'package:agrolens_v1/screens/auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _wrap(Widget child) => MaterialApp(home: Scaffold(body: child));

bool _obscured(WidgetTester tester) => tester.widget<TextField>(find.byType(TextField)).obscureText;

void main() {
  testWidgets('kata sandi tersembunyi, ikon mata menampilkan dan menyembunyikan lagi', (tester) async {
    final ctrl = TextEditingController(text: 'Padi2026!');
    await tester.pumpWidget(_wrap(AuthField('Kata Sandi', '••••••••', Icons.lock_outline, ctrl, obscure: true)));

    expect(_obscured(tester), isTrue);
    expect(find.byIcon(Icons.visibility_outlined), findsOneWidget);
    expect(find.byTooltip('Tampilkan kata sandi'), findsOneWidget);
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.enableSuggestions, isFalse);
    expect(field.autocorrect, isFalse);

    await tester.tap(find.byIcon(Icons.visibility_outlined));
    await tester.pump();
    expect(_obscured(tester), isFalse);
    expect(find.byIcon(Icons.visibility_off_outlined), findsOneWidget);
    expect(find.byTooltip('Sembunyikan kata sandi'), findsOneWidget);
    expect(ctrl.text, 'Padi2026!', reason: 'isi tidak berubah saat ditampilkan');

    await tester.tap(find.byIcon(Icons.visibility_off_outlined));
    await tester.pump();
    expect(_obscured(tester), isTrue);
  });

  testWidgets('kolom biasa (email) tidak punya ikon mata', (tester) async {
    await tester.pumpWidget(_wrap(AuthField('Email', 'contoh@email.com', Icons.person_outline, TextEditingController())));
    expect(_obscured(tester), isFalse);
    expect(find.byIcon(Icons.visibility_outlined), findsNothing);
    expect(find.byIcon(Icons.visibility_off_outlined), findsNothing);
  });

  testWidgets('dua kolom sandi (sandi + konfirmasi) diatur masing-masing', (tester) async {
    await tester.pumpWidget(_wrap(Column(children: [
      AuthField('Kata Sandi', '', Icons.lock_outline, TextEditingController(), obscure: true),
      AuthField('Konfirmasi', '', Icons.lock_outline, TextEditingController(), obscure: true),
    ])));
    await tester.tap(find.byIcon(Icons.visibility_outlined).first);
    await tester.pump();
    final fields = tester.widgetList<TextField>(find.byType(TextField)).toList();
    expect(fields[0].obscureText, isFalse);
    expect(fields[1].obscureText, isTrue);
  });
}
