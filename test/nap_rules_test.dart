// NAPS: one nap not fragments, no prompts at bedtime, no dead-end confirms.
//
// What was reported from two weeks of wear:
//   1. "Did you nap?" asked while lying in bed trying to fall asleep.
//   2. Confirming that suggestion refused, because the night now covered it.
//   3. One long nap with some tossing and turning logged as several short
//      ones (two real afternoons: pieces 34 and 100 minutes apart with a
//      resting heart rate between them).
//
// The rules are in lib/compute/nap_rules.dart; the retirement of suggestions
// a night covers is in ActivityStore and LocalDb.putDayResult.

import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:openstrap_edge/compute/derivation_engine.dart';
import 'package:openstrap_edge/compute/nap_rules.dart';
import 'package:openstrap_edge/compute/substrate.dart';
import 'package:openstrap_edge/data/activity_store.dart';
import 'package:openstrap_edge/data/day_label.dart';
import 'package:openstrap_edge/data/db.dart';
import 'package:openstrap_edge/models/activity_suggestion.dart';

/// What the wearer is doing in one stretch of a synthetic day.
enum _Doing {
  /// Up and about: wrist moving, awake heart rate.
  awake,

  /// Asleep: perfectly still, low heart rate.
  asleep,

  /// Tossing and turning in bed: 40 s of movement in every four minutes (so
  /// no still run reaches the detector's five), heart rate still at rest.
  restless,

  /// Walking: wrist moving, heart rate up, steps counted.
  walking,
}

int _sec(int y, int mo, int d, int h, [int mi = 0]) =>
    DateTime(y, mo, d, h, mi).millisecondsSinceEpoch ~/ 1000;

/// A 1 Hz day starting at [startSec], built from `(minutes, doing)` stretches.
Substrate _day(int startSec, List<(int, _Doing)> plan) {
  final ts = <int>[], hr = <int>[], steps = <int>[];
  final ax = <double>[], ay = <double>[], az = <double>[];
  var t = startSec, counted = 0;
  for (final (minutes, doing) in plan) {
    for (var i = 0; i < minutes * 60; i++, t++) {
      final moving = switch (doing) {
        _Doing.asleep => false,
        _Doing.restless => i % 240 < 40 || i >= minutes * 60 - 60,
        _ => true,
      };
      ts.add(t);
      hr.add(switch (doing) {
        _Doing.asleep => 56,
        _Doing.restless => 58,
        _Doing.awake => 78,
        _Doing.walking => 104,
      });
      if (doing == _Doing.walking && i.isEven) counted++;
      steps.add(counted);
      if (moving) {
        // A ramp, not an alternation: the stillness mask smooths with a 5 s
        // median, which erases a 1 Hz square wave.
        final rad = (t % 9) * 10.0 * math.pi / 180.0;
        ax.add(math.cos(rad));
        ay.add(0.0);
        az.add(math.sin(rad));
      } else {
        ax.add(0.0);
        ay.add(0.0);
        az.add(1.0);
      }
    }
  }
  final n = ts.length;
  return Substrate(
    tsSec: ts,
    hr: hr,
    rrTsMs: const [],
    rrMs: const [],
    ax: ax,
    ay: ay,
    az: az,
    spo2Red: List<int>.filled(n, 0),
    spo2Ir: List<int>.filled(n, 0),
    skinTemp: List<int>.filled(n, 0),
    skinContact: List<int>.filled(n, 0),
    stepCount: steps,
  );
}

/// The nap candidates the derive pass would get for [s].
List<Map<String, dynamic>> _candidates(Substrate s, int midnight) {
  final out = <Map<String, dynamic>>[];
  final periods = DerivationEngine.debugAttachNaps(
    <String, dynamic>{},
    <String, dynamic>{},
    s,
    0,
    0,
    candidates: out,
    attributionStartSec: midnight,
    attributionEndSec: midnight + 86400,
  );
  expect(periods, isNotNull, reason: 'the day must have been judged');
  return out;
}

int _startOf(Map<String, dynamic> c) => (c['start'] as num).toInt();
int _endOf(Map<String, dynamic> c) => (c['end'] as num).toInt();

void main() {
  final midnight = _sec(2026, 12, 14, 0);
  final ten = _sec(2026, 12, 14, 10);

  group('one nap, not fragments', () {
    test('two bouts 34 minutes apart with a resting heart rate between them '
        'are one nap', () {
      final s = _day(ten, [
        (120, _Doing.awake),
        (20, _Doing.asleep),
        (34, _Doing.restless),
        (85, _Doing.asleep),
        (120, _Doing.awake),
      ]);
      final c = _candidates(s, midnight);
      expect(c, hasLength(1));
      final napStart = ten + 120 * 60;
      expect(_startOf(c.single), closeTo(napStart, 90),
          reason: 'starts where the first bout starts');
      expect(_endOf(c.single), closeTo(napStart + 139 * 60, 90),
          reason: 'ends where the last bout ends');
      expect(c.single['in_bed_min'], closeTo(139, 3));
      // The restless time is in bed but awake.
      expect(c.single['duration_min'], closeTo(105, 4));
      expect(c.single['efficiency'] as double, closeTo(105 / 139, 0.04));
      expect(c.single['pieces'], 2);
    });

    test('two bouts 40 minutes apart with a walk between them stay two naps',
        () {
      final s = _day(ten, [
        (120, _Doing.awake),
        (25, _Doing.asleep),
        (40, _Doing.walking),
        (30, _Doing.asleep),
        (120, _Doing.awake),
      ]);
      final c = _candidates(s, midnight);
      expect(c, hasLength(2));
      expect(c.every((n) => n['pieces'] == null), isTrue);
    });

    test('a join that would pass three hours is not made', () {
      final s = _day(ten, [
        (120, _Doing.awake),
        (100, _Doing.asleep),
        (30, _Doing.restless),
        (60, _Doing.asleep),
        (120, _Doing.awake),
      ]);
      final c = _candidates(s, midnight);
      expect(c, hasLength(2), reason: '100 + 30 + 60 min is over the 3 h cap');
      expect(c.map((n) => n['in_bed_min']),
          everyElement(lessThanOrEqualTo(180)));
    });

    test('a gap is refused for each reason on its own', () {
      // Two 20-minute bouts, 30 minutes apart, on a hand-built record.
      const a = NapBout(startSec: 0, endSec: 1200, tstSec: 1200, confidence: 0.8);
      const b = NapBout(
          startSec: 3000, endSec: 4200, tstSec: 1200, confidence: 0.7);
      NapDayRecord record({
        double gapHr = 58,
        bool Function(int t)? moving,
        int stepsPerMin = 0,
      }) {
        final ts = [for (var t = 0; t < 4200; t++) t];
        final inGap = [for (final t in ts) t >= 1200 && t < 3000];
        return NapDayRecord(
          tsSec: ts,
          hr: [for (final t in ts) inGap[t] ? gapHr : 56.0],
          moving: [for (final t in ts) inGap[t] && (moving?.call(t) ?? false)],
          stepCount: [
            for (final t in ts)
              inGap[t] ? ((t - 1200) * stepsPerMin) ~/ 60 : (t < 1200 ? 0 : 30 * stepsPerMin),
          ],
        );
      }

      expect(napGapIsCalm(a, b, record()), isTrue);
      expect(napGapIsCalm(a, b, record(gapHr: 64)), isFalse,
          reason: 'heart rate 8 bpm above the nap is not resting');
      expect(napGapIsCalm(a, b, record(moving: (t) => t.isEven)), isFalse,
          reason: 'moving half the time');
      expect(napGapIsCalm(a, b, record(stepsPerMin: 3)), isFalse,
          reason: '90 steps is a walk');
      expect(
          napGapIsCalm(a, b, record(), blocked: const [
            [1500, 2100],
          ]),
          isFalse,
          reason: 'a workout, a charge or off-wrist time in the gap');
      final joined = mergeNapBouts([a, b], record());
      expect(joined.single.tstSec, 2400);
      expect(joined.single.confidence, 0.7, reason: 'the lowest of the pieces');
    });
  });

  group('usual bedtime', () {
    test('is the median of recent nights, with a default until there are three',
        () {
      expect(usualNight(const []), (bedMin: 22 * 60 + 30, wakeMin: 7 * 60));
      final usual = usualNight([
        (onset: DateTime(2026, 12, 14, 21, 11), wake: DateTime(2026, 12, 15, 7, 36)),
        (onset: DateTime(2026, 12, 15, 21, 17), wake: DateTime(2026, 12, 16, 7, 30)),
        (onset: DateTime(2026, 12, 16, 22, 0), wake: DateTime(2026, 12, 17, 9, 17)),
        (onset: DateTime(2026, 12, 17, 21, 20), wake: DateTime(2026, 12, 18, 8, 22)),
        (onset: DateTime(2026, 12, 18, 22, 45), wake: DateTime(2026, 12, 19, 9, 49)),
        // After midnight: later than 23:01, not earlier than 21:11.
        (onset: DateTime(2026, 12, 20, 0, 16), wake: DateTime(2026, 12, 20, 8, 46)),
        (onset: DateTime(2026, 12, 20, 22, 59), wake: DateTime(2026, 12, 21, 9, 58)),
      ]);
      expect(usual.bedMin, 22 * 60);
      expect(inBedtimeZone(DateTime(2026, 12, 21, 20, 0), usual), isTrue);
      expect(inBedtimeZone(DateTime(2026, 12, 21, 2, 30), usual), isTrue);
      expect(inBedtimeZone(DateTime(2026, 12, 21, 17, 50), usual), isFalse);
      expect(inBedtimeZone(DateTime(2026, 12, 21, 13, 0), usual), isFalse);
    });
  });

  group('with the review store', () {
    late Database db;
    late ActivityStore store;
    final usual = usualNight(const []); // bed 22:30, zone from 20:30

    setUpAll(() {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
    });
    setUp(() async {
      await LocalDb.close();
      LocalDb.dbName = 'nap_rules_test.db';
      await databaseFactory.deleteDatabase(
        p.join(await databaseFactory.getDatabasesPath(), LocalDb.dbName),
      );
      db = await LocalDb.instance;
      await db.update('activity_review_meta', {'activated_at': 0});
      store = ActivityStore(db);
    });
    tearDown(() async {
      await LocalDb.close();
      await databaseFactory.deleteDatabase(
        p.join(await databaseFactory.getDatabasesPath(), LocalDb.dbName),
      );
    });

    /// Saves the night [onsetSec, offsetSec) as the main sleep of [wakeDay].
    Future<void> saveNight(int onsetSec, int offsetSec) async {
      final window = {'onset_ms': onsetSec * 1000, 'offset_ms': offsetSec * 1000};
      await LocalDb.putDayResult(
        dayId: dayLabelOf(DateTime.fromMillisecondsSinceEpoch(offsetSec * 1000)),
        algoVersion: kAlgoVersion,
        payloadJson: jsonEncode({
          'sleep': {
            'window': {'value': window},
          },
          'scalars': {'nap_min': 0},
          'naps': {'value': const [], 'count': 0},
        }),
        windowJson: jsonEncode(window),
        source: 'band',
      );
    }

    Map<String, dynamic> candidate(int start, int end, {bool upAfter = false}) => {
          'start': start,
          'end': end,
          'duration_min': (end - start) ~/ 60,
          'in_bed_min': (end - start) ~/ 60,
          'confidence': 0.85,
          kNapUpAfterKey: upAfter,
        };

    test('a still stretch in bed at 22:00, with the night found later from '
        '22:05: no notification, and nothing pending once the night is saved',
        () async {
      // Two days back, so the night is in the past whenever this runs.
      final today = DateTime.now();
      int at(int h, int mi) => DateTime(
              today.year, today.month, today.day - 2, h, mi)
          .millisecondsSinceEpoch ~/
          1000;
      final stretch = candidate(at(22, 0), at(22, 20), upAfter: true);

      // The evening pass: she rolled over at 22:20 and a sync landed. The
      // night is not known yet.
      final evening = planNapReview(
        [stretch],
        usual: usual,
        nightKnown: (_) => false,
        dataNowSec: at(22, 26),
      );
      expect(evening.offer, isEmpty, reason: 'held until the night is known');
      expect(evening.notify, isEmpty);
      expect(evening.autoLog, isEmpty);
      expect(await store.reconcile(ActivityKind.nap, evening.offer), isEmpty);

      // The night is worked out: 22:05 to 06:30.
      await saveNight(at(22, 5), at(22, 5) + 505 * 60);

      // Should the stretch reach the store again, the night wins.
      final morning = planNapReview(
        [stretch],
        usual: usual,
        nightKnown: (_) => true,
        dataNowSec: at(22, 5) + 510 * 60,
      );
      expect(morning.notify, isEmpty, reason: 'never a late notification');
      expect(await store.reconcile(ActivityKind.nap, morning.offer), isEmpty);
      expect(await store.pendingCount(), 0);
      expect(await db.query('activity_suggestions', where: "status = 'pending'"),
          isEmpty);
    });

    test('a pending suggestion a newly saved night overlaps is superseded, '
        'and confirming it says so kindly, not as an error', () async {
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final start = now - 10 * 3600;
      final stale = (await store.reconcile(ActivityKind.nap, [
        {'start': start, 'end': start + 1200, 'duration_min': 20, 'confidence': 0.85},
      ]))
          .single;
      expect(await store.pendingCount(), 1);

      await saveNight(start + 300, start + 8 * 3600);

      expect((await store.get(stale.id))!.status,
          ActivityReviewStatus.superseded);
      expect(await store.pendingCount(), 0);

      // The list was already open: she taps Confirm on the row she still sees.
      await expectLater(
        store.confirm(stale, startTs: stale.startTs, endTs: stale.endTs),
        throwsA(isA<NapCoveredBySleep>().having((e) => e.message, 'message',
            "This was part of your night's sleep, so it's already counted.")),
      );
      expect(await db.query('sleep_nap'), isEmpty, reason: 'nothing logged');
      expect((await store.get(stale.id))!.status,
          ActivityReviewStatus.superseded);
    });

    test('a suggestion the save hook never saw is retired by the sweep, and '
        'by a confirm', () async {
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final start = now - 10 * 3600;
      Future<ActivitySuggestion> stuck(int s) async {
        // As an older build left it: the night is in the history and the
        // suggestion is still pending.
        final id = 'nap:$s';
        await db.insert('activity_suggestions', {
          'id': id, 'kind': 'nap', 'day_id': 'x',
          'start_ts': s, 'end_ts': s + 1200,
          'detection_start': s, 'detection_end': s + 1200,
          'details_json': '{}', 'status': 'pending', 'revision': 0,
          'created_at': 0, 'updated_at': 0,
        });
        return (await store.get(id))!;
      }

      await saveNight(start, start + 8 * 3600);
      final a = await stuck(start + 600);
      final b = await stuck(start + 3600);
      final apart = await stuck(start - 4 * 3600); // a real afternoon nap

      await expectLater(
        store.confirm(a, startTs: a.startTs, endTs: a.endTs),
        throwsA(isA<NapCoveredBySleep>()),
      );
      expect((await store.get(a.id))!.status, ActivityReviewStatus.superseded);

      expect(await store.retireNapsInsideSavedNights(), 1);
      expect((await store.get(b.id))!.status, ActivityReviewStatus.superseded);
      expect((await store.get(apart.id))!.status, ActivityReviewStatus.pending);
    });

    test('genuine double-logging is still refused', () async {
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final start = now - 6 * 3600;
      final s = (await store.reconcile(ActivityKind.nap, [
        {'start': start, 'end': start + 1800, 'duration_min': 28, 'confidence': 0.85},
      ]))
          .single;
      await db.insert('sleep_nap', {
        'day_id': dayLabelOf(DateTime.fromMillisecondsSinceEpoch(start * 1000)),
        'start_ts': start + 600,
        'end_ts': start + 2400,
        'source': 'manual',
        'created_at': now,
      });
      await expectLater(
        store.confirm(s, startTs: s.startTs, endTs: s.endTs),
        throwsA(isA<ActivityReviewException>()
            .having((e) => e is NapCoveredBySleep, 'covered by sleep', isFalse)),
      );
      expect((await store.get(s.id))!.status, ActivityReviewStatus.pending);
    });

    test('a real 18:00 evening nap, then an hour up and bed at 23:00, is '
        'still offered for review', () async {
      final today = DateTime.now();
      final dayStart = DateTime(today.year, today.month, today.day - 2);
      final local = dayStart.millisecondsSinceEpoch ~/ 1000;
      final from = DateTime(dayStart.year, dayStart.month, dayStart.day, 15)
              .millisecondsSinceEpoch ~/
          1000;
      // 15:00 awake, 18:00 nap for 40 min, up until 23:00, then in bed.
      final s = _day(from, [
        (180, _Doing.awake),
        (40, _Doing.asleep),
        (260, _Doing.awake),
        (60, _Doing.asleep),
      ]);
      final c = _candidates(s, local);
      expect(c, hasLength(1), reason: 'the stretch from 23:00 is unfinished');
      expect(DateTime.fromMillisecondsSinceEpoch(_startOf(c.single) * 1000).hour,
          18);
      expect(c.single[kNapUpAfterKey], isTrue,
          reason: 'she was clearly up afterwards');

      final plan = planNapReview(
        c,
        usual: usual,
        nightKnown: (_) => false,
        dataNowSec: s.tsSec.last,
      );
      expect(plan.offer, hasLength(1));
      expect(plan.notify, hasLength(1));
      expect(plan.offer.single.containsKey(kNapUpAfterKey), isFalse,
          reason: 'the flag is not stored with the suggestion');
      final offered = await store.reconcile(ActivityKind.nap, plan.offer);
      expect(offered, hasLength(1));
      expect(await store.pendingNapOverlapping(
              _startOf(c.single), _endOf(c.single)),
          isNotNull);
    });

    test('a nap is not asked about until she has been up for a while', () {
      // 20 minutes asleep, then only five minutes of record after it.
      final s = _day(ten, [
        (180, _Doing.awake),
        (20, _Doing.asleep),
        (5, _Doing.awake),
      ]);
      final c = _candidates(s, midnight);
      expect(c, hasLength(1));
      expect(c.single[kNapUpAfterKey], isFalse);
      final plan = planNapReview(c,
          usual: usual, nightKnown: (_) => false, dataNowSec: s.tsSec.last);
      expect(plan.offer, hasLength(1), reason: 'in the list straight away');
      expect(plan.notify, isEmpty);
      expect(plan.autoLog, isEmpty, reason: 'nor logged without asking');
    });
  });
}
