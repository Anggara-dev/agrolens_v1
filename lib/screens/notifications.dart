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
  bool _selecting = false; // mode pilih (checklist) pada tab yang terbuka
  final Set<Object> _sel = {}; // id notifikasi (int) atau id percakapan (String)
  static const _red = Color(0xFFE5393A);
  static const _icons = {
    'ph': Icons.science_outlined, 'plant': Icons.eco_outlined, 'drop': Icons.water_drop_outlined,
    'temp': Icons.thermostat, 'wifi': Icons.wifi, 'wifioff': Icons.wifi_off,
  };

  void _open(NotifItem n) {
    app.update(() => n.read = true);
    openNotifAction(Navigator.of(context), n.action);
  }

  /// Id item pada tab yang terbuka.
  List<Object> get _ids => tab == 0 ? [for (final n in app.notifs) n.id] : [for (final t in app.threads) t.id];

  void _startSelect([Object? first]) => setState(() {
        _selecting = true;
        _sel.clear();
        if (first != null) _sel.add(first);
      });

  void _stopSelect() => setState(() {
        _selecting = false;
        _sel.clear();
      });

  void _toggle(Object id) => setState(() => _sel.contains(id) ? _sel.remove(id) : _sel.add(id));

  void _toggleAll(bool all) => setState(() {
        _sel.clear();
        if (all) _sel.addAll(_ids);
      });

  Widget _check(Object id) => Checkbox(
        value: _sel.contains(id),
        onChanged: (_) => _toggle(id),
        activeColor: kDark,
        side: const BorderSide(color: Colors.white, width: 2),
      );

  Future<void> _delete(Set<Object> ids, {bool all = false}) async {
    final count = ids.length;
    if (count == 0) return;
    final chat = tab == 1;
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(switch ((chat, all)) {
          (false, true) => tr('Hapus semua notifikasi?', 'Delete all notifications?'),
          (false, false) => tr('Hapus $count notifikasi?', 'Delete $count notification(s)?'),
          (true, true) => tr('Hapus semua percakapan?', 'Delete all conversations?'),
          (true, false) => tr('Hapus $count percakapan?', 'Delete $count conversation(s)?'),
        }),
        content: Text(chat
            ? tr('Percakapan yang dihapus beserta seluruh pesannya tidak dapat dikembalikan.', 'Deleted conversations and all their messages cannot be restored.')
            : tr('Notifikasi yang dihapus tidak dapat dikembalikan.', 'Deleted notifications cannot be restored.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('Batal', 'Cancel'))),
          TextButton(onPressed: () => Navigator.pop(c, true), child: Text(tr('Hapus', 'Delete'), style: const TextStyle(color: Color(0xFFD32F2F)))),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    if (chat) {
      app.deleteThreads(ids.whereType<String>().toSet());
    } else {
      app.deleteNotifs(ids.whereType<int>().toSet());
    }
    _stopSelect();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(chat ? tr('$count percakapan dihapus', '$count conversation(s) deleted') : tr('$count notifikasi dihapus', '$count notification(s) deleted'))));
  }

  Widget _pill(String label, IconData icon, VoidCallback? onTap, {Color color = kDark, Key? key}) => Material(
        key: key,
        color: onTap == null ? Colors.white54 : Colors.white,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, size: 17, color: onTap == null ? Colors.black26 : color),
              const SizedBox(width: 5),
              Text(label, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: onTap == null ? Colors.black26 : color)),
            ]),
          ),
        ),
      );

  /// Baris aksi di atas daftar (Notifikasi atau Chat): Pilih / Hapus semua, atau (mode pilih) Pilih semua / Batal / Hapus.
  Widget _selectBar() {
    if (!_selecting) {
      return Row(mainAxisAlignment: MainAxisAlignment.end, children: [
        _pill(tr('Pilih', 'Select'), Icons.checklist_rounded, _startSelect, key: const Key('sel_select')),
        const SizedBox(width: 8),
        _pill(tr('Hapus semua', 'Delete all'), Icons.delete_sweep_outlined, () => _delete(_ids.toSet(), all: true), color: _red, key: const Key('sel_delete_all')),
      ]);
    }
    final total = _ids.length, n = _sel.length;
    return Row(children: [
      Checkbox(
        key: const Key('sel_select_all'),
        value: n == 0 ? false : (n == total ? true : null),
        tristate: true,
        onChanged: (_) => _toggleAll(n < total),
        activeColor: kDark,
        side: const BorderSide(color: kDark, width: 2),
      ),
      Expanded(
        child: GestureDetector(
          onTap: () => _toggleAll(n < total),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(n == 0 ? tr('Pilih semua', 'Select all') : tr('$n dipilih', '$n selected'),
                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14, color: kDark)),
          ),
        ),
      ),
      _pill(tr('Batal', 'Cancel'), Icons.close_rounded, _stopSelect, key: const Key('sel_cancel')),
      const SizedBox(width: 8),
      _pill(tr('Hapus', 'Delete'), Icons.delete_outline, n == 0 ? null : () => _delete({..._sel}), color: _red, key: const Key('sel_delete')),
    ]);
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
          onTap: () => setState(() {
            tab = i;
            _selecting = false;
            _sel.clear();
          }),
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
        onTap: () => _selecting ? _toggle(n.id) : _open(n),
        onLongPress: _selecting ? null : () => _startSelect(n.id),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Row(children: [
            if (_selecting) _check(n.id),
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
              if (!_selecting)
                PopupMenuButton<String>(
                  icon: const Icon(Icons.more_horiz, color: Colors.black),
                  onSelected: (v) => v == 'read' ? app.update(() => n.read = true) : app.deleteNotifs({n.id}),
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
      onTap: () => _selecting ? _toggle(t.id) : go(context, ChatPage(ctx: app.lastResult, thread: t)),
      onLongPress: _selecting ? null : () => _startSelect(t.id),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(children: [
          if (_selecting) _check(t.id),
          const CircleAvatar(radius: 28, backgroundColor: kBg, child: Text('🌱', style: TextStyle(fontSize: 26))),
          const SizedBox(width: 14),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(t.title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15)),
            Text(last, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFFEAF2D2), fontSize: 14)),
            Text(relTime(t.time), style: const TextStyle(color: Color(0xFF2F4A1E), fontSize: 13)),
          ])),
          if (!_selecting)
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_horiz, color: Colors.black),
              onSelected: (v) => v == 'read' ? app.update(() => t.unread = false) : app.deleteThreads({t.id}),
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
        builder: (_, __) {
          // item yang sudah terhapus (mis. dari perangkat lain) tidak lagi dihitung terpilih
          final ids = _ids;
          _sel.retainAll(ids);
          if (_selecting && ids.isEmpty) _selecting = false;
          return PopScope(
            canPop: !_selecting, // tombol kembali keluar dari mode pilih dahulu
            onPopInvokedWithResult: (didPop, _) {
              if (!didPop) _stopSelect();
            },
            child: _page(),
          );
        },
      );

  Widget _page() => NavScaffold(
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
                  GestureDetector(onTap: () => Navigator.maybePop(context), child: const Padding(padding: EdgeInsets.only(left: 4, right: 8), child: Icon(Icons.chevron_left, size: 30))),
                  Expanded(child: Container(padding: const EdgeInsets.all(4), decoration: BoxDecoration(color: const Color(0xFFE1EACD), borderRadius: BorderRadius.circular(32)), child: Row(children: [_tabBtn(tr('Notifikasi', 'Notifications'), 0, app.unreadNotif), _tabBtn('Chat', 1, app.unreadChat)]))),
                ]),
                const SizedBox(height: 6),
                if (_ids.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 2), child: _selectBar()),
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
      );
}
