// The EmmaFit daytime stress level (snag H5c): every rule of the 0–3 scale.

import 'package:flutter/gestures.dart' show kLongPressTimeout;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/screens/stress_day.dart';
import 'package:openstrap_edge/ui2/ui2.dart';
import 'support/emma_fonts.dart';

const _day = 1796342400; // a local midnight, on a 5-minute boundary
const _resting = 44.0, _max = 190.0, _exercise = 95.0;

/// One heart-rate point a minute over [fromMin, toMin) at [bpm].
List<({int t, double v})> _hr(int fromMin, int toMin, double bpm) => [
      for (var m = fromMin; m < toMin; m++) (t: _day + m * 60, v: bpm),
    ];

DayStress _run({
  required List<({int t, double v})> hr,
  List<DayStressSpan>? bandOff,
  List<({int t, double v})> movement = const [],
  List<DayStressHrv> hrv = const [],
  List<DayStressSpan> asleep = const [],
  List<DayStressSpan> workouts = const [],
  double? usualDayHrv,
  int endMin = 24 * 60,
}) =>
    dayStress(DayStressInput(
      dayStart: _day,
      dayEnd: _day + endMin * 60,
      hr: hr,
      movement: movement,
      hrv: hrv,
      asleep: asleep,
      workouts: workouts,
      restingHr: _resting,
      maxHr: _max,
      exerciseHr: _exercise,
      usualDayHrv: usualDayHrv,
      bandOff: bandOff,
    ));

void main() {
  group('scale', () {
    test('heart rate maps onto 0–3 by reserve', () {
      // reserve % = (hr − 44) ÷ 146; level = (reserve − 7) ÷ 6
      expect(dayStressFromHeartRate(44, _resting, _max), 0);
      expect(dayStressFromHeartRate(54.22, _resting, _max), closeTo(0, .001));
      expect(dayStressFromHeartRate(62.98, _resting, _max), closeTo(1, .001));
      expect(dayStressFromHeartRate(71.74, _resting, _max), closeTo(2, .001));
      expect(dayStressFromHeartRate(80.5, _resting, _max), closeTo(3, .001));
      expect(dayStressFromHeartRate(120, _resting, _max), 3);
    });

    test('cut-offs: low under 1, medium under 2, high from 2', () {
      expect(dayStressLevelOf(0), DayStressLevel.low);
      expect(dayStressLevelOf(.99), DayStressLevel.low);
      expect(dayStressLevelOf(1), DayStressLevel.medium);
      expect(dayStressLevelOf(1.99), DayStressLevel.medium);
      expect(dayStressLevelOf(2), DayStressLevel.high);
      expect(dayStressLevelOf(3), DayStressLevel.high);
    });

    test('HRV nudge: lower than usual raises, capped at half a level', () {
      expect(dayStressHrvNudge(60, 60), 0);
      expect(dayStressHrvNudge(40, 60), closeTo(.5, 1e-9));
      expect(dayStressHrvNudge(20, 60), .5);
      expect(dayStressHrvNudge(90, 60), closeTo(-.5, 1e-9));
      expect(dayStressHrvNudge(200, 60), -.5);
      expect(dayStressHrvNudge(0, 60), 0);
    });
  });

  group('usual resting heart rate from band nights', () {
    test('needs two nights, takes the median of the latest fourteen', () {
      expect(usualRestingFromBandNights([]), isNull);
      expect(usualRestingFromBandNights([45]), isNull);
      expect(usualRestingFromBandNights([45, 43]), 44);
      expect(usualRestingFromBandNights([45, 43, 50]), 45);
      // Only the newest fourteen count: the old 70s are ignored.
      expect(
        usualRestingFromBandNights(
            [...List.filled(14, 44.0), ...List.filled(20, 70.0)]),
        44,
      );
    });
  });

  group('blocks', () {
    test('a block needs three minutes of heart rate', () {
      final d = _run(hr: [..._hr(600, 602, 60), ..._hr(605, 608, 60)]);
      expect([for (final b in d.bins) b.t], [_day + 605 * 60]);
    });

    test('a calm waking hour is scored from heart rate', () {
      final d = _run(hr: _hr(600, 660, 67.36));
      expect(d.bins, hasLength(12));
      expect(d.bins.every((b) => b.scored && !b.active && !b.asleep), isTrue);
      expect(d.bins.first.level, closeTo(1.5, .001));
      expect(d.totals().mediumMin, 60);
    });

    test('sleep is scored but never counted, and never active', () {
      final d = _run(
        hr: _hr(0, 120, 100), // a racing heart, asleep
        asleep: [(from: _day - 3600, to: _day + 60 * 60)],
      );
      final night = d.bins.where((b) => b.asleep).toList();
      expect(night, hasLength(12));
      expect(night.every((b) => b.scored && !b.active), isTrue);
      final t = d.totals();
      // Only the waking hour is in the totals, and at 100 bpm it is active.
      expect(t.scoredMin, 0);
      expect(t.activeMin, 60);
    });

    test('the HRV nudge needs 30 beat pairs, a usual, and waking', () {
      final hrv = [
        (t: _day + 600 * 60, rmssd: 40.0, n: 30),
        (t: _day + 605 * 60, rmssd: 40.0, n: 29),
      ];
      final hr = _hr(600, 610, 62.98);
      final on = _run(hr: hr, hrv: hrv, usualDayHrv: 60);
      expect(on.bins[0].level, closeTo(1.5, .001));
      expect(on.bins[1].level, closeTo(1, .001));
      final off = _run(hr: hr, hrv: hrv);
      expect(off.bins[0].level, closeTo(1, .001));
    });
  });

  group('exercise is left out', () {
    test('a busy wrist, an exercise heart rate or a workout is active', () {
      final d = _run(
        hr: [
          ..._hr(600, 605, 60), // busy wrist
          ..._hr(700, 705, 96), // exercise zone
          ..._hr(800, 805, 60), // inside a logged workout
          ..._hr(900, 905, 60), // none of them
        ],
        movement: [(t: _day + 600 * 60, v: .2)],
        workouts: [(from: _day + 800 * 60, to: _day + 830 * 60)],
      );
      expect([for (final b in d.bins) b.active], [true, true, true, false]);
      expect([for (final b in d.bins) b.scored], [false, false, false, true]);
    });

    test('a short spell waits at least 10 minutes', () {
      final d = _run(hr: [..._hr(600, 605, 100), ..._hr(605, 630, 60)]);
      expect(
        [for (final b in d.bins) b.cooling],
        [false, true, true, false, false, false],
      );
    });

    test('a 20-minute spell waits 20 minutes', () {
      final d = _run(hr: [..._hr(600, 620, 100), ..._hr(620, 660, 60)]);
      expect(d.bins.where((b) => b.active), hasLength(4));
      expect(d.bins.where((b) => b.cooling), hasLength(4));
      expect(d.bins.where((b) => b.scored), hasLength(4));
    });

    test('a 25-minute spell waits 25, a 30-minute spell a full hour', () {
      final short = _run(hr: [..._hr(600, 625, 100), ..._hr(625, 720, 60)]);
      expect(short.bins.where((b) => b.cooling), hasLength(5));
      final long = _run(hr: [..._hr(600, 630, 100), ..._hr(630, 720, 60)]);
      expect(long.bins.where((b) => b.cooling), hasLength(12));
      expect(long.bins.where((b) => b.scored), hasLength(6));
    });

    test('spells up to 10 minutes apart are one spell', () {
      // 15 active, 10 calm, 15 active: one 40-minute spell, so a full hour.
      final d = _run(hr: [
        ..._hr(600, 615, 100),
        ..._hr(615, 625, 60),
        ..._hr(625, 640, 100),
        ..._hr(640, 720, 60),
      ]);
      expect(d.bins.where((b) => b.active), hasLength(8));
      expect(d.bins.where((b) => b.cooling), hasLength(12));
      // 15 minutes apart: two spells, each with its own 15-minute wait.
      final apart = _run(hr: [
        ..._hr(600, 615, 100),
        ..._hr(615, 630, 60),
        ..._hr(630, 645, 100),
        ..._hr(645, 720, 60),
      ]);
      expect(apart.bins.where((b) => b.active), hasLength(6));
      expect(apart.bins.where((b) => b.cooling), hasLength(6));
    });

    test('active and cool-down time is counted apart from the levels', () {
      final d = _run(hr: [..._hr(600, 620, 100), ..._hr(620, 660, 50)]);
      final t = d.totals();
      expect(t.activeMin, 40);
      expect(t.lowMin, 20);
      expect(t.trackedMin, 60);
    });
  });

  group('totals', () {
    test('split by level, and cut at a time of day', () {
      final d = _run(hr: [
        ..._hr(600, 660, 50), // low
        ..._hr(660, 720, 67), // medium
        ..._hr(720, 780, 76), // high
      ]);
      final t = d.totals();
      expect([t.lowMin, t.mediumMin, t.highMin], [60, 60, 60]);
      final cut = d.totals(before: _day + 690 * 60);
      expect([cut.lowMin, cut.mediumMin, cut.highMin], [60, 30, 0]);
    });

    test('usual by this time needs five earlier days and is their median', () {
      const a = DayStressTotals(lowMin: 100, mediumMin: 10);
      const b = DayStressTotals(lowMin: 200, mediumMin: 50, highMin: 5);
      const c = DayStressTotals(lowMin: 300, mediumMin: 90, highMin: 30);
      expect(typicalDayStress(const [a, b, c, a]), isNull);
      final t = typicalDayStress(const [a, b, c, a, c])!;
      expect([t.lowMin, t.mediumMin, t.highMin], [200, 50, 5]);
    });
  });

  group('the gauge', () {
    test('averages the last 15 scored minutes', () {
      final d = _run(hr: [
        ..._hr(600, 605, 50),
        ..._hr(605, 610, 62.98),
        ..._hr(610, 615, 71.74),
        ..._hr(615, 620, 71.74),
      ]);
      final n = d.nowAt(_day + 621 * 60);
      expect(n.kind, DayStressNowKind.reading);
      expect(n.level, closeTo((1 + 2 + 2) / 3, .001));
      expect(n.at, _day + 620 * 60);
    });

    test('goes stale after 30 minutes without a reading', () {
      final d = _run(hr: _hr(600, 620, 62.98));
      expect(d.nowAt(_day + 650 * 60).kind, DayStressNowKind.reading);
      final n = d.nowAt(_day + 651 * 60);
      expect(n.kind, DayStressNowKind.stale);
      expect(n.level, closeTo(1, .001));
    });

    test('says active while she is moving, keeping the last reading', () {
      final d = _run(hr: [..._hr(600, 620, 62.98), ..._hr(620, 640, 110)]);
      final n = d.nowAt(_day + 640 * 60);
      expect(n.kind, DayStressNowKind.active);
      expect(n.level, closeTo(1, .001));
      expect(n.at, _day + 620 * 60);
    });

    test('nothing scored yet', () {
      expect(_run(hr: const []).nowAt(_day + 600).kind, DayStressNowKind.none);
      final moving = _run(hr: _hr(600, 620, 110));
      final n = moving.nowAt(_day + 620 * 60);
      expect(n.kind, DayStressNowKind.active);
      expect(n.level, isNull);
    });

    test('a night is not a reading for the gauge', () {
      final d = _run(
        hr: _hr(0, 60, 50),
        asleep: [(from: _day - 3600, to: _day + 3600)],
      );
      expect(d.nowAt(_day + 3600).kind, DayStressNowKind.none);
    });
  });

  group('the day line (H7)', () {
    test('an active or cooling block is drawn from heart rate, not counted',
        () {
      final day = _run(hr: [
        ..._hr(600, 630, 62.98),
        ..._hr(630, 640, 110),
        ..._hr(640, 700, 62.98),
      ]);
      final active = day.bins.firstWhere((b) => b.active);
      expect(active.level, isNull);
      expect(active.heartLevel, closeTo(dayStressFromHeartRate(110, 44, 190), 1e-9));
      expect(active.shown, active.heartLevel);
      final cooling = day.bins.firstWhere((b) => b.cooling);
      expect(cooling.level, isNull);
      expect(cooling.shown, closeTo(1.0, .01));
      final scored = day.bins.firstWhere((b) => b.scored);
      expect(scored.heartLevel, isNull);
      expect(scored.shown, scored.level);
      // The totals are exactly as before: active and cooling time apart.
      expect(day.totals().activeMin, 20);
    });

    test('joins: solid between scored blocks, faded through active ones', () {
      final day = _run(hr: [
        ..._hr(600, 610, 62.98),
        ..._hr(610, 615, 110),
        ..._hr(615, 700, 62.98),
      ], bandOff: const []);
      final i = day.bins.indexWhere((b) => b.active);
      expect(dayStressJoin(day, 0), DayStressJoin.solid);
      expect(dayStressJoin(day, i - 1), DayStressJoin.faded);
      expect(dayStressJoin(day, i), DayStressJoin.faded);
    });

    test('a short hole while the band was on is bridged, faded', () {
      final day = _run(
        hr: [..._hr(600, 620, 62.98), ..._hr(640, 660, 62.98)],
        bandOff: const [],
      );
      expect(day.bins, hasLength(8));
      expect(dayStressJoin(day, 3), DayStressJoin.faded);
    });

    test('the band being off breaks the line, and so does no wear record', () {
      final hr = [..._hr(600, 620, 62.98), ..._hr(640, 660, 62.98)];
      final off = _run(hr: hr, bandOff: [
        (from: _day + 621 * 60, to: _day + 639 * 60),
      ]);
      expect(dayStressJoin(off, 3), DayStressJoin.broken);
      final unknown = _run(hr: hr);
      expect(dayStressJoin(unknown, 3), DayStressJoin.broken);
    });

    test('a hole of 30 minutes or more breaks even with the band on', () {
      final day = _run(
        hr: [..._hr(600, 620, 62.98), ..._hr(650, 670, 62.98)],
        bandOff: const [],
      );
      expect(dayStressJoin(day, 3), DayStressJoin.broken);
    });

    test('band-off gaps of 30 minutes or more are labelled, held to the day',
        () {
      final day = _run(
        hr: _hr(600, 700, 62.98),
        bandOff: [
          (from: _day - 3600, to: _day + 20 * 60),
          (from: _day + 120 * 60, to: _day + 149 * 60),
          (from: _day + 200 * 60, to: _day + 230 * 60),
        ],
        endMin: 780,
      );
      expect(dayStressBandOffGaps(day), [
        (from: _day + 200 * 60, to: _day + 230 * 60),
      ]);
      final first = _run(
        hr: _hr(600, 700, 62.98),
        bandOff: [(from: _day - 3600, to: _day + 40 * 60)],
      );
      expect(dayStressBandOffGaps(first), [(from: _day, to: _day + 40 * 60)]);
    });
  });

  group('on screen', () {
    setUpAll(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      await loadEmmaFonts();
    });

    Widget frame(Widget child) => MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildTheme(Brightness.dark),
          home: Builder(
            builder: (c) => Scaffold(
              backgroundColor: P.of(c).bg,
              body: SingleChildScrollView(child: child),
            ),
          ),
        );

    testWidgets('gauge, chart and totals draw a day', (tester) async {
      tester.view.physicalSize = const Size(390 * 3, 1400 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final day = _run(
        hr: [
          ..._hr(0, 420, 46),
          ..._hr(420, 600, 52),
          ..._hr(600, 640, 110),
          ..._hr(640, 780, 67.36),
        ],
        asleep: [(from: _day - 3600, to: _day + 420 * 60)],
        endMin: 780,
      );
      final view = DayStressView(
        day: day,
        now: day.nowAt(_day + 780 * 60),
        totals: day.totals(),
        restingHr: _resting,
        bandNights: 2,
        learning: true,
      );
      await tester.pumpWidget(frame(Column(children: [
        DayStressGauge(view),
        DayStressChart(view),
        DayStressTotalsCard(view),
      ])));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      // 67 bpm on a resting 44 and max 190 is level 1.5, Medium.
      expect(find.text('1.5'), findsOneWidget);
      expect(find.text('Medium'), findsNWidgets(2));
      expect(find.text('Still learning your usual'), findsOneWidget);
      expect(find.text('Time in each level today'), findsOneWidget);
      expect(find.textContaining('Active, left out'), findsOneWidget);
      expect(find.textContaining(RegExp('^usual ')), findsNothing);
    });

    testWidgets('while she is moving the gauge says Active', (tester) async {
      final day = _run(hr: [..._hr(600, 620, 62.98), ..._hr(620, 640, 110)]);
      final view = DayStressView(
        day: day,
        now: day.nowAt(_day + 640 * 60),
        totals: day.totals(),
        typical: const DayStressTotals(lowMin: 90, mediumMin: 30, highMin: 0),
        restingHr: _resting,
        bandNights: 14,
      );
      await tester.pumpWidget(frame(Column(children: [
        DayStressGauge(view),
        DayStressTotalsCard(view),
      ])));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Active'), findsOneWidget);
      expect(find.textContaining('Last reading 1.0'), findsOneWidget);
      expect(find.text('Still learning your usual'), findsNothing);
      expect(find.textContaining(RegExp('^usual ')), findsNWidgets(3));
    });

    testWidgets('pressing along the chart moves the gauge, letting go '
        'brings it back', (tester) async {
      tester.view.physicalSize = const Size(390 * 3, 1400 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final day = _run(
        hr: [
          ..._hr(0, 420, 46),
          ..._hr(420, 600, 52),
          ..._hr(600, 640, 110),
          ..._hr(640, 780, 67.36),
        ],
        asleep: [(from: _day - 3600, to: _day + 420 * 60)],
        bandOff: const [],
        endMin: 780,
      );
      final view = DayStressView(
        day: day,
        now: day.nowAt(_day + 780 * 60),
        totals: day.totals(),
        restingHr: _resting,
        bandNights: 14,
      );
      await tester.pumpWidget(frame(DayStressToday(view)));
      await tester.pumpAndSettle();
      expect(find.textContaining('Now · '), findsOneWidget);
      expect(find.text('1.5'), findsOneWidget);

      // Hold near the start of the chart (asleep), then drag into the
      // morning (52 bpm, Low) and on into the active spell.
      final chart = find.byType(Scrubber);
      final box = tester.getRect(chart);
      final g = await tester.startGesture(
          Offset(box.left + box.width * .2, box.center.dy));
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
      expect(find.textContaining('Asleep · '), findsOneWidget);
      expect(find.textContaining('Now · '), findsNothing);

      await g.moveTo(Offset(box.left + box.width * .65, box.center.dy));
      await tester.pump();
      expect(find.textContaining(RegExp(r'^At ')), findsOneWidget);
      expect(find.text('0.0'), findsOneWidget); // 52 bpm, Low

      await g.moveTo(Offset(box.left + box.width * (615 / 780), box.center.dy));
      await tester.pump();
      expect(find.textContaining('Not scored · '), findsOneWidget);
      expect(find.text('Active'), findsOneWidget);

      await g.up();
      await tester.pump();
      expect(find.textContaining('Now · '), findsOneWidget);
      expect(find.text('1.5'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
