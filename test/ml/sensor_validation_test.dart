import 'package:flutter_test/flutter_test.dart';

import 'package:agrolens_v1/ml/sensor_validation.dart';

final _t0 = DateTime(2026, 11, 25, 12);

EnvSnapshot env({double? temp, double? hum, double? ph, double? soil, List<EnvReading> history = const []}) =>
    EnvSnapshot(temp: temp, hum: hum, ph: ph, soil: soil, time: _t0, history: history);

void main() {
  group('faktor suhu EPIRICE', () {
    test('nilai di titik tabel dan interpolasi', () {
      expect(tempFactor('Blast', 20), 1);
      expect(tempFactor('Blight', 31), 1);
      expect(tempFactor('Brown Spot', 25), 1);
      expect(tempFactor('Blast', 27), closeTo(0.44, 1e-9));
      expect(tempFactor('Blast', 50), 0);
      expect(optimumTemp('Blight'), 31);
    });
  });

  group('ringkasan 24 jam', () {
    test('rata-rata dan jam basah dari riwayat tiap 10 menit', () {
      final h = [
        for (var i = 0; i < 144; i++)
          EnvReading(_t0.subtract(Duration(minutes: 1440 - i * 10)), 26, i < 72 ? 95 : 80),
      ];
      final s = summarizeEnv(env(temp: 26, hum: 80, history: h));
      expect(s.daily, isTrue);
      expect(s.hum, closeTo(87.5, 0.01));
      expect(s.wetHours, closeTo(12, 0.01));
      expect(s.temp, closeTo(26, 0.01));
    });

    test('riwayat kurang dari 12 jam memakai bacaan saat ini', () {
      final h = [for (var i = 0; i < 6; i++) EnvReading(_t0.subtract(Duration(minutes: 60 - i * 10)), 30, 95)];
      final s = summarizeEnv(env(temp: 27, hum: 91, history: h));
      expect(s.daily, isFalse);
      expect(s.hum, 91);
      expect(s.temp, 27);
    });

    test('jeda lebih dari 30 menit tidak dihitung', () {
      final h = [
        for (var i = 0; i < 72; i++) EnvReading(_t0.subtract(Duration(hours: 24, minutes: -i * 10)), 25, 95),
        // alat mati 12 jam, lalu 1 bacaan
        EnvReading(_t0, 25, 60),
      ];
      final s = summarizeEnv(env(temp: 25, hum: 60, history: h));
      expect(s.hours, lessThan(12.1));
    });
  });

  group('validasi penyakit', () {
    test('hawar daun bakteri pada 27 °C dan 92 % didukung sensor', () {
      final v = validateWithSensors(label: 'Blight', status: 'terindikasi', yellowPct: 10, env: env(temp: 27, hum: 92, soil: 60, ph: 6.2));
      expect(v.verdict, 'didukung');
      expect(v.headline, 'Didukung sensor');
      expect(v.checks.first.sensor, 'Suhu udara');
      expect(v.checks.first.state, CheckState.mendukung);
      expect(v.supports, isTrue);
    });

    test('blas pada 30 °C dan udara kering tidak didukung sensor', () {
      final v = validateWithSensors(label: 'Blast', status: 'terindikasi', yellowPct: 10, env: env(temp: 30, hum: 70, soil: 70));
      expect(v.verdict, 'tidak_didukung');
      expect(v.summary, contains('beberapa hari'));
    });

    test('blas pada 22 °C dengan tanah kering didukung, dengan saran pengairan', () {
      final v = validateWithSensors(label: 'Blast', status: 'terindikasi', yellowPct: 10, env: env(temp: 22, hum: 70, soil: 30));
      expect(v.verdict, 'didukung');
      expect(v.actions.join(), contains('Airi lahan'));
    });

    test('pH di luar rentang mendukung bercak cokelat', () {
      final v = validateWithSensors(label: 'Brown Spot', status: 'terindikasi', yellowPct: 10, env: env(temp: 31, hum: 70, ph: 4.8, soil: 70));
      expect(v.checks.where((c) => c.sensor == 'pH tanah').single.state, CheckState.mendukung);
      expect(v.verdict, 'didukung'); // suhu 31 °C (faktor 0,82) + pH
    });

    test('bacaan pH 14 ditandai tidak valid dan tidak dipakai', () {
      final v = validateWithSensors(label: 'Brown Spot', status: 'terindikasi', yellowPct: 60, env: env(temp: 31, hum: 70, ph: 14, soil: 70), dap: 40);
      expect(v.checks.where((c) => c.sensor == 'pH tanah').single.state, CheckState.tidakAda);
      expect(v.causes.join(), isNot(contains('pH tinggi')));
    });

    test('tungro tidak dapat dipastikan sensor', () {
      final v = validateWithSensors(label: 'Tungro', status: 'terindikasi', yellowPct: 20, env: env(temp: 28, hum: 80), dap: 30);
      expect(v.verdict, 'tidak_dicek');
      expect(v.yellowing, isTrue);
      expect(v.causes.first, contains('Virus tungro'));
      expect(v.checks.any((c) => c.sensor == 'Umur tanaman'), isTrue);
      expect(v.actions, contains('Periksa wereng hijau di sekitar rumpun bergejala.'));
    });

    test('tanpa sensor dan hasil tidak pasti', () {
      expect(validateWithSensors(label: 'Blast', status: 'terindikasi', yellowPct: 0, env: null).headline, 'Sensor tidak tersedia');
      expect(validateWithSensors(label: null, status: 'tidak_pasti', yellowPct: 0, env: env(temp: 27, hum: 95)).verdict, 'tidak_dicek');
    });
  });

  group('tanaman sehat', () {
    test('sehat tetapi udara lembap dan suhu cocok -> waspada', () {
      final v = validateWithSensors(label: 'Healthy', status: 'sehat', yellowPct: 10, env: env(temp: 25, hum: 95));
      expect(v.verdict, 'waspada');
      expect(v.summary, contains('Blas'));
      expect(v.actions.single, contains('3–5 hari'));
    });

    test('sehat dan udara tidak lembap -> sesuai', () {
      final v = validateWithSensors(label: 'Healthy', status: 'sehat', yellowPct: 10, env: env(temp: 29, hum: 70));
      expect(v.verdict, 'sesuai');
      expect(v.supports, isTrue);
    });
  });

  group('daun menguning', () {
    test('suhu tinggi dan tanah kering menjadi penyebab', () {
      final v = validateWithSensors(label: 'Healthy', status: 'sehat', yellowPct: 60, env: env(temp: 36, hum: 60, soil: 30, ph: 6.0), dap: 50);
      expect(v.yellowing, isTrue);
      expect(v.causes, hasLength(2));
      expect(v.causes[0], contains('Suhu tinggi 36,0 °C'));
      expect(v.causes[1], contains('Tanah kering'));
      expect(v.actions, contains('Airi lahan sampai tergenang dangkal (±3–5 cm).'));
    });

    test('umur ≥ 90 HST dianggap pemasakan', () {
      final v = validateWithSensors(label: 'Healthy', status: 'sehat', yellowPct: 70, env: env(temp: 29, hum: 70, soil: 70), dap: 95);
      expect(v.causes.single, contains('fase pemasakan'));
    });

    test('tanpa penyebab lingkungan -> cek nitrogen dengan Bagan Warna Daun', () {
      final v = validateWithSensors(label: 'Healthy', status: 'sehat', yellowPct: 50, env: env(temp: 29, hum: 70, soil: 70, ph: 6.2));
      expect(v.causes.first, contains('nitrogen'));
      expect(v.causes.last, contains('tanggal tanam'));
      expect(v.actions.single, contains('Bagan Warna Daun'));
    });

    test('daun hijau tidak dianalisis penguningan', () {
      final v = validateWithSensors(label: 'Healthy', status: 'sehat', yellowPct: 20, env: env(temp: 36, hum: 60, soil: 30));
      expect(v.yellowing, isFalse);
      expect(v.causes, isEmpty);
    });
  });

  test('JSON bolak-balik', () {
    final v = validateWithSensors(label: 'Blast', status: 'terindikasi', yellowPct: 55, env: env(temp: 22, hum: 93, soil: 30, ph: 5.0), dap: 40);
    final back = SensorValidation.fromJson(v.toJson())!;
    expect(back.verdict, v.verdict);
    expect(back.headline, v.headline);
    expect(back.checks.length, v.checks.length);
    expect(back.checks.first.state, v.checks.first.state);
    expect(back.causes, v.causes);
    expect(back.actions, v.actions);
    expect(back.yellowPct, 55);
  });

  group('kemungkinan penyakit lain', () {
    test('kandidat: selain diagnosis utama dan Healthy, skor >= 0,35, urut skor, maks. 2', () {
      final c = otherCandidates('Blight', {'Blight': 0.82, 'Blast': 0.41, 'Brown Spot': 0.37, 'Tungro': 0.36, 'Healthy': 0.6});
      expect(c.map((e) => e.$1), ['Blast', 'Brown Spot']);
      expect(c.first.$2, 0.41);
      expect(otherCandidates('Blight', {'Blight': 0.9, 'Blast': 0.2}), isEmpty);
      expect(otherCandidates(null, {'Blast': 0.8}), isEmpty); // hasil tidak pasti
    });

    test('tanaman sehat dengan bercak penyakit lemah -> penyakit itu jadi kemungkinan lain', () {
      expect(otherCandidates('Healthy', {'Healthy': 0.7, 'Blast': 0.45}).single.$1, 'Blast');
    });

    test('tiap kemungkinan divalidasi sensor; saran hanya untuk diagnosis utama', () {
      final v = validateWithAlternatives(
        label: 'Blight',
        status: 'terindikasi',
        yellowPct: 10,
        env: env(temp: 22, hum: 93, soil: 30),
        evidence: {'Blight': 0.8, 'Blast': 0.45},
      );
      expect(v.headline, isNotEmpty);
      final o = v.others.single;
      expect(o.label, 'Blast');
      expect(o.verdict, 'didukung'); // 22 °C cocok untuk blas, udara basah, tanah kering
      expect(o.supports, isTrue);
      expect(v.actions.join(), isNot(contains('Airi lahan'))); // saran tanah kering untuk blas tidak ikut
    });

    test('tanpa kandidat, hasil sama dengan validasi biasa', () {
      final a = validateWithAlternatives(label: 'Blight', status: 'terindikasi', yellowPct: 10, env: env(temp: 27, hum: 92), evidence: {'Blight': 0.9});
      expect(a.others, isEmpty);
      expect(a.toJson().containsKey('o'), isFalse);
    });

    test('JSON bolak-balik menyimpan kemungkinan lain', () {
      final v = validateWithAlternatives(
          label: 'Blight', status: 'terindikasi', yellowPct: 10, env: env(temp: 27, hum: 92), evidence: {'Blight': 0.8, 'Brown Spot': 0.4});
      final back = SensorValidation.fromJson(v.toJson())!;
      expect(back.others.single.label, 'Brown Spot');
      expect(back.others.single.score, closeTo(0.4, 1e-9));
      expect(back.others.single.headline, v.others.single.headline);
    });
  });

  test('saran gabungan tanpa duplikat', () {
    final v = validateWithSensors(label: 'Blast', status: 'terindikasi', yellowPct: 0, env: env(temp: 22, hum: 70, soil: 30));
    final a = combinedAdvice(['Airi lahan sampai tergenang dangkal (±3–5 cm).', 'Musnahkan sisa tanaman.'], v);
    expect(a.where((s) => s.startsWith('Airi')).length, 1);
    expect(a.first, startsWith('Airi'));
  });
}
