import 'dart:convert';
import 'dart:typed_data';

import 'package:agrolens_v1/data.dart' show SensorData;
import 'package:agrolens_v1/features/ar/unity_protocol.dart';
import 'package:agrolens_v1/ml/detection.dart';
import 'package:agrolens_v1/ml/plant_health_model.dart';
import 'package:agrolens_v1/ml/sensor_reading.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('pesan Unity -> Flutter', () {
    test('ready, ask, dan placed dibaca', () {
      expect(UnityEvent.parse('{"type":"ready"}')!.type, 'ready');
      final ask = UnityEvent.parse('{"type":"ask","id":"u3","text":"","method":"","distance":0}')!;
      expect(ask.id, 'u3');
      expect(ask.text, isNull); // string kosong dari JsonUtility dianggap tidak ada
      final placed = UnityEvent.parse('{"type":"placed","id":"u1","method":"plane","distance":0.42}')!;
      expect(placed.method, 'plane');
      expect(placed.distance, closeTo(0.42, 1e-9));
    });

    test('pesan rusak atau tanpa type diabaikan', () {
      expect(UnityEvent.parse('bukan json'), isNull);
      expect(UnityEvent.parse('[1,2]'), isNull);
      expect(UnityEvent.parse('{"id":"x"}'), isNull);
      expect(UnityEvent.parse('{"type":""}'), isNull);
    });

    test('frame: JPEG base64 didekode', () {
      final bytes = Uint8List.fromList([0xFF, 0xD8, 1, 2, 3, 0xFF, 0xD9]);
      final e = UnityEvent.parse(jsonEncode({'type': 'frame', 'seq': 7, 'w': 480, 'h': 640, 't': 123, 'jpg': base64Encode(bytes)}))!;
      final f = UnityFrame.fromEvent(e)!;
      expect(f.seq, 7);
      expect((f.width, f.height), (480, 640));
      expect(f.jpg, bytes);
      expect(f.view, isNull); // Unity lama tanpa bagian layar: seluruh gambar
      expect(UnityFrame.fromEvent(UnityEvent.parse('{"type":"frame","seq":1}')!), isNull);
      expect(UnityFrame.fromEvent(UnityEvent.parse('{"type":"ready"}')!), isNull);
    });

    test('frame: bagian yang tampak di layar dibaca dan dijepit', () {
      final jpg = base64Encode([0xFF, 0xD8, 0xFF, 0xD9]);
      UnityFrame f(Map<String, Object> v) =>
          UnityFrame.fromEvent(UnityEvent.parse(jsonEncode({'type': 'frame', 'seq': 1, 'jpg': jpg, ...v}))!)!;
      final a = f({'vx1': 0.207, 'vy1': 0, 'vx2': 0.793, 'vy2': 1});
      expect(a.view!.left, closeTo(0.207, 1e-9));
      expect(a.view!.right, closeTo(0.793, 1e-9));
      expect((a.view!.top, a.view!.bottom), (0.0, 1.0));
      expect(f({'vx1': -0.2, 'vy1': 0, 'vx2': 1.3, 'vy2': 1}).view, const Rect.fromLTRB(0, 0, 1, 1));
      expect(f({'vx1': 0.5, 'vy1': 0, 'vx2': 0.52, 'vy2': 1}).view, isNull); // terlalu sempit: tidak masuk akal
      expect(f({'vx1': 0.2}).view, isNull);
    });

    test('frame: kecepatan putar kamera dibaca; tidak ada atau tidak sah = null', () {
      final jpg = base64Encode([0xFF, 0xD8, 0xFF, 0xD9]);
      UnityFrame f(Map<String, Object> v) =>
          UnityFrame.fromEvent(UnityEvent.parse(jsonEncode({'type': 'frame', 'seq': 1, 'jpg': jpg, ...v}))!)!;
      expect(f({'motion': 12.5}).motion, 12.5);
      expect(f({'motion': 0}).motion, 0);
      expect(f({}).motion, isNull);
      expect(f({'motion': -3}).motion, isNull);
      expect(f({'motion': 'cepat'}).motion, isNull);
    });

    test('hanya deteksi yang pusatnya tampak di layar yang dipakai', () {
      const view = Rect.fromLTRB(0.207, 0, 0.793, 1);
      const dets = [
        Detection('Blast', 0.64, 0.10, 0.30, 0.30, 0.40), // pusat x 0.20: terpotong di tepi kiri layar
        Detection('Blast', 0.70, 0.40, 0.30, 0.60, 0.50), // tengah layar
        Detection('Blight', 0.50, 0.70, 0.60, 0.95, 0.80), // pusat x 0.825: di luar tepi kanan
      ];
      expect(detectionsInView(dets, view).map((d) => d.x1), [0.40]);
      expect(detectionsInView(dets, null), dets);
    });
  });

  group('pesan Flutter -> Unity', () {
    test('frame_result: kotak dijepit 0..1, tahap, dan petunjuk', () {
      final m = frameResultMsg(
        seq: 5,
        boxes: const [Detection('Blight', 0.8766, -0.1, 0.2, 0.5, 1.3)],
        progress: 1.4,
        stage: UnityStage.validate,
        hint: 'Tahan HP',
      );
      expect(m['type'], 'frame_result');
      expect(m['seq'], 5);
      final b = (m['boxes'] as List).single as Map;
      expect(b['x1'], 0.0);
      expect(b['y2'], 1.0);
      expect(b['label'], 'Blight');
      expect(b['conf'], 0.877);
      expect(m['progress'], 1.0);
      expect(m['stage'], 'validate');
      expect(m['hint'], 'Tahan HP');
      expect(frameResultMsg(seq: 1).containsKey('hint'), isFalse);
    });

    test('tahap analisis dari keadaan sesi', () {
      expect(stageFor(riceInView: false, progress: 0.5), UnityStage.detect);
      expect(stageFor(riceInView: true, progress: 0), UnityStage.classify);
      expect(stageFor(riceInView: true, progress: 0.4), UnityStage.validate);
    });

    test('sensor: hanya sensor yang tersedia dikirim', () {
      final m = sensorMsg(const SensorData(31.26, 88.04, 6.12, 41.5),
          available: {'temp', 'ph'}, live: true, time: DateTime(2026, 11, 28, 9, 5));
      expect(m['temp'], 31.3);
      expect(m['ph'], 6.1);
      expect(m.containsKey('hum'), isFalse);
      expect(m.containsKey('soil'), isFalse);
      expect(m['live'], isTrue);
      expect(m['time'], '09.05');
    });

    test('putusan tidak didukung sensor bila data sensor tidak layak digabung', () {
      final t = DateTime(2026, 11, 25, 12);
      final h = evaluatePlantHealth([Detection('Blast', 0.9, 0.2, 0.2, 0.4, 0.4)], {'Blast': 0.9}, null, t);
      expect(h.relevance.combined, isFalse);
      expect(phmCheckJson(h)['v'], 'tidak_dicek');
    });

    test('validated memuat relasi sensor PHM v5 dan kemungkinan penyakit lain', () {
      final t = DateTime(2026, 11, 25, 12);
      final h = evaluatePlantHealth(
        [Detection('Blight', 0.9, 0.2, 0.2, 0.4, 0.4), Detection('Brown Spot', 0.6, 0.6, 0.6, 0.7, 0.7)],
        {'Blight': 0.9},
        SensorReading(temperatureC: 27, airHumidityPct: 92, soilPh: 6.2, soilMoisturePct: 60, timestamp: t),
        t,
      );
      final check = phmCheckJson(h);
      final m = validatedMsg(
        id: 'u1',
        u: 0.5,
        v: 1.2,
        label: 'Blight',
        title: 'Hawar Daun Bakteri',
        status: 'terindikasi',
        term: h.term,
        risk: h.risk,
        riskWhy: riskWhyText(h),
        level: 'tinggi',
        color: const Color(0xFFFB8C00),
        score: 0.8712,
        advice: const ['Kurangi pupuk nitrogen.'],
        check: check,
        saved: true,
      );
      expect(m['type'], 'validated');
      expect(m['v'], 1.0);
      expect(m['color'], '#FB8C00');
      expect(m['score'], 0.87); // persen bulat, sama dengan dasar tingkat keyakinan
      // PHM v5: istilah hasil dan tingkat risiko ikut dikirim untuk chip dan lencana kartu Unity.
      expect(['indikasi', 'dugaan', 'tampak sehat', 'belum dapat dipastikan'], contains(m['term']));
      expect(['rendah', 'sedang', 'tinggi', 'tidak_dapat_dinilai'], contains(m['risk']));
      // alasan risiko ikut dikirim agar kartu menjelaskan mengapa risikonya setingkat itu
      expect(m['riskWhy'], startsWith('Karena '));
      expect(m['riskWhy'], contains('keyakinan'));
      final c = m['check'] as Map<String, dynamic>;
      expect(['didukung', 'sebagian', 'tidak_didukung', 'tidak_dicek'], contains(c['v']));
      expect((c['c'] as List), isNotEmpty);
      expect(c['s'], contains('Pastikan di lahan: ${h.visual.knowledge!.signs.first}'));
      for (final x in c['c'] as List) {
        expect(['mendukung', 'tidakMendukung', 'normal', 'catatan', 'tidakAda'], contains((x as Map)['k']));
      }
      expect(h.alsoDetected, contains('Brown Spot'));
      expect(c.containsKey('o'), isFalse); // kemungkinan penyakit lain tidak lagi dikirim ke lembar detail
      // Harus bisa dikodekan JSON (dikirim sebagai string ke Unity).
      expect(() => jsonEncode(m), returnsNormally);
    });

    test('warna ke heksadesimal', () {
      expect(colorHex(const Color(0xFF43A047)), '#43A047');
      expect(colorHex(const Color(0x80000000)), '#000000');
    });
  });

  test('titik label: tengah kotak dengan keyakinan tertinggi', () {
    expect(anchorPoint(const []), (0.5, 0.5));
    final (u, v) = anchorPoint(const [
      Detection('Blast', 0.4, 0.0, 0.0, 0.2, 0.2),
      Detection('Blight', 0.9, 0.4, 0.4, 0.6, 0.8),
    ]);
    expect(u, closeTo(0.5, 1e-9));
    expect(v, closeTo(0.6, 1e-9));
  });

  test('validated membawa nomor frame dan kotak objek untuk penempatan label', () {
    const box = Detection('Blight', 0.9, 0.4, 0.4, 0.6, 1.3);
    final m = validatedMsg(
      id: 'u2',
      u: 0.5,
      v: 0.6,
      seq: 42,
      box: box,
      label: 'Blight',
      title: 'Hawar Daun Bakteri',
      status: 'terindikasi',
      level: 'tinggi',
      color: const Color(0xFFFB8C00),
      score: 0.8,
      advice: const [],
    );
    expect(m['seq'], 42);
    expect([m['bx1'], m['by1'], m['bx2'], m['by2']], [0.4, 0.4, 0.6, 1.0]);
    final tanpaKotak = validatedMsg(
        id: 'u3', u: 0.5, v: 0.5, label: 'Healthy', title: 'Padi Sehat', status: 'sehat', level: 'rendah', color: Colors.green, score: 0.9, advice: const []);
    expect(tanpaKotak.containsKey('bx1'), isFalse);
    expect(tanpaKotak.containsKey('term'), isFalse); // pesan lama tanpa istilah v5 tetap sah
    expect(tanpaKotak.containsKey('riskWhy'), isFalse);
  });

  test('HUD AR hanya menggambar kotak objek dengan keyakinan cukup', () {
    const lemah = Detection('Blast', 0.40, 0.0, 0.0, 0.2, 0.2);
    const kuat = Detection('Healthy', 0.88, 0.3, 0.3, 0.6, 0.6);
    const kanopi = Detection('Healthy', 0.9, 0.0, 0.0, 1.0, 1.0); // satu gambar penuh = kotak kanopi
    expect(arDisplayBoxes(const [lemah, kuat, kanopi]), [kuat]);
    expect(anchorBox(const [lemah, kuat]), kuat);
    expect(anchorBox(const []), isNull);
  });

  test('RGBA ke RGB', () {
    final rgba = Uint8List.fromList([1, 2, 3, 255, 4, 5, 6, 128]);
    expect(rgbaToRgb(rgba, 2, 1), [1, 2, 3, 4, 5, 6]);
  });
}
