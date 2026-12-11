import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LengthLimitingTextInputFormatter;
import '../l10n.dart';
import '../data.dart';
import '../state.dart';
import 'common.dart';
import 'done.dart';

class ChatPage extends StatefulWidget {
  final ScanResult ctx;
  final ChatThread? thread; // jika dari tab Chat: lanjutkan percakapan lama
  final bool sheet; // true: panel di atas kamera Scan/AR (FR-29)
  final ValueChanged<ChatThread>? onThread;
  const ChatPage({super.key, required this.ctx, this.thread, this.sheet = false, this.onThread});
  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  late final ChatThread t;
  final ctrl = TextEditingController();
  final scroll = ScrollController();
  bool loading = false;
  late bool _saved; // thread baru disimpan setelah pengguna mengirim pesan pertamanya

  @override
  void initState() {
    super.initState();
    // Chat baru dimulai kosong: tidak ada pertanyaan otomatis, pengguna menulis pesannya sendiri.
    t = widget.thread ?? ChatThread(DateTime.now().microsecondsSinceEpoch.toString(), tr('Percakapan baru', 'New conversation'), DateTime.now(), []);
    _saved = widget.thread != null;
    if (widget.thread != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => app.update(() => t.unread = false));
    }
  }

  @override
  void dispose() {
    ctrl.dispose();
    scroll.dispose();
    super.dispose();
  }

  /// Ada hasil scan untuk konteks? (dari layar Scan, atau pemeriksaan tersimpan di Riwayat)
  bool get _hasScan => widget.ctx.phmStatus != null || widget.ctx.label != null || app.latest != null;

  String get _ctxLine => _hasScan
      ? tr('Kesehatan ${widget.ctx.health}% · ${widget.ctx.pest ? "terindikasi gangguan" : "tanpa gangguan"}',
          'Health ${widget.ctx.health}% · ${widget.ctx.pest ? "problem indicated" : "no problems"}')
      : tr('Belum ada hasil scan · lakukan Scan untuk menambah konteks', 'No scan result yet · run a Scan to add context');

  /// Model NLP Ask AgroLens berbahasa Indonesia: di mode English, UI tetap English tetapi jawaban Indonesia.
  Widget _langNote() => !isEn
      ? const SizedBox.shrink()
      : const Padding(
          padding: EdgeInsets.fromLTRB(20, 4, 20, 0),
          child: Text('Ask AgroLens understands and answers in Indonesian (Bahasa Indonesia). Questions in Indonesian give the best results.',
              style: TextStyle(fontSize: 11.5, color: Color(0xFF8A5A00), fontStyle: FontStyle.italic)),
        );

  void _down() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (scroll.hasClients) scroll.animateTo(scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
      });

  Future<void> _reply(String q) async {
    setState(() => loading = true);
    final a = await chatService.ask(q, widget.ctx, sensorNotifier.value, history: t.msgs);
    if (!mounted) return;
    app.update(() => t.msgs.add((false, a)));
    setState(() => loading = false);
    _down();
  }

  /// [nlp] = teks yang dikirim ke NLP (pertanyaan cepat dalam Bahasa Indonesia saat UI English).
  void send(String q, {String? nlp}) {
    if (q.trim().isEmpty || loading) return;
    ctrl.clear();
    app.update(() => t.msgs.add((true, q.trim())));
    if (!_saved) {
      // pesan pertama menjadi judul percakapan, lalu thread disimpan ke daftar chat
      _saved = true;
      t.title = q.trim();
      t.time = DateTime.now();
      app.saveThread(t);
      widget.onThread?.call(t);
    }
    setState(() {});
    _down();
    _reply(nlp ?? q);
  }

  Widget _bubble((bool, String) m) {
    final user = m.$1;
    final bubble = Container(
      constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * (user ? .78 : .72)),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(color: user ? const Color(0xFFDDE8F5) : Colors.white, borderRadius: BorderRadius.circular(24), boxShadow: user ? null : const [BoxShadow(color: Color(0x14000000), blurRadius: 8, offset: Offset(0, 2))]),
      child: Text(m.$2, style: const TextStyle(fontSize: 15, height: 1.5, color: Color(0xFF1F2E1F))),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: user
          ? Align(alignment: Alignment.centerRight, child: bubble)
          : Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const CircleAvatar(radius: 20, backgroundColor: Color(0xFFEAF1EA), child: Text('🌱', style: TextStyle(fontSize: 18))),
              const SizedBox(width: 8),
              Flexible(child: bubble),
            ]),
    );
  }

  Widget _input() => Padding(
        padding: const EdgeInsets.all(12),
        child: Row(children: [
          // Batas 1000 karakter: pertanyaan pertama menjadi judul percakapan, dan database.rules.json menolak judul
          // yang lebih panjang (percakapan itu tidak akan tersinkron).
          Expanded(child: TextField(controller: ctrl, onSubmitted: send, inputFormatters: [LengthLimitingTextInputFormatter(1000)], decoration: InputDecoration(hintText: tr('Tulis pertanyaan...', 'Write a question...'), filled: true, fillColor: Colors.white, contentPadding: const EdgeInsets.symmetric(horizontal: 22, vertical: 18), border: OutlineInputBorder(borderRadius: BorderRadius.circular(32), borderSide: BorderSide.none)))),
          const SizedBox(width: 10),
          CircleAvatar(radius: 30, backgroundColor: const Color(0xFF2E5E48), child: IconButton(onPressed: () => send(ctrl.text), icon: const Icon(Icons.send, color: Colors.white))),
        ]),
      );

  Widget _messages() => ListView(controller: scroll, padding: const EdgeInsets.all(16), children: [
        for (final m in t.msgs) _bubble(m),
        if (loading) Padding(padding: const EdgeInsets.all(8), child: Text(tr('AgroLens sedang mengetik…', 'AgroLens is typing…'), style: const TextStyle(color: Colors.black54))),
      ]);

  Widget _chips() => SizedBox(
        height: 52,
        child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12), children: [
          for (final (id, en) in const [
            ('Kapan waktu panen?', 'When is harvest time?'),
            ('Perlu pengairan?', 'Does it need irrigation?'),
            ('Ada risiko hama?', 'Any pest risk?'),
            ('Bagaimana kondisi lingkungan?', 'How are the environmental conditions?'),
          ])
            Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ActionChip(label: Text(tr(id, en)), backgroundColor: Colors.white, side: BorderSide.none, onPressed: () => send(tr(id, en), nlp: id))),
        ]),
      );

  /// Panel chat di atas tampilan kamera: overlay AR tetap terlihat di bagian atas.
  Widget _sheet(BuildContext context) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: Container(
          height: MediaQuery.of(context).size.height * .62,
          decoration: const BoxDecoration(color: kBg, borderRadius: BorderRadius.vertical(top: Radius.circular(30))),
          child: SafeArea(
            top: false,
            child: Column(children: [
              Container(width: 44, height: 5, margin: const EdgeInsets.only(top: 10), decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(4))),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 8, 0),
                child: Row(children: [
                  const Text('✨ Ask AgroLens', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: kDark)),
                  const Spacer(),
                  IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close, color: kGreen)),
                ]),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                        tr('Konteks: hasil scan · $_ctxLine · ${app.sensorFresh ? "data sensor terkini" : "data sensor belum diperbarui"}',
                            'Context: scan result · $_ctxLine · ${app.sensorFresh ? "current sensor data" : "sensor data not updated"}'),
                        style: const TextStyle(fontSize: 12, color: Colors.black54))),
              ),
              _langNote(),
              Expanded(child: _messages()),
              _chips(),
              _input(),
            ]),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => widget.sheet ? _sheet(context) : Scaffold(
        body: SafeArea(
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 16, 8),
              child: Row(children: [
                IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.chevron_left, color: kGreen, size: 30)),
                const Expanded(child: Text('Ask AgroLens', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: kDark))),
                GestureDetector(
                  onTap: () => Navigator.pushAndRemoveUntil(context, MaterialPageRoute(builder: (_) => const DonePage()), (r) => r.isFirst),
                  child: pill(tr('Selesai', 'Done'), bg: const Color(0xFFEAF1EA), fg: kGreen, size: 15),
                ),
              ]),
            ),
            cardBox(Row(children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: SizedBox(width: 56, height: 56, child: AppImage('rice_close', fallback: Container(color: const Color(0xFF8A6A2A), child: const Icon(Icons.grass, color: Colors.amber)))),
              ),
              const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(_hasScan ? tr('Padi · fase ${widget.ctx.phase.toLowerCase()}', 'Rice · ${widget.ctx.phase.toLowerCase()} phase') : tr('Padi', 'Rice'),
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                Text(_hasScan ? tr('Hasil scan terbaru · $_ctxLine', 'Latest scan result · $_ctxLine') : _ctxLine, style: const TextStyle(fontSize: 12, color: Colors.black54)),
              ])),
            ]), padding: const EdgeInsets.all(12)),
            _langNote(),
            Expanded(child: _messages()),
            _chips(),
            _input(),
          ]),
        ),
      );
}
