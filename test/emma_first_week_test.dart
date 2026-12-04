// Stage 6a first-week states: Emma starts with no history. The Sleep tab and
// the Recovery detail must render without a chart, a usual range or a
// comparison drawn from nothing, and say "Still learning your normal" instead.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/models/metric.dart';
import 'package:openstrap_edge/ui2/screens/screens.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

final _onset = DateTime(2026, 12, 5, 23, 10).millisecondsSinceEpoch ~/ 1000;

/// Her first night, with nothing before it.
SleepData _firstNight() => SleepData(
      day: '2026-12-06',
      latestDay: '2026-12-06',
      days: const ['2026-12-06'],
      nightsSoFar: 1,
      week: const [null, null, null, null, null, null, 431],
      night: {
        'duration_min': 431,
        'in_bed_min': 470,
        'awake_min': 26,
        'efficiency': .92,
        'onset_ts': _onset,
        'wake_ts': _onset + 470 * 60,
        'light_min': 240,
        'deep_min': 80,
        'rem_min': 111,
        'hypnogram': [
          {'t': _onset, 'stage': 'light'},
          {'t': _onset + 3600, 'stage': 'deep'},
          {'t': _onset + 7200, 'stage': 'rem'},
          {'t': _onset + 470 * 60, 'stage': 'awake'},
        ],
      },
      awakenings: 3,
      longestSleepMin: 151,
    );

Future<void> _pump(WidgetTester t, Widget home) async {
  t.view.physicalSize = const Size(390 * 3, 4000 * 3);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(theme: buildTheme(Brightness.dark), home: home));
  await t.pumpAndSettle();
}

void main() {
  group('Sleep tab, no history', () {
    testWidgets('nothing recorded yet: the friendly first-week card',
        (t) async {
      await _pump(t, const SleepDetail(data: SleepData(), embedded: true));
      expect(t.takeException(), isNull);
      expect(find.text('Still learning your normal'), findsOneWidget);
      expect(find.text('No night to show'), findsNothing);
    });

    testWidgets('first night: real figures, learning notes instead of charts',
        (t) async {
      await _pump(t, SleepDetail(data: _firstNight(), embedded: true));
      expect(t.takeException(), isNull);
      // The night itself is real and shown.
      expect(find.text('Through the night'), findsOneWidget);
      expect(find.text('Sleep quality'), findsOneWidget);
      // No week chart, no "vs your usual", no 8-hour default passed off as
      // her need: learning notes in their place.
      expect(find.text('Last 7 nights'), findsOneWidget);
      expect(find.byType(BarRow), findsNothing);
      expect(find.text('Still learning your normal'), findsWidgets);
      expect(find.textContaining('1 of 7 nights so far'), findsWidgets);
      // Snag H2: the score runs on the 8 h starting need, labelled as such
      // and as an EmmaFit estimate.
      expect(find.text('Sleep score'), findsOneWidget);
      expect(find.text('EmmaFit estimate'), findsOneWidget);
      expect(find.text('Starting need'), findsOneWidget);
      expect(find.textContaining('within your usual range'), findsNothing);
    });
  });

  group('Recovery detail, no history', () {
    testWidgets('never scored: learning hero, no trend chart', (t) async {
      await _pump(t, const ReadinessDetail(data: ReadinessData()));
      expect(t.takeException(), isNull);
      expect(find.text('Learning'), findsOneWidget);
      expect(find.text('Still learning your normal'), findsWidgets);
      expect(find.text('Recovery trend'), findsOneWidget);
      expect(find.byType(BarRow), findsNothing);
      expect(find.byType(RangeToggle), findsNothing);
      expect(find.text('Recovery is not scored'), findsNothing);
    });

    testWidgets('a few nights in: night count, still no 7-day view',
        (t) async {
      await _pump(
          t,
          ReadinessDetail(
              data: ReadinessData(
            absentDiag: const {
              'hrv': {'value': true, 'baseline_n': 3},
              'rhr': {'value': true, 'baseline_n': 3},
              'resp': {'value': true, 'baseline_n': 3},
              'temp': {'value': false, 'baseline_n': 0},
            },
            series: [for (var i = 0; i < 90; i++) null],
            sleepMin: const Metric(value: 431, confidence: .8),
          )));
      expect(t.takeException(), isNull);
      expect(find.textContaining('Night 3 of 14'), findsOneWidget);
      expect(find.text('Last night’s sleep'), findsOneWidget);
      expect(find.byType(BarRow), findsNothing);
    });

    testWidgets('a week of scores: the 7-day view, no 30-day option yet',
        (t) async {
      await _pump(
          t,
          ReadinessDetail(
              data: ReadinessData(
            readiness: const Metric(value: 64, confidence: .8),
            series: [
              for (var i = 0; i < 83; i++) null,
              52, 58, 61, 49, 66, 70, 64,
            ],
          )));
      expect(t.takeException(), isNull);
      expect(find.text('64'), findsOneWidget);
      expect(find.text('Good to go'), findsWidgets);
      expect(find.byType(BarRow), findsOneWidget);
      expect(find.byType(RangeToggle), findsNothing);
    });
  });
}
