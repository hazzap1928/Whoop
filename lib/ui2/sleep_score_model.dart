// sleep_score_model.dart — the EmmaFit sleep score (snag H2), as data.
//
// PURE. No clock, no I/O, no widgets, no l10n: fixed inputs in, a score out,
// so every rule below is a unit test. [SleepScoreBook] gathers the inputs.
//
// A 0–100 score of our own, built in the app layer from numbers the engine
// already stores. It replaces "% of need" (which read 107 % on a long night)
// as the headline on the Sleep ring, the Today sleep ring and Trends.
//
//   hours vs need   55 %   asleep ÷ need, capped at 100 %
//   efficiency      20 %   70 % or less → 0, 95 % or more → 100, linear between
//   consistency     15 %   this night's sleep/wake agreement with the night
//                          before (the regularity index pair): 60 → 0, 90 → 100
//   sleep stress    10 %   the overnight Baevsky stress index: under 150
//                          (Baevsky's low/normal) → 100, falling to 0 at 500
//
// A part with no figure drops out and the others are re-weighted. Hours vs
// need is never missing: until a need is learned the score runs against the
// standard 8 h starting need, labelled as an EmmaFit estimate.
//
// Never above 100. In the first [kSleepScoreEstimateNights] nights, or while
// the need is the 8 h starting figure, it is an "EmmaFit estimate" and is
// capped at 99.
//
// Sleep stages are deliberately NOT an ingredient: Deep is a low-confidence
// wrist overlay and the stage minutes can still shift during the morning.

import 'dart:math' as math;

import 'sleep_ring_model.dart' show kDefaultSleepTargetMin;

const double kSleepScoreWeightHours = .55;
const double kSleepScoreWeightEfficiency = .20;
const double kSleepScoreWeightConsistency = .15;
const double kSleepScoreWeightStress = .10;

/// Nights during which the score is labelled an EmmaFit estimate and can't
/// reach 100.
const int kSleepScoreEstimateNights = 14;

/// The highest an estimate can show.
const int kSleepScoreEstimateCap = 99;

/// The standard starting need, used only until EmmaFit learns hers.
const int kSleepScoreStartingNeedMin = kDefaultSleepTargetMin;

enum SleepScorePartKind { hours, consistency, efficiency, stress }

/// Where a part's 0–100 value sits. Low under 70, Fair 70–89, Good 90+.
enum SleepScoreLevel { low, fair, good }

SleepScoreLevel sleepScoreLevelOf(int v) => v >= 90
    ? SleepScoreLevel.good
    : v >= 70
        ? SleepScoreLevel.fair
        : SleepScoreLevel.low;

/// One row of the breakdown. [value] is null when that ingredient had no
/// figure for the night (then it took no part in the score).
class SleepScorePart {
  final SleepScorePartKind kind;
  final int? value;
  final double weight;
  const SleepScorePart(this.kind, this.value, this.weight);

  SleepScoreLevel? get level => value == null ? null : sleepScoreLevelOf(value!);
}

class SleepScore {
  /// 0–100, never above [kSleepScoreEstimateCap] while [estimate].
  final int score;

  /// "EmmaFit estimate": first fortnight, or the need is the starting 8 h.
  final bool estimate;

  final int asleepMin;
  final int needMin;

  /// [needMin] is the standard starting need, not one learned for her.
  final bool needIsDefault;

  /// Hours vs need, consistency, efficiency, stress, in that order.
  final List<SleepScorePart> parts;

  const SleepScore({
    required this.score,
    required this.estimate,
    required this.asleepMin,
    required this.needMin,
    required this.needIsDefault,
    required this.parts,
  });

  /// Asleep minus need, minutes: positive is more than needed.
  int get diffMin => asleepMin - needMin;

  SleepScorePart part(SleepScorePartKind k) =>
      parts.firstWhere((p) => p.kind == k);
}

double _clamp01(double x) => x.isNaN ? 0 : x.clamp(0.0, 1.0);
bool _ok(num? v) => v != null && v.isFinite;

double efficiencyPart(double pct) => _clamp01((pct - 70) / (95 - 70));
double consistencyPart(double sri) => _clamp01((sri - 60) / (90 - 60));
double stressPart(double si) =>
    si < 150 ? 1.0 : _clamp01(1 - (si - 150) / (500 - 150));

/// The night's score, or null when there is no night (nothing asleep).
///
/// [needMin] null or unusable → the [kSleepScoreStartingNeedMin] starting
/// need, flagged. [efficiencyPct] is whole percent (0–100). [consistency] is
/// the 0–100 regularity pair for this night. [stressSi] is the raw Baevsky
/// stress index. [nightNumber] counts this install's nights, 1 = the first.
SleepScore? sleepScore({
  required num asleepMin,
  num? needMin,
  double? efficiencyPct,
  double? consistency,
  double? stressSi,
  required int nightNumber,
}) {
  if (!asleepMin.isFinite || asleepMin.round() <= 0) return null;
  final learned = _ok(needMin) && needMin!.round() > 0;
  final need = learned ? needMin.round() : kSleepScoreStartingNeedMin;
  final asleep = asleepMin.round();

  final hours = _clamp01(asleep / need);
  final eff = _ok(efficiencyPct) ? efficiencyPart(efficiencyPct!) : null;
  final cons = _ok(consistency) ? consistencyPart(consistency!) : null;
  final stress = _ok(stressSi) && stressSi! > 0 ? stressPart(stressSi) : null;

  final raw = <(SleepScorePartKind, double?, double)>[
    (SleepScorePartKind.hours, hours, kSleepScoreWeightHours),
    (SleepScorePartKind.consistency, cons, kSleepScoreWeightConsistency),
    (SleepScorePartKind.efficiency, eff, kSleepScoreWeightEfficiency),
    (SleepScorePartKind.stress, stress, kSleepScoreWeightStress),
  ];
  var sum = 0.0, weights = 0.0;
  for (final (_, v, w) in raw) {
    if (v == null) continue;
    sum += v * w;
    weights += w;
  }
  final estimate = !learned || nightNumber <= kSleepScoreEstimateNights;
  var score = math.min(100, (100 * sum / weights).round());
  if (estimate) score = math.min(score, kSleepScoreEstimateCap);

  return SleepScore(
    score: score,
    estimate: estimate,
    asleepMin: asleep,
    needMin: need,
    needIsDefault: !learned,
    parts: [
      for (final (k, v, w) in raw)
        SleepScorePart(k, v == null ? null : (v * 100).round(), w),
    ],
  );
}
