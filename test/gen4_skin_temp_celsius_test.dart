// WHOOP 4 nightly skin temperature in °C, from the record's byte 72 (tenths
// of a degree), and what the screens say about it.
//
//   - a clean night near 34 °C is accepted and reads "34.x °C"
//   - a night with two hours off the wrist is refused
//   - a night outside 25-42 °C is not measured
//   - the difference from her usual appears from 3 prior nights, as an early
//     estimate until 14, against the median of the prior nights
//   - a night stored before the cutover (kAlgoVersion 145) is never served
//     and never enters the baseline or the night count
//   - WHOOP 5 (hundredths of a degree) still reads correctly

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/compute/derivation_engine.dart';
import 'package:openstrap_edge/compute/onehz_pipeline.dart';
import 'package:openstrap_edge/data/day_label.dart';
import 'package:openstrap_edge/data/db.dart';
import 'package:openstrap_edge/data/local_repository_impl.dart';
import 'package:openstrap_edge/state/units_controller.dart';
import 'package:openstrap_edge/ui2/skin_temp_text.dart';
import 'package:openstrap_edge/ui2/trend.dart' show Side;
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _hour = 3600;

/// A day derived from [temps] (one sleeping skin-temperature sample a second,
/// in the device's own counts) with [history] as the prior nights' means.
Map<String, dynamic> _derive(
  List<int> temps, {
  List<double> history = const [],
  String family = 'gen4',
  String date = '2026-06-01',
}) {
  const t0 = 1780000000;
  const n = 6 * _hour;
  return deriveDayBundle(
    DayBundleInput(
      date: date,
      dayTsSec: [for (var i = 0; i < n; i++) t0 + i],
      dayHr: List<int>.filled(n, 60),
      sleepTsSec: const [],
      sleepHr: const [],
      sleepRrTsMs: const [],
      sleepRrMs: const [],
      sleepSkinTemp: temps,
      sleepJson: const {},
      hypnoStages: const [],
      sleepOnsetSec: 0,
      sleepOffsetSec: 0,
      profile: const {},
      skinTempAdcHistory: history,
      deviceFamily: family,
    ).toJson(),
  );
}

Map<String, dynamic> _scalars(Map<String, dynamic> bundle) =>
    (bundle['scalars'] as Map).cast<String, dynamic>();

/// A settled 7 h night whose mean is [counts] (it alternates one count either
/// side on odd tenths so a mean like 341.0 is exact).
List<int> _night(int counts) => List<int>.filled(7 * _hour, counts);

/// What the read seam hands the screens for a derived night's scalars.
SkinTempNight? _served(Map<String, dynamic> s) => SkinTempNight.of({
      'temp_c': s['skin_temp_night_c'],
      'prior_n': s['skin_temp_prior_n'],
      'dev_c': s['skin_temp_dev_c'],
    });

void main() {
  // The number formatter reads the display language off the binding.
  TestWidgetsFlutterBinding.ensureInitialized();

  group('the night', () {
    test('a clean night near 34 °C is accepted and shows 34.1 °C', () {
      final s = _scalars(_derive(_night(341)));
      expect(s['skin_temp_adc'], closeTo(341, 1e-9));
      expect(s['skin_temp_night_c'], closeTo(34.1, 1e-9));
      expect(s['skin_temp_settled_frac'] as num, greaterThanOrEqualTo(0.8));
      expect(skinTempText(_served(s)!.tempC, null), '34.1 °C');
    });

    test('340 counts displays as 34.0 °C', () {
      final s = _scalars(_derive(_night(340)));
      expect(skinTempText(_served(s)!.tempC, null), '34.0 °C');
    });

    test('a night with two hours off the wrist is refused', () {
      // Five hours on the wrist at 34.1 °C, two on the bedside table at 22 °C.
      final temps = [
        ...List<int>.filled(5 * _hour, 341),
        ...List<int>.filled(2 * _hour, 220),
      ];
      final s = _scalars(_derive(temps, history: const [340, 341, 342, 340]));
      expect(s['skin_temp_settled_frac'] as num, lessThan(0.8));
      expect(s['skin_temp_adc'], isNull, reason: 'not banked for later nights');
      expect(s['skin_temp_night_c'], isNull);
      expect(s['skin_temp_dev_c'], isNull);
      expect(s['skin_temp_z'], isNull);
      expect(_served(s), isNull);
    });

    test('a night outside 25-42 °C is not measured', () {
      for (final counts in [200, 249, 421, 600]) {
        final s = _scalars(_derive(_night(counts),
            history: const [340, 341, 342, 340]));
        expect(s['skin_temp_night_c'], isNull, reason: '$counts counts');
        expect(s['skin_temp_adc'], isNull, reason: '$counts counts');
        expect(s['skin_temp_dev_c'], isNull, reason: '$counts counts');
      }
      // The edges themselves are wrist temperatures.
      expect(_scalars(_derive(_night(250)))['skin_temp_night_c'], 25.0);
      expect(_scalars(_derive(_night(420)))['skin_temp_night_c'], 42.0);
    });

    test('a night with no byte 72 at all has no temperature', () {
      final s = _scalars(_derive(List<int>.filled(7 * _hour, 0)));
      expect(s['skin_temp_adc'], isNull);
      expect(s['skin_temp_night_c'], isNull);
    });
  });

  group('the difference from her usual', () {
    test('no difference with 0 or 2 prior nights, one from 3', () {
      expect(_scalars(_derive(_night(343)))['skin_temp_dev_c'], isNull);
      expect(
          _scalars(_derive(_night(343), history: const [340, 341]))[
              'skin_temp_dev_c'],
          isNull);
      final s = _scalars(_derive(_night(343), history: const [339, 340, 342]));
      // 3 counts above the median (340) of the three prior nights.
      expect(s['skin_temp_dev_c'], closeTo(0.3, 1e-9));
      expect(s['skin_temp_prior_n'], 3);
    });

    test('usual is the median of the prior nights, not their mean', () {
      // One warm outlier among the prior nights must not move her usual.
      final s = _scalars(
          _derive(_night(343), history: const [340, 340, 340, 340, 380]));
      expect(s['skin_temp_dev_c'], closeTo(0.3, 1e-9));
    });

    test('wording with 0, 2, 3 and 14 prior nights', () {
      SkinTempNight night(List<double> history) =>
          _served(_scalars(_derive(_night(343), history: history)))!;

      final n0 = night(const []);
      expect(n0.nightsNeeded, 3);
      expect(skinTempCompareText(n0, null),
          '3 more nights to compare with your usual');

      final n2 = night(const [340, 340]);
      expect(n2.nightsNeeded, 1);
      expect(skinTempCompareText(n2, null),
          '1 more night to compare with your usual');

      final n3 = night(const [340, 340, 340]);
      expect(n3.nightsNeeded, 0);
      expect(n3.early, isTrue);
      expect(skinTempCompareText(n3, null),
          '+0.3 °C vs your usual · early estimate');

      final n13 = night(List<double>.filled(13, 340));
      expect(n13.early, isTrue);

      final n14 = night(List<double>.filled(14, 340));
      expect(n14.early, isFalse);
      expect(skinTempCompareText(n14, null), '+0.3 °C vs your usual');
    });

    test('a cooler night is signed with a real minus, and zero has no minus',
        () {
      expect(skinTempDeltaText(-0.3, null), '−0.3 °C');
      expect(skinTempDeltaText(0.0, null), '+0.0 °C');
      expect(skinTempDeltaText(-0.04, null), '+0.0 °C');
    });

    test('an imperial user reads °F, the difference without the +32', () {
      final f = UnitsController.seed(UnitSystem.imperial);
      expect(skinTempText(34.0, f), '93.2 °F');
      expect(skinTempDeltaText(0.5, f), '+0.9 °F');
    });
  });

  group('the usual range and its words', () {
    test('no range before 3 prior nights', () {
      expect(skinTempUsualRange(const [34.0, 34.1, 34.2]), isNull);
      expect(skinTempUsualRange(const [34.0, 34.1, 34.0, 34.2]), isNotNull);
    });

    test('nights that agree to a tenth still leave 0.3 °C either side', () {
      final band = skinTempUsualRange(const [34.0, 34.0, 34.0, 34.2])!;
      expect(band.lo, closeTo(33.7, 1e-9));
      expect(band.hi, closeTo(34.3, 1e-9));
      expect(band.side(34.2), Side.inside);
      expect(skinTempWords(34.2, band), 'Normal');
      expect(skinTempWords(34.5, band), 'Slightly above usual');
      expect(skinTempWords(35.4, band), 'Above usual');
      expect(skinTempWords(33.0, band), 'Below usual');
    });

    test('the range looks back 28 nights and no further', () {
      // 10 old cold nights, then 28 at 34.0, then tonight.
      final band = skinTempUsualRange([
        ...List<double>.filled(10, 30.0),
        ...List<double>.filled(28, 34.0),
        34.1,
      ])!;
      expect(band.usual, closeTo(34.0, 1e-9));
    });
  });

  group('WHOOP 5 is unchanged', () {
    test('a night in hundredths of a degree still reads +0.30 °C', () {
      final s = _scalars(_derive(
        _night(3430),
        family: 'gen5',
        history: List<double>.filled(14, 3400),
      ));
      expect(s['skin_temp_dev_c'], closeTo(0.3, 1e-9));
      // The °C night value is WHOOP 4's; WHOOP 5 rows gain no new key.
      expect(s.containsKey('skin_temp_night_c'), isFalse);
      expect(s.containsKey('skin_temp_prior_n'), isFalse);
    });

    test('and still waits for 14 prior nights', () {
      final s = _scalars(_derive(
        _night(3430),
        family: 'gen5',
        history: List<double>.filled(13, 3400),
      ));
      expect(s['skin_temp_dev_c'], isNull);
    });
  });

  group('the through-the-night line is in °C', () {
    test('legacy payloads lose it; a new one keeps it', () {
      Map<String, dynamic> payload(String family) => {
            'device_family': family,
            'scalars': {'skin_temp_adc': 3400.0, 'skin_temp_dev_c': 0.2},
            'series': {
              'skin_temp_day': [
                {'t': 1, 'v': 160.0}
              ],
              'hr_curve': [
                {'t': 1, 'v': 60}
              ],
            },
          };
      // WHOOP 5 before the cutover: counts minus the day's median ("+160").
      final old5 = withoutLegacySkinTemp(payload('gen5'), 144);
      expect((old5['series'] as Map).containsKey('skin_temp_day'), isFalse);
      expect((old5['series'] as Map).containsKey('hr_curve'), isTrue);
      // Its nightly numbers were always real degrees and stay.
      expect((old5['scalars'] as Map)['skin_temp_dev_c'], 0.2);

      final new5 = withoutLegacySkinTemp(payload('gen5'), kAlgoVersion);
      expect((new5['series'] as Map).containsKey('skin_temp_day'), isTrue);
    });
  });

  group('the cutover', () {
    test('kAlgoVersion is at the cutover', () {
      expect(kGen4TempCutover, 145);
      expect(kAlgoVersion, greaterThanOrEqualTo(kGen4TempCutover));
    });

    test('which stored days are legacy', () {
      expect(isLegacyGen4Temp(144, 'gen4'), isTrue);
      expect(isLegacyGen4Temp(144, null), isTrue, reason: 'unstamped');
      expect(isLegacyGen4Temp(145, 'gen4'), isFalse);
      expect(isLegacyGen4Temp(144, 'gen5'), isFalse);
    });

    test('the old 734.6 night is stripped from a payload', () {
      final payload = <String, dynamic>{
        'device_family': 'gen4',
        'scalars': {
          'rhr': 52.0,
          'skin_temp_adc': 734.6,
          'skin_temp_z': 1.2,
          'skin_temp_ambient_r': 0.1,
        },
        'series': {
          'skin_temp_day': [
            {'t': 1, 'v': 160.0}
          ],
        },
        'wellness': {
          'skin_temp': {'value': 1.2},
          'stress': {'value': 40},
        },
      };
      expect(stripLegacyGen4Temp(payload, 144), isTrue);
      final sc = payload['scalars'] as Map;
      expect(sc.keys, ['rhr']);
      expect((payload['series'] as Map).containsKey('skin_temp_day'), isFalse);
      expect((payload['wellness'] as Map).keys, ['stress']);
      // The same payload stored at 145 is left alone.
      final fresh = <String, dynamic>{
        'device_family': 'gen4',
        'scalars': {'skin_temp_adc': 341.0},
      };
      expect(stripLegacyGen4Temp(fresh, 145), isFalse);
      expect((fresh['scalars'] as Map)['skin_temp_adc'], 341.0);
    });

    test('only stamped nights from the cutover on are admitted', () {
      final admitted = skinTempAdmittedDates(
        ['2026-12-17', '2026-12-18', '2026-12-19', '2026-12-20'],
        const {},
        const {},
        [
          {'date': '2026-12-17', 'algo_version': 144, 'device_family': 'gen4'},
          {'date': '2026-12-18', 'algo_version': 144, 'device_family': null},
          {'date': '2026-12-19', 'algo_version': 145, 'device_family': 'gen4'},
          // 2026-12-20 has no version stamp at all.
        ],
      );
      expect(admitted, {'2026-12-19'});
    });
  });

  group('the old night in a real database', () {
    setUpAll(() {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
    });

    setUp(() async {
      await LocalDb.close();
      LocalDb.dbName = 'gen4_skin_temp_cutover.db';
      await databaseFactory.deleteDatabase(p.join(
          await databaseFactory.getDatabasesPath(), LocalDb.dbName));
    });

    tearDown(() async {
      await LocalDb.close();
    });

    /// Stores [day] as the pipeline's own bundle for [temps], under
    /// [algoVersion], with its nightly series row.
    Future<void> store(
      String day,
      int algoVersion, {
      required Map<String, dynamic> bundle,
    }) async {
      final s = _scalars(bundle);
      await LocalDb.putDayResult(
        dayId: day,
        algoVersion: algoVersion,
        payloadJson: jsonEncode(bundle),
        windowJson: jsonEncode(const {}),
        series: {
          for (final k in const [
            'skin_temp_adc',
            'skin_temp_z',
            'skin_temp_night_c',
            'skin_temp_dev_c',
          ])
            if (s[k] case final num v) k: v.toDouble(),
        },
        source: 'band',
        deviceFamily: 'gen4',
      );
    }

    /// Emma's banked night as build 1 stored it: byte 68, mean 734.6.
    Map<String, dynamic> oldBundle(String day) => {
          'date': day,
          'device_family': 'gen4',
          'scalars': {
            'rhr': 52.0,
            'skin_temp_adc': 734.6,
            'skin_temp_z': 1.2,
            'skin_temp_settled_frac': 0.93,
          },
          'series': {
            'skin_temp_day': [
              {'t': 1781000000, 'v': 160.0}
            ],
          },
          'wellness': {
            'skin_temp': {'value': 1.2, 'tier': 'RELATIVE'},
          },
        };

    Future<List<Map<String, dynamic>>> rows(String key) =>
        LocalDb.metricSeries(key);

    test('the 734.6 night is never served, counted or left in the series',
        () async {
      final day = todayLabel();
      await store(day, 144, bundle: oldBundle(day));
      // It is on disk exactly as build 1 left it ...
      expect((await rows('skin_temp_adc')).single['value'], 734.6);

      // ... and no screen sees any of it.
      final repo = LocalRepositoryImpl(getProfileMap: () => const {});
      final block =
          ((await repo.getDayHeart(day))['skin_temp'] as Map?) ?? const {};
      expect(block['value'], isNull);
      expect(block['temp_c'], isNull);
      expect(block['dev_c'], isNull);
      expect(SkinTempNight.of(block), isNull);
      // Not measured, not "need more nights": the night is over.
      expect(block['note'], needInputNote('skin_temp'));
      final sleep = await repo.getDaySleepV2(day);
      final line = (sleep['timeline'] as Map?)?['skin_temp'];
      expect(line == null || (line as List).isEmpty, isTrue,
          reason: 'no "+160" on the sleep screen');

      // It is not one of her nights.
      expect(await skinTempBaselineNights(), 0);

      // The one-time cleanup removes its series rows and nothing else.
      await LocalDb.putMetricSeriesValue(day, 'rhr', 52.0);
      final removed = await LocalDb.dropLegacyGen4SkinTempSeries(
          kGen4TempCutover, kLegacyGen4TempSeries);
      expect(removed, 2);
      expect(await rows('skin_temp_adc'), isEmpty);
      expect(await rows('skin_temp_z'), isEmpty);
      expect((await rows('rhr')).single['value'], 52.0);
      // The stored day itself is untouched.
      final kept = jsonDecode(
          (await LocalDb.dayResult(day))!['payload_json'] as String) as Map;
      expect((kept['scalars'] as Map)['skin_temp_adc'], 734.6);
    });

    test('a night stored at 145 is served in °C and counted', () async {
      final day = todayLabel();
      await store(day, kAlgoVersion,
          bundle: _derive(_night(343),
              history: const [340, 340, 340], date: day));
      final repo = LocalRepositoryImpl(getProfileMap: () => const {});
      final night =
          SkinTempNight.of((await repo.getDayHeart(day))['skin_temp'])!;
      expect(skinTempText(night.tempC, null), '34.3 °C');
      expect(skinTempCompareText(night, null),
          '+0.3 °C vs your usual · early estimate');
      expect(await skinTempBaselineNights(), 1);
      // The cleanup leaves a current night alone.
      expect(
          await LocalDb.dropLegacyGen4SkinTempSeries(
              kGen4TempCutover, kLegacyGen4TempSeries),
          0);
      expect((await rows('skin_temp_adc')).single['value'], 343.0);
    });

    test('an old night beside new ones stays out of the count', () async {
      await store('2026-12-17', 144, bundle: oldBundle('2026-12-17'));
      for (final (i, day) in ['2026-12-22', '2026-12-23'].indexed) {
        await store(day, kAlgoVersion,
            bundle: _derive(_night(340 + i), date: day));
      }
      expect(await skinTempBaselineNights(), 2);
      await LocalDb.dropLegacyGen4SkinTempSeries(
          kGen4TempCutover, kLegacyGen4TempSeries);
      expect([for (final r in await rows('skin_temp_adc')) r['value']],
          [340.0, 341.0]);
    });
  });
}
