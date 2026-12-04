// Stage 6b first-week states: Emma starts with no history. The Strain detail
// and the Trends tab must render without a chart, an average, a direction or
// a range switch drawn from nothing, and say "Still learning your normal"
// instead; a few days in they show what is real and still hold back the rest.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/activity/day_strain.dart';
import 'package:openstrap_edge/ui2/screens/screens.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

Future<void> _pump(WidgetTester t, Widget home, {double scale = 1}) async {
  t.view.physicalSize = const Size(390 * 3, 4000 * 3);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  await t.pumpWidget(MediaQuery(
    data: MediaQueryData(
        size: const Size(390, 4000), textScaler: TextScaler.linear(scale)),
    child: MaterialApp(
        theme: buildTheme(Brightness.dark), home: Scaffold(body: home)),
  ));
  await t.pumpAndSettle();
}

/// [days] slots of 90, the last [have] filled from [values].
List<double?> _tail(int have, double Function(int) values) => [
      for (var i = 0; i < 90 - have; i++) null,
      for (var i = 0; i < have; i++) values(i),
    ];

/// Waking minutes 07:00–18:00 climbing to [to].
List<double?> _curve(double to) {
  final c = List<double?>.filled(1440, null);
  for (var m = 7 * 60; m <= 18 * 60; m++) {
    c[m] = (m - 7 * 60) / (11 * 60) * to;
  }
  return c;
}

void main() {
  group('Strain detail', () {
    testWidgets('no history: friendly learning trend, no bars, no switch',
        (t) async {
      await _pump(t, const DayStrainDetail(data: DayStrainData(name: 'Emma')));
      expect(t.takeException(), isNull);
      expect(find.text('No strain yet'), findsOneWidget);
      expect(find.text('Strain trend'), findsOneWidget);
      expect(find.text('Still learning your normal, Emma'), findsOneWidget);
      expect(find.byType(BarRow), findsNothing);
      expect(find.byType(RangeToggle), findsNothing);
      // Nothing measured is never drawn as a number or a dash.
      expect(find.text('Peak heart rate'), findsNothing);
      expect(find.text('—'), findsNothing);
    });

    testWidgets('a few days: real ring and curve, trend still learning',
        (t) async {
      await _pump(
          t,
          DayStrainDetail(
              data: DayStrainData(
            day: DateTime(2026, 12, 8),
            curve: _curve(9.4),
            strain: 9.4,
            peakHr: 171,
            wornMin: 640,
            zoneMin: const [120, 40, 12, 4, 1],
            steps: 6400,
            calories: 410,
            history: _tail(3, (i) => 8 + i.toDouble()),
            name: 'Emma',
          )));
      expect(t.takeException(), isNull);
      expect(find.text('9.4'), findsOneWidget);
      expect(find.text('Through the day'), findsOneWidget);
      expect(find.byType(Scrubber), findsOneWidget,
          reason: 'only the curve scrubs; no trend bars yet');
      expect(find.text('Time in heart-rate zones'), findsOneWidget);
      expect(find.text('Z5'), findsOneWidget);
      expect(find.text('Steps'), findsOneWidget);
      expect(find.textContaining('3 of 7 days so far'), findsOneWidget);
      expect(find.byType(BarRow), findsNothing);
    });

    testWidgets('a week: 7-day bars, no 30-day option, no usual band yet',
        (t) async {
      await _pump(
          t,
          DayStrainDetail(
              data: DayStrainData(
            day: DateTime(2026, 12, 8),
            curve: _curve(10),
            strain: 10,
            history: _tail(7, (i) => 6 + i.toDouble()),
          )));
      expect(t.takeException(), isNull);
      expect(find.byType(BarRow), findsOneWidget);
      expect(find.byType(RangeToggle), findsNothing);
      expect(find.textContaining('Shaded band'), findsNothing);
      expect(find.textContaining('Your usual range appears after 14'),
          findsOneWidget);
    });
  });

  testWidgets('both screens lay out at the largest iOS text size', (t) async {
    await _pump(
        t,
        DayStrainDetail(
            data: DayStrainData(
          day: DateTime(2026, 12, 8),
          curve: _curve(10),
          strain: 10,
          peakHr: 171,
          wornMin: 640,
          zoneMin: const [120, 40, 12, 4, 1],
          steps: 6400,
          calories: 410,
          history: _tail(30, (i) => 6 + (i % 7).toDouble()),
        )),
        scale: 3.1);
    expect(t.takeException(), isNull);
    await _pump(
        t,
        TrendsScreen(
            data: TrendsData(
          recovery: _tail(30, (i) => 40 + i.toDouble()),
          strain: _tail(30, (i) => 8 + (i % 5).toDouble()),
          sleep: _tail(30, (i) => 400 + 3.0 * i),
          sleepStored: [for (var i = 0; i < 30; i++) 400 + 3.0 * i],
          hrv: _tail(30, (i) => 50 + (i % 6).toDouble()),
          hrvStored: [for (var i = 0; i < 30; i++) 50 + (i % 6).toDouble()],
          rhr: _tail(30, (i) => 55 - (i % 3).toDouble()),
          rhrStored: [for (var i = 0; i < 30; i++) 55 - (i % 3).toDouble()],
        )),
        scale: 3.1);
    expect(t.takeException(), isNull);
    // A month in: both ranges offered, usual ranges and verdicts drawn.
    expect(find.text('30 days'), findsOneWidget);
    expect(find.text('7 days'), findsOneWidget);
    expect(find.text('90 days'), findsNothing);
    expect(find.textContaining('your usual'), findsWidgets);
  });

  group('Trends tab', () {
    testWidgets('no history: learning cards, no switch, no charts', (t) async {
      await _pump(t, const TrendsScreen(data: TrendsData(name: 'Emma')));
      expect(t.takeException(), isNull);
      expect(find.text('Trends'), findsOneWidget);
      expect(find.text('Strain vs recovery'), findsOneWidget);
      expect(find.text('Sleep score'), findsOneWidget);
      expect(find.text('Time asleep'), findsOneWidget);
      expect(find.text('HRV'), findsOneWidget);
      expect(find.text('Resting heart rate'), findsOneWidget);
      expect(find.text('Still learning your normal, Emma'), findsNWidgets(5));
      expect(find.byType(Scrubber), findsNothing);
      expect(find.text('7 days'), findsNothing);
      expect(find.text('average'), findsNothing);
      expect(find.text('—'), findsNothing);
      // Everything the Health screen held is one tap away.
      expect(find.text('More about your health'), findsOneWidget);
      expect(find.text('Labs'), findsOneWidget);
    });

    testWidgets('a few days: latest readings, still no averages or ranges',
        (t) async {
      await _pump(
          t,
          TrendsScreen(
              data: TrendsData(
            name: 'Emma',
            recovery: _tail(3, (i) => 50 + 5.0 * i),
            strain: _tail(3, (i) => 9 + i.toDouble()),
            sleep: _tail(3, (i) => 420 + 10.0 * i),
            sleepStored: const [420, 430, 440],
            hrv: _tail(3, (i) => 55 + i.toDouble()),
            hrvStored: const [55, 56, 57],
            rhr: _tail(3, (i) => 54 - i.toDouble()),
            rhrStored: const [54, 53, 52],
          )));
      expect(t.takeException(), isNull);
      expect(find.text('Latest 52 bpm'), findsOneWidget);
      expect(find.text('Latest 57 ms'), findsOneWidget);
      expect(find.textContaining('3 of 7 days so far'), findsOneWidget);
      expect(find.byType(Scrubber), findsNothing);
      expect(find.text('average'), findsNothing);
      expect(find.textContaining('your usual'), findsNothing);
    });

    testWidgets('ten days: 7-day view, averages, usual range still learning',
        (t) async {
      await _pump(
          t,
          TrendsScreen(
              data: TrendsData(
            name: 'Emma',
            recovery: _tail(10, (i) => 50 + 2.0 * i),
            strain: _tail(10, (i) => 8 + .5 * i),
            sleep: _tail(10, (i) => 420 + 5.0 * i),
            sleepStored: [for (var i = 0; i < 10; i++) 420 + 5.0 * i],
            hrv: _tail(10, (i) => 55 + i.toDouble()),
            hrvStored: [for (var i = 0; i < 10; i++) 55 + i.toDouble()],
            rhr: _tail(10, (i) => 54 - .2 * i),
            rhrStored: [for (var i = 0; i < 10; i++) 54 - .2 * i],
          )));
      expect(t.takeException(), isNull);
      // One range only: a caption, not a switch.
      expect(find.text('Last 7 days'), findsOneWidget);
      expect(find.text('30 days'), findsNothing);
      expect(find.text('Avg recovery'), findsOneWidget);
      expect(find.text('average'), findsNWidgets(3));
      expect(find.byType(Scrubber), findsNWidgets(4));
      // No usual range before 14 nights: said in one line, no verdict.
      expect(find.textContaining('after 14 nights · 10 so far'),
          findsNWidgets(3));
      expect(find.textContaining('Within your usual'), findsNothing);
    });
  });
}
