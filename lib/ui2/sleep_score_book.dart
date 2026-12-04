// sleep_score_book.dart — gathers each night's sleep score inputs (snag H2).
//
// READ ONLY. Everything here is a figure the engine already stores; nothing is
// written and nothing in the engine changes:
//
//   * time asleep, efficiency, stress — `metric_series` via `getChart`
//     ('sleep', 'efficiency', 'stress'), one row per day
//   * the need saved for each day — `metric_series` 'sleep_need_min'
//   * consistency — the cross-day rollup's regularity pairs, one per night
//
// The pure scoring lives in sleep_score_model.dart.

import 'dart:math' as math;

import '../compute/onehz_pipeline.dart'
    show kStressScoreCeilingSi, kStressScoreFloorSi;
import '../data/day_label.dart';
import '../data/local_repository.dart';
import 'sleep_score_model.dart';

/// The raw Baevsky stress index behind a stored 0–100 stress score: the exact
/// inverse of the pipeline's `stressScoreFromSi`. Only scores strictly inside
/// (0, 100) invert; the ends were clamped and no longer say which SI they were.
double? stressSiFromScore(double? score) {
  if (score == null || !score.isFinite) return null;
  final lo = math.log(kStressScoreFloorSi), hi = math.log(kStressScoreCeilingSi);
  if (score >= 100) return kStressScoreCeilingSi;
  if (score <= 0) return kStressScoreFloorSi;
  return math.exp(lo + score / 100 * (hi - lo));
}

class SleepScoreBook {
  /// Day label → value. Asleep in minutes, efficiency whole %, stress the
  /// stored 0–100 score, need minutes, consistency 0–100.
  final Map<String, double> asleep, efficiency, stress, need, consistency;

  /// Today's live need from the cross-day rollup (minutes), used only for
  /// today when no need was saved for it or the day before.
  final double? liveNeedMin;

  /// Today's label, injectable for tests.
  final String today;

  const SleepScoreBook({
    this.asleep = const {},
    this.efficiency = const {},
    this.stress = const {},
    this.need = const {},
    this.consistency = const {},
    this.liveNeedMin,
    required this.today,
  });

  static const empty = SleepScoreBook(today: '');

  /// One chart's points keyed by their LOCAL day (points are stamped at local
  /// noon).
  static Map<String, double> byDay(Object? chart) {
    final pts = chart is Map ? chart['points'] : null;
    if (pts is! List) return const {};
    return {
      for (final e in pts)
        if (e is Map && e['v'] is num && e['t'] is num)
          dayLabelOf(DateTime.fromMillisecondsSinceEpoch(
                  (e['t'] as num).round() * 1000)):
              (e['v'] as num).toDouble(),
    };
  }

  /// The regularity pairs out of a `getInsights()` result: date → 0–100.
  static Map<String, double> consistencyOf(Map<String, dynamic>? insights) {
    var reg = insights?['regularity'];
    if (reg is Map && reg['value'] is Map) reg = reg['value'];
    final pairs = reg is Map ? reg['pairs'] : null;
    if (pairs is! List) return const {};
    return {
      for (final p in pairs)
        if (p is Map && p['date'] is String && p['sri'] is num)
          p['date'] as String: (p['sri'] as num).toDouble(),
    };
  }

  static double? liveNeedOf(Map<String, dynamic>? insights) {
    final coach = insights?['sleep_coach'];
    var need = coach is Map ? coach['need'] : null;
    if (need is Map && need['value'] is Map) need = need['value'];
    final sec = need is Map ? need['need_sec'] : null;
    return sec is num && sec.isFinite && sec > 0 ? sec / 60 : null;
  }

  /// Reads the four series and the rollup. A series that fails to read costs
  /// its own ingredient only; [insights] can be passed when the caller already
  /// has it.
  static Future<SleepScoreBook> load(LocalRepository repo,
      {Map<String, dynamic>? insights, String? today}) async {
    Future<Map<String, double>> series(String key) async {
      try {
        return byDay(await repo.getChart(key));
      } catch (_) {
        return const {};
      }
    }

    Map<String, dynamic>? cd = insights;
    if (cd == null) {
      try {
        cd = await repo.getInsights();
      } catch (_) {}
    }
    return SleepScoreBook(
      asleep: await series('sleep'),
      efficiency: await series('efficiency'),
      stress: await series('stress'),
      need: await series('sleep_need_min'),
      consistency: consistencyOf(cd),
      liveNeedMin: liveNeedOf(cd),
      today: today ?? todayLabel(),
    );
  }

  /// This night's place in the install: stored nights before [day], plus one.
  int nightNumber(String day) =>
      asleep.keys.where((d) => d.compareTo(day) < 0).length + 1;

  /// The need [day]'s night is judged against: the need going INTO the night
  /// (saved the day before), else the one saved that day, else — for today
  /// only — the live estimate. Null means none was learned yet: the model
  /// then uses the standard starting need.
  double? needFor(String day) {
    final prev = dayLabelBefore(day, 1);
    return (prev == null ? null : need[prev]) ??
        need[day] ??
        (day == today ? liveNeedMin : null);
  }

  /// [day]'s score. [asleepMin] / [efficiencyPct] override the stored figures
  /// when the caller holds the night itself (so the ring and the tiles beside
  /// it agree to the minute).
  SleepScore? scoreFor(String day, {num? asleepMin, double? efficiencyPct}) {
    final a = asleepMin ?? asleep[day];
    if (a == null) return null;
    return sleepScore(
      asleepMin: a,
      needMin: needFor(day),
      efficiencyPct: efficiencyPct ?? efficiency[day],
      consistency: consistency[day],
      stressSi: stressSiFromScore(stress[day]),
      nightNumber: nightNumber(day),
    );
  }
}
