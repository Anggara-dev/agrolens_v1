// Halaman Riwayat (SRS: History). Menampilkan hasil Scan yang tervalidasi & tersimpan otomatis:
// gambar frame + kotak deteksi, hasil Plant Health Model, data sensor, waktu, dan versi model.
// Widget ini bisa dipakai langsung atau dijadikan acuan untuk desain halaman Riwayat Anda.
import 'package:flutter/material.dart';

import 'detection_painter.dart';
import 'scan_repository.dart';

const _hijau = Color(0xFF2E7D32);
const _krem = Color(0xFFFAF7F0);

String _jam(DateTime t) =>
    '${t.day.toString().padLeft(2, '0')}/${t.month.toString().padLeft(2, '0')}/${t.year} '
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

/// Gambar riwayat + kotak deteksi di atasnya.
class ScanRecordImage extends StatelessWidget {
  final ScanRecord record;
  const ScanRecordImage(this.record, {super.key});

  @override
  Widget build(BuildContext context) {
    final png = record.gambarPng;
    if (png == null || record.gambarLebar == 0) {
      return const AspectRatio(aspectRatio: 3 / 4, child: ColoredBox(color: Colors.black12));
    }
    return AspectRatio(
      aspectRatio: record.gambarLebar / record.gambarTinggi,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Image.memory(png, fit: BoxFit.fill, gaplessPlayback: true),
          CustomPaint(painter: DetectionPainter(record.deteksi)),
        ],
      ),
    );
  }
}

class ScanHistoryPage extends StatelessWidget {
  final ScanRepository repository;
  const ScanHistoryPage({super.key, required this.repository});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _krem,
      appBar: AppBar(title: const Text('Riwayat Pemeriksaan')),
      body: ListenableBuilder(
        listenable: repository,
        builder: (context, _) => FutureBuilder<List<ScanRecord>>(
          future: repository.all(),
          builder: (context, snap) {
            final items = snap.data ?? const <ScanRecord>[];
            if (items.isEmpty) {
              return const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text('Belum ada riwayat.\nHasil Scan yang tervalidasi akan tersimpan otomatis di sini.',
                      textAlign: TextAlign.center),
                ),
              );
            }
            return ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: items.length,
              separatorBuilder: (_, __) => const SizedBox(height: 12),
              itemBuilder: (context, i) => _ItemRiwayat(items[i]),
            );
          },
        ),
      ),
    );
  }
}

class _ItemRiwayat extends StatelessWidget {
  final ScanRecord r;
  const _ItemRiwayat(this.r);

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ScanRecordDetailPage(r))),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 84,
                child: ClipRRect(borderRadius: BorderRadius.circular(10), child: ScanRecordImage(r)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(r.judul, style: const TextStyle(fontWeight: FontWeight.w700, color: _hijau, fontSize: 15)),
                    const SizedBox(height: 2),
                    Text(_jam(r.waktuPemeriksaan), style: const TextStyle(fontSize: 12, color: Colors.black54)),
                    const SizedBox(height: 4),
                    Text(r.kondisiVisual, style: const TextStyle(fontSize: 12)),
                    if (r.rekomendasi.isNotEmpty)
                      Text('Saran: ${r.rekomendasi.first}',
                          maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class ScanRecordDetailPage extends StatelessWidget {
  final ScanRecord r;
  const ScanRecordDetailPage(this.r, {super.key});

  @override
  Widget build(BuildContext context) {
    String fmt(double? v, String unit) => v == null ? '-' : '${v.toStringAsFixed(1).replaceAll('.', ',')}$unit';
    return Scaffold(
      backgroundColor: _krem,
      appBar: AppBar(title: const Text('Detail Pemeriksaan')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          ClipRRect(borderRadius: BorderRadius.circular(16), child: ScanRecordImage(r)),
          const SizedBox(height: 12),
          Text(r.judul, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: _hijau)),
          Text(r.penilaianKesehatan, style: const TextStyle(fontSize: 13)),
          const SizedBox(height: 8),
          for (final n in r.catatan) Text('• $n', style: const TextStyle(fontSize: 13)),
          const SizedBox(height: 12),
          const Text('Rekomendasi', style: TextStyle(fontWeight: FontWeight.w700)),
          for (final s in r.rekomendasi) Text('• $s', style: const TextStyle(fontSize: 13)),
          const SizedBox(height: 12),
          const Text('Data sensor saat pemeriksaan', style: TextStyle(fontWeight: FontWeight.w700)),
          Text('Suhu udara ${fmt(r.suhuUdara, ' °C')} · pH tanah ${fmt(r.phTanah, '')} · '
              'Kelembapan tanah ${fmt(r.kelembapanTanah, '%')}'),
          const SizedBox(height: 12),
          Text(
            'Mulai deteksi ${_jam(r.waktuMulaiDeteksi)} · tervalidasi ${_jam(r.waktuValidasi)}\n'
            'Model: ${r.modelYolo} + ${r.modelCnn}',
            style: const TextStyle(fontSize: 11, color: Colors.black54),
          ),
        ],
      ),
    );
  }
}
