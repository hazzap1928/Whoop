// day_stress_book.dart — gathers the inputs of the daytime stress level
// (snag H5c) from reads the app already has, and runs [dayStress] on them.
//
// Reads only. Nothing here writes, and nothing here is engine or database
// code: every figure comes off a stored day through [LocalRepository].
//
// Two things are built here rather than taken from the engine:
//
//   usual resting heart rate   the median of the most recent band nights only
//                              (nights the engine tagged with a band). Nights
//                              from before the band, or imported from another
//                              source, read differently and are left out.
//   usual by this time         today's Low / Medium / High so far against the
//                              same hours of her earlier band days.

import '../data/day_label.dart';
import '../data/local_repository.dart';
import 'day_stress_model.dart';

/// Everything the Stress screen draws for today.
class DayStressView {
  final DayStress day;
  final DayStressNow now;
  final DayStressTotals totals;

  /// Null until [kDayStressTypicalMinDays] earlier band days exist.
  final DayStressTotals? typical;

  /// Still on fewer than [kDayStressRestingNights] band nights.
  final bool learning;
  final double restingHr;
  final int bandNights;

  const DayStressView({
    required this.day,
    required this.now,
    required this.totals,
    required this.restingHr,
    required this.bandNights,
    this.typical,
    this.learning = false,
  });
}

class DayStressBook {
  DayStressBook._();

  /// Today's view, or null when there is nothing honest to show: no data for
  /// today yet, under [kDayStressRestingMinNights] band nights, or no maximum
  /// heart rate (no age on the profile).
  static Future<DayStressView?> load(LocalRepository repo,
          {DateTime? now}) =>
      repo.sharingDayReads(() => _load(repo, now ?? DateTime.now()));

  static Future<DayStressView?> _load(LocalRepository repo, DateTime now) async {
    final today = todayLabel(now);
    final nowSec = now.millisecondsSinceEpoch ~/ 1000;
    final timeline = await repo.getDayTimeline(today);
    // Today's request falls back to the latest complete day when today has
    // nothing derived yet. That is not today.
    if (timeline['date'] != today) return null;

    // Band days, newest first: the nights for the usual resting heart rate
    // and the days for daytime HRV and "usual by this time".
    final nights = <double>[];
    final dayHrv = <double>[];
    final earlier = <String>[];
    Map<String, dynamic>? todayHeart;
    for (var k = 0; k < kDayStressLookbackDays; k++) {
      final label =
          dayLabelOf(DateTime(now.year, now.month, now.day - k, 12));
      final family = (await repo.getDayHrv(label))['device_family'];
      if (family is! String || family.isEmpty) continue;
      final heart = await repo.getDayHeart(label);
      if (k == 0) todayHeart = heart;
      final rhr = heart['resting_hr'];
      if (rhr is num && rhr > 0) nights.add(rhr.toDouble());
      if (k == 0) continue;
      earlier.add(label);
      final dh = heart['daytime_hrv'];
      final mean = dh is Map ? dh['mean_rmssd'] : null;
      if (mean is num && mean > 0) dayHrv.add(mean.toDouble());
    }
    final resting = usualRestingFromBandNights(nights);
    if (resting == null) return null;

    final strain = await repo.getDayStrain(today);
    final maxHr = (strain['max_hr_used'] as num?)?.toDouble();
    if (maxHr == null || maxHr <= resting) return null;
    final floors = strain['zone_lower_bpm'];
    final exerciseHr = floors is List && floors.isNotEmpty && floors.first is num
        ? (floors.first as num).toDouble()
        : maxHr * .5;
    final usualDayHrv =
        dayHrv.length >= kDayStressHrvMinDays ? medianOf(dayHrv) : null;

    // Each night's start, by the day it belongs to, so a night that began
    // before midnight is asleep on the evening it began.
    final onsets = <String, int>{};
    for (final r
        in await repo.sleepWindows(days: kDayStressLookbackDays + 2)) {
      final d = r['date'], o = r['onset_ts'];
      if (d is String && o is num) onsets[d] = o.toInt();
    }

    Future<DayStress?> build(String label, Map<String, dynamic> tl,
        Map<String, dynamic>? heart, int dayEnd,
        {List<DayStressSpan>? bandOff}) async {
      final start = localDayStartSec(label);
      if (start == null) return null;
      final asleep = <DayStressSpan>[
        ..._spans(tl['sleep'], 'onset_ts', 'wake_ts', dayEnd),
        ..._spans(tl['naps'], 'start', 'end', dayEnd),
      ];
      // Noon of the next day, so a 23- or 25-hour day still lands on it.
      final next =
          DateTime.fromMillisecondsSinceEpoch((start + 36 * 3600) * 1000);
      final nextOnset = onsets[dayLabelOf(next)];
      if (nextOnset != null && nextOnset > start && nextOnset < dayEnd) {
        asleep.add((from: nextOnset, to: dayEnd));
      }
      final dh = heart?['daytime_hrv'];
      final hrvTl = dh is Map ? dh['timeline'] : null;
      return dayStress(DayStressInput(
        dayStart: start,
        dayEnd: dayEnd,
        hr: _points(tl['hr']),
        movement: _points(tl['activity']),
        hrv: [
          if (hrvTl is List)
            for (final e in hrvTl)
              if (e is Map && e['t'] is num && e['rmssd'] is num)
                (
                  t: (e['t'] as num).toInt(),
                  rmssd: (e['rmssd'] as num).toDouble(),
                  n: (e['n'] as num?)?.toInt() ?? 0,
                ),
        ],
        asleep: asleep,
        workouts: _spans(tl['sessions'], 'start_ts', 'end_ts', dayEnd),
        restingHr: resting,
        maxHr: maxHr,
        exerciseHr: exerciseHr,
        usualDayHrv: usualDayHrv,
        bandOff: bandOff,
      ));
    }

    todayHeart ??= await repo.getDayHeart(today);
    final day = await build(today, timeline, todayHeart, nowSec,
        bandOff: _bandOff(await repo.getDayWear(today)));
    if (day == null) return null;

    // The same hours of her earlier band days, on today's scale.
    final soFar = nowSec - day.dayStart;
    final past = <DayStressTotals>[];
    for (final label in earlier.take(kDayStressTypicalDays)) {
      final tl = await repo.getDayTimeline(label);
      final end = localDayEndSec(label);
      if (tl['date'] != label || end == null) continue;
      final d = await build(label, tl, await repo.getDayHeart(label), end);
      if (d == null) continue;
      final t = d.totals(before: d.dayStart + soFar);
      if (t.trackedMin >= kDayStressTypicalMinTrackedMin) past.add(t);
    }

    return DayStressView(
      day: day,
      now: day.nowAt(nowSec),
      totals: day.totals(),
      typical: typicalDayStress(past),
      learning: nights.length < kDayStressRestingNights,
      restingHr: resting,
      bandNights: nights.length,
    );
  }

  /// The off segments of a day's wear record, or null when it has none (an
  /// absent record is "never looked", not "never off").
  static List<DayStressSpan>? _bandOff(Map<String, dynamic> wear) {
    final segs = wear['segments'];
    if (segs is! List) return null;
    return [
      for (final e in segs)
        if (e is Map &&
            e['on'] == false &&
            e['start'] is num &&
            e['end'] is num)
          (from: (e['start'] as num).toInt(), to: (e['end'] as num).toInt()),
    ];
  }

  static List<({int t, double v})> _points(Object? list) => [
        if (list is List)
          for (final e in list)
            if (e is Map && e['t'] is num && e['v'] is num)
              (t: (e['t'] as num).toInt(), v: (e['v'] as num).toDouble()),
      ];

  /// `[{from, to}]` spans off a list of maps. A span with no end (a workout
  /// still running) is open through [openEnd].
  static List<DayStressSpan> _spans(
          Object? list, String fromKey, String toKey, int openEnd) =>
      [
        if (list is List)
          for (final e in list)
            if (e is Map && e[fromKey] is num)
              (
                from: (e[fromKey] as num).toInt(),
                to: e[toKey] is num ? (e[toKey] as num).toInt() : openEnd,
              ),
      ];
}
