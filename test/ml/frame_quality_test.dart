// Gerbang kualitas frame Scan AR: HP berputar cepat atau gambar terlalu gelap tidak dianalisis.
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:agrolens_v1/ml/frame_quality.dart';

Uint8List _solid(int w, int h, int r, int g, int b) {
  final out = Uint8List(w * h * 3);
  for (var i = 0; i < out.length; i += 3) {
    out[i] = r;
    out[i + 1] = g;
    out[i + 2] = b;
  }
  return out;
}

void main() {
  test('meanLuma: warna rata memberi luma BT.601', () {
    expect(meanLuma(_solid(48, 64, 255, 255, 255), 48, 64), closeTo(255, 1e-6));
    expect(meanLuma(_solid(48, 64, 0, 0, 0), 48, 64), 0);
    expect(meanLuma(_solid(48, 64, 100, 150, 50), 48, 64), closeTo(0.299 * 100 + 0.587 * 150 + 0.114 * 50, 1e-6));
  });

  test('meanLuma: data tidak lengkap = 0 (tidak melempar)', () {
    expect(meanLuma(Uint8List(10), 48, 64), 0);
    expect(meanLuma(Uint8List(0), 0, 0), 0);
  });

  test('frameIssue: bergerak, gelap, atau layak', () {
    expect(frameIssue(motionDegPerSec: 60), 'bergerak');
    expect(frameIssue(motionDegPerSec: 10, luma: 20), 'gelap');
    expect(frameIssue(motionDegPerSec: 10, luma: 120), isNull);
    expect(frameIssue(motionDegPerSec: kMaxMotionDegPerSec, luma: kMinMeanLuma), isNull); // tepat di batas: layak
  });

  test('heatModeOf: status 3 memperlambat, baru status 4 menjeda', () {
    expect(heatModeOf(0), HeatMode.normal);
    expect(heatModeOf(1), HeatMode.normal);
    expect(heatModeOf(2), HeatMode.eco);
    expect(heatModeOf(0, lowMemory: true), HeatMode.eco);
    expect(heatModeOf(0, lowRam: true), HeatMode.eco);
    expect(heatModeOf(3), HeatMode.slow);
    expect(heatModeOf(3, lowRam: true), HeatMode.slow);
    expect(heatModeOf(4), HeatMode.paused);
    expect(heatModeOf(6), HeatMode.paused);
  });

  test('frameIssue: data yang tidak tersedia tidak menolak frame (Unity versi lama)', () {
    expect(frameIssue(), isNull);
    expect(frameIssue(luma: 100), isNull);
  });
}
