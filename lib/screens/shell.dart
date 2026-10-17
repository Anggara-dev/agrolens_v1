import 'package:flutter/material.dart';
import 'common.dart';
import 'home.dart';
import 'monitor.dart';
import 'history.dart';
import 'account.dart';
import 'scan.dart';

class Shell extends StatelessWidget {
  const Shell({super.key});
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
