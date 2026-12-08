// First-fortnight EARLY ESTIMATES (lib/compute/early_estimates.dart): the
// maths at night 0, night 1 and night 7, the z cap on near-identical nights,
// the hand-over to the real score, and that nothing is ever stored.

import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_analytics/onehz.dart' as ana;
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:openstrap_edge/compute/derivation_engine.dart'
    show DerivationEngine, kAlgoVersion;
import 'package:openstrap_edge/compute/early_estimates.dart';
import 'package:openstrap_edge/compute/hr_max.dart' show estimatedMaxHr;
import 'package:openstrap_edge/data/db.dart';
import 'package:openstrap_edge/data/day_label.dart';
import 'package:openstrap_edge/data/local_repository_impl.dart';
import 'package:openstrap_edge/l10n/app_localizations.dart';
import 'package:openstrap_edge/models/metric.dart';
import 'package:openstrap_edge/state/app_state.dart';
import 'package:openstrap_edge/ui2/activity/day_strain.dart';
import 'package:openstrap_edge/ui2/screens/home_screen.dart';
import 'package:openstrap_edge/ui2/ui2.dart' show buildTheme;

double _logistic(double z) => 100 / (1 + math.exp(-z));

void main() {
  group('early recovery', () {
    test('night 0: no nights of her own, scored against typical values only',
        () {
      // A woman of 28 whose night matches the typical values exactly scores
      // the middle of the scale.
      final typical = earlyRecovery(
        lnRmssd: typicalLnRmssd(28),
        rhr: typicalSleepRhr('f'),
        resp: typicalSleepResp('f'),
        age: 28,
        sex: 'f',
      )!;
      expect(typical.z, closeTo(0, 1e-9));
      expect(typical.score, closeTo(50, 1e-9));

      // A night 6 bpm under the typical resting rate is a better night.
      final better = earlyRecovery(
        lnRmssd: typicalLnRmssd(28),
        rhr: typicalSleepRhr('f') - 6,
        resp: typicalSleepResp('f'),
        age: 28,
        sex: 'f',
      )!;
      // RHR z = +2 (6 / 3 bpm), carrying half the 0.70 autonomic weight,
      // renormalised over 0.90: 0.35 × 2 / 0.9.
      expect(better.z, closeTo(0.35 * 2 / 0.9, 1e-9));
      expect(better.score, closeTo(_logistic(0.35 * 2 / 0.9), 1e-9));
    });

    test('night 1: the sample night against one night of her own', () {
      // Resting HR 58, ln HRV 4.12, breathing 16.0 against one earlier night
      // of 63.8 / 3.95 / 16.3, woman aged 28.
      final r = earlyRecovery(
        lnRmssd: 4.12,
        rhr: 58,
        resp: 16.0,
        lnRmssdHistory: const [3.95],
        rhrHistory: const [63.8],
        respHistory: const [16.3],
        age: 28,
        sex: 'f',
      )!;
      // usual = (2 × typical + her one night) / 3, per input.
      final lnUsual = (2 * math.log(62) + 3.95) / 3;
      final rhrUsual = (2 * 58 + 63.8) / 3;
      final respUsual = (2 * 15.0 + 16.3) / 3;
      final zHrv = (4.12 - lnUsual) / 0.20;
      final zRhr = -(58 - rhrUsual) / 3.0;
      final zResp = -(16.0 - respUsual) / 0.6;
      final z = (0.35 * zHrv + 0.35 * zRhr + 0.20 * zResp) / 0.90;
      expect(r.z, closeTo(z, 1e-9));
      expect(r.score, closeTo(_logistic(z), 1e-9));
      expect(r.score, closeTo(53.5, 0.1));
      // ignore: avoid_print
      print('sample night early recovery: ${r.score.toStringAsFixed(2)} '
          '(z ${r.z.toStringAsFixed(3)}; HRV ${zHrv.toStringAsFixed(3)}, '
          'RHR ${zRhr.toStringAsFixed(3)}, breathing ${zResp.toStringAsFixed(3)})');
    });

    test('night 7: six nights of her own outweigh the typical value 6 to 2',
        () {
      final rhrHist = [61.0, 60.0, 62.0, 61.0, 60.0, 62.0]; // mean 61
      final lnHist = [3.9, 4.0, 3.95, 3.9, 4.0, 3.95]; // mean 3.95
      final respHist = [16.0, 16.2, 15.8, 16.0, 16.2, 15.8]; // mean 16
      final r = earlyRecovery(
        lnRmssd: 3.95,
        rhr: 61,
        resp: 16,
        lnRmssdHistory: lnHist,
        rhrHistory: rhrHist,
        respHistory: respHist,
        age: 28,
        sex: 'f',
      )!;
      expect(blendedUsual(58, rhrHist), closeTo((2 * 58 + 6 * 61) / 8, 1e-9));
      // A night at her own average reads only slightly off the middle: the
      // typical values still pull the usual 25 % of the way.
      expect(r.score, inInclusiveRange(40, 60));
    });

    test('a night with no reading does not count towards that average', () {
      // Two nights of HRV but only one of breathing: the missing breathing
      // night is not in the history at all, and is not filled in.
      expect(blendedUsual(15, const [17]), closeTo((30 + 17) / 3, 1e-9));
      expect(blendedUsual(15, const [17, double.nan]),
          closeTo((30 + 17) / 3, 1e-9));
    });

    test('two near-identical earlier nights cannot produce a silly z', () {
      // Her own two nights are 4.00 and 4.01 ln RMSSD. Scaled by her own
      // spread, tonight's 4.60 would be z ≈ 84 — exactly the "maximal
      // recovery out of nothing" the real score's 14-night gate exists for.
      const hist = [4.00, 4.01];
      final ownSd = math.sqrt(
          hist.map((x) => math.pow(x - 4.005, 2)).reduce((a, b) => a + b));
      expect((4.60 - 4.005) / ownSd, greaterThan(50));
      // Two exactly identical nights have no spread at all: the engine's
      // robust z refuses outright.
      expect(ana.robustZ(4.60, const [4.0, 4.0]), isNull);

      final r = earlyRecovery(
        lnRmssd: 4.60,
        rhr: 40, // 18 bpm under two identical nights of 58
        resp: 12, // far under two identical nights of 16
        lnRmssdHistory: hist,
        rhrHistory: const [58, 58],
        respHistory: const [16, 16],
        age: 28,
        sex: 'f',
      )!;
      for (final c in r.contributions.values) {
        // Each contribution is weight × z / 0.9 with z capped at 2.5.
        expect(c.abs(), lessThanOrEqualTo(0.35 * kEarlyZCap / 0.9 + 1e-9));
      }
      expect(r.z, closeTo(kEarlyZCap, 1e-9));
      expect(r.score, lessThanOrEqualTo(kEarlyScoreMax));
      expect(r.score, _logistic(kEarlyZCap) > 95 ? 95 : _logistic(kEarlyZCap));
    });

    test('one input is not a composite; no age, no typical HRV', () {
      expect(
          earlyRecovery(
              lnRmssd: null, rhr: 58, resp: null, age: 28, sex: 'f'),
          isNull);
      expect(
          earlyRecovery(lnRmssd: 4.1, rhr: 58, resp: 16, age: null, sex: 'f'),
          isNull);
    });
  });

  group('early strain', () {
    final day = [for (var i = 0; i < 600; i++) i < 60 ? 140.0 : 75.0];

    test('day one prices waking minutes at the population quiet level', () {
      expect(earlyQuietLevel(const []), ana.quietWakingHrr);
      final s = earlyStrain(
          wakeHrPerMin: day, restingHr: 55, maxHr: 190, sex: 'f')!;
      final real = ana.strainScoreFromSeries(day,
          restingHr: 55,
          maxHr: 190,
          quietHrr: ana.quietWakingHrr,
          sex: ana.Sex.female,
          quietSettled: false);
      expect(s, real.value);
      expect(s, inInclusiveRange(0, 21));
    });

    test('later days use the median of the earlier days she has', () {
      expect(earlyQuietLevel(const [0.25, 0.30]), closeTo(0.275, 1e-9));
      // A level above 0.40 HRR is not quiet waking and is left out.
      expect(earlyQuietLevel(const [0.25, 0.9]), 0.25);
    });

    test('missing resting HR, max HR or sex keeps today\'s behaviour', () {
      expect(
          earlyStrain(wakeHrPerMin: day, restingHr: null, maxHr: 190, sex: 'f'),
          isNull);
      expect(
          earlyStrain(wakeHrPerMin: day, restingHr: 55, maxHr: null, sex: 'f'),
          isNull);
      expect(earlyStrain(wakeHrPerMin: const [], restingHr: 55, maxHr: 190,
          sex: 'f'), isNull);
    });

    test('never below a logged workout, by the real strain\'s own floor', () {
      final raw = earlyStrain(
          wakeHrPerMin: day, restingHr: 55, maxHr: 190, sex: 'f')!;
      expect(raw, lessThan(12.5));
      final sessions = [
        {'status': 'done', 'private': 0, 'strain': 12.5},
        // Neither a private nor an unfinished workout lifts the day.
        {'status': 'done', 'private': 1, 'strain': 17.0},
        {'status': 'live', 'private': 0, 'strain': 18.0},
      ];
      final floored = earlyStrain(
          wakeHrPerMin: day,
          restingHr: 55,
          maxHr: 190,
          sex: 'f',
          sessions: sessions);
      expect(floored, 12.5);
      expect(floored, DerivationEngine.strainFlooredAtSessions(raw, sessions));
      // A workout lighter than the day changes nothing.
      expect(
          earlyStrain(
              wakeHrPerMin: day,
              restingHr: 55,
              maxHr: 190,
              sex: 'f',
              sessions: const [
                {'status': 'done', 'private': 0, 'strain': 0.5},
              ]),
          raw);
      // No estimate stays no estimate: the floor never invents one.
      expect(
          earlyStrain(
              wakeHrPerMin: const [],
              restingHr: 55,
              maxHr: 190,
              sex: 'f',
              sessions: sessions),
          isNull);
    });

    test('sleep minutes are not waking minutes', () {
      final curve = [
        for (var m = 0; m < 10; m++) {'t': 1000 + m * 60, 'v': 60 + m},
      ];
      final wake = wakeMinutesFromCurve(
          curve, [(startSec: 1000, endSec: 1000 + 5 * 60)]);
      expect(wake, [65.0, 66.0, 67.0, 68.0, 69.0]);
    });
  });

  group('Today rings', () {
    Future<void> pump(WidgetTester t, HomeData d) => t.pumpWidget(MaterialApp(
          theme: buildTheme(Brightness.light),
          home: Scaffold(body: SingleChildScrollView(child: RingTrio(d: d))),
        ));

    testWidgets('night 3: muted early numbers with the label', (t) async {
      await pump(
          t,
          const HomeData(
            readiness: Metric(note: 'need_baseline:have=2,need=14'),
            readinessEarly: EarlyFigure(54, step: 3, need: 14),
            strain: Metric(note: 'need_baseline:have=1,need=3'),
            strainEarly: EarlyFigure(8.7, step: 2, need: 3),
          ));
      expect(find.textContaining('Early estimate'), findsWidgets);
      expect(find.textContaining('Learning your usual'), findsNothing);
      expect(find.text('54%'), findsOneWidget);
      expect(find.text('8.7'), findsOneWidget);
    });

    testWidgets('handover night: the real score replaces the early one',
        (t) async {
      await pump(
          t,
          const HomeData(
            readiness: Metric(value: 61, confidence: .8, tier: MetricTier.high),
            readinessEarly: EarlyFigure(54, step: 14, need: 14),
            strain: Metric(value: 9.1, confidence: .6),
            strainEarly: EarlyFigure(8.7, step: 3, need: 3),
          ));
      expect(find.text('61%'), findsOneWidget);
      expect(find.text('54%'), findsNothing);
      expect(find.textContaining('Early estimate'), findsNothing);
    });
  });

  group('Strain detail', () {
    Future<void> pump(WidgetTester t, DayStrainData d) async {
      t.view.physicalSize = const Size(390 * 3, 4000 * 3);
      t.view.devicePixelRatio = 3;
      addTearDown(t.view.reset);
      final app = AppState.forTesting();
      addTearDown(app.dispose);
      await t.pumpWidget(ChangeNotifierProvider<AppState>.value(
        value: app,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: buildTheme(Brightness.dark),
          home: DayStrainDetail(data: d),
        ),
      ));
      await t.pumpAndSettle();
    }

    testWidgets('an early estimate stands alone: no "No strain trace" card',
        (t) async {
      await pump(
          t,
          DayStrainData(
            day: DateTime(2026, 5, 20),
            early: const EarlyFigure(8.7, step: 2, need: 3),
            note: 'need_baseline:have=1,need=3',
            peakHr: 152,
            wornMin: 743,
            coveragePct: 74,
          ));
      expect(find.text('8.7'), findsOneWidget);
      expect(find.textContaining('Early estimate'), findsWidgets);
      expect(find.text('No strain trace for this day'), findsNothing);
    });

    testWidgets('with no early estimate the missing card still explains',
        (t) async {
      await pump(
          t,
          DayStrainData(
            day: DateTime(2026, 5, 20),
            note: 'need_baseline:have=1,need=3',
            peakHr: 152,
            wornMin: 743,
            coveragePct: 74,
          ));
      expect(find.text('No strain trace for this day'), findsOneWidget);
      expect(find.textContaining('Early estimate'), findsNothing);
    });
  });

  group('repository: computed on read, never stored', () {
    setUpAll(() async {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      LocalDb.dbName = 'openstrap_early_estimates_test.db';
      final dir = await databaseFactory.getDatabasesPath();
      await databaseFactory.deleteDatabase(p.join(dir, LocalDb.dbName));
    });
    tearDownAll(() async {
      await LocalDb.close();
      final dir = await databaseFactory.getDatabasesPath();
      await databaseFactory.deleteDatabase(p.join(dir, LocalDb.dbName));
    });

    final repo = LocalRepositoryImpl(
        getProfileMap: () => {'age': 28, 'sex': 'f'});
    final today = todayLabel();
    final midnight = DateTime.parse(today).millisecondsSinceEpoch ~/ 1000;
    // Asleep 00:00-07:00, then 60 minutes at 140 bpm and 9 hours at 75.
    final curve = [
      for (var m = 0; m < 420 + 600; m++)
        {'t': midnight + m * 60, 'v': m < 420 ? 52 : (m < 480 ? 140 : 75)},
    ];
    Map<String, dynamic> bundle({double? strain, String? note}) => {
          'date': today,
          'device_family': 'gen4',
          'scalars': {'strain': strain, 'rhr': 55.0, 'rhr_nocturnal': 55.0},
          'series': {'hr_curve': curve},
          if (note != null) 'absent_notes': {'strain': note},
        };
    final window = jsonEncode({
      'onset_ms': midnight * 1000,
      'offset_ms': (midnight + 420 * 60) * 1000,
    });

    // ── recovery through getToday ───────────────────────────────────────
    final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final wakeSec = nowSec - 3 * 3600;
    Map<String, dynamic> night({double? readiness, required int edgeSec}) => {
          'date': today,
          'data_edge_sec': edgeSec,
          'sleep': {
            'window': {
              'value': {
                'onset_ms': (wakeSec - 8 * 3600) * 1000,
                'offset_ms': wakeSec * 1000,
              },
            },
            'accounting': {
              'value': {'tst_sec': 7 * 3600},
            },
          },
          'clinical': {
            'readiness_composite': {
              'value': null,
              if (readiness == null)
                'note': ana.needBaselineNote(have: 1, need: 14),
            },
          },
          'scalars': {
            'readiness': readiness,
            'ln_rmssd': 4.12,
            'rhr': 58.0,
            'rhr_nocturnal': 58.0,
            'resp_rate': 16.0,
          },
        };
    final yesterday =
        dayLabelOf(DateTime.parse(today).subtract(const Duration(days: 1)));

    Future<void> putNight(Map<String, dynamic> b) async {
      await LocalDb.putDayResult(
        dayId: today,
        algoVersion: kAlgoVersion,
        payloadJson: jsonEncode(b),
        windowJson: '{}',
        finalized: true,
      );
      await LocalDb.refreshComputeFreshness();
    }

    test('night 1 (settled): early recovery from the sample night', () async {
      // One earlier night of her own: 63.8 / 3.95 / 16.3.
      await LocalDb.putMetricSeriesValue(yesterday, 'rhr', 63.8);
      await LocalDb.putMetricSeriesValue(yesterday, 'ln_rmssd', 3.95);
      await LocalDb.putMetricSeriesValue(yesterday, 'resp_rate', 16.3);
      await putNight(night(edgeSec: nowSec - 60));
      final t = await repo.getToday();
      final daily = t['daily'] as Map;
      expect((daily['readiness'] as Map)['value'], '—');
      final early = EarlyFigure.fromJson(daily['readiness_early'])!;
      expect(early.value, closeTo(53.54, 0.01));
      expect(early.step, 2);
      expect(early.need, 14);
      // Nothing written back.
      expect(await LocalDb.trailingSeriesValues('readiness', 10), isEmpty);
      expect(await LocalDb.trailingSeriesValues('readiness_z', 10), isEmpty);
    });

    test('a night still coming in gets no early recovery', () async {
      // The band's data stops a minute after waking: not settled.
      await putNight(night(edgeSec: wakeSec + 60));
      final t = await repo.getToday();
      expect((t['daily'] as Map)['readiness_early'], isNull);
    });

    test('handover night: a real readiness means no early value', () async {
      await putNight(night(readiness: 63, edgeSec: nowSec - 60));
      final t = await repo.getToday();
      final daily = t['daily'] as Map;
      expect((daily['readiness'] as Map)['value'], 63);
      expect(daily['readiness_early'], isNull);
    });

    test('day 1: strain absent for a baseline reason gets an early value',
        () async {
      await LocalDb.putDayResult(
        dayId: today,
        algoVersion: kAlgoVersion,
        payloadJson:
            jsonEncode(bundle(note: ana.needBaselineNote(have: 0, need: 3))),
        windowJson: window,
        finalized: true,
      );
      final before = (await LocalDb.dayResult(today))!['payload_json'];
      final s = await repo.getDayStrain(today);
      final early = EarlyFigure.fromJson(s['strain_early'])!;
      expect(s['strain'], isNull);
      expect(early.step, 1);
      expect(early.need, 3);
      // The same number the maths gives over the waking minutes alone.
      expect(
          early.value,
          earlyStrain(
            wakeHrPerMin: [
              for (var m = 420; m < 1020; m++) m < 480 ? 140.0 : 75.0
            ],
            restingHr: 55,
            maxHr: estimatedMaxHr(28, 'gen4'),
            sex: 'f',
          ));
      // Nothing written: the stored row is byte-for-byte what it was, and no
      // strain or readiness series row exists.
      expect((await LocalDb.dayResult(today))!['payload_json'], before);
      expect(await LocalDb.trailingSeriesValues('strain', 10), isEmpty);
      expect(await LocalDb.trailingSeriesValues('readiness', 10), isEmpty);
    });

    test('any other reason for a blank keeps today\'s behaviour', () async {
      await LocalDb.putDayResult(
        dayId: today,
        algoVersion: kAlgoVersion,
        payloadJson: jsonEncode(bundle(note: 'need_input:name=sex')),
        windowJson: window,
        finalized: true,
      );
      expect((await repo.getDayStrain(today))['strain_early'], isNull);
    });

    test('handover day: a real strain means no early value', () async {
      await LocalDb.putDayResult(
        dayId: today,
        algoVersion: kAlgoVersion,
        payloadJson: jsonEncode(bundle(strain: 9.4)),
        windowJson: window,
        finalized: true,
      );
      final s = await repo.getDayStrain(today);
      expect(s['strain'], 9.4);
      expect(s['strain_early'], isNull);
    });

    test('a logged workout floors the early strain, as it does the real one',
        () async {
      await LocalDb.putDayResult(
        dayId: today,
        algoVersion: kAlgoVersion,
        payloadJson:
            jsonEncode(bundle(note: ana.needBaselineNote(have: 0, need: 3))),
        windowJson: window,
        finalized: true,
      );
      final unfloored =
          EarlyFigure.fromJson((await repo.getDayStrain(today))['strain_early'])!
              .value;
      expect(unfloored, lessThan(13.2));
      final start = midnight + 9 * 3600;
      await LocalDb.putSession({
        'id': 'early-floor-run',
        'start_ts': start,
        'end_ts': start + 3600,
        'type': 'running',
        'status': 'done',
        'strain': 13.2,
        'created_at': start,
      });
      addTearDown(() async => (await LocalDb.instance)
          .delete('sessions', where: 'id = ?', whereArgs: ['early-floor-run']));
      final early =
          EarlyFigure.fromJson((await repo.getDayStrain(today))['strain_early'])!;
      expect(early.value, 13.2);
      expect(early.step, 1);
      // Nothing stored for it.
      expect(await LocalDb.trailingSeriesValues('strain', 10), isEmpty);
    });

    group('past days in the Home day switcher', () {
      final dayMid = DateTime.parse(yesterday).millisecondsSinceEpoch ~/ 1000;
      Map<String, dynamic> pastDay({double? readiness, double? strain}) => {
            'date': yesterday,
            'device_family': 'gen4',
            'sleep': {
              'window': {
                'value': {
                  'onset_ms': dayMid * 1000,
                  'offset_ms': (dayMid + 420 * 60) * 1000,
                },
              },
            },
            'clinical': {
              'readiness_composite': {
                'value': readiness,
                if (readiness == null)
                  'note': ana.needBaselineNote(have: 0, need: 14),
              },
            },
            'scalars': {
              'readiness': readiness,
              'strain': strain,
              'ln_rmssd': 4.12,
              'rhr': 58.0,
              'rhr_nocturnal': 58.0,
              'resp_rate': 16.0,
            },
            'series': {
              'hr_curve': [
                for (var m = 0; m < 420 + 600; m++)
                  {
                    't': dayMid + m * 60,
                    'v': m < 420 ? 52 : (m < 480 ? 140 : 75),
                  },
              ],
            },
            if (strain == null)
              'absent_notes': {
                'strain': ana.needBaselineNote(have: 0, need: 3),
              },
          };
      Future<void> putPast(Map<String, dynamic> b) async {
        await LocalDb.putDayResult(
          dayId: yesterday,
          algoVersion: kAlgoVersion,
          payloadJson: jsonEncode(b),
          windowJson: jsonEncode({
            'onset_ms': dayMid * 1000,
            'offset_ms': (dayMid + 420 * 60) * 1000,
          }),
          finalized: true,
        );
        await LocalDb.refreshComputeFreshness();
      }

      test('a past day with need_baseline gets both early figures', () async {
        await putPast(pastDay());
        final before = (await LocalDb.dayResult(yesterday))!['payload_json'];
        final o = await repo.getDayOverview(yesterday);
        expect(o['readiness'], isNull);
        final rec = EarlyFigure.fromJson(o['readiness_early'])!;
        // Her first night: the typical values alone, nothing before it.
        expect(
            rec.value,
            earlyRecovery(
                    lnRmssd: 4.12, rhr: 58, resp: 16, age: 28, sex: 'f')!
                .score);
        expect(rec.step, 1);
        expect(rec.need, 14);
        final s = await repo.getDayStrain(yesterday);
        expect(s['strain'], isNull);
        final st = EarlyFigure.fromJson(s['strain_early'])!;
        expect(st.step, 1);
        expect(st.need, 3);
        expect(st.value, greaterThan(0));
        // Read, not written.
        expect((await LocalDb.dayResult(yesterday))!['payload_json'], before);
      });

      testWidgets('the switcher\'s rings show them, not "Learning your usual"',
          (t) async {
        await t.runAsync(() => putPast(pastDay()));
        final d = (await t.runAsync(() => HomeData.loadForDay(repo, yesterday)))!;
        expect(d.readinessEarly, isNotNull);
        expect(d.strainEarly, isNotNull);
        await t.pumpWidget(MaterialApp(
          theme: buildTheme(Brightness.light),
          home: Scaffold(body: SingleChildScrollView(child: RingTrio(d: d))),
        ));
        expect(find.textContaining('Early estimate'), findsWidgets);
        expect(find.textContaining('Learning your usual'), findsNothing);
      });

      test('a real score on a past day means no early value', () async {
        await putPast(pastDay(readiness: 66, strain: 10.2));
        final o = await repo.getDayOverview(yesterday);
        expect(o['readiness'], 66);
        expect(o['readiness_early'], isNull);
        final s = await repo.getDayStrain(yesterday);
        expect(s['strain'], 10.2);
        expect(s['strain_early'], isNull);
      });

      test('a past day blank for another reason keeps its own state',
          () async {
        final b = pastDay();
        (b['clinical'] as Map)['readiness_composite'] = {
          'value': null,
          'note': 'need_input:name=scored_night',
        };
        b['absent_notes'] = {'strain': 'need_input:name=sex'};
        await putPast(b);
        expect((await repo.getDayOverview(yesterday))['readiness_early'],
            isNull);
        expect((await repo.getDayStrain(yesterday))['strain_early'], isNull);
      });
    });
  });
}
