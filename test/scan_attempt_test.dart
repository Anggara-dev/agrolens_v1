// Batas waktu deteksi Scan (maks. 60 detik) dan pemeriksaan "frame memuat tanaman".
import 'dart:typed_data';

import 'package:agrolens_v1/features/scan_live/scan_attempt.dart';
import 'package:flutter_test/flutter_test.dart';

final t0 = DateTime(2026, 10, 31, 9, 0, 0);
DateTime at(double sec) => t0.add(Duration(milliseconds: (sec * 1000).round()));

Uint8List solid(int r, int g, int b, {int n = 48 * 64}) {
  final out = Uint8List(n * 4);
  for (var i = 0; i < n; i++) {
    out[i * 4] = r;
    out[i * 4 + 1] = g;
    out[i * 4 + 2] = b;
    out[i * 4 + 3] = 255;
  }
  return out;
}

void main() {
  test('batas bawaan 60 detik', () {
    expect(ScanAttempt.defaultLimit, const Duration(seconds: 60));
    final a = ScanAttempt(start: t0);
    expect(a.remaining(at(0)), const Duration(seconds: 60));
    expect(a.remaining(at(42.5)), const Duration(milliseconds: 17500));
    expect(a.remaining(at(75)), Duration.zero);
  });

  test('berhasil sebelum 60 detik: langsung dinyatakan berhasil, tidak menunggu', () {
    final a = ScanAttempt(start: t0);
    a.frame(object: true);
    a.frame(object: true);
    expect(a.succeed(at(3.4), hasObject: true), isTrue);
    expect(a.finished, isTrue);
    expect(a.detectionTime, const Duration(milliseconds: 3400));
    expect(a.checkTimeout(at(61)), isFalse); // tidak berubah menjadi gagal setelah berhasil
    expect(a.timedOut, isFalse);
  });

  test('tanpa objek padi: keberhasilan ditolak', () {
    final a = ScanAttempt(start: t0);
    expect(a.succeed(at(5), hasObject: false), isFalse);
    expect(a.finished, isFalse);
  });

  test('lewat 60 detik: gagal, dan validasi yang terlambat ditolak', () {
    final a = ScanAttempt(start: t0);
    expect(a.checkTimeout(at(59.9)), isFalse);
    expect(a.checkTimeout(at(60)), isTrue);
    expect(a.checkTimeout(at(61)), isFalse); // hanya sekali
    expect(a.timedOut, isTrue);
    expect(a.succeed(at(60.2), hasObject: true), isFalse);
    expect(a.detectionTime, isNull);
  });

  test('keberhasilan setelah batas waktu ditolak walau timer belum berbunyi', () {
    final a = ScanAttempt(start: t0);
    expect(a.succeed(at(60.5), hasObject: true), isFalse);
  });

  test('expire(): dipakai timer, tidak menimpa keberhasilan', () {
    final ok = ScanAttempt(start: t0)..succeed(at(10), hasObject: true);
    expect(ok.expire(), isFalse);
    expect(ok.timedOut, isFalse);
    final fail = ScanAttempt(start: t0);
    expect(fail.expire(), isTrue);
    expect(fail.timedOut, isTrue);
  });

  test('alasan gagal dihitung dari frame yang benar-benar diproses', () {
    final none = ScanAttempt(start: t0)..expire();
    expect(none.failureReason, contains('Kamera belum mengirim gambar'));

    final noObj = ScanAttempt(start: t0);
    for (var i = 0; i < 40; i++) {
      noObj.frame(object: false);
    }
    noObj.expire();
    expect(noObj.failureReason, contains('tidak terdeteksi pada 40 frame'));

    final unstable = ScanAttempt(start: t0);
    for (var i = 0; i < 50; i++) {
      unstable.frame(object: i.isEven);
    }
    unstable.expire();
    expect(unstable.failureReason, contains('25 dari 50 frame'));
    unstable.frame(object: true); // setelah selesai tidak dihitung lagi
    expect(unstable.frames, 50);
  });

  test('plantPixelRatio: daun hijau/kuning = tanaman, abu-abu/gelap/biru = bukan', () {
    expect(plantPixelRatio(solid(60, 140, 40)), 1.0); // hijau daun
    expect(plantPixelRatio(solid(200, 170, 40)), 1.0); // kuning bulir
    expect(plantPixelRatio(solid(128, 128, 128)), 0.0); // dinding abu-abu
    expect(plantPixelRatio(solid(10, 20, 10)), 0.0); // terlalu gelap
    expect(plantPixelRatio(solid(40, 60, 200)), 0.0); // biru (layar/langit)
    final half = Uint8List.fromList([...solid(60, 140, 40, n: 100), ...solid(128, 128, 128, n: 100)]);
    expect(plantPixelRatio(half), closeTo(0.5, 1e-9));
    expect(plantPixelRatio(half) >= kMinPlantRatio, isTrue);
    expect(plantPixelRatio(Uint8List(0)), 0.0);
  });
}
