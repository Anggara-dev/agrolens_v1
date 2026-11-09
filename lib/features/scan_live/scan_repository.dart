// Penyimpanan hasil pemeriksaan (fitur History). Struktur mengikuti ERD di SRS:
// Pemeriksaan (Waktu_Pemeriksaan, Status_Validasi, Waktu_Mulai_Deteksi, Waktu_Validasi)
// 1:1 Hasil_Analisis (Kondisi_Visual, Penilaian_Kesehatan, Rekomendasi) + Data_Sensor.
// v3: hasil tervalidasi DISIMPAN OTOMATIS (tanpa tombol) beserta gambar frame & kotak deteksi.
// Saat ini disimpan di memori (hilang saat aplikasi ditutup); nanti ganti dengan Firebase.
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import '../../ml/detection.dart';
import '../../ml/plant_health_model.dart';
import '../../ml/scan_validator.dart';

class ScanRecord {
  final String id;
  final DateTime waktuPemeriksaan;
  final bool statusValidasi;
  final DateTime waktuMulaiDeteksi;
  final DateTime waktuValidasi;
  final String status; // terindikasi | sehat | waspada
  final String? label; // kelas YOLO (Blast, Blight, Brown Spot, Healthy, Tungro)
  final String judul; // mis. "Terindikasi Blas"
  final String kondisiVisual; // label + ringkasan deteksi
  final String penilaianKesehatan; // status + tingkat keyakinan
  final List<String> catatan;
  final List<String> rekomendasi;
  final double skor;
  final double? suhuUdara, phTanah, kelembapanTanah;
  final DateTime? waktuPembacaanSensor;
  final String modelYolo, modelCnn; // NFR-17: versi model tercatat
  final Uint8List? gambarPng; // frame saat tervalidasi (orientasi tampilan)
  final int gambarLebar, gambarTinggi;
  final List<Detection> deteksi; // koordinat 0..1 relatif terhadap gambar

  const ScanRecord({
    required this.id,
    required this.waktuPemeriksaan,
    required this.statusValidasi,
    required this.waktuMulaiDeteksi,
    required this.waktuValidasi,
    required this.status,
    required this.label,
    required this.judul,
    required this.kondisiVisual,
    required this.penilaianKesehatan,
    required this.catatan,
    required this.rekomendasi,
    required this.skor,
    required this.suhuUdara,
    required this.phTanah,
    required this.kelembapanTanah,
    required this.waktuPembacaanSensor,
    required this.modelYolo,
    required this.modelCnn,
    required this.gambarPng,
    required this.gambarLebar,
    required this.gambarTinggi,
    required this.deteksi,
  });

  factory ScanRecord.fromValidated({
    required PlantHealthResult health,
    required ValidationEvent event,
    required List<Detection> detections,
    required String modelYolo,
    required String modelCnn,
    Uint8List? imagePng,
    int imageWidth = 0,
    int imageHeight = 0,
  }) {
    final d = describeHealth(health);
    // FR-32: data sensor terakhir tetap disimpan bersama waktu pembacaannya, walau bukan data terkini.
    final s = health.sensor;
    final now = DateTime.now();
    return ScanRecord(
      id: now.microsecondsSinceEpoch.toString(),
      waktuPemeriksaan: now,
      statusValidasi: true,
      waktuMulaiDeteksi: DateTime.fromMillisecondsSinceEpoch(event.startMs),
      waktuValidasi: DateTime.fromMillisecondsSinceEpoch(event.validatedMs),
      status: health.status,
      label: health.label,
      judul: d.title,
      kondisiVisual: '${kNamaPenyakit[health.label] ?? '-'}; ${detections.length} area terdeteksi',
      penilaianKesehatan: '${d.title} — ${d.subtitle}',
      catatan: d.notes,
      rekomendasi: d.recommendations,
      skor: health.score,
      suhuUdara: s?.temperatureC,
      phTanah: s?.soilPh,
      kelembapanTanah: s?.soilMoisturePct,
      waktuPembacaanSensor: s?.timestamp,
      modelYolo: modelYolo,
      modelCnn: modelCnn,
      gambarPng: imagePng,
      gambarLebar: imageWidth,
      gambarTinggi: imageHeight,
      deteksi: List.unmodifiable(detections),
    );
  }

  /// Untuk disimpan ke Firebase nanti (gambar diunggah terpisah, mis. ke Storage).
  Map<String, Object?> toMap() => {
        'id': id,
        'waktu_pemeriksaan': waktuPemeriksaan.toIso8601String(),
        'status_validasi': statusValidasi,
        'waktu_mulai_deteksi': waktuMulaiDeteksi.toIso8601String(),
        'waktu_validasi': waktuValidasi.toIso8601String(),
        'status': status,
        'label': label,
        'kondisi_visual': kondisiVisual,
        'penilaian_kesehatan': penilaianKesehatan,
        'rekomendasi': rekomendasi,
        'skor': skor,
        'suhu_udara': suhuUdara,
        'ph_tanah': phTanah,
        'kelembapan_tanah': kelembapanTanah,
        'waktu_pembacaan_sensor': waktuPembacaanSensor?.toIso8601String(),
        'model_yolo': modelYolo,
        'model_cnn': modelCnn,
        'deteksi': [
          for (final e in deteksi) {'label': e.label, 'conf': e.conf, 'box': [e.x1, e.y1, e.x2, e.y2]},
        ],
      };
}

/// Repository riwayat. Turunan ChangeNotifier agar halaman Riwayat ikut diperbarui otomatis.
abstract class ScanRepository extends ChangeNotifier {
  Future<void> save(ScanRecord record);
  Future<List<ScanRecord>> all();
}

class InMemoryScanRepository extends ScanRepository {
  final List<ScanRecord> _items = [];

  @override
  Future<void> save(ScanRecord record) async {
    _items.insert(0, record);
    notifyListeners();
  }

  @override
  Future<List<ScanRecord>> all() async => List.unmodifiable(_items);
}
