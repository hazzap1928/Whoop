// day_stress_model.dart — the EmmaFit daytime stress level (snag H5c), as data.
//
// PURE. No clock, no I/O, no widgets, no l10n: fixed inputs in, levels out, so
// every rule below is a unit test. [DayStressBook] gathers the inputs.
//
// A 0–3 level of our own, built in the app layer from numbers the engine
// already stores (the day's heart-rate curve, movement curve, still-minute
// HRV, sleep and workouts). An EmmaFit estimate, not a medical measure.
//
// Every 5 minutes while the band is on:
//
//   heart rate   how far the block's average heart rate sits between her usual
//                resting heart rate and her maximum, as a percentage (heart
//                rate reserve). Level = (that − 7) ÷ 6, held to 0–3. Her resting
//                heart rate is an overnight figure, and sitting awake runs
//                some way above it, which is what the 7 allows for.
//   HRV nudge    a still block with 30+ clean beat pairs, compared with her
//                usual daytime HRV: lower than usual raises the level, higher
//                lowers it, by 0.5 at most. Off until that usual exists.
//
//   Low 0–1 · Medium 1–2 · High 2–3
//
// Exercise is left out. A waking block is "active" (not scored) when the wrist
// is busy, the heart rate is in her exercise zones, or it sits inside a logged
// workout. Active spells up to 10 minutes apart are one spell. After a spell
// scoring waits as long as the spell lasted (10 to 30 minutes), or a full hour
// after 30 minutes or more.
//
// A block with under 3 minutes of heart rate is a gap: no level, no time
// counted. Sleep is scored from heart rate alone and shown on the chart, but
// only waking time is counted in the Low / Medium / High totals.
//
// On the chart (snag H7) an active or cooling block still has a place on the
// line: the heart-rate part of the same scale, drawn faded and never counted
// ([DayStressBin.shown]). The line breaks only where the band was off, by the
// engine's wear record; a short hole while it was on is bridged ([dayStressJoin]).

import 'dart:math' as math;

/// One block of the day.
const int kDayStressBinSec = 300;

/// Minutes of heart rate a block needs before it is scored at all.
const int kDayStressMinHrMinutes = 3;

/// Level = (heart-rate reserve % − offset) ÷ step.
const double kDayStressReserveOffsetPct = 7;
const double kDayStressReserveStepPct = 6;

/// Wrist movement (share of seconds moving) at or above which a block is
/// active rather than scored.
const double kDayStressActiveMovement = .20;

/// Active spells this close together are one spell.
const int kDayStressMergeGapSec = 600;

/// Cool-down after a spell: its own length, held between these, in blocks…
const int kDayStressCoolMinBins = 2;
const int kDayStressCoolMaxBins = 6;

/// …or a full hour after a spell this long.
const int kDayStressLongSpellBins = 6;
const int kDayStressLongCoolBins = 12;

/// The HRV nudge: beat pairs a still block needs, the most it can move the
/// level, and the HRV ratio at which it reaches that.
const int kDayStressHrvMinPairs = 30;
const double kDayStressHrvMaxNudge = .5;
const double kDayStressHrvFullRatio = 1.5;

/// The gauge averages the scored blocks of this many seconds…
const int kDayStressNowWindowSec = 900;

/// …and is stale once the newest of them ended this long ago.
const int kDayStressStaleSec = 1800;

/// Band nights the usual resting heart rate is built from, and how many it
/// needs before there is a gauge at all.
const int kDayStressRestingNights = 14;
const int kDayStressRestingMinNights = 2;

/// Days of daytime HRV before the nudge switches on.
const int kDayStressHrvMinDays = 7;

/// Earlier days a "usual by this time" comparison needs, how far back it
/// looks, and the tracked minutes an earlier day needs to count.
const int kDayStressTypicalMinDays = 5;
const int kDayStressTypicalDays = 14;
const int kDayStressTypicalMinTrackedMin = 120;

/// How far back the band nights are looked for.
const int kDayStressLookbackDays = 28;

/// The chart bridges a hole shorter than this while the band was on, and
/// labels a band-off gap at least this long.
const int kDayStressBridgeMaxSec = 1800;
const int kDayStressBandOffLabelSec = 1800;

enum DayStressLevel { low, medium, high }

DayStressLevel dayStressLevelOf(double level) => level >= 2
    ? DayStressLevel.high
    : level >= 1
        ? DayStressLevel.medium
        : DayStressLevel.low;

/// The heart-rate part alone: 0–3 from where [hr] sits between [restingHr]
/// and [maxHr].
double dayStressFromHeartRate(double hr, double restingHr, double maxHr) {
  final reserve = (hr - restingHr) / (maxHr - restingHr) * 100;
  return ((reserve - kDayStressReserveOffsetPct) / kDayStressReserveStepPct)
      .clamp(0.0, 3.0);
}

/// How far a still block's HRV moves the level: positive when [rmssd] is
/// under [usual], capped at [kDayStressHrvMaxNudge] either way.
double dayStressHrvNudge(double rmssd, double usual) {
  if (rmssd <= 0 || usual <= 0) return 0;
  final r = math.log(rmssd / usual) / math.log(kDayStressHrvFullRatio);
  return -kDayStressHrvMaxNudge * r.clamp(-1.0, 1.0);
}

/// Her usual resting heart rate from band nights only: the median of the most
/// recent [kDayStressRestingNights]. Null under [kDayStressRestingMinNights].
double? usualRestingFromBandNights(List<double> newestFirst) {
  final n = newestFirst.take(kDayStressRestingNights).toList();
  if (n.length < kDayStressRestingMinNights) return null;
  return _median(n);
}

double _median(List<double> xs) {
  final s = [...xs]..sort();
  final m = s.length ~/ 2;
  return s.length.isOdd ? s[m] : (s[m - 1] + s[m]) / 2;
}

/// The median of a list, or null when it is empty.
double? medianOf(List<double> xs) => xs.isEmpty ? null : _median(xs);

typedef DayStressSpan = ({int from, int to});
typedef DayStressHrv = ({int t, double rmssd, int n});

/// Everything one day's levels are computed from. Times are epoch seconds.
class DayStressInput {
  /// Local midnight, and the last moment there can be data for (now, or the
  /// next midnight once the day is over).
  final int dayStart, dayEnd;

  /// Heart rate, one point a minute.
  final List<({int t, double v})> hr;

  /// Movement per 5-minute block, 0–1.
  final List<({int t, double v})> movement;

  /// Still-minute HRV per 5-minute block.
  final List<DayStressHrv> hrv;

  /// Sleep and naps, including a night that began before this day's midnight
  /// and the next night's start when it fell before the following midnight.
  final List<DayStressSpan> asleep;

  /// Logged workouts.
  final List<DayStressSpan> workouts;

  final double restingHr, maxHr;

  /// The floor of her lowest exercise zone, in bpm.
  final double exerciseHr;

  /// Her usual daytime HRV, or null while the nudge is off.
  final double? usualDayHrv;

  /// When the band was off the wrist, from the engine's wear record, or null
  /// when the day has no wear record (then every hole breaks the line).
  final List<DayStressSpan>? bandOff;

  const DayStressInput({
    required this.dayStart,
    required this.dayEnd,
    required this.hr,
    required this.restingHr,
    required this.maxHr,
    required this.exerciseHr,
    this.movement = const [],
    this.hrv = const [],
    this.asleep = const [],
    this.workouts = const [],
    this.usualDayHrv,
    this.bandOff,
  });
}

/// One 5-minute block that had heart rate.
class DayStressBin {
  /// Start of the block, epoch seconds.
  final int t;
  final double hr;
  final bool asleep;

  /// Moving, in an exercise zone or inside a workout.
  final bool active;

  /// Waiting out the cool-down after an active spell.
  final bool cooling;

  /// 0–3, or null when [active] or [cooling].
  final double? level;

  /// The heart-rate part of the scale for a block that is not scored, so the
  /// chart can still draw it (faded). Never counted anywhere.
  final double? heartLevel;

  const DayStressBin({
    required this.t,
    required this.hr,
    this.asleep = false,
    this.active = false,
    this.cooling = false,
    this.level,
    this.heartLevel,
  });

  bool get scored => level != null;

  /// Where the chart draws this block: its level, or for an active or
  /// cooling block the heart-rate part alone.
  double get shown => level ?? heartLevel ?? 0;
}

/// Waking minutes in each level, plus the minutes left out as active.
class DayStressTotals {
  final int lowMin, mediumMin, highMin, activeMin;
  const DayStressTotals({
    this.lowMin = 0,
    this.mediumMin = 0,
    this.highMin = 0,
    this.activeMin = 0,
  });

  int get scoredMin => lowMin + mediumMin + highMin;
  int get trackedMin => scoredMin + activeMin;
}

enum DayStressNowKind {
  /// A fresh reading.
  reading,

  /// Her latest block is active or cooling down; [DayStressNow.level] is the
  /// last reading before it, when there is one.
  active,

  /// The last reading is more than [kDayStressStaleSec] old.
  stale,

  /// Nothing scored yet today.
  none,
}

class DayStressNow {
  final DayStressNowKind kind;
  final double? level;

  /// When the reading ends (the end of its newest block), epoch seconds.
  final int? at;
  const DayStressNow(this.kind, {this.level, this.at});
}

/// A day of levels.
class DayStress {
  /// Blocks with heart rate, oldest first. A missing block is a gap.
  final List<DayStressBin> bins;
  final int dayStart, dayEnd;

  /// When the band was off, or null when the day has no wear record.
  final List<DayStressSpan>? bandOff;
  const DayStress(this.bins,
      {required this.dayStart, required this.dayEnd, this.bandOff});

  /// Waking totals, optionally only for blocks starting before [before].
  DayStressTotals totals({int? before}) {
    var lo = 0, me = 0, hi = 0, ac = 0;
    const m = kDayStressBinSec ~/ 60;
    for (final b in bins) {
      if (b.asleep) continue;
      if (before != null && b.t >= before) break;
      final l = b.level;
      if (l == null) {
        ac += m;
        continue;
      }
      switch (dayStressLevelOf(l)) {
        case DayStressLevel.low:
          lo += m;
        case DayStressLevel.medium:
          me += m;
        case DayStressLevel.high:
          hi += m;
      }
    }
    return DayStressTotals(
        lowMin: lo, mediumMin: me, highMin: hi, activeMin: ac);
  }

  /// What the gauge shows at [now].
  DayStressNow nowAt(int now) {
    DayStressBin? last;
    for (final b in bins.reversed) {
      if (b.scored && !b.asleep) {
        last = b;
        break;
      }
    }
    final newest = bins.isEmpty ? null : bins.last;
    final moving =
        newest != null && !newest.asleep && (newest.active || newest.cooling);
    if (last == null) {
      return DayStressNow(
          moving ? DayStressNowKind.active : DayStressNowKind.none);
    }
    var sum = 0.0, n = 0;
    for (final b in bins) {
      if (b.scored &&
          !b.asleep &&
          b.t <= last.t &&
          b.t > last.t - kDayStressNowWindowSec) {
        sum += b.level!;
        n++;
      }
    }
    final level = sum / n;
    final at = math.min(last.t + kDayStressBinSec, now);
    if (moving && newest.t > last.t) {
      return DayStressNow(DayStressNowKind.active, level: level, at: at);
    }
    if (now - (last.t + kDayStressBinSec) > kDayStressStaleSec) {
      return DayStressNow(DayStressNowKind.stale, level: level, at: at);
    }
    return DayStressNow(DayStressNowKind.reading, level: level, at: at);
  }
}

bool _within(List<DayStressSpan> spans, int t) {
  for (final s in spans) {
    if (t >= s.from && t < s.to) return true;
  }
  return false;
}

/// The day's levels from [i]. Never throws on thin data: a day with no heart
/// rate is a day with no blocks.
DayStress dayStress(DayStressInput i) {
  const w = kDayStressBinSec;
  final hrSum = <int, double>{}, hrN = <int, int>{};
  for (final p in i.hr) {
    if (p.v <= 0 || p.t < i.dayStart || p.t >= i.dayEnd) continue;
    final b = p.t ~/ w * w;
    hrSum[b] = (hrSum[b] ?? 0) + p.v;
    hrN[b] = (hrN[b] ?? 0) + 1;
  }
  final ts = [
    for (final e in hrN.entries)
      if (e.value >= kDayStressMinHrMinutes) e.key,
  ]..sort();
  if (ts.isEmpty || i.maxHr <= i.restingHr) {
    return DayStress(const [],
        dayStart: i.dayStart, dayEnd: i.dayEnd, bandOff: i.bandOff);
  }
  final move = {for (final p in i.movement) p.t ~/ w * w: p.v};
  final hrv = {for (final p in i.hrv) p.t ~/ w * w: p};
  double hrOf(int t) => hrSum[t]! / hrN[t]!;
  final asleep = {for (final t in ts) t: _within(i.asleep, t)};

  // Active blocks, then spells (blocks up to the merge gap apart).
  final active = <int>{
    for (final t in ts)
      if (!asleep[t]! &&
          ((move[t] ?? 0) >= kDayStressActiveMovement ||
              hrOf(t) >= i.exerciseHr ||
              _within(i.workouts, t)))
        t,
  };
  final spells = <List<int>>[]; // [first block, last block]
  for (final t in ts) {
    if (!active.contains(t)) continue;
    if (spells.isNotEmpty && t - spells.last[1] - w <= kDayStressMergeGapSec) {
      spells.last[1] = t;
    } else {
      spells.add([t, t]);
    }
  }
  final cooling = <int>{};
  for (final s in spells) {
    final len = (s[1] - s[0]) ~/ w + 1;
    final cool = len >= kDayStressLongSpellBins
        ? kDayStressLongCoolBins
        : len.clamp(kDayStressCoolMinBins, kDayStressCoolMaxBins);
    for (final t in ts) {
      if (asleep[t]!) continue;
      if (t >= s[0] && t <= s[1]) {
        active.add(t);
      } else if (t > s[1] && t <= s[1] + cool * w) {
        cooling.add(t);
      }
    }
  }

  final bins = <DayStressBin>[];
  for (final t in ts) {
    final sl = asleep[t]!;
    final act = active.contains(t);
    final cool = !act && cooling.contains(t);
    double? level, heart;
    if (act || cool) {
      heart = dayStressFromHeartRate(hrOf(t), i.restingHr, i.maxHr);
    } else {
      var l = dayStressFromHeartRate(hrOf(t), i.restingHr, i.maxHr);
      final h = hrv[t];
      final usual = i.usualDayHrv;
      if (!sl && h != null && usual != null && h.n >= kDayStressHrvMinPairs) {
        l = (l + dayStressHrvNudge(h.rmssd, usual)).clamp(0.0, 3.0);
      }
      level = l;
    }
    bins.add(DayStressBin(
      t: t,
      hr: hrOf(t),
      asleep: sl,
      active: act,
      cooling: cool,
      level: level,
      heartLevel: heart,
    ));
  }
  return DayStress(bins,
      dayStart: i.dayStart, dayEnd: i.dayEnd, bandOff: i.bandOff);
}

/// How the chart joins one block to the next.
enum DayStressJoin {
  /// Both scored and side by side: the level's colour.
  solid,

  /// Either is active or cooling, or a short hole while the band was on:
  /// drawn faded.
  faded,

  /// The band was off, the hole is long, or there is no wear record.
  broken,
}

bool _overlaps(List<DayStressSpan> spans, int from, int to) {
  for (final s in spans) {
    if (s.from < to && s.to > from) return true;
  }
  return false;
}

/// How [d]'s block [i] joins block i + 1.
DayStressJoin dayStressJoin(DayStress d, int i) {
  final a = d.bins[i], b = d.bins[i + 1];
  final hole = b.t - a.t - kDayStressBinSec;
  if (hole <= 0) {
    return a.scored && b.scored ? DayStressJoin.solid : DayStressJoin.faded;
  }
  final off = d.bandOff;
  if (off == null ||
      hole >= kDayStressBridgeMaxSec ||
      _overlaps(off, a.t + kDayStressBinSec, b.t)) {
    return DayStressJoin.broken;
  }
  return DayStressJoin.faded;
}

/// The band-off gaps long enough to label on [d]'s chart, held to its day.
List<DayStressSpan> dayStressBandOffGaps(DayStress d) => [
      for (final s in d.bandOff ?? const <DayStressSpan>[])
        if (math.min(s.to, d.dayEnd) - math.max(s.from, d.dayStart) >=
            kDayStressBandOffLabelSec)
          (from: math.max(s.from, d.dayStart), to: math.min(s.to, d.dayEnd)),
    ];

/// "Usual by this time": the median waking minutes in each level across
/// [earlier] days, each already cut at the same time of day. Null under
/// [kDayStressTypicalMinDays] days.
DayStressTotals? typicalDayStress(List<DayStressTotals> earlier) {
  if (earlier.length < kDayStressTypicalMinDays) return null;
  int med(int Function(DayStressTotals) f) =>
      _median([for (final d in earlier) f(d).toDouble()]).round();
  return DayStressTotals(
    lowMin: med((d) => d.lowMin),
    mediumMin: med((d) => d.mediumMin),
    highMin: med((d) => d.highMin),
    activeMin: med((d) => d.activeMin),
  );
}
