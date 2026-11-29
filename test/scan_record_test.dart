// Riwayat pemeriksaan (FR-46, ERD Pemeriksaan): skor keyakinan, level, dan versi model ikut tersimpan.
import 'package:agrolens_v1/data.dart';
import 'package:agrolens_v1/state.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Skor_Keyakinan, level, dan Versi_Model tersimpan dan terbaca kembali', () {
    final r = ScanRecord(
      time: DateTime(2026, 10, 31, 9, 0, 2), started: DateTime(2026, 10, 31, 9, 0, 0),
      title: 'Terindikasi Blas', status: 'gangguan', note: 'catatan', score: 13, maturity: 40, pest: true,
      label: 'Blast', advice: 'saran', conf: 87, level: 'tinggi', model: 'yolo26n_v3 + mobilenetv3_v31 · $kPhmVersion',
    );
    final j = r.toJson();
    expect(j['conf'], 87);
    expect(j['level'], 'tinggi');
    expect(j['model'], 'yolo26n_v3 + mobilenetv3_v31 · PHM v5');
    final back = ScanRecord.fromJson(j);
    expect(back.conf, 87);
    expect(back.level, 'tinggi');
    expect(back.model, r.model);
    expect(back.validSec, 2.0);
  });

  test('riwayat lama tanpa conf/level tetap terbaca', () {
    final old = {'t': '2026-10-01T06:00:00.000', 'title': 'Scan lama', 'status': 'normal', 'note': '', 'score': 92, 'mat': 88, 'pest': false, 'temp': 28, 'ph': 6.4, 'soil': 62};
    final r = ScanRecord.fromJson(old);
    expect(r.conf, isNull);
    expect(r.level, isNull);
    expect(r.model, modelVersion);
    expect(r.fromAr, isFalse); // riwayat lama tanpa tanda Scan AR
  });

  test('sumber Scan AR (FR-33) tersimpan dan terbaca kembali', () {
    final r = ScanRecord(time: DateTime(2026, 11, 10, 8), title: 'Padi sehat', status: 'baik', note: '', score: 95, maturity: 50, pest: false, source: 'ar');
    final j = r.toJson();
    expect(j['src'], 'ar');
    expect(ScanRecord.fromJson(j).fromAr, isTrue);
    final plain = ScanRecord(time: DateTime(2026, 11, 10, 8), title: 'Padi sehat', status: 'baik', note: '', score: 95, maturity: 50, pest: false);
    expect(plain.toJson().containsKey('src'), isFalse);
  });

  test('PHM v5: istilah, risiko, fase, dan kualitas sensor tersimpan; sensor kosong tidak diberi angka bawaan', () {
    final r = ScanRecord(
      time: DateTime(2026, 11, 22, 9), title: 'Indikasi Penyakit Blas', status: 'gangguan', note: '', score: 8, maturity: 50, pest: true,
      temp: 27, hum: 88, soil: 80, // pH tidak tersedia
      term: 'indikasi', risk: 'sedang', phase: 'lewat_umur', hst: 100, variety: 'Inpari 32', sensorFreshness: 'terkini',
      sensorQuality: {'temp': 'ok', 'hum': 'ok', 'ph': 'tidak_tersedia', 'soil': 'ok'},
    );
    final j = r.toJson();
    expect(j.containsKey('ph'), isFalse);
    final back = ScanRecord.fromJson(j);
    expect(back.ph, isNull);
    expect(back.temp, 27);
    expect(back.term, 'indikasi');
    expect(back.risk, 'sedang');
    expect(back.phase, 'lewat_umur');
    expect(back.hst, 100);
    expect(back.variety, 'Inpari 32');
    expect(back.sensorQuality!['ph'], 'tidak_tersedia');
  });

  test('mode cadangan analisis warna dicatat terpisah dari model AI', () {
    expect(kFallbackModel, isNot(modelVersion));
    expect(kFallbackModel, contains('tanpa model AI'));
  });
}
