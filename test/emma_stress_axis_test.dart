// EmmaFit Stress, Today chart: the middle axis label is a whole hour, not the
// midpoint's own odd time.

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/screens/stress_day.dart';

int _at(int h, int m) => DateTime(2026, 12, 4, h, m).millisecondsSinceEpoch ~/ 1000;

void main() {
  test('the middle label is the whole hour nearest the midpoint', () {
    // 06:42 to 16:51: the midpoint is 11:46, so the label is 12:00.
    expect(dayStressMidHour(_at(6, 42), _at(16, 51)), _at(12, 0));
    // 07:10 to 15:20: the midpoint is 11:15, so the label is 11:00.
    expect(dayStressMidHour(_at(7, 10), _at(15, 20)), _at(11, 0));
  });

  test('no middle label when a whole hour would crowd an end', () {
    // 09:05 to 09:50: 09:00 and 10:00 are both outside the span.
    expect(dayStressMidHour(_at(9, 5), _at(9, 50)), isNull);
    expect(dayStressMidHour(_at(9, 0), _at(9, 0)), isNull);
  });
}
