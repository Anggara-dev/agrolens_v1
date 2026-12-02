// Membandingkan hasil di HP dengan hasil referensi Colab (notebook 04). Dart murni.
import 'dart:math' as math;
import 'dart:typed_data';

import '../l10n.dart';
import 'detection.dart';

class GoldenCheck {
  final String name;
  final bool pass;
  final List<String> messages;
  const GoldenCheck(this.name, this.pass, this.messages);
}

const double kChecksumRelTol = 1e-5;
const double kFirstValuesTol = 1e-5;
const double kCnnProbTol = 0.02;
const double kDetMinConf = 0.30; // deteksi di sekitar ambang 0,25 diabaikan (rawan beda tipis)
const double kDetIouMin = 0.90;
const double kDetConfTol = 0.03;

bool _checksumOk(Map<String, Object> got, Map<String, dynamic> exp, List<String> msg, String what) {
  bool rel(double a, double b) => (a - b).abs() <= kChecksumRelTol * math.max(1.0, b.abs());
  var ok = (got['n'] as int) == (exp['n'] as num).toInt();
  ok &= rel((got['sum'] as num).toDouble(), (exp['sum'] as num).toDouble());
  ok &= rel((got['sum_sq'] as num).toDouble(), (exp['sum_sq'] as num).toDouble());
  final g8 = (got['first8'] as List).cast<num>();
  final e8 = (exp['first8'] as List).cast<num>();
  for (var i = 0; i < e8.length && i < g8.length; i++) {
    ok &= (g8[i] - e8[i]).abs() <= kFirstValuesTol;
  }
  msg.add(ok
      ? tr('Pra-proses $what identik dengan Colab', '$what preprocessing identical to Colab')
      : tr('Pra-proses $what BERBEDA: sum ${got['sum']} vs ${exp['sum']}', '$what preprocessing DIFFERENT: sum ${got['sum']} vs ${exp['sum']}'));
  return ok;
}

GoldenCheck compareGolden({
  required String name,
  required Map<String, dynamic> expected,
  required Map<String, Object> yoloChecksum,
  required Map<String, Object> cnnChecksum,
  required List<Detection> detections,
  required Float32List cnnProbs,
}) {
  final msg = <String>[];
  var pass = true;
  pass &= _checksumOk(yoloChecksum, expected['yolo_checksum'] as Map<String, dynamic>, msg, 'YOLO');
  pass &= _checksumOk(cnnChecksum, expected['cnn_checksum'] as Map<String, dynamic>, msg, 'CNN');

  // ---- CNN
  final ep = (expected['cnn_probs'] as List).map((e) => (e as num).toDouble()).toList();
  var maxDiff = 0.0, argG = 0, argE = 0;
  for (var i = 0; i < ep.length; i++) {
    maxDiff = math.max(maxDiff, (cnnProbs[i] - ep[i]).abs());
    if (cnnProbs[i] > cnnProbs[argG]) argG = i;
    if (ep[i] > ep[argE]) argE = i;
  }
  final cnnOk = argG == argE && maxDiff <= kCnnProbTol;
  pass &= cnnOk;
  msg.add(tr('CNN: kelas ${cnnOk ? 'sama' : 'BERBEDA'} (selisih prob maks ${maxDiff.toStringAsFixed(4)})',
      'CNN: class ${cnnOk ? 'same' : 'DIFFERENT'} (max prob difference ${maxDiff.toStringAsFixed(4)})'));

  // ---- YOLO
  final exp = (expected['yolo_dets'] as List)
      .map((e) {
        final m = e as Map<String, dynamic>;
        final b = (m['box'] as List).map((v) => (v as num).toDouble()).toList();
        return Detection(m['label'] as String, (m['conf'] as num).toDouble(), b[0], b[1], b[2], b[3]);
      })
      .where((d) => d.conf >= kDetMinConf)
      .toList();
  final got = detections.where((d) => d.conf >= kDetMinConf).toList();
  final used = List<bool>.filled(got.length, false);
  var matched = 0;
  for (final e in exp) {
    for (var j = 0; j < got.length; j++) {
      if (used[j] || got[j].label != e.label) continue;
      if (iou(got[j], e) >= kDetIouMin && (got[j].conf - e.conf).abs() <= kDetConfTol) {
        used[j] = true;
        matched++;
        break;
      }
    }
  }
  final yoloOk = matched == exp.length && matched == got.length;
  pass &= yoloOk;
  msg.add(tr('YOLO: $matched/${exp.length} deteksi cocok, ${got.length} deteksi di HP ${yoloOk ? '(sama)' : '(BERBEDA)'}',
      'YOLO: $matched/${exp.length} detections match, ${got.length} detections on the phone ${yoloOk ? '(same)' : '(DIFFERENT)'}'));
  return GoldenCheck(name, pass, msg);
}
