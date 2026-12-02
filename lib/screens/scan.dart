import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../l10n.dart';
import '../features/ar/ar_channel.dart';
import '../features/ar/unity_scan_page.dart';

/// Pintu masuk Scan (tombol Deteksi, Riwayat, notifikasi): langsung membuka Scan AR Unity (FR-33 – FR-36).
///
/// - Kamera AR, label 3D, dan lembar detail dari Unity (unity/Agrolens_AR_PTC); diagnosis tetap di Flutter.
/// - HP tanpa ARCore atau izin kamera mendapat penjelasan dari halaman Scan AR itu sendiri.
/// - APK tanpa tampilan Unity (android/unityLibrary tidak ada saat build): pesan di halaman ini.
class ScanPage extends StatefulWidget {
  const ScanPage({super.key});
  @override
  State<ScanPage> createState() => _ScanPageState();
}

class _ScanPageState extends State<ScanPage> {
  bool _missing = kIsWeb;

  @override
  void initState() {
    super.initState();
    if (!kIsWeb) _open();
  }

  Future<void> _open() async {
    final unity = await ArChannel.hasUnity();
    if (!mounted) return;
    if (!unity) {
      setState(() => _missing = true);
      return;
    }
    Navigator.pushReplacement(
      context,
      PageRouteBuilder(
        pageBuilder: (_, __, ___) => const UnityScanPage(),
        transitionDuration: Duration.zero,
        reverseTransitionDuration: const Duration(milliseconds: 200),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        body: Center(
          child: _missing
              ? Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.view_in_ar, color: Colors.white, size: 44),
                    const SizedBox(height: 12),
                    Text(
                        kIsWeb
                            ? tr('Scan AR hanya tersedia di aplikasi Android.', 'AR Scan is only available in the Android app.')
                            : tr('Tampilan Scan AR belum ikut di aplikasi ini. Pasang versi aplikasi yang lengkap.',
                                'The AR Scan view is not included in this app build. Install the full version of the app.'),
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.white, fontSize: 16)),
                    const SizedBox(height: 16),
                    FilledButton(onPressed: () => Navigator.maybePop(context), child: Text(tr('Kembali', 'Back'))),
                  ]),
                )
              : const SizedBox(width: 32, height: 32, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 3)),
        ),
      );
}
