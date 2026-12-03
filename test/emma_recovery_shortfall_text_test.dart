// Snag S5: when her usual ranges are learned and recovery is not scored
// because last night produced too few usable readings, the screens say that,
// not "needs more consistently measured nights".

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/screens/readiness_detail.dart';

void main() {
  test('3 Dec: baselines learned, one reading came through', () {
    // The stored diagnostic for the real band night, verbatim.
    final diag = <String, dynamic>{
      'hrv': {'value': false, 'baseline_n': 19},
      'rhr': {'value': true, 'baseline_n': 19},
      'resp': {'value': false, 'baseline_n': 19},
      'temp': {'value': true, 'baseline_n': 19, 'settled_frac': 0.7706},
      'note': 'need_inputs:have=1,need=2,weight=0.7,need_weight=0.5 — '
          'renormalising this few would hand the whole score to one input.',
    };
    expect(recoveryShortfallText(null, diag, metricName: 'recovery'),
        'Recovery needs 2 overnight readings, and last night gave 1.');
  });

  test('still learning: the night count stands', () {
    final diag = <String, dynamic>{
      'hrv': {'value': true, 'baseline_n': 3},
      'rhr': {'value': true, 'baseline_n': 3},
      'resp': {'value': true, 'baseline_n': 3},
      'temp': {'value': true, 'baseline_n': 3, 'settled_frac': 0.9},
      'note': 'need_inputs:have=0,need=2,weight=0,need_weight=0.5',
    };
    expect(recoveryShortfallText(null, diag, metricName: 'recovery'),
        'Needs 11 more nights before recovery can score.');
  });

  test('no diagnostic, or another kind of note: nothing invented', () {
    expect(recoveryShortfallText(null, null), isNull);
    expect(
        recoveryShortfallText(null, {'note': 'unstable_baseline:z=9'}), isNull);
  });
}
