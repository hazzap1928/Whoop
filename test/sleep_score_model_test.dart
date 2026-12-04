import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/compute/onehz_pipeline.dart' show stressScoreFromSi;
import 'package:openstrap_edge/ui2/sleep_score_book.dart';
import 'package:openstrap_edge/ui2/sleep_score_model.dart';

void main() {
  group('sleepScore', () {
    test('a long night never goes above 100', () {
      final s = sleepScore(
          asleepMin: 558, // 9h 18m against 8h 45m: 106 % of need
          needMin: 525,
          efficiencyPct: 99,
          consistency: 95,
          stressSi: 20,
          nightNumber: 30)!;
      expect(s.score, 100);
      expect(s.estimate, isFalse);
      expect(s.part(SleepScorePartKind.hours).value, 100);
      expect(s.diffMin, 33);
    });

    test('first fortnight is an estimate and stops at 99', () {
      final s = sleepScore(
          asleepMin: 600,
          needMin: 480,
          efficiencyPct: 99,
          consistency: 95,
          stressSi: 20,
          nightNumber: 14)!;
      expect(s.estimate, isTrue);
      expect(s.score, 99);
      final s15 = sleepScore(
          asleepMin: 600,
          needMin: 480,
          efficiencyPct: 99,
          consistency: 95,
          stressSi: 20,
          nightNumber: 15)!;
      expect(s15.estimate, isFalse);
      expect(s15.score, 100);
    });

    test('no learned need: standard 8 h starting need, estimate, cap 99', () {
      final s = sleepScore(
          asleepMin: 540,
          efficiencyPct: 99,
          consistency: 95,
          stressSi: 20,
          nightNumber: 40)!;
      expect(s.needIsDefault, isTrue);
      expect(s.needMin, kSleepScoreStartingNeedMin);
      expect(s.needMin, 480);
      expect(s.estimate, isTrue);
      expect(s.score, 99);
    });

    test('a missing part drops out and the rest are re-weighted', () {
      // Hours 100 %, efficiency 100, no consistency, stress 100: all present
      // parts full, so the score is full however the weights are shared.
      final s = sleepScore(
          asleepMin: 500, needMin: 480, efficiencyPct: 96, stressSi: 30,
          nightNumber: 20)!;
      expect(s.part(SleepScorePartKind.consistency).value, isNull);
      expect(s.score, 100);
      // Only hours: the score is hours vs need alone.
      final h = sleepScore(asleepMin: 360, needMin: 480, nightNumber: 20)!;
      expect(h.score, 75);
    });

    test('weights: 55 / 20 / 15 / 10', () {
      // Hours 60 %, everything else 0.
      final s = sleepScore(
          asleepMin: 288,
          needMin: 480,
          efficiencyPct: 60,
          consistency: 50,
          stressSi: 600,
          nightNumber: 30)!;
      expect(s.score, 33);
      // Hours 0-ish aside, a perfect efficiency adds exactly 20 points.
      final e = sleepScore(
          asleepMin: 288,
          needMin: 480,
          efficiencyPct: 95,
          consistency: 50,
          stressSi: 600,
          nightNumber: 30)!;
      expect(e.score - s.score, 20);
    });

    test('efficiency: 70 % → 0, 95 % → 100', () {
      expect(efficiencyPart(70), 0);
      expect(efficiencyPart(95), 1);
      expect(efficiencyPart(82.5), closeTo(.5, 1e-9));
      expect(efficiencyPart(99), 1);
    });

    test('consistency: 60 → 0, 90 → 100', () {
      expect(consistencyPart(60), 0);
      expect(consistencyPart(90), 1);
      expect(consistencyPart(75), closeTo(.5, 1e-9));
    });

    test('stress: under 150 full, 0 at 500', () {
      expect(stressPart(149), 1);
      expect(stressPart(325), closeTo(.5, 1e-9));
      expect(stressPart(500), 0);
      expect(stressPart(900), 0);
    });

    test('levels: Low under 70, Fair 70-89, Good 90+', () {
      expect(sleepScoreLevelOf(69), SleepScoreLevel.low);
      expect(sleepScoreLevelOf(70), SleepScoreLevel.fair);
      expect(sleepScoreLevelOf(89), SleepScoreLevel.fair);
      expect(sleepScoreLevelOf(90), SleepScoreLevel.good);
    });

    test('no night, no score', () {
      expect(sleepScore(asleepMin: 0, needMin: 480, nightNumber: 1), isNull);
    });
  });

  group('SleepScoreBook', () {
    test('the need going into the night wins, then that day, then live', () {
      const book = SleepScoreBook(
        asleep: {'2026-12-03': 558, '2026-12-04': 427},
        need: {'2026-12-03': 525, '2026-12-04': 513},
        liveNeedMin: 500,
        today: '2026-12-05',
      );
      expect(book.needFor('2026-12-04'), 525); // saved the day before
      expect(book.needFor('2026-12-03'), 525); // nothing before: its own day
      expect(book.needFor('2026-12-05'), 513); // today: yesterday's saved need
      expect(book.needFor('2026-12-01'), isNull); // past, none saved
      const fresh = SleepScoreBook(liveNeedMin: 500, today: '2026-12-05');
      expect(fresh.needFor('2026-12-05'), 500); // today only: the live need
    });

    test('night number counts stored nights before, plus one', () {
      const book = SleepScoreBook(
        asleep: {'2026-12-01': 400, '2026-12-03': 500, '2026-12-04': 420},
        today: '2026-12-04',
      );
      expect(book.nightNumber('2026-12-01'), 1);
      expect(book.nightNumber('2026-12-04'), 3);
      expect(book.nightNumber('2026-12-05'), 4);
    });

    test('stress index round-trips through the stored score', () {
      for (final si in [10.0, 21.0, 150.0, 300.0, 500.0]) {
        expect(stressSiFromScore(stressScoreFromSi(si)), closeTo(si, 1e-6));
      }
      expect(stressSiFromScore(null), isNull);
    });

    test('regularity pairs are read out of the rollup envelope', () {
      final m = SleepScoreBook.consistencyOf({
        'regularity': {
          'value': {
            'sri': 79.5,
            'pairs': [
              {'date': '2026-12-04', 'sri': 67.9},
              {'date': 'bad'},
            ],
          },
        },
      });
      expect(m, {'2026-12-04': 67.9});
      expect(
          SleepScoreBook.liveNeedOf({
            'sleep_coach': {
              'need': {
                'value': {'need_sec': 30780},
              },
            },
          }),
          513);
    });

    test('4 Dec on Harry\'s phone: 7h 07m against 8h 45m', () {
      const book = SleepScoreBook(
        asleep: {'2026-12-03': 558, '2026-12-04': 427},
        efficiency: {'2026-12-04': 85.8},
        consistency: {'2026-12-04': 67.9},
        stress: {'2026-12-04': 31.5},
        need: {'2026-12-03': 525, '2026-12-04': 513},
        today: '2026-12-04',
      );
      final s = book.scoreFor('2026-12-04')!;
      expect(s.needMin, 525);
      expect(s.part(SleepScorePartKind.hours).value, 81);
      expect(s.part(SleepScorePartKind.efficiency).value, 63);
      expect(s.part(SleepScorePartKind.consistency).value, 26);
      expect(s.part(SleepScorePartKind.stress).value, 100);
      expect(s.score, 71);
    });
  });
}
