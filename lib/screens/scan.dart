import 'dart:typed_data';
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import '../data.dart';
import '../state.dart';
import 'chat.dart';
import 'common.dart';
import 'done.dart';

enum _Stage { ready, analyzing, result }

/// Alur: kamera (ketuk tombol Deteksi) -> menganalisis -> hasil AR -> Ask AgroLens / Selesai.
class ScanPage extends StatefulWidget {
  const ScanPage({super.key});
  @override
  State<ScanPage> createState() => _ScanPageState();
}

class _ScanPageState extends State<ScanPage> {
  _Stage stage = _Stage.ready;
  int step = 2;
  bool busy = false;
  ScanResult? result;
  Uint8List? photo;
  CameraController? cam;
  String? camError;

  @override
  void initState() {
    super.initState();
    _initCam();
  }

  Future<void> _initCam() async {
    try {
      final cams = await availableCameras();
      if (cams.isEmpty) throw 'tidak ada kamera';
      final c = CameraController(cams.firstWhere((x) => x.lensDirection == CameraLensDirection.back, orElse: () => cams.first), ResolutionPreset.medium, enableAudio: false);
      await c.initialize();
      if (!mounted) {
        c.dispose();
        return;
      }
      setState(() => cam = c);
    } catch (_) {
      if (mounted) setState(() => camError = 'Kamera tidak tersedia, memakai mode simulasi.');
    }
  }

  @override
  void dispose() {
    cam?.dispose();
    super.dispose();
  }

  Future<void> run() async {
    if (busy || stage != _Stage.ready) return;
    busy = true;
    Uint8List? bytes;
    try {
      final c = cam;
      if (c != null && c.value.isInitialized) {
        final f = await c.takePicture();
        bytes = await f.readAsBytes();
      }
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      photo = bytes;
      stage = _Stage.analyzing;
      step = 2;
    });
    Future.delayed(const Duration(seconds: 2), () {
      if (mounted) setState(() => step = 3);
    });
    final r = await scanService.analyze(bytes);
    if (!mounted) return;
    app.addScan(r, bytes);
    setState(() {
      result = r;
      stage = _Stage.result;
    });
  }

  Widget _bg() {
    final c = cam;
    if (photo != null && stage != _Stage.ready) return SizedBox.expand(child: Image.memory(photo!, fit: BoxFit.cover));
    if (stage == _Stage.ready && c != null && c.value.isInitialized) {
      final size = MediaQuery.of(context).size;
      var scale = size.aspectRatio * c.value.aspectRatio;
      if (scale < 1) scale = 1 / scale;
      return SizedBox.expand(child: ClipRect(child: Transform.scale(scale: scale, child: Center(child: CameraPreview(c)))));
    }
    return AppImage('rice_close', fallback: gradientBox(const [Color(0xFFB8C93A), Color(0xFFD9A441), Color(0xFF8A6A2A)]));
  }

  @override
  Widget build(BuildContext context) => NavScaffold(
        onScan: run,
        body: Stack(fit: StackFit.expand, children: [
          _bg(),
          Container(color: Colors.black.withOpacity(.1)),
          SafeArea(child: switch (stage) { _Stage.ready => ready(), _Stage.analyzing => analyzing(), _Stage.result => resultView() }),
        ]),
      );

  Widget topBar() => Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          const Text('Scan Tanaman', style: TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.bold)),
          Container(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10), decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(24)), child: const Row(mainAxisSize: MainAxisSize.min, children: [CircleAvatar(radius: 6, backgroundColor: Color(0xFFE5393A)), SizedBox(width: 8), Text('Realtime CV', style: TextStyle(fontWeight: FontWeight.w800))])),
        ]),
      );

  Widget ready() => Column(children: [
        topBar(),
        const Padding(padding: EdgeInsets.fromLTRB(40, 28, 40, 0), child: Text('Arahkan kamera ke bagian tanaman padi yang ingin diperiksa.', textAlign: TextAlign.center, style: TextStyle(color: Colors.white, fontSize: 17, shadows: [Shadow(blurRadius: 6, color: Colors.black54)]))),
        if (camError != null) Padding(padding: const EdgeInsets.only(top: 10), child: pill(camError!, bg: Colors.black54, fg: Colors.white)),
        const Spacer(),
        const SizedBox(width: 280, height: 320, child: CornerFrame()),
        const Spacer(),
        pill('Ketuk tombol Deteksi untuk memindai', bg: Colors.black45, fg: Colors.white, size: 13),
        const SizedBox(height: 108),
      ]);

  Widget analyzing() {
    Widget s(int i, String t) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 14),
          child: Row(children: [
            SizedBox(width: 22, child: step > i ? const Icon(Icons.check, color: Color(0xFF2E7D32), size: 20) : (step == i ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black87)) : const Icon(Icons.circle_outlined, color: Colors.black45, size: 18))),
            const SizedBox(width: 14),
            Text(t, style: TextStyle(fontWeight: step == i ? FontWeight.w800 : FontWeight.w400, color: step > i ? const Color(0xFF2E7D32) : (step == i ? Colors.black : Colors.black54), fontSize: 18)),
          ]),
        );
    return Column(children: [
      topBar(),
      Expanded(
        child: LayoutBuilder(builder: (_, c) {
          final w = c.maxWidth, h = c.maxHeight;
          return Stack(children: [
            Positioned(left: w * .22, right: w * .03, top: h * .05, bottom: h * .22, child: const DashBox(radius: 22)),
            Positioned(left: w * .31, width: w * .16, top: h * .27, bottom: h * .02, child: const DashBox(radius: 14)),
            Positioned(left: w * .36, right: w * .01, top: h * .55, height: h * .2, child: const DashBox(radius: 26)),
            Center(child: Container(width: 160, height: 160, decoration: const BoxDecoration(color: kLime, shape: BoxShape.circle), child: const Column(mainAxisAlignment: MainAxisAlignment.center, children: [Text('🌾', style: TextStyle(fontSize: 38)), SizedBox(height: 6), Text('MENGANALISIS', style: TextStyle(fontWeight: FontWeight.w800))]))),
          ]);
        }),
      ),
      Container(margin: const EdgeInsets.fromLTRB(10, 0, 10, 104), padding: const EdgeInsets.symmetric(vertical: 10), decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(30)), child: Column(children: [s(0, 'Kamera smartphone aktif'), s(1, 'Deteksi tanaman padi'), s(2, 'Analisis malai & daun'), s(3, 'Membuat AR overlay')])),
    ]);
  }

  Widget label(String t) => Container(padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12), decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(24)), child: Text(t, style: const TextStyle(fontWeight: FontWeight.w800)));

  Widget resultView() {
    final r = result!;
    final ripe = r.maturity >= 85;
    final sh = MediaQuery.of(context).size.height;
    Widget stat(Widget icon, String t, Widget value) => Column(children: [icon, Text(t, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800)), value]);
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
        child: Row(children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Padi · Oryza sativa', style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold)),
            Text('Fase ${r.phase.toLowerCase()} · ±${app.daysSincePlanting} HST · sawah 2 ha', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 12)),
          ])),
          const SizedBox(width: 10),
          GestureDetector(
            onTap: () => Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const DonePage())),
            child: Container(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9), decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(24)), child: const Row(mainAxisSize: MainAxisSize.min, children: [CircleAvatar(radius: 6, backgroundColor: Color(0xFF2E7D32)), SizedBox(width: 8), Text('Selesai', style: TextStyle(fontWeight: FontWeight.w800))])),
          ),
        ]),
      ),
      const SizedBox(height: 10),
      label('Malai ${ripe ? "masak" : "belum masak"} · ${r.maturity}%'),
      Container(width: 2, height: 10, color: Colors.white),
      Expanded(
        child: LayoutBuilder(builder: (_, c) {
          final w = c.maxWidth, h = c.maxHeight;
          return Stack(clipBehavior: Clip.none, children: [
            Positioned(left: w * .27, right: w * .02, top: 0, bottom: h * .16, child: Container(decoration: BoxDecoration(border: Border.all(color: kLime, width: 3), borderRadius: BorderRadius.circular(18)))),
            Positioned(left: w * .33, width: w * .17, top: h * .28, bottom: 4, child: const DashBox(radius: 14)),
            Positioned(left: w * .4, right: w * .02, top: h * .6, height: h * .18, child: const DashBox(color: Color(0xFFF2A33A), radius: 24)),
            Positioned(
              left: w * .03, top: 4, bottom: 4,
              child: FittedBox(
                fit: BoxFit.scaleDown, alignment: Alignment.topLeft,
                child: Container(
                  width: 110, padding: const EdgeInsets.symmetric(vertical: 16),
                  decoration: BoxDecoration(color: kLime, borderRadius: BorderRadius.circular(30)),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    stat(const Icon(Icons.favorite_border), 'KESEHATAN', Text('${r.health}%', style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900))),
                    const SizedBox(height: 12),
                    stat(const Text('🌾', style: TextStyle(fontSize: 22)), 'KEMATANGAN', Text('${r.maturity}%', style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900))),
                    const SizedBox(height: 12),
                    stat(const Text('🐛', style: TextStyle(fontSize: 22)), 'HAMA', Text(r.pest ? 'ADA' : 'TIDAK\nADA', textAlign: TextAlign.center, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900, height: 1.05))),
                  ]),
                ),
              ),
            ),
            Positioned(right: w * .02, bottom: 0, child: label(ripe ? 'Daun bendera mulai mengering' : 'Daun masih hijau')),
          ]);
        }),
      ),
      ConstrainedBox(
        constraints: BoxConstraints(maxHeight: sh * .34),
        child: cardBox(
          SingleChildScrollView(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, runSpacing: 6, children: [
                Text(r.headline, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800)),
                pill(r.harvest, bg: kLime, fg: Colors.black, size: 13),
              ]),
              const SizedBox(height: 6),
              Text(r.note, style: const TextStyle(color: Colors.black54, fontSize: 14)),
              const SizedBox(height: 3),
              const Text('Estimasi dari analisis warna foto, bukan diagnosis pasti.', style: TextStyle(color: Colors.black38, fontSize: 11)),
              const SizedBox(height: 10),
              Center(child: FilledButton(onPressed: () => go(context, ChatPage(ctx: r)), style: FilledButton.styleFrom(backgroundColor: const Color(0xFF16210F), padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 16)), child: const Text('✨ Ask AgroLens', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)))),
            ]),
          ),
          margin: const EdgeInsets.fromLTRB(12, 8, 12, 100),
        ),
      ),
    ]);
  }
}
