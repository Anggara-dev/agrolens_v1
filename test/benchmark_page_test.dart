// Benchmark Model AI (Akun → Model AI): tidak berjalan otomatis, XNNPACK/GPU/NNAPI tidak diuji kecuali dipilih.
import 'package:agrolens_v1/features/scan_live/runtime_benchmark_page.dart';
import 'package:agrolens_v1/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  tearDown(() => appLang.value = AppLang.id);

  testWidgets('dibuka pertama kali: menunggu tombol Mulai, XNNPACK/GPU/NNAPI mati', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const MaterialApp(home: RuntimeBenchmarkPage()));
    await tester.pump();
    expect(find.text('Mulai Benchmark'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing); // belum ada pengujian berjalan
    final sw = tester.widget<SwitchListTile>(find.byType(SwitchListTile));
    expect(sw.value, isFalse);
    expect(find.text('Uji juga XNNPACK, GPU & NNAPI'), findsOneWidget);
  });

  testWidgets('benchmark yang terputus dilanjutkan otomatis', (tester) async {
    SharedPreferences.setMockInitialValues({'agrolens_bench_running': 'gpu', 'agrolens_bench_risky': true});
    await tester.pumpWidget(const MaterialApp(home: RuntimeBenchmarkPage()));
    await tester.pump();
    expect(find.text('Mulai Benchmark'), findsNothing); // langsung masuk layar pengujian
    // Tutup halaman: pengujian berhenti di konfigurasi berikutnya (tanpa model TFLite di tes).
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('layar awal berbahasa Inggris', (tester) async {
    SharedPreferences.setMockInitialValues({});
    appLang.value = AppLang.en;
    await tester.pumpWidget(const MaterialApp(home: RuntimeBenchmarkPage()));
    await tester.pump();
    expect(find.text('Start Benchmark'), findsOneWidget);
    expect(find.text('Also test XNNPACK, GPU & NNAPI'), findsOneWidget);
  });
}
