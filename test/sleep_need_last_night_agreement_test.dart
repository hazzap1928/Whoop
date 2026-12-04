// Friday 4 Dec: one night, two needs on screen.
//
//   Today ring caption   "7h 08m, Need 8h 45m"
//   Sleep tab hero       "Your need 8h 45m", "1h 37m short of your need"
//   Today card           "7h 08m asleep, 1h 27m under your 8h 35m need."  ← wrong
//   Recovery detail      "7h 07m · 83% of your need"                       ← wrong
//   Sleep "Hours vs need" 81%
//
// 8h 35m is TONIGHT's need (bedtime, sleep plan). LAST night is judged against
// the need going into it, the sleep score book's [SleepScoreBook.needFor]. The
// card and the Recovery row divided by tonight's need.
//
// And Trends' "Latest" sleep score read 72 beside Today's 71: Trends scored the
// newest night from the stored series while Today scores it from the night's
// own time asleep and efficiency, and Trends only re-read on a data revision,
// never on coming back to the tab.
//
// The numbers below are that night's.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/data/local_repository.dart';
import 'package:openstrap_edge/l10n/app_localizations.dart';
import 'package:openstrap_edge/models/metric.dart';
import 'package:openstrap_edge/state/app_state.dart';
import 'package:openstrap_edge/ui2/screens/screens.dart';
import 'package:openstrap_edge/ui2/ui2.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _today = '2026-12-04';
const _yesterday = '2026-12-03';
const _lastNightNeed = 525.0; // 8h 45m, saved on the 3rd: going INTO the night
const _tonightNeed = 515.0; // 8h 35m, saved today: tonight's

int _noon(int y, int m, int d) =>
    DateTime(y, m, d, 12).millisecondsSinceEpoch ~/ 1000;

Map<String, dynamic> _chart(Map<int, double> byNoon) => {
      'points': [
        for (final e in byNoon.entries) {'t': e.key, 'v': e.value},
      ],
    };

SleepScoreBook _book() => const SleepScoreBook(
      need: {_yesterday: _lastNightNeed, _today: _tonightNeed},
      liveNeedMin: _tonightNeed,
      today: _today,
    );

/// A repo with the 4 Dec night. The stored series disagree with the night's
/// own figures on purpose (asleep 7h 20m, efficiency 99 %): a screen that
/// scores the newest night from the series reads a different number.
class _Repo extends LocalRepository {
  int recoveryReads = 0;

  @override
  Future<Map<String, dynamic>> getToday() async => {
        'status': {'today_day': _today, 'overnight_day': _today},
        'daily': {
          'readiness': {'value': 60, 'confidence': .8, 'tier': 'HIGH'},
        },
        'sleep': {
          'duration_min': {'value': 427, 'unit': 'min'},
        },
      };

  @override
  Future<Map<String, dynamic>> getDaySleepV2(String date) async =>
      {'duration_min': 427, 'efficiency': .86};

  @override
  Future<Map<String, dynamic>> getInsights() async => {
        'sleep_coach': {
          'need': {
            'value': {'need_sec': _tonightNeed * 60},
          },
        },
      };

  @override
  Future<Map<String, dynamic>> getChart(String metric,
      {int? from, int? to, Set<String> signals = const {}}) async {
    if (metric == 'recovery') recoveryReads++;
    final n3 = _noon(2026, 12, 3), n4 = _noon(2026, 12, 4);
    return switch (metric) {
      'sleep' => _chart({n3: 450, n4: 440}),
      'efficiency' => _chart({n3: 90, n4: 99}),
      'sleep_need_min' => _chart({n3: _lastNightNeed, n4: _tonightNeed}),
      _ => const {},
    };
  }

  @override
  Future<Map<String, dynamic>> getDayHeart(String date) async => {};

  @override
  Future<Map<String, dynamic>> getProfile() async => {};

  @override
  Future<List<String>> availableDays() async => const [_yesterday, _today];
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('Bug 1: Today card uses the need last night was judged against', () {
    final score = _book().scoreFor(_today, asleepMin: 428)!;
    final d = HomeData(
      dayId: _today,
      readiness:
          const Metric(value: 60, confidence: .8, tier: MetricTier.high),
      strain:
          const Metric(value: 5, confidence: .6, tier: MetricTier.estimate),
      sleepMin: const Metric(
          value: 428, unit: 'min', confidence: .8, tier: MetricTier.estimate),
      // TONIGHT's need: bedtime and the sleep plan read this one.
      sleepNeedMin: const Metric(
          value: _tonightNeed,
          unit: 'min',
          confidence: .8,
          tier: MetricTier.estimate),
      sleepScore: score,
    );

    test('the ring and the card read the same need', () {
      expect(score.needMin, 525);
      expect(lastNightNeedMin(d), score.needMin);
      expect(pressingRings(d), contains(HomeRingKind.sleep));
    });

    testWidgets('card says 1h 37m under 8h 45m, the ring says Need 8h 45m',
        (t) async {
      t.view.physicalSize = const Size(390 * 3, 1200 * 3);
      t.view.devicePixelRatio = 3;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(
        theme: buildTheme(Brightness.light),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: SingleChildScrollView(child: RingTrio(d: d))),
      ));
      await t.pumpAndSettle();
      expect(find.textContaining('1h 37m under your 8h 45m need'),
          findsOneWidget);
      expect(find.textContaining('8h 35m'), findsNothing,
          reason: 'tonight\'s need has no place on last night\'s card');
    });
  });

  group('Bug 2: Recovery "Last night\'s sleep" uses last night\'s need', () {
    test('lastNightNeedFor is the book\'s need for the night', () async {
      final repo = _Repo();
      expect(lastNightNeedFor(await repo.getToday(), _book()), _lastNightNeed);
    });

    test('ReadinessData.load carries it, and the % matches Hours vs need',
        () async {
      final d = await ReadinessData.load(_Repo());
      expect(d.needMin, _lastNightNeed);
      final pct = sleepRingModel(durationMin: 427, needMin: d.needMin).pct;
      // The Sleep tab's "Hours vs need" for the same night.
      final hours = _book()
          .scoreFor(_today, asleepMin: 427)!
          .part(SleepScorePartKind.hours)
          .value;
      expect(pct, 81);
      expect(pct, hours);
    });
  });

  group('Bug 3: Trends "Latest" sleep score is Today\'s', () {
    test('the newest night is scored from the night, not the series',
        () async {
      final repo = _Repo();
      final trends = await TrendsData.load(repo);
      final home = await HomeData.load(repo);
      expect(home.sleepScore, isNotNull);
      // The fixture is only a test if the series alone would disagree.
      final fromSeries = (await SleepScoreBook.load(repo)).scoreFor(_today)!;
      expect(fromSeries.score, isNot(home.sleepScore!.score));
      expect(trends.sleepScoreStored.last, home.sleepScore!.score.toDouble());
      // The older night still comes from the stored series.
      expect(trends.sleepScoreStored.length, 2);
    });

    testWidgets('coming back to the Trends tab re-reads', (t) async {
      final repo = _Repo();
      final app = AppState.forTesting();
      addTearDown(app.dispose);
      app.repo = repo;
      final tab = ValueNotifier(ShellDomain.health);
      addTearDown(tab.dispose);
      await t.pumpWidget(MaterialApp(
        theme: buildTheme(Brightness.light),
        home: ChangeNotifierProvider<AppState>.value(
          value: app,
          child: Scaffold(body: TrendsScreen(selection: tab)),
        ),
      ));
      Future<void> settle() async {
        await t.runAsync(() => Future<void>.delayed(
            const Duration(milliseconds: 50)));
        await t.pump();
      }

      await settle();
      final first = repo.recoveryReads;
      expect(first, 1);

      tab.value = ShellDomain.today; // leave: nothing to read
      await settle();
      expect(repo.recoveryReads, first);

      tab.value = ShellDomain.health; // come back: read again
      await settle();
      expect(repo.recoveryReads, first + 1);
    });
  });
}
