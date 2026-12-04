// Snag H3: the four sleep-stage rows on the Sleep tab.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/screens/screens.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

final _onset = DateTime(2026, 5, 19, 23, 0).millisecondsSinceEpoch ~/ 1000;

Map<String, dynamic> _night() => {
      'duration_min': 420,
      'in_bed_min': 480,
      'awake_min': 60,
      'efficiency': .88,
      'onset_ts': _onset,
      'wake_ts': _onset + 480 * 60,
      'light_min': 250,
      'deep_min': 80,
      'rem_min': 90,
      'hypnogram': [
        {'t': _onset, 'stage': 'light'},
        {'t': _onset + 3600, 'stage': 'deep'},
        {'t': _onset + 7200, 'stage': 'rem'},
        {'t': _onset + 9000, 'stage': 'light'},
        {'t': _onset + 470 * 60, 'stage': 'awake'},
        {'t': _onset + 480 * 60, 'stage': 'awake'},
      ],
    };

Future<void> _pump(WidgetTester t, SleepData d) async {
  t.view.physicalSize = const Size(390 * 3, 5200 * 3);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(
    theme: buildTheme(Brightness.light),
    home: SleepDetail(data: d),
  ));
  await t.pumpAndSettle();
}

Finder _row(String label) => find.byWidgetPredicate(
    (w) => w is Semantics && w.properties.label == label);

List<double> _flat(int n, double v) => List<double>.filled(n, v);

void main() {
  test('shares always add up to 100', () {
    expect(stagePercents([60, 250, 80, 90]), [12, 52, 17, 19]);
    expect(stagePercents([1, 1, 1]).fold<int>(0, (a, b) => a + b), 100);
    expect(stagePercents([0, 0]), [0, 0]);
  });

  testWidgets('rows run Awake, Light, Deep, REM with share, figure and total',
      (t) async {
    await _pump(t, SleepData(day: '2026-05-20', night: _night()));
    final rows = find.byType(SleepStageRows);
    expect(rows, findsOneWidget);
    final names = [
      for (final s in t.widget<SleepStageRows>(rows).rows) s.stage,
    ];
    expect(names, [
      SleepStage.awake,
      SleepStage.light,
      SleepStage.deep,
      SleepStage.rem,
    ]);
    expect(_row('Light, 52% of the night, 4h 10m'),
        findsOneWidget);
    expect(_row('Awake, 12% of the night, 1h 00m'),
        findsOneWidget);
    // Total of the four rows, top right.
    expect(find.textContaining('8h 00m', findRichText: true), findsWidgets);
  });

  testWidgets('the usual band waits for 7 nights',
      (t) async {
    await _pump(
        t,
        SleepData(
            day: '2026-05-20',
            night: _night(),
            lightHistory: _flat(3, 240),
            deepHistory: _flat(3, 70)));
    expect(find.text('Your usual range'), findsNothing);
  });

  testWidgets('with 7+ nights the band shows for Light, Deep and REM only',
      (t) async {
    await _pump(
        t,
        SleepData(
            day: '2026-05-20',
            night: _night(),
            lightHistory: _flat(10, 240),
            deepHistory: _flat(10, 70),
            remHistory: _flat(10, 95)));
    expect(find.text('Your usual range'), findsOneWidget);
    final rows = t.widget<SleepStageRows>(find.byType(SleepStageRows)).rows;
    expect(rows.firstWhere((r) => r.stage == SleepStage.awake).usual, isNull);
    expect(rows.firstWhere((r) => r.stage == SleepStage.light).usual,
        (lo: 240.0, hi: 240.0));
  });

  testWidgets('tapping a stage switches to the timeline and back', (t) async {
    await _pump(t, SleepData(day: '2026-05-20', night: _night()));
    SleepStageRows rows() =>
        t.widget<SleepStageRows>(find.byType(SleepStageRows));
    Hypnogram hyp() => t
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((w) => w.painter)
        .whereType<Hypnogram>()
        .first;
    expect(rows().selected, isNull);
    expect(hyp().focus, isNull);

    await t.tap(_row('Deep, 17% of the night, 1h 20m'));
    await t.pumpAndSettle();
    expect(rows().selected, SleepStage.deep);
    expect(hyp().focus, SleepStage.deep);

    await t.tap(_row('Deep, 17% of the night, 1h 20m'));
    await t.pumpAndSettle();
    expect(rows().selected, isNull);
    expect(hyp().focus, isNull);
  });
}
