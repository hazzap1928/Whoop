// EARLY ESTIMATES — a recovery score and a day strain for the first fortnight.
//
// The real scores wait for a personal baseline: recovery needs 14 earlier
// nights of each input (`readinessCompositeMinBaseline`), strain needs three
// earlier days of her quiet waking level (`quietHrrMinDays`). Until then Today
// used to show "Learning your usual". These two functions give a number from
// the first night instead, clearly labelled as an early estimate.
//
// IN PLAIN ENGLISH
//
//   Early recovery. Last night's HRV (ln RMSSD), resting heart rate and
//   breathing rate are each compared with a "usual": a typical value for her
//   age and sex, counted as if it were [kEarlyPriorNights] nights, averaged
//   with however many nights of her own she has. A night with no reading for
//   one input simply does not count towards that input's average. Each
//   difference is divided by a TYPICAL NIGHT-TO-NIGHT SPREAD (not her own,
//   which two near-identical nights would make absurdly small), capped at
//   ±[kEarlyZCap], and combined with the engine's own disclosed weights
//   (`combineReadinessZ`: HRV + resting HR 0.70, breathing 0.20). The result
//   goes through the SAME curve the real score uses before it is calibrated
//   (`calibratedReadinessScore` with no history), so the hand-over on the
//   first real night does not jump. Held between 10 and 95: an estimate this
//   early has no business saying 2 or 99.
//
//   Early strain. The engine's own strain maths (`strainScoreFromSeries`),
//   with the one missing piece — her quiet waking level — taken as the median
//   of whatever earlier days she has, or the package's population figure
//   (`quietWakingHrr`, 0.20 of heart-rate reserve) on day one. Like the
//   real strain, it is never shown below a logged workout's own strain: the
//   same floor (`DerivationEngine.strainFlooredAtSessions`) lifts it.
//
// WHAT THESE ARE NOT. Never the real `readiness` or `strain`: they are worked
// out when a screen loads, from numbers already stored, and never written to
// `day_result`, `metric_series`, the backup, the widgets, or the readiness_z
// history. They exist only while the real one is absent for a baseline reason.

import 'dart:convert';
import 'dart:math' as math;

import 'package:openstrap_analytics/onehz.dart' as ana;

import 'derivation_engine.dart' show DerivationEngine;
import 'profile.dart' show workoutSex;

/// How many nights the population "usual" counts for in the blend.
const double kEarlyPriorNights = 2;

/// Cap on each input's z. A first-fortnight comparison against a blended
/// usual cannot support anything stronger.
const double kEarlyZCap = 2.5;

/// The early score's floor and ceiling.
const double kEarlyScoreMin = 10, kEarlyScoreMax = 95;

/// Typical NIGHT-TO-NIGHT spreads within one person (not between people),
/// used as the scale for every early z. Roughly what one person's nightly
/// values move by on ordinary nights: ln RMSSD ~0.20 (about ±20 % RMSSD),
/// lowest-30-minute sleeping heart rate ~3 bpm, sleeping breathing rate
/// ~0.6 breaths/min.
const double kEarlyLnRmssdSpread = 0.20;
const double kEarlyRhrSpread = 3.0;
const double kEarlyRespSpread = 0.6;

/// A typical nightly RMSSD (ms) for an adult of [age]: about 70 ms at 20,
/// falling about 1 ms a year, kept within 25–80 ms. Returned as ln RMSSD. Sex
/// makes little consistent difference to nocturnal RMSSD, so none is applied.
double typicalLnRmssd(num age) =>
    math.log((70 - (age - 20) * 1.0).clamp(25, 80).toDouble());

/// A typical lowest-30-minute sleeping heart rate (bpm): women run a few
/// beats higher than men. Age moves it little in adults.
double typicalSleepRhr(String? sex) => switch (workoutSex(sex)) {
      'female' => 58.0,
      'male' => 55.0,
      _ => 56.5,
    };

/// A typical sleeping breathing rate (breaths/min).
double typicalSleepResp(String? sex) => switch (workoutSex(sex)) {
      'female' => 15.0,
      'male' => 14.5,
      _ => 14.75,
    };

/// One early figure and where it is in the learning period: [step] of [need]
/// (night 3 of 14, day 1 of 3).
class EarlyFigure {
  final double value;
  final int step;
  final int need;
  const EarlyFigure(this.value, {required this.step, required this.need});

  Map<String, dynamic> toJson() => {
        'value': value,
        'step': step,
        'need': need,
      };

  static EarlyFigure? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final v = raw['value'], s = raw['step'], n = raw['need'];
    if (v is! num || s is! num || n is! num) return null;
    return EarlyFigure(v.toDouble(), step: s.toInt(), need: n.toInt());
  }
}

/// The blended usual: [typical] counted as [kEarlyPriorNights] nights,
/// averaged with her own [history] (nights with no reading are simply not in
/// it — never filled in).
double blendedUsual(double typical, List<double> history) {
  final own = [for (final v in history) if (v.isFinite) v];
  final sum = own.fold(0.0, (a, b) => a + b);
  return (kEarlyPriorNights * typical + sum) / (kEarlyPriorNights + own.length);
}

double _cappedZ(double value, double usual, double spread) =>
    ((value - usual) / spread).clamp(-kEarlyZCap, kEarlyZCap).toDouble();

/// The early recovery result: the 0–100 score and the composite z behind it.
typedef EarlyRecoveryScore = ({
  double score,
  double z,
  Map<String, double> contributions,
});

/// Early recovery for one settled night. Null when fewer than two inputs are
/// present (the engine's own rule: one input is not a composite), or with no
/// age to set a typical HRV against.
EarlyRecoveryScore? earlyRecovery({
  required double? lnRmssd,
  required double? rhr,
  required double? resp,
  List<double> lnRmssdHistory = const [],
  List<double> rhrHistory = const [],
  List<double> respHistory = const [],
  required num? age,
  required String? sex,
}) {
  if (age == null || !age.isFinite || age <= 0) return null;
  final hrv = ana.hrvInput(null, const []);
  final rhrIn = ana.rhrInput(null, const []);
  final resIn = ana.respInput(null, const []);
  final parts = <({String label, double weight, double orientedZ})>[];
  if (lnRmssd != null && lnRmssd.isFinite) {
    final z = _cappedZ(lnRmssd, blendedUsual(typicalLnRmssd(age), lnRmssdHistory),
        kEarlyLnRmssdSpread);
    parts.add((label: hrv.label, weight: hrv.weight, orientedZ: hrv.goodSign * z));
  }
  if (rhr != null && rhr.isFinite && rhr > 0) {
    final z = _cappedZ(
        rhr, blendedUsual(typicalSleepRhr(sex), rhrHistory), kEarlyRhrSpread);
    parts.add(
        (label: rhrIn.label, weight: rhrIn.weight, orientedZ: rhrIn.goodSign * z));
  }
  if (resp != null && resp.isFinite && resp > 0) {
    final z = _cappedZ(
        resp, blendedUsual(typicalSleepResp(sex), respHistory), kEarlyRespSpread);
    parts.add(
        (label: resIn.label, weight: resIn.weight, orientedZ: resIn.goodSign * z));
  }
  final combined = ana.combineReadinessZ(parts);
  if (parts.length < ana.readinessCompositeMinInputs ||
      combined.weightSum < ana.readinessCompositeMinWeight) {
    return null;
  }
  // The real score's own curve before calibration: logistic(z).
  final raw = ana.calibratedReadinessScore(combined.z, const []).score;
  return (
    score: raw.clamp(kEarlyScoreMin, kEarlyScoreMax).toDouble(),
    z: combined.z,
    contributions: combined.contributions,
  );
}

/// The quiet waking level an early strain is priced against: the median of
/// her earlier days' levels when she has any, else the population figure.
double earlyQuietLevel(List<double> priorDailyLevels) {
  final valid = [
    for (final q in priorDailyLevels)
      if (q.isFinite && q > 0 && q <= ana.maxQuietHrr) q,
  ];
  if (valid.isEmpty) return ana.quietWakingHrr;
  final w = valid.length > ana.quietHrrWindowDays
      ? valid.sublist(valid.length - ana.quietHrrWindowDays)
      : valid;
  return ana.median(w)!;
}

/// Early day strain (0–21) from per-minute waking heart rate. Null when any
/// input the real strain also needs is missing (no waking minutes, resting
/// HR, max HR or sex) — those keep today's behaviour.
///
/// [sessions] are the day's stored workout rows (`LocalDb.sessionsInRange`):
/// the figure is raised to the highest strain of a finished, non-private one,
/// by the very function the real strain uses, so a logged strain-8 run never
/// sits under an early strain-3 day. A null estimate stays null.
double? earlyStrain({
  required List<double> wakeHrPerMin,
  required double? restingHr,
  required double? maxHr,
  required String? sex,
  List<double> priorQuietLevels = const [],
  List<Map<String, dynamic>> sessions = const [],
}) {
  if (wakeHrPerMin.isEmpty || restingHr == null || maxHr == null || sex == null) {
    return null;
  }
  final m = ana.strainScoreFromSeries(
    wakeHrPerMin,
    restingHr: restingHr,
    maxHr: maxHr,
    quietHrr: earlyQuietLevel(priorQuietLevels),
    sex: workoutSex(sex) == 'female' ? ana.Sex.female : ana.Sex.male,
    quietSettled: false,
  );
  return DerivationEngine.strainFlooredAtSessions(
      m.present ? m.value : null, sessions);
}

/// The waking minutes of a stored day: its per-minute `hr_curve` points
/// (`{t: epoch s, v: bpm}`) with every minute inside a sleep window dropped —
/// the same "day minus sleep" the pipeline prices strain over.
List<double> wakeMinutesFromCurve(
  List<Object?> hrCurve,
  List<({int startSec, int endSec})> sleepWindows,
) {
  bool asleep(int t) =>
      sleepWindows.any((w) => t >= w.startSec && t < w.endSec);
  return [
    for (final p in hrCurve)
      if (p is Map && p['t'] is num && p['v'] is num)
        if ((p['v'] as num) > 0 && !asleep((p['t'] as num).toInt()))
          (p['v'] as num).toDouble(),
  ];
}

/// A stored `day_result.window_json` (`{onset_ms, offset_ms, …}`, possibly
/// wrapped in an envelope's `value`) as epoch seconds, or null.
({int startSec, int endSec})? sleepWindowFromJson(String? raw) {
  if (raw == null || raw.isEmpty) return null;
  Object? decoded;
  try {
    decoded = jsonDecode(raw);
  } on FormatException {
    return null;
  }
  if (decoded is! Map) return null;
  final env = decoded['value'];
  final v = env is Map ? env : decoded;
  final on = v['onset_ms'], off = v['offset_ms'];
  if (on is! num || off is! num) return null;
  final start = (on / 1000).round(), end = (off / 1000).round();
  return start > 0 && end > start ? (startSec: start, endSec: end) : null;
}
