// Swipe between days. The day-based screens could only change day from the
// date switcher at the top of the scroll; a sideways swipe anywhere on the
// day's page now does the same thing, through the same "go to this day".
//
// Pinned here: a swipe right goes back a day and the switcher follows; the
// switcher still moves the day a swipe starts from; the swipe stops at today
// and at the first day of data; a day with no record still gets a page; a
// drag on a chart or a mostly-vertical drag never changes day; the left edge
// of a pushed screen is left to the iOS back swipe; the hint shows once.

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:openstrap_edge/data/day_label.dart';
import 'package:openstrap_edge/data/local_repository.dart';
import 'package:openstrap_edge/state/app_state.dart';
import 'package:openstrap_edge/state/prefs.dart';
import 'package:openstrap_edge/ui2/activity/day_strain.dart';
import 'package:openstrap_edge/ui2/screens/metric_detail.dart'
    show DayNav, dayNavLabel, dayNavNeighbours;
import 'package:openstrap_edge/ui2/screens/readiness_detail.dart';
import 'package:openstrap_edge/ui2/ui2.dart';
import 'package:openstrap_edge/ui2/widgets/day_swipe.dart';

String _ago(int n) {
  final now = DateTime.now();
  return dayLabelOf(DateTime(now.year, now.month, now.day - n));
}

/// Today back to four days ago, newest first, with NO record three days ago:
/// the band was off.
final _days = [_ago(0), _ago(1), _ago(2), _ago(4)];

class _Repo extends LocalRepository {
  final asked = <String>[];

  @override
  Future<List<String>> availableDays() async => _days;

  @override
  Future<Map<String, dynamic>> getDayStrain(String date) async {
    asked.add(date);
    if (!_days.contains(date)) return const {};
    final d = DateTime.parse(date);
    int at(int h) =>
        DateTime(d.year, d.month, d.day, h).millisecondsSinceEpoch ~/ 1000;
    return {
      'strain': 5.0,
      'curve': [
        {'t': at(9), 'v': 1.0},
        {'t': at(18), 'v': 5.0},
      ],
    };
  }

  @override
  Future<Map<String, dynamic>> getDayWear(String date) async => const {};

  @override
  Future<Map<String, dynamic>> getDayOverview(String date) async {
    asked.add(date);
    return const {};
  }
}

/// Lets the repo reads land and the swipe settle. The spinner on a loading
/// page never settles by itself, so this pumps until it has gone.
Future<void> _settle(WidgetTester t) async {
  for (final sw = Stopwatch()..start();
      sw.elapsed < const Duration(seconds: 10);) {
    await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)));
    await t.pump(const Duration(milliseconds: 300));
    if (find.byType(CircularProgressIndicator).evaluate().isEmpty) return;
  }
}

Future<_Repo> _open(WidgetTester t, Widget screen,
    {bool pushed = false}) async {
  t.view.physicalSize = const Size(390 * 3, 2400 * 3);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  final repo = _Repo();
  final app = AppState.forTesting()..repo = repo;
  addTearDown(app.dispose);
  await t.pumpWidget(ChangeNotifierProvider<AppState>.value(
    value: app,
    child: MaterialApp(
      theme: buildTheme(Brightness.dark),
      home: pushed ? const Scaffold(body: Text('Today tab')) : screen,
    ),
  ));
  if (pushed) {
    t.state<NavigatorState>(find.byType(Navigator))
        .push(MaterialPageRoute<void>(builder: (_) => screen));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
  }
  await _settle(t);
  return repo;
}

/// A sideways drag across the top of the day's page, away from any chart.
/// [dx] > 0 is the finger moving right: the day before.
Future<void> _swipe(WidgetTester t, double dx, {double dy = 0}) async {
  await t.dragFrom(const Offset(195, 300), Offset(dx, dy));
  await _settle(t);
}

Finder _showing(String day) => find.text(dayNavLabel(day));

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('a swipe right goes back a day and the switcher follows',
      (t) async {
    final repo = await _open(t, const DayStrainDetail());
    expect(_showing(_ago(0)), findsOneWidget);

    await _swipe(t, 260);

    expect(_showing(_ago(1)), findsOneWidget);
    expect(find.byType(DayNav), findsOneWidget);
    expect(repo.asked.last, _ago(1));

    // And left again: the day after.
    await _swipe(t, -260);
    expect(_showing(_ago(0)), findsOneWidget);
    expect(repo.asked.last, _ago(0));
  });

  testWidgets('the switcher moves the day the next swipe starts from',
      (t) async {
    final repo = await _open(t, const DayStrainDetail());
    await t.tap(find.bySemanticsLabel('Previous day'));
    await _settle(t);
    await t.tap(find.bySemanticsLabel('Previous day'));
    await _settle(t);
    expect(_showing(_ago(2)), findsOneWidget);

    // One swipe left from where the switcher put it, not from today.
    await _swipe(t, -260);
    expect(_showing(_ago(1)), findsOneWidget);
    expect(repo.asked.last, _ago(1));
  });

  testWidgets('it cannot swipe past today', (t) async {
    final repo = await _open(t, const DayStrainDetail());
    final reads = repo.asked.length;

    await _swipe(t, -300);

    expect(_showing(_ago(0)), findsOneWidget);
    expect(repo.asked.length, reads, reason: 'no day after today was read');
  });

  testWidgets('it cannot swipe before the first day of data', (t) async {
    final repo = await _open(t, DayStrainDetail(day: _ago(4)));
    expect(_showing(_ago(4)), findsOneWidget);
    final reads = repo.asked.length;

    await _swipe(t, 300);

    expect(_showing(_ago(4)), findsOneWidget);
    expect(repo.asked.length, reads);
  });

  testWidgets('a day with no record still gets a page, and can be walked off',
      (t) async {
    final repo = await _open(t, DayStrainDetail(day: _ago(2)));

    await _swipe(t, 260);

    // Three days ago is not in the record: the swipe lands on it, not past it.
    expect(_showing(_ago(3)), findsOneWidget);
    expect(repo.asked.last, _ago(3));
    expect(find.text(StrainCopy.noStrainYet), findsWidgets);

    // The switcher's arrows lead off the gap to the recorded days either side.
    expect(dayNavNeighbours(_ago(3), _days), (_ago(4), _ago(2)));
    await t.tap(find.bySemanticsLabel('Previous day'));
    await _settle(t);
    expect(_showing(_ago(4)), findsOneWidget);
  });

  testWidgets('a drag across a chart reads the chart, not another day',
      (t) async {
    final repo = await _open(t, const DayStrainDetail());
    final reads = repo.asked.length;
    final chart = find.byType(Scrubber).first;
    // Every drag-to-read chart wears the shield the swipe stands down for.
    expect(
        find.descendant(of: chart, matching: find.byType(DaySwipeShield)),
        findsOneWidget);
    await t.ensureVisible(chart);
    await t.pump();

    await t.drag(chart, const Offset(260, 0));
    await _settle(t);

    expect(_showing(_ago(0)), findsOneWidget);
    expect(repo.asked.length, reads);
  });

  testWidgets('a mostly-vertical drag never changes day', (t) async {
    final repo = await _open(t, const DayStrainDetail());
    final reads = repo.asked.length;

    // Far enough sideways to turn a page, were it not mostly downwards.
    await _swipe(t, 220, dy: 400);
    await _swipe(t, -220, dy: -400);

    expect(_showing(_ago(0)), findsOneWidget);
    expect(repo.asked.length, reads);
  });

  testWidgets('the left edge of a pushed screen is left to the back swipe',
      (t) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      final repo =
          await _open(t, DayStrainDetail(day: _ago(1)), pushed: true);
      final reads = repo.asked.length;
      expect(_showing(_ago(1)), findsOneWidget);

      await t.dragFrom(const Offset(4, 300), const Offset(300, 0));
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      await _settle(t);

      // The route went back; the day never moved.
      expect(repo.asked.length, reads);
      expect(find.text('Today tab'), findsOneWidget);
      expect(find.byType(DayStrainDetail), findsNothing);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('Recovery: a swipe right goes back a day and the switcher follows',
      (t) async {
    final repo = await _open(t, const ReadinessDetail());
    expect(find.byType(DayNav), findsOneWidget);
    expect(_showing(_ago(0)), findsOneWidget);

    await _swipe(t, 260);

    expect(_showing(_ago(1)), findsOneWidget);
    expect(find.byType(DayNav), findsOneWidget);
    expect(repo.asked.last, _ago(1));

    // Not past today.
    await _swipe(t, -260);
    await _swipe(t, -260);
    expect(_showing(_ago(0)), findsOneWidget);
  });

  testWidgets('Recovery: the switcher moves the day the next swipe starts from',
      (t) async {
    final repo = await _open(t, const ReadinessDetail());
    await t.tap(find.bySemanticsLabel('Previous day'));
    await _settle(t);
    await t.tap(find.bySemanticsLabel('Previous day'));
    await _settle(t);
    expect(_showing(_ago(2)), findsOneWidget);
    expect(repo.asked.last, _ago(2));

    await _swipe(t, -260);
    expect(_showing(_ago(1)), findsOneWidget);
    expect(repo.asked.last, _ago(1));

    await t.tap(find.bySemanticsLabel('Next day'));
    await _settle(t);
    expect(_showing(_ago(0)), findsOneWidget);
  });

  testWidgets('the hint shows the first time, and never again', (t) async {
    SharedPreferences.setMockInitialValues({});
    await t.runAsync(Prefs.reload);

    await _open(t, const DayStrainDetail());
    expect(find.text(kDaySwipeHintText), findsOneWidget);
    expect(Prefs.getBool(kDaySwipeHintSeen, false), isTrue);

    // It goes once she has swiped.
    await _swipe(t, 260);
    expect(find.text(kDaySwipeHintText), findsNothing);

    // The next open, of this screen or another, has none.
    await t.pumpWidget(const SizedBox());
    await _open(t, const DayStrainDetail());
    expect(find.text(kDaySwipeHintText), findsNothing);
    await t.pumpWidget(const SizedBox());
    await _open(t, const ReadinessDetail());
    expect(find.text(kDaySwipeHintText), findsNothing);
  });

  // The widget alone, with nothing else competing for the touch: each rule
  // here is the swipe's own, not a side effect of another gesture winning.
  group('DaySwipe alone', () {
    Future<List<String>> open(WidgetTester t, {bool pushed = false}) async {
      final went = <String>[];
      final page = Scaffold(
        body: DaySwipe(
          day: _ago(1),
          first: _ago(4),
          last: _ago(0),
          onDay: went.add,
          placeholder: (_, day) => Text('loading $day'),
          child: Column(children: [
            const SizedBox(height: 100, child: Center(child: Text('page'))),
            DaySwipeShield(
              child: Container(
                  key: const Key('chart'), height: 100, color: Colors.pink),
            ),
            SizedBox(
              height: 100,
              child: ListView(
                key: const Key('chips'),
                scrollDirection: Axis.horizontal,
                children: [
                  for (var i = 0; i < 20; i++)
                    SizedBox(width: 90, child: Text('chip $i')),
                ],
              ),
            ),
          ]),
        ),
      );
      await t.pumpWidget(MaterialApp(
          home: pushed ? const Scaffold(body: Text('Today tab')) : page));
      if (pushed) {
        t.state<NavigatorState>(find.byType(Navigator))
            .push(MaterialPageRoute<void>(builder: (_) => page));
        await t.pumpAndSettle();
      }
      return went;
    }

    testWidgets('a swipe on the page changes day; one on a chart does not',
        (t) async {
      final went = await open(t);

      await t.drag(find.byKey(const Key('chart')), const Offset(500, 0));
      await t.pumpAndSettle();
      expect(went, isEmpty);

      await t.drag(find.text('page'), const Offset(500, 0));
      await t.pumpAndSettle();
      expect(went, [_ago(2)]);
    });

    testWidgets('a horizontal list keeps its own drag', (t) async {
      final went = await open(t);
      await t.drag(find.byKey(const Key('chips')), const Offset(-400, 0));
      await t.pumpAndSettle();
      expect(went, isEmpty);
      expect(find.text('chip 0').hitTestable(), findsNothing,
          reason: 'the list scrolled');
    });

    testWidgets('a diagonal drag is not a swipe', (t) async {
      final went = await open(t);
      // Sideways first and further than down, but not clearly sideways.
      final g = await t.startGesture(t.getCenter(find.text('page')));
      for (var i = 0; i < 130; i++) {
        await g.moveBy(const Offset(5, 4));
      }
      await g.up();
      await t.pumpAndSettle();
      expect(went, isEmpty);
    });

    testWidgets('the neighbour slides in under the finger, then the day steps',
        (t) async {
      final went = await open(t);
      final g = await t.startGesture(t.getCenter(find.text('page')));
      await g.moveBy(const Offset(30, 0));
      await g.moveBy(const Offset(450, 0));
      await t.pump();
      // Mid-swipe: yesterday's page is on screen beside this one, and the
      // day has not changed yet.
      expect(find.text('loading ${_ago(2)}'), findsOneWidget);
      expect(went, isEmpty);
      await g.up();
      await t.pumpAndSettle();
      expect(went, [_ago(2)]);
      expect(find.textContaining('loading'), findsNothing,
          reason: 'nothing but the live day is built at rest');
    });

    testWidgets('one fast run of flicks passes several days and steps once',
        (t) async {
      final went = await open(t);
      // Three flicks right with no pause to settle between them.
      for (var i = 0; i < 3; i++) {
        // A fixed spot: the page itself is moving under the finger.
        final g = await t.startGesture(const Offset(400, 50));
        await g.moveBy(const Offset(30, 0));
        await g.moveBy(const Offset(700, 0));
        await g.up();
        await t.pump(const Duration(milliseconds: 30));
      }
      await t.pumpAndSettle();
      // From one day ago, three days back is the first day of data: one
      // step, straight there, and no further.
      expect(went, [_ago(4)]);
    });

    testWidgets('just inside the left edge of a pushed screen is not a swipe',
        (t) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      try {
        final went = await open(t, pushed: true);
        // Past the route's own 20 pt strip, so only the swipe's own rule
        // stands between this drag and another day.
        await t.dragFrom(const Offset(24, 50), const Offset(500, 0));
        await t.pumpAndSettle();
        expect(went, isEmpty);

        await t.dragFrom(const Offset(200, 50), const Offset(500, 0));
        await t.pumpAndSettle();
        expect(went, [_ago(2)]);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  });
}
