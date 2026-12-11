// Peringatan sensor: margin agar notifikasi tidak berulang di batas, dan data dengan waktu "masa depan" ditolak.
import 'package:agrolens_v1/data.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('peringatan sensor di luar batas ideal', () {
    final hum = specOf('hum'); // 60–90 %, margin 1,5 %

    test('keluar batas langsung terdeteksi', () {
      expect(sensorOutOfRange(hum, 90.1, wasOut: false), isTrue);
      expect(sensorOutOfRange(hum, 59.9, wasOut: false), isTrue);
      expect(sensorOutOfRange(hum, 90.0, wasOut: false), isFalse);
    });

    test('nilai yang naik-turun tepat di batas tidak memicu "kembali normal" berulang', () {
      var out = false, alerts = 0;
      for (final v in [89.8, 90.2, 89.9, 90.1, 89.7, 90.3, 89.6]) {
        final now = sensorOutOfRange(hum, v, wasOut: out);
        if (now != out) alerts++;
        out = now;
      }
      expect(alerts, 1); // hanya sekali "di atas batas"; belum dianggap kembali normal
      expect(out, isTrue);
    });

    test('kembali normal setelah masuk margin 5 % lebar rentang', () {
      expect(sensorOutOfRange(hum, 89.0, wasOut: true), isTrue); // masih di atas 88,5
      expect(sensorOutOfRange(hum, 88.5, wasOut: true), isFalse);
      expect(sensorOutOfRange(hum, 61.0, wasOut: true), isTrue); // masih di bawah 61,5
      expect(sensorOutOfRange(hum, 61.5, wasOut: true), isFalse);
      final ph = specOf('ph'); // 5,5–7,0, margin 0,075
      expect(sensorOutOfRange(ph, 5.55, wasOut: true), isTrue);
      expect(sensorOutOfRange(ph, 5.6, wasOut: true), isFalse);
    });
  });

  group('waktu data sensor', () {
    final now = DateTime(2026, 12, 11, 9, 0);
    test('data terkini dan data lama diterima', () {
      expect(sensorTimeValid(now, now), isTrue);
      expect(sensorTimeValid(now.subtract(const Duration(hours: 5)), now), isTrue);
      expect(sensorTimeValid(now.add(const Duration(minutes: 4)), now), isTrue); // selisih jam kecil
    });
    test('data lebih dari 5 menit di depan jam HP ditolak (jam alat salah)', () {
      expect(sensorTimeValid(now.add(const Duration(minutes: 6)), now), isFalse);
      expect(sensorTimeValid(DateTime(2036, 1, 1), now), isFalse);
    });
  });
}
