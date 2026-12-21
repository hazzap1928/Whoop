// NAP REVIEW RULES — what is offered for review, and when.
//
// The detector (analytics `detectNaps`) joins still runs only across gaps
// under five minutes and drops any piece under fifteen. On a real afternoon
// that turned one long nap with some tossing and turning into several short
// ones, asked "Did you nap?" about lying in bed at night, and left the answer
// stuck once the night had been worked out. Three rules, all orchestration
// over what the detector already returned:
//
//   1. [mergeNapBouts]: neighbouring bouts are one nap when the time between
//      them was calm (resting heart rate, little wrist movement, no walking,
//      nothing else going on). The restless time is in bed but awake.
//   2. [napClearlyUpAfter]: a nap is only asked about once the wearer has
//      clearly been up for a while after it.
//   3. [planNapReview]: a bout that starts around the usual bedtime is held
//      back until that night has been worked out, and is never notified.
//
// Detected naps are only ever suggestions (the stored day holds confirmed and
// logged naps alone), so nothing here changes a derived number.
//
// The numbers are CHOICES. The heart-rate ones were set against two real
// afternoons of minute heart rate; the movement ones were not, because that
// record held no movement.

import 'nap_edits.dart' show kMaxNapSec;

/// Longest calm gap two bouts are joined across.
const int kNapMergeMaxGapSec = 120 * 60;

/// How far the gap's median heart rate may sit above the bouts' own (bpm).
const double kNapMergeHrRiseBpm = 6;

/// A five-minute stretch this far above the bouts' heart rate is a climb.
const double kNapMergeHrSpikeBpm = 15;
const int kNapMergeHrSpikeSec = 5 * 60;

/// Most of the gap the wrist may be moving for.
const double kNapMergeMaxMovingFraction = 0.35;

/// Most steps the gap may hold, where the band counts them.
const int kNapMergeMaxSteps = 40;

/// A hole in the record this long cannot be called calm.
const int kNapMergeMaxHoleSec = 5 * 60;

/// Share of the gap that must carry a heart rate, and a movement reading.
const double kNapMergeMinCoverage = 0.5;

/// Being up: this long with the wrist moving at least [kNapUpMovingFraction]
/// of the time, or heart rate at least [kNapUpHrRiseBpm] above the nap's.
const int kNapUpSpellSec = 20 * 60;
const double kNapUpMovingFraction = 0.5;
const double kNapUpHrRiseBpm = 8;

/// A bedtime-zone bout is released once the record runs this far past it and
/// no night has been found.
const int kNapBedtimeHoldMaxSec = 14 * 3600;

/// The bedtime zone opens this long before the usual bedtime.
const int kNapBedtimeLeadMin = 120;

/// Used until [kNapBedtimeMinNights] nights are known.
const int kNapDefaultBedtimeMin = 22 * 60 + 30;
const int kNapDefaultWakeMin = 7 * 60;
const int kNapBedtimeMinNights = 3;
const int kNapBedtimeNights = 7;

/// One detected bout, in epoch seconds.
class NapBout {
  const NapBout({
    required this.startSec,
    required this.endSec,
    required this.tstSec,
    required this.confidence,
    this.pieces = 1,
  });
  final int startSec, endSec, tstSec;
  final double confidence;

  /// How many detected bouts this one was joined from.
  final int pieces;
}

/// The day's per-second record the rules read. Parallel lists, [tsSec]
/// ascending. [hr] is 0 where no heart rate landed. [moving] is the van Hees
/// test for that second, null where gravity was not measured. [stepCount] is
/// the band's cumulative counter, -1 where it carried none.
class NapDayRecord {
  NapDayRecord({
    required this.tsSec,
    required this.hr,
    required this.moving,
    this.stepCount = const [],
  });
  final List<int> tsSec;
  final List<double> hr;
  final List<bool?> moving;
  final List<int> stepCount;

  /// First index whose second is at or after [sec].
  int indexAt(int sec) {
    var lo = 0, hi = tsSec.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (tsSec[mid] < sec) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo;
  }

  double? medianHr(int fromSec, int toSec) {
    final v = <double>[];
    for (var i = indexAt(fromSec); i < tsSec.length && tsSec[i] < toSec; i++) {
      if (hr[i] > 0) v.add(hr[i]);
    }
    if (v.isEmpty) return null;
    v.sort();
    final m = v.length ~/ 2;
    return v.length.isOdd ? v[m] : (v[m - 1] + v[m]) / 2;
  }

  /// Whether some [kNapUpSpellSec] stretch inside [fromSec, toSec) shows the
  /// wearer up, against [restHr] (the nap's own heart rate).
  bool hasUpSpell(int fromSec, int toSec, double? restHr) {
    for (var s = fromSec; s + kNapUpSpellSec <= toSec; s += 60) {
      final e = s + kNapUpSpellSec;
      var measured = 0, moved = 0;
      for (var i = indexAt(s); i < tsSec.length && tsSec[i] < e; i++) {
        final m = moving[i];
        if (m == null) continue;
        measured++;
        if (m) moved++;
      }
      // Half the stretch must be measured for either answer to mean anything.
      if (measured >= kNapUpSpellSec * kNapMergeMinCoverage &&
          moved / measured >= kNapUpMovingFraction) {
        return true;
      }
      final med = medianHr(s, e);
      if (restHr != null && med != null && med >= restHr + kNapUpHrRiseBpm) {
        return true;
      }
    }
    return false;
  }
}

bool _overlapsAny(int s, int e, List<List<int>> spans) =>
    spans.any((x) => x.length >= 2 && s < x[1] && e > x[0]);

/// Whether the time between [a] and [b] was calm enough for them to be one
/// nap. [blocked] holds spans nothing is joined across: workouts, charging,
/// off-wrist time and naps the wearer already decided.
bool napGapIsCalm(
  NapBout a,
  NapBout b,
  NapDayRecord d, {
  List<List<int>> blocked = const [],
}) {
  final gap = b.startSec - a.endSec;
  if (gap < 0 || gap > kNapMergeMaxGapSec) return false;
  if (b.endSec - a.startSec > kMaxNapSec) return false;
  if (gap == 0) return true;
  if (_overlapsAny(a.endSec, b.startSec, blocked)) return false;

  final lo = d.indexAt(a.endSec), hi = d.indexAt(b.startSec);
  // A hole anywhere from the last second of [a] to the first of [b].
  for (var i = lo > 0 ? lo : 1; i <= hi && i < d.tsSec.length; i++) {
    if (d.tsSec[i] - d.tsSec[i - 1] > kNapMergeMaxHoleSec) return false;
  }

  var hrN = 0, measured = 0, moved = 0, steps = 0;
  int? lastSteps;
  for (var i = lo; i < hi; i++) {
    if (d.hr[i] > 0) hrN++;
    final m = d.moving[i];
    if (m != null) {
      measured++;
      if (m) moved++;
    }
    final c = i < d.stepCount.length ? d.stepCount[i] : -1;
    if (c >= 0) {
      // A fall is the counter wrapping or resetting, not steps taken back.
      if (lastSteps != null && c > lastSteps) steps += c - lastSteps;
      lastSteps = c;
    }
  }
  if (hrN < gap * kNapMergeMinCoverage) return false;
  if (measured < gap * kNapMergeMinCoverage) return false;
  if (moved / measured > kNapMergeMaxMovingFraction) return false;
  if (steps > kNapMergeMaxSteps) return false;

  // The bouts' own heart rate is the reference: "resting" for this person,
  // this afternoon.
  final ref = _medianOf([
    for (var i = d.indexAt(a.startSec); i < lo; i++)
      if (d.hr[i] > 0) d.hr[i],
    for (var i = hi; i < d.tsSec.length && d.tsSec[i] < b.endSec; i++)
      if (d.hr[i] > 0) d.hr[i],
  ]);
  final gapHr = d.medianHr(a.endSec, b.startSec);
  if (ref == null || gapHr == null) return false;
  if (gapHr > ref + kNapMergeHrRiseBpm) return false;
  // A sustained climb, on a running sum over the gap's heart-rate seconds.
  var sum = 0.0, n = 0, tail = lo;
  for (var i = lo; i < hi; i++) {
    if (d.hr[i] > 0) {
      sum += d.hr[i];
      n++;
    }
    while (d.tsSec[i] - d.tsSec[tail] >= kNapMergeHrSpikeSec) {
      if (d.hr[tail] > 0) {
        sum -= d.hr[tail];
        n--;
      }
      tail++;
    }
    if (d.tsSec[i] - d.tsSec[tail] >= kNapMergeHrSpikeSec - 1 &&
        n >= kNapMergeHrSpikeSec * kNapMergeMinCoverage &&
        sum / n > ref + kNapMergeHrSpikeBpm) {
      return false;
    }
  }
  // Up and about for twenty minutes is getting up, however calm the rest was.
  if (d.hasUpSpell(a.endSec, b.startSec, ref)) return false;
  return true;
}

double? _medianOf(List<double> v) {
  if (v.isEmpty) return null;
  v.sort();
  final m = v.length ~/ 2;
  return v.length.isOdd ? v[m] : (v[m - 1] + v[m]) / 2;
}

/// Joins neighbouring [bouts] (sorted by start) across calm gaps. The joined
/// nap runs from the first start to the last end; time asleep is the sum of
/// the pieces, so the gap counts as in bed but awake; confidence is the
/// lowest of the pieces.
List<NapBout> mergeNapBouts(
  List<NapBout> bouts,
  NapDayRecord d, {
  List<List<int>> blocked = const [],
}) {
  final out = <NapBout>[];
  for (final b in bouts) {
    if (out.isNotEmpty && napGapIsCalm(out.last, b, d, blocked: blocked)) {
      final a = out.removeLast();
      out.add(NapBout(
        startSec: a.startSec,
        endSec: b.endSec,
        tstSec: a.tstSec + b.tstSec,
        confidence: a.confidence < b.confidence ? a.confidence : b.confidence,
        pieces: a.pieces + b.pieces,
      ));
    } else {
      out.add(b);
    }
  }
  return out;
}

/// Whether the record after [bout] shows the wearer clearly up: twenty
/// minutes of movement, or of heart rate back above the nap's. Looks no
/// further than [untilSec] (the next bout, or the end of the record).
bool napClearlyUpAfter(NapBout bout, NapDayRecord d, int untilSec) =>
    d.hasUpSpell(bout.endSec, untilSec,
        d.medianHr(bout.startSec, bout.endSec));

/// The usual bedtime and wake, as local minutes of the day.
typedef UsualNight = ({int bedMin, int wakeMin});

/// The median bedtime and wake over [nights] (local onset and wake of recent
/// main sleeps, newest last). Falls back to 22:30 and 07:00 below
/// [kNapBedtimeMinNights] nights.
UsualNight usualNight(List<({DateTime onset, DateTime wake})> nights) {
  final recent = nights.length > kNapBedtimeNights
      ? nights.sublist(nights.length - kNapBedtimeNights)
      : nights;
  if (recent.length < kNapBedtimeMinNights) {
    return (bedMin: kNapDefaultBedtimeMin, wakeMin: kNapDefaultWakeMin);
  }
  int med(List<int> v) {
    v.sort();
    final m = v.length ~/ 2;
    return v.length.isOdd ? v[m] : ((v[m - 1] + v[m]) / 2).round();
  }

  // A bedtime after midnight sorts after 23:59, not before 00:01.
  final beds = [
    for (final n in recent)
      (n.onset.hour * 60 + n.onset.minute) +
          (n.onset.hour < 12 ? 24 * 60 : 0),
  ];
  final wakes = [for (final n in recent) n.wake.hour * 60 + n.wake.minute];
  return (bedMin: med(beds) % (24 * 60), wakeMin: med(wakes));
}

/// Whether local time [t] falls in the bedtime zone: from
/// [kNapBedtimeLeadMin] before the usual bedtime until the usual wake.
bool inBedtimeZone(DateTime t, UsualNight usual) {
  const day = 24 * 60;
  final m = t.hour * 60 + t.minute;
  final open = (usual.bedMin - kNapBedtimeLeadMin) % day;
  final close = usual.wakeMin % day;
  if (open == close) return false;
  return open < close ? (m >= open && m < close) : (m >= open || m < close);
}

/// What one derive pass does with the day's nap candidates.
class NapReviewPlan {
  const NapReviewPlan({
    required this.offer,
    required this.notify,
    required this.autoLog,
  });

  /// Candidates that go to the review list.
  final List<Map<String, dynamic>> offer;

  /// The ones "Did you nap?" may be asked about.
  final List<Map<String, dynamic>> notify;

  /// The ones the opt-in setting may log without asking.
  final List<Map<String, dynamic>> autoLog;
}

/// Key a candidate carries out of the compute isolate saying the wearer was
/// clearly up after it. Stripped before the candidate is stored.
const String kNapUpAfterKey = 'up_after';

/// Sorts the day's [candidates] into what is offered, asked about and logged.
///
/// A candidate starting in the bedtime zone is HELD (not offered at all)
/// until its night is worked out: [nightKnown] says whether the main sleep
/// that could contain it has been saved, and the hold also ends once the
/// record runs [kNapBedtimeHoldMaxSec] past it. Once released it is offered
/// quietly: never notified, never logged without asking. A candidate inside
/// the night never gets here: the derive pass and the review store both drop
/// it against the saved window.
///
/// Outside the zone a candidate is offered at once, and asked about or
/// logged only once the wearer was clearly up after it. One nothing can be
/// joined to any more (the record runs [kNapMergeMaxGapSec] past it) may be
/// logged too, but is not asked about.
NapReviewPlan planNapReview(
  List<Map<String, dynamic>> candidates, {
  required UsualNight usual,
  required bool Function(int startSec) nightKnown,
  required int dataNowSec,
}) {
  final offer = <Map<String, dynamic>>[];
  final notify = <Map<String, dynamic>>[];
  final autoLog = <Map<String, dynamic>>[];
  for (final raw in candidates) {
    final c = Map<String, dynamic>.from(raw);
    final upAfter = c.remove(kNapUpAfterKey) == true;
    final start = (c['start'] as num).toInt();
    final end = (c['end'] as num).toInt();
    final bedtime = inBedtimeZone(
        DateTime.fromMillisecondsSinceEpoch(start * 1000), usual);
    if (bedtime) {
      if (nightKnown(start) || dataNowSec >= end + kNapBedtimeHoldMaxSec) {
        offer.add(c);
      }
      continue;
    }
    offer.add(c);
    if (upAfter) notify.add(c);
    if (upAfter || dataNowSec >= end + kNapMergeMaxGapSec) autoLog.add(c);
  }
  return NapReviewPlan(offer: offer, notify: notify, autoLog: autoLog);
}
