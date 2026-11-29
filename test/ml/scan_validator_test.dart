import 'package:flutter_test/flutter_test.dart';

import 'package:agrolens_v1/ml/scan_validator.dart';
import '_vectors.dart';

void main() {
  final cases = (loadVectors()['validator'] as List).cast<Map<String, dynamic>>();
  for (final c in cases) {
    test('ScanValidator: ${c['name']}', () {
      final v = ScanValidator();
      final got = <ValidationEvent>[];
      for (final step in (c['seq'] as List).cast<List>()) {
        final ev = v.add((step[0] as num).toInt(), step[1] as String, step[2] as String?, (step[3] as num).toDouble());
        if (ev != null) got.add(ev);
      }
      final exp = (c['expected'] as List).cast<Map<String, dynamic>>();
      expect(got.length, exp.length);
      for (var i = 0; i < exp.length; i++) {
        expect(got[i].key, exp[i]['key']);
        expect(got[i].startMs, exp[i]['start_ms']);
        expect(got[i].validatedMs, exp[i]['validated_ms']);
        expect(got[i].frames, exp[i]['frames']);
        expect(got[i].meanScore, closeTo((exp[i]['mean_score'] as num).toDouble(), 1e-6));
      }
    });
  }
}
