import 'package:flutter/material.dart';
import '../l10n.dart';
import '../state.dart';
import 'chat.dart';
import 'common.dart';
import 'pages.dart';
import 'scan.dart';

/// Membuka halaman tujuan notifikasi (dari daftar Notifikasi atau dari status bar HP).
/// [fromSystem]: aksi kosong membuka daftar Notifikasi.
void openNotifAction(NavigatorState nav, String action, {bool fromSystem = false}) {
  Route<void> page(Widget w) => MaterialPageRoute(builder: (_) => w);
  switch (action) {
    case 'monitor':
      tabIndex.value = 1;
      nav.popUntil((r) => r.isFirst);
    case 'scan':
      nav.push(page(const ScanPage()));
    case 'devices':
      nav.push(page(const DevicesPage()));
    case 'profile':
      nav.push(page(const ProfilePage()));
    default:
      if (fromSystem) nav.push(page(const NotificationsPage()));
  }
}

class NotificationsPage extends StatefulWidget {
  const NotificationsPage({super.key});
  @override
  State<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends State<NotificationsPage> {
  int tab = 0;
  static const _icons = {
    'ph': Icons.science_outlined, 'plant': Icons.eco_outlined, 'drop': Icons.water_drop_outlined,
    'temp': Icons.thermostat, 'wifi': Icons.wifi, 'wifioff': Icons.wifi_off,
  };

  void _open(NotifItem n) {
    app.update(() => n.read = true);
    openNotifAction(Navigator.of(context), n.action);
  }

  Widget _badge(String level) {
    final (c, ic) = switch (level) {
      'warn' => (const Color(0xFFF2A33A), Icons.warning_amber_rounded),
      'alert' => (const Color(0xFFE5393A), Icons.priority_high),
      _ => (const Color(0xFF2E7D32), Icons.check),
    };
    return Container(width: 22, height: 22, decoration: BoxDecoration(color: c, shape: BoxShape.circle, border: Border.all(color: kOlive, width: 2)), child: Icon(ic, color: Colors.white, size: 13));
  }

  Widget _tabBtn(String t, int i, int count) => Expanded(
        child: GestureDetector(
          onTap: () => setState(() => tab = i),
          child: Container(
            height: 54, alignment: Alignment.center,
            decoration: BoxDecoration(color: tab == i ? Colors.white : Colors.transparent, borderRadius: BorderRadius.circular(28)),
            child: Stack(clipBehavior: Clip.none, children: [
              Text(t, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16, color: tab == i ? kDark : Colors.black54)),
              if (count > 0) Positioned(right: -22, top: -8, child: Container(width: 22, height: 22, alignment: Alignment.center, decoration: const BoxDecoration(color: Color(0xFFE5393A), shape: BoxShape.circle), child: Text('$count', style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold)))),
            ]),
          ),
        ),
      );

  List<PopupMenuEntry<String>> _menu() => [
        PopupMenuItem(value: 'read', child: Text(tr('Tandai dibaca', 'Mark as read'))),
        PopupMenuItem(value: 'del', child: Text(tr('Hapus', 'Delete'))),
      ];

  Widget _notifRow(NotifItem n) => InkWell(
        onTap: () => _open(n),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Row(children: [
            Stack(clipBehavior: Clip.none, children: [
              CircleAvatar(radius: 28, backgroundColor: kBg, child: Icon(_icons[n.icon] ?? Icons.notifications_none, color: kDark, size: 30)),
              Positioned(right: -4, bottom: -4, child: _badge(n.level)),
            ]),
            const SizedBox(width: 14),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(n.title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15)),
              Text(n.sub, style: const TextStyle(color: Color(0xFFEAF2D2), fontSize: 14)),
              Text(relTime(n.time), style: const TextStyle(color: Color(0xFF2F4A1E), fontSize: 13)),
            ])),
            Column(children: [
              PopupMenuButton<String>(
                icon: const Icon(Icons.more_horiz, color: Colors.black),
                onSelected: (v) => app.update(() => v == 'read' ? n.read = true : app.notifs.remove(n)),
                itemBuilder: (_) => _menu(),
              ),
              if (!n.read) Container(width: 10, height: 10, margin: const EdgeInsets.only(right: 12), decoration: const BoxDecoration(color: Color(0xFFFFD54F), shape: BoxShape.circle)),
            ]),
          ]),
        ),
      );

  Widget _chatRow(ChatThread t) {
    final last = t.msgs.isEmpty ? '' : t.msgs.last.$2.replaceAll('\n', ' ');
    return InkWell(
      onTap: () => go(context, ChatPage(ctx: app.lastResult, thread: t)),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(children: [
          const CircleAvatar(radius: 28, backgroundColor: kBg, child: Text('🌱', style: TextStyle(fontSize: 26))),
          const SizedBox(width: 14),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(t.title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15)),
            Text(last, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFFEAF2D2), fontSize: 14)),
            Text(relTime(t.time), style: const TextStyle(color: Color(0xFF2F4A1E), fontSize: 13)),
          ])),
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_horiz, color: Colors.black),
            onSelected: (v) => app.update(() => v == 'read' ? t.unread = false : app.threads.remove(t)),
            itemBuilder: (_) => _menu(),
          ),
          if (t.unread) Container(width: 10, height: 10, margin: const EdgeInsets.only(right: 4), decoration: const BoxDecoration(color: Color(0xFFFFD54F), shape: BoxShape.circle)),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: app,
        builder: (_, __) => NavScaffold(
          onScan: () {
            Navigator.of(context).popUntil((r) => r.isFirst);
            go(context, const ScanPage());
          },
          body: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
              child: Container(
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 6),
                decoration: BoxDecoration(color: kOlive, borderRadius: BorderRadius.circular(40)),
                child: Column(children: [
                  Row(children: [
                    GestureDetector(onTap: () => Navigator.pop(context), child: const Padding(padding: EdgeInsets.only(left: 4, right: 8), child: Icon(Icons.chevron_left, size: 30))),
                    Expanded(child: Container(padding: const EdgeInsets.all(4), decoration: BoxDecoration(color: const Color(0xFFE1EACD), borderRadius: BorderRadius.circular(32)), child: Row(children: [_tabBtn(tr('Notifikasi', 'Notifications'), 0, app.unreadNotif), _tabBtn('Chat', 1, app.unreadChat)]))),
                  ]),
                  const SizedBox(height: 6),
                  Expanded(
                    child: tab == 0
                        ? (app.notifs.isEmpty
                            ? Center(child: Text(tr('Belum ada notifikasi.', 'No notifications yet.'), style: const TextStyle(color: Colors.white)))
                            : ListView(children: [for (final n in app.notifs) _notifRow(n)]))
                        : (app.threads.isEmpty
                            ? Center(child: Text(tr('Belum ada percakapan.', 'No conversations yet.'), style: const TextStyle(color: Colors.white)))
                            : ListView(children: [for (final t in app.threads) _chatRow(t)])),
                  ),
                ]),
              ),
            ),
          ),
        ),
      );
}
