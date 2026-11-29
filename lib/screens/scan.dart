import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../l10n.dart';
import '../features/ar/ar_channel.dart';
import '../features/ar/ar_scan_page.dart';
import '../features/ar/unity_scan_page.dart';

/// Pintu masuk Scan (tombol Deteksi, Riwayat, notifikasi): langsung membuka Scan AR (FR-33 – FR-36).
///
/// - Tampilan Unity bila ikut APK dan HP cukup kuat (RAM ≥ 3 GB, lihat ArBridge.hasUnity).
/// - Selain itu Scan AR native (ARCore + label Flutter), dengan model dan alur validasi yang sama.
/// - HP tanpa ARCore mendapat penjelasan dari halaman Scan AR itu sendiri.
class ScanPage extends StatefulWidget {
  const ScanPage({super.key});
  @override
  State<ScanPage> createState() => _ScanPageState();
}

class _ScanPageState extends State<ScanPage> {
  @override
  void initState() {
    super.initState();
    if (!kIsWeb) _open();
  }

  Future<void> _open() async {
    final unity = await ArChannel.hasUnity();
    if (!mounted) return;
    Navigator.pushReplacement(
      context,
      PageRouteBuilder(
        pageBuilder: (_, __, ___) => unity ? const UnityScanPage() : const ArScanPage(),
        transitionDuration: Duration.zero,
        reverseTransitionDuration: const Duration(milliseconds: 200),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        body: Center(
          child: kIsWeb
              ? Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.view_in_ar, color: Colors.white, size: 44),
                    const SizedBox(height: 12),
                    Text(tr('Scan AR hanya tersedia di aplikasi Android.', 'AR Scan is only available in the Android app.'),
                        textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 16)),
                    const SizedBox(height: 16),
                    FilledButton(onPressed: () => Navigator.maybePop(context), child: Text(tr('Kembali', 'Back'))),
                  ]),
                )
              : const SizedBox(width: 32, height: 32, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 3)),
        ),
      );
}
