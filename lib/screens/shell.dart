import 'package:flutter/material.dart';
import '../system_notifications.dart';
import 'common.dart';
import 'home.dart';
import 'monitor.dart';
import 'history.dart';
import 'account.dart';
import 'scan.dart';

class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  @override
  void initState() {
    super.initState();
    // Android 13+: izin notifikasi diminta setelah pengguna masuk (NFR-12: izin diminta ke pengguna).
    WidgetsBinding.instance.addPostFrameCallback((_) => systemNotifier.requestPermission());
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
        valueListenable: tabIndex,
        builder: (_, i, __) => Scaffold(
          extendBody: true,
          body: IndexedStack(index: i, children: const [HomePage(), MonitorPage(), SizedBox(), HistoryPage(), AccountPage()]),
          bottomNavigationBar: BottomBar(current: i, onTap: (v) => tabIndex.value = v, onScan: () => go(context, const ScanPage())),
        ),
      );
}
