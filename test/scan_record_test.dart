// Riwayat pemeriksaan (FR-46, ERD Pemeriksaan): skor keyakinan, level, dan versi model ikut tersimpan.
import 'package:agrolens_v1/data.dart';
import 'package:agrolens_v1/ml/sensor_validation.dart';
import 'package:agrolens_v1/state.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Skor_Keyakinan, level, dan Versi_Model tersimpan dan terbaca kembali', () {
    final r = ScanRecord(
      time: DateTime(2026, 10, 31, 9, 0, 2), started: DateTime(2026, 10, 31, 9, 0, 0),
      title: 'Terindikasi Blas', status: 'gangguan', note: 'catatan', score: 13, maturity: 40, pest: true,
      label: 'Blast', advice: 'saran', conf: 87, level: 'tinggi', model: 'yolo26n_v2 + mobilenetv3_v1 · $kPhmVersion',
    );
    final j = r.toJson();
    expect(j['conf'], 87);
    expect(j['level'], 'tinggi');
    expect(j['model'], 'yolo26n_v2 + mobilenetv3_v1 · PHM v4');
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

  test('validasi sensor IoT tersimpan di riwayat dan terbaca kembali', () {
    final v = validateWithSensors(
      label: 'Blight',
      status: 'terindikasi',
      yellowPct: 10,
      env: EnvSnapshot(temp: 27, hum: 92, soil: 60, ph: 6.2, time: DateTime(2026, 11, 25, 9)),
    );
    final r = ScanRecord(time: DateTime(2026, 11, 25, 9), title: 'Terindikasi Hawar', status: 'gangguan', note: '', score: 30, maturity: 40, pest: true, check: v);
    final back = ScanRecord.fromJson(r.toJson());
    expect(back.check?.verdict, 'didukung');
    expect(back.check?.checks.length, v.checks.length);
    final plain = ScanRecord(time: DateTime(2026, 11, 25, 9), title: 'Padi sehat', status: 'baik', note: '', score: 95, maturity: 50, pest: false);
    expect(plain.toJson().containsKey('chk'), isFalse);
    expect(ScanRecord.fromJson(plain.toJson()).check, isNull);
  });

  test('mode cadangan analisis warna dicatat terpisah dari model AI', () {
    expect(kFallbackModel, isNot(modelVersion));
    expect(kFallbackModel, contains('tanpa model AI'));
  });
}
