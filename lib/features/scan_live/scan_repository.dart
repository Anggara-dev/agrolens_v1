// Penyimpanan hasil pemeriksaan (fitur History). Struktur mengikuti ERD di SRS:
// Pemeriksaan (Waktu_Pemeriksaan, Status_Validasi, Waktu_Mulai_Deteksi, Waktu_Validasi)
// 1:1 Hasil_Analisis (Kondisi_Visual, Penilaian_Kesehatan, Rekomendasi) + Data_Sensor.
// Saat ini disimpan di memori; nanti ganti dengan implementasi Firebase.
import '../../ml/plant_health_model.dart';
import '../../ml/scan_validator.dart';

class ScanRecord {
  final String id;
  final DateTime waktuPemeriksaan;
  final bool statusValidasi;
  final DateTime waktuMulaiDeteksi;
  final DateTime waktuValidasi;
  final String kondisiVisual; // label + ringkasan deteksi
  final String penilaianKesehatan; // status + tingkat keyakinan
  final List<String> rekomendasi;
  final double? suhuUdara, phTanah, kelembapanTanah;
  final DateTime? waktuPembacaanSensor;
  final String modelYolo, modelCnn; // NFR-17: versi model tercatat

  const ScanRecord({
    required this.id,
    required this.waktuPemeriksaan,
    required this.statusValidasi,
    required this.waktuMulaiDeteksi,
    required this.waktuValidasi,
    required this.kondisiVisual,
    required this.penilaianKesehatan,
    required this.rekomendasi,
    required this.suhuUdara,
    required this.phTanah,
    required this.kelembapanTanah,
    required this.waktuPembacaanSensor,
    required this.modelYolo,
    required this.modelCnn,
  });

  factory ScanRecord.fromValidated({
    required PlantHealthResult health,
    required ValidationEvent event,
    required String modelYolo,
    required String modelCnn,
  }) {
    final d = describeHealth(health);
    final s = health.sensor;
    final now = DateTime.now();
    return ScanRecord(
      id: now.microsecondsSinceEpoch.toString(),
      waktuPemeriksaan: now,
      statusValidasi: true,
      waktuMulaiDeteksi: DateTime.fromMillisecondsSinceEpoch(event.startMs),
      waktuValidasi: DateTime.fromMillisecondsSinceEpoch(event.validatedMs),
      kondisiVisual: '${health.label ?? '-'}; ${health.lesionCount} bercak terdeteksi',
      penilaianKesehatan: '${d.title} — ${d.subtitle}',
      rekomendasi: d.recommendations,
      suhuUdara: health.envState == 'terkini' ? s?.temperatureC : null,
      phTanah: health.envState == 'terkini' ? s?.soilPh : null,
      kelembapanTanah: health.envState == 'terkini' ? s?.soilMoisturePct : null,
      waktuPembacaanSensor: s?.timestamp,
      modelYolo: modelYolo,
      modelCnn: modelCnn,
    );
  }

  Map<String, Object?> toMap() => {
        'id': id,
        'waktu_pemeriksaan': waktuPemeriksaan.toIso8601String(),
        'status_validasi': statusValidasi,
        'waktu_mulai_deteksi': waktuMulaiDeteksi.toIso8601String(),
        'waktu_validasi': waktuValidasi.toIso8601String(),
        'kondisi_visual': kondisiVisual,
        'penilaian_kesehatan': penilaianKesehatan,
        'rekomendasi': rekomendasi,
        'suhu_udara': suhuUdara,
        'ph_tanah': phTanah,
        'kelembapan_tanah': kelembapanTanah,
        'waktu_pembacaan_sensor': waktuPembacaanSensor?.toIso8601String(),
        'model_yolo': modelYolo,
        'model_cnn': modelCnn,
      };
}

abstract class ScanRepository {
  Future<void> save(ScanRecord record);
  Future<List<ScanRecord>> all();
}

class InMemoryScanRepository implements ScanRepository {
  final List<ScanRecord> _items = [];

  @override
  Future<void> save(ScanRecord record) async => _items.insert(0, record);

  @override
  Future<List<ScanRecord>> all() async => List.unmodifiable(_items);
}
