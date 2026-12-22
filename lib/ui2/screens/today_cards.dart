// TODAY — the EmmaFit pieces of ../design/mockups/01-Today.html.
//
// Everything here RENDERS; nothing here computes a metric. Every number comes
// off the same envelopes and series the rest of the app reads (`getToday`,
// `getChart`, the day bundle's personal `baselines`), and every "usual range"
// is [usualRangeFor] — the one the Trends charts draw — so Today cannot
// disagree with the chart a tap away. A reading that does not exist renders as
// "—" or not at all, never as a sample number.
//
// The screen that assembles these lives in home_screen.dart, which also owns
// the one timer (the live heart-rate window), because that file is the only
// screen allowed a raw Duration.

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';

import '../../data/local_repository.dart';
import '../../l10n/app_localizations.dart';
import '../../l10n/decimal_text.dart';
import '../../models/activity_suggestion.dart';
import '../../models/metric.dart';
import '../../state/app_state.dart';
import '../../state/clock_format.dart' show formatClockOf;
import '../activity/catalogue.dart' show Activity, activityByName;
import '../../state/units_controller.dart';
import '../skeleton/guide_plot.dart' show GuideDecoration;
import '../ui2.dart';
import 'home_screen.dart'
    show
        clock,
        deviceBatteryOf,
        go,
        heldOverNightOf,
        hm,
        lowBattery,
        metricOf,
        pointsOf,
        thousands;
import 'detected_activities.dart' show DetectedActivitiesCard;
import 'stress_screen.dart' show StressScreen;
import 'wellness_screen.dart' show stressLevelLabel;
import 'health_trend.dart' show HealthTrendScreen;
import 'workout_screen.dart' show TodayWorkout;

/// Copy the EmmaFit Today screen adds that has no catalogue entry yet. UK
/// English only for now (this is a one-person app); every label that already
/// had a translated entry reads through [AppLocalizations] instead. Kept in one
/// place so it can be moved into the ARB files in one go.
class TodayCopy {
  TodayCopy._();
  static const healthMonitor = 'Health monitor';
  static const stressMonitor = 'Stress monitor';
  static const liveHeartRate = 'Live heart rate';
  static const workouts = 'Workouts';
  static const startWorkout = 'Start workout';
  static const autoDetected = 'AUTO-DETECTED';
  static const whatWasIt = 'What was it?';
  static const other = 'Other…';
  static const noWorkoutsYet = 'No workouts yet today.';
  static const calories = 'Active calories';
  static const kcalSoFar = 'kcal from activity so far';
  static String withResting(String total) => '$total kcal with resting burn';
  static const recommendedBedtime = 'Recommended bedtime';
  static const lastNight = 'Last night';
  static const allNormal = 'All normal';
  static const notMeasured = 'Not measured last night';
  static const waitingForNight = 'Waiting for last night';
  static const learningUsual = 'Learning your usual ranges';
  // First-fortnight early estimates (compute/early_estimates.dart).
  static String earlyNight(int n, int need) =>
      'Early estimate · night $n of $need';
  static String earlyDay(int n, int need) => 'Early estimate · day $n of $need';
  static const earlyShort = 'Early estimate';
  static const earlyRecoveryBody =
      'This early estimate compares last night with typical values for your '
      'age and your nights so far, and gets accurate after about 2 weeks.';
  static const earlyStrainBody =
      'This early estimate uses a typical resting level until EmmaFit learns '
      'yours, and gets accurate after about 2 weeks.';
  static const stillLearning = 'still learning';
  static const tapToUpdate = 'tap to update';
  static const tapForReading = 'Tap to take a reading';
  static const liveNow = 'Live now · tap to stop';
  static const connecting = 'Listening for your band…';
  static const noStressReading = 'No reading last night';
  static const close = 'Close';
  static const notMeasuredShort = 'Not measured';
  static const notYet = 'Not yet';
  static const notRecorded = 'Not recorded';
  static const motionOff = 'Motion access is off';
  static const openSettings = 'Open Settings';
  static const healthFootnote =
      'Green dot = within your usual range. Amber = outside it in a direction '
      'worth watching. Grey = outside it, but not a concern. Readings the band '
      'could not take last night are left out.';
  static const noEstimate = 'No estimate';

  static const skinNormal = 'Normal';
  static const skinUsual = 'Compared with your usual nights';

  static String inRange(int n, int of) => '$n of $of fine';
  static String yourUsual(String range) => 'Your usual: $range';
  static String lastChecked(String time) => 'Last checked $time · $tapToUpdate';
  static String measuredWhileAsleep(String from, String to) =>
      'Last night · measured while you slept, $from – $to';
  static String looksLike(String what) => 'Looks like $what';
  static String need(String h) => 'Need $h';
  static String strainTarget(String lo, String hi) => 'Target strain $lo–$hi';
  static String goalPct(int pct, String goal) => '$pct% of $goal';

  /// One line about the day's recovery, keyed by [readinessBand]'s tier.
  static String recoveryLine(int tier) => switch (tier) {
        3 => "You're well recovered. A good day to push, if you want to.",
        2 => 'Steady recovery. A normal day suits you.',
        1 => "Recovery's a little low today. Keep it gentle.",
        0 => 'Your body is asking for rest today.',
        _ => '',
      };
}

// ═══════════════════ data ═══════════════════

/// One overnight reading for the Health monitor sheet.
class VitalReading {
  /// The metric's key (MetricDetail / usualRangeFor).
  final String key;
  final String label;
  final IconData icon;

  /// The reading, or null when last night has none.
  final double? raw;
  final String unit;
  final UsualRange? band;
  final String Function(double) fmt;

  /// When set, the reading is shown as these words instead of a number and
  /// unit (skin temperature: the band's sensor has no calibrated degrees).
  final String Function(double raw, UsualRange? band)? words;

  /// Replaces the `Your usual: <range>` line when the range has no unit a
  /// person can read.
  final String? usualText;

  /// The reading in plain words, shown AFTER the usual line beside a real
  /// number and unit (skin temperature in °C: "Slightly above usual").
  /// Replaces the generic above/below word.
  final String? verdict;

  const VitalReading(this.key, this.label, this.icon, this.raw, this.unit,
      this.band, this.fmt,
      {this.words, this.usualText, this.verdict});

  bool get measured => raw != null;

  /// Inside / above / below her usual, or null when there is no reading or no
  /// usual range to judge it against.
  Side? get side => raw == null || band == null ? null : band!.side(raw!);

  /// The side of the usual range that is worth a look, per metric: a raised
  /// resting heart rate, breathing rate or skin temperature, a lowered HRV or
  /// blood oxygen. The other side (a low resting rate, a high HRV) is read
  /// neutrally. Display only: the pipeline's range is not changed.
  static const worrySide = <String, Side>{
    'resting_hr': Side.above,
    'resp_rate': Side.above,
    'hrv': Side.below,
    'skin_temp': Side.above,
    'spo2': Side.below,
  };

  /// Outside her usual in the direction worth watching (amber).
  bool get worrying => side != null && side == worrySide[key];

  /// Outside her usual, but not in a direction that is a concern (neutral).
  bool get benign => side != null && side != Side.inside && !worrying;

  String get valueText => raw == null
      ? TodayCopy.notMeasuredShort
      : (words != null ? words!(raw!, band) : fmt(raw!));

  /// [text] followed by the unit, with no space before a percent sign.
  String withUnit(String text) => unit == '%' ? '$text%' : '$text $unit';
  String? get rangeText =>
      band == null ? null : '${fmt(band!.lo)}–${fmt(band!.hi)}';
}

/// Last night's resting HR, HRV, respiratory rate, blood oxygen and skin
/// temperature, each against her own usual range; plus the stress reading.
///
/// Only TODAY'S OWN night counts. When the overnight block is held over from
/// an older night (before the morning sync), every row is empty and the tile
/// says it is waiting — the same rule Home's rings already follow.
class TodayVitals {
  final List<VitalReading> rows;
  final bool ownNight;
  final int? onsetTs, wakeTs;
  final Metric stress;

  /// The pipeline's own level for last night's score: low / normal /
  /// elevated / high. Null when there is no score.
  final String? stressLevel;
  final UsualRange? stressBand;

  const TodayVitals({
    this.rows = const [],
    this.ownNight = false,
    this.onsetTs,
    this.wakeTs,
    this.stress = Metric.empty,
    this.stressLevel,
    this.stressBand,
  });

  static const empty = TodayVitals();

  /// [sleep] is the night's `getDaySleepV2` map (onset/wake) and [heart] the
  /// day's `getDayHeart` map (baselines), both already read by the caller in
  /// its shared-decode scope; [rhr] is the gated resting rate Home holds.
  static Future<TodayVitals> load(
      LocalRepository repo,
      Map<String, dynamic> today,
      Metric rhr,
      Map<String, dynamic>? sleep,
      Map<String, dynamic>? heart,
      [AppLocalizations? l, UnitsController? units]) async {
    final own = heldOverNightOf(today) == null;
    final day = (today['status'] as Map?)?['today_day']?.toString();

    Future<T?> soft<T>(Future<T> Function() f) async {
      try {
        return await f();
      } catch (_) {
        return null;
      }
    }

    final baselines = heart?['baselines'] is Map
        ? (heart!['baselines'] as Map).cast<String, dynamic>()
        : null;
    Future<List<double>> series(String k) async {
      final pts = pointsOf(await soft(() => repo.getChart(k)));
      return [for (final p in pts) p.v];
    }

    // The newest stored point, if it is today's (blood oxygen is import-only
    // and arrives as a dated series, not on the day bundle).
    Future<double?> todaysPoint(String k) async {
      final pts = pointsOf(await soft(() => repo.getChart(k)));
      if (pts.isEmpty || day == null) return null;
      final last = pts.last;
      final at = DateTime.fromMillisecondsSinceEpoch(last.t * 1000);
      final label =
          '${at.year.toString().padLeft(4, '0')}-${at.month.toString().padLeft(2, '0')}-${at.day.toString().padLeft(2, '0')}';
      return label == day ? last.v : null;
    }

    double? v(Object? raw) => metricOf(raw).value?.toDouble();
    final hrvBlock = today['hrv'];
    final hrv = hrvBlock is Map ? (hrvBlock['rmssd'] as num?)?.toDouble() : null;

    String whole(double x) => '${x.round()}';
    String one(double x) => displayFixed(x, 1);
    String signed(double x) =>
        '${x >= 0 ? '+' : '−'}${displayFixed(x.abs(), 2)}';

    // Skin temperature in words, judged only against the same usual range the
    // dot uses (see [skinTempWords]).
    String skinWords(double x, UsualRange? b) =>
        b == null ? TodayCopy.stillLearning : skinTempWords(x, b);

    // WHOOP 4 reads in °C: the night's temperature as a number, judged
    // against the usual range of her own earlier nights, also in °C.
    final skinNight = own ? SkinTempNight.of(today['skin_temp']) : null;
    VitalReading? skinCelsius;
    if (skinNight != null) {
      final nights = await series('skin_temp_night_c');
      // The stored series ends with this night once it is banked; if it is
      // not there yet, it is added so the range is still "the nights before".
      if (nights.isEmpty || (nights.last - skinNight.tempC).abs() > 0.006) {
        nights.add(skinNight.tempC);
      }
      final band =
          skinNight.nightsNeeded > 0 ? null : skinTempUsualRange(nights);
      skinCelsius = VitalReading(
          'skin_temp',
          l?.healthRowSkinTemp ?? 'Skin temperature',
          LucideIcons.thermometer,
          skinNight.tempC,
          skinTempUnit(units),
          band,
          (x) => skinTempNumber(x, units),
          usualText: band == null && skinNight.nightsNeeded > 0
              ? skinTempNightsNeededText(skinNight.nightsNeeded)
              : null,
          verdict: band == null
              ? null
              : '${skinTempWords(skinNight.tempC, band)}'
                  '${skinNight.early ? ' · $kSkinTempEarly' : ''}');
    }
    final skinSeries =
        skinCelsius != null ? const <double>[] : await series('skin_temp_z');
    final spo2Series = await series('spo2');
    final stressSeries = await series('stress');

    final rows = [
      VitalReading(
          'resting_hr',
          l?.healthRowRestingHr ?? 'Resting heart rate',
          LucideIcons.heart,
          own ? rhr.value?.toDouble() : null,
          'bpm',
          usualRangeFor('resting_hr', const [], baselines),
          whole),
      VitalReading('hrv', l?.healthRowHrv ?? 'HRV', LucideIcons.activity,
          own ? hrv : null, 'ms', usualRangeFor('hrv', const [], baselines), whole),
      VitalReading(
          'resp_rate',
          l?.healthRowRespRate ?? 'Respiratory rate',
          LucideIcons.wind,
          own ? v(today['resp']) : null,
          'br/min',
          usualRangeFor('resp_rate', const [], baselines),
          one),
      // Blood oxygen arrives only from Apple Health. No stored point ever:
      // the row is left out, so the sheet and the count never mention it.
      if (spo2Series.isNotEmpty)
        VitalReading(
          'spo2',
          l?.wearableRowSpo2 ?? 'Blood oxygen',
          LucideIcons.droplet,
          own ? await todaysPoint('spo2') : null,
          '%',
          usualRangeFor('spo2', spo2Series, null),
          whole),
      // Another device's deviation from her own nights is in SDs, not
      // degrees, and is shown in words.
      skinCelsius ??
      VitalReading(
          'skin_temp',
          l?.healthRowSkinTemp ?? 'Skin temperature',
          LucideIcons.thermometer,
          own ? v(today['skin_temp']) : null,
          'SD',
          usualRangeFor('skin_temp_z', skinSeries, null),
          signed,
          words: skinWords,
          usualText: TodayCopy.skinUsual),
    ];

    return TodayVitals(
      rows: rows,
      ownNight: own,
      onsetTs: (sleep?['onset_ts'] as num?)?.toInt(),
      wakeTs: (sleep?['wake_ts'] as num?)?.toInt(),
      stress: own ? metricOf(today['stress']) : Metric.empty,
      stressLevel: own && today['stress'] is Map
          ? (today['stress'] as Map)['level']?.toString()
          : null,
      stressBand: usualRangeFor('stress', stressSeries, null),
    );
  }

  List<VitalReading> get measured => [for (final r in rows) if (r.measured) r];
  List<VitalReading> get judged => [for (final r in rows) if (r.side != null) r];
  List<VitalReading> get outside =>
      [for (final r in judged) if (r.side != Side.inside) r];

  /// The tile's two lines: a headline and a detail, and whether it is a
  /// warning (amber).
  ///
  /// Only readings last night actually produced AND that have a usual range
  /// are counted, so the denominator is what was judged, never the five the
  /// sheet could show. A reading outside her usual in the healthy direction
  /// counts as fine, so the count never reads worse than the night was. Amber is kept for a reading outside her usual in the
  /// direction worth watching ([VitalReading.worrying]); one outside it the
  /// other way is named neutrally under "All normal".
  ({String title, String sub, bool warn, bool ok}) status(
      [AppLocalizations? l]) {
    final j = judged;
    if (!ownNight) {
      return (title: TodayCopy.waitingForNight, sub: '', warn: false, ok: false);
    }
    if (measured.isEmpty) {
      return (
        title: l?.emmaHealthNotMeasured ?? TodayCopy.notMeasured,
        sub: '',
        warn: false,
        ok: false
      );
    }
    if (j.isEmpty) {
      return (
        title: l?.emmaHealthLearning ?? TodayCopy.learningUsual,
        sub: '',
        warn: false,
        ok: false
      );
    }
    final worry = [for (final r in j) if (r.worrying) r];
    final neutral = [for (final r in j) if (r.benign) r];
    // "Fine" is everything not worth watching: inside her usual, or outside
    // it in the healthy direction (a low resting rate, a high HRV).
    final fine = j.length - worry.length;
    String count(int n) =>
        l?.emmaHealthInRange(n, j.length) ?? TodayCopy.inRange(n, j.length);
    String more(List<VitalReading> rs) =>
        rs.length > 1 ? ' +${rs.length - 1}' : '';
    final allNormal = l?.emmaHealthAllNormal ?? TodayCopy.allNormal;
    if (worry.isEmpty) {
      if (neutral.isEmpty) {
        return (title: allNormal, sub: count(fine), warn: false, ok: true);
      }
      final first = neutral.first;
      final line = first.side == Side.above
          ? (l?.emmaHealthAboveUsual(first.label) ??
              '${first.label} above usual')
          : (l?.emmaHealthBelowUsual(first.label) ??
              '${first.label} below usual');
      return (
        title: allNormal,
        sub: '$line${more(neutral)}',
        warn: false,
        ok: true
      );
    }
    final first = worry.first;
    final title = first.side == Side.above
        ? (l?.emmaHealthElevated(first.label) ?? 'Elevated · ${first.label}')
        : (l?.emmaHealthLow(first.label) ?? 'Low · ${first.label}');
    return (
      title: '$title${more(worry)}',
      sub: count(fine),
      warn: true,
      ok: false
    );
  }
}

// ═══════════════════ header ═══════════════════

/// Avatar, date, greeting and the band battery pill.
class TodayHeader extends StatelessWidget {
  /// The date's tap target, which folds the day switcher out.
  static const dateKey = ValueKey('today-date');

  final String? name;
  final String date;
  final String greeting;
  final VoidCallback onAvatar;
  final VoidCallback? onDate;

  const TodayHeader({
    super.key,
    required this.name,
    required this.date,
    required this.greeting,
    required this.onAvatar,
    this.onDate,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    final initial = (name ?? '').trim();
    final battery = deviceBatteryOf(c);
    return Padding(
      padding: const EdgeInsets.only(top: S.x4, bottom: S.x4),
      child: Row(children: [
        Pressable(
          onTap: onAvatar,
          semanticLabel: l?.homeProfileSettings ?? 'Profile and settings',
          child: Container(
            width: 44,
            height: 44,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: C.avatarFill,
              border: Border.all(color: C.accent, width: 2),
            ),
            child: initial.isEmpty
                ? const Icon(LucideIcons.user, size: 20, color: C.accent)
                : ExcludeSemantics(
                    child: Text(initial.characters.first.toUpperCase(),
                        style: F.n17.copyWith(
                            color: C.accent, fontWeight: FontWeight.w700)),
                  ),
          ),
        ),
        const SizedBox(width: S.x3),
        Expanded(
          child: Pressable(
            key: dateKey,
            onTap: onDate,
            semanticLabel: '$date. $greeting',
            // Full width, so the lines start beside the avatar (01-Today):
            // a Pressable centres a child narrower than itself.
            child: SizedBox(
              width: double.infinity,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(date, style: F.cap.copyWith(color: p.ink2)),
                  const SizedBox(height: 2),
                  Text(greeting, style: F.t2.copyWith(color: p.ink)),
                ],
              ),
            ),
          ),
        ),
        if (battery != null) ...[
          const SizedBox(width: S.x2),
          _BatteryPill(pct: battery.$1, charging: battery.$2),
        ],
      ]),
    );
  }
}

class _BatteryPill extends StatelessWidget {
  final double pct;
  final bool charging;
  const _BatteryPill({required this.pct, required this.charging});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final low = lowBattery(pct, charging);
    final ink = low ? p.on(C.red) : p.ink2;
    return Semantics(
      label: 'Band battery ${pct.round()}%${charging ? ', charging' : ''}',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: S.x3, vertical: S.x2),
        decoration: BoxDecoration(color: p.card, borderRadius: R.rPill),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(charging ? LucideIcons.batteryCharging : LucideIcons.batteryMedium,
              size: 16, color: low ? ink : C.recovery),
          const SizedBox(width: S.x1 + 2),
          Text('${pct.round()}%', style: F.cap.copyWith(color: ink)),
        ]),
      ),
    );
  }
}

// ═══════════════════ message card ═══════════════════

/// The hero-gradient card with one short line about the day.
class TodayMessageCard extends StatelessWidget {
  final String text;
  final VoidCallback? onTap;
  const TodayMessageCard(this.text, {super.key, this.onTap});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Pressable(
      onTap: onTap,
      semanticLabel: text,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: S.x4 + 2, vertical: S.x4),
        decoration: const BoxDecoration(
            gradient: C.heroGradient, borderRadius: R.rLg),
        foregroundDecoration: P.of(c).cardEdge(),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Padding(
            padding: EdgeInsets.only(top: 2),
            child: Icon(LucideIcons.sparkles, size: 18, color: C.accentSoft),
          ),
          const SizedBox(width: S.x3),
          Expanded(
            child: Text(text, style: F.body.copyWith(color: p.ink, height: 1.4)),
          ),
        ]),
      ),
    );
  }
}

// ═══════════════════ monitors ═══════════════════

/// A tile with a title and chevron over [child]. Equal heights are the
/// caller's job (IntrinsicHeight).
class _MonitorTile extends StatelessWidget {
  final String title;
  final Widget child;
  final VoidCallback? onTap;
  final String semantic;
  const _MonitorTile(this.title, this.child,
      {required this.semantic, this.onTap});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Surface(
      onTap: onTap,
      semanticLabel: semantic,
      pad: const EdgeInsets.symmetric(horizontal: S.x4, vertical: S.x4 - 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(
              child: Text(title,
                  style: F.cap.copyWith(
                      color: p.ink2, fontWeight: FontWeight.w500)),
            ),
            Icon(LucideIcons.chevronRight, size: 16, color: p.ink3),
          ]),
          const SizedBox(height: S.x3),
          child,
        ],
      ),
    );
  }
}

/// The small square that leads a monitor tile's status: an icon or a number on
/// a tint of the status colour.
class _Badge extends StatelessWidget {
  final Color color;
  final Widget child;
  final double width;
  const _Badge(this.color, this.child, {this.width = 32});

  @override
  Widget build(BuildContext c) => Container(
        constraints: BoxConstraints(minWidth: width, minHeight: 32),
        padding: const EdgeInsets.symmetric(horizontal: S.x1),
        alignment: Alignment.center,
        decoration: BoxDecoration(
            color: P.of(c).wash(color), borderRadius: R.rMd),
        child: child,
      );
}

class HealthMonitorTile extends StatelessWidget {
  final TodayVitals v;
  final VoidCallback onTap;
  const HealthMonitorTile(this.v, {super.key, required this.onTap});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final s = v.status(AppLocalizations.of(c));
    final color = s.warn ? C.stressHigh : (s.ok ? C.recovery : p.ink3);
    return _MonitorTile(
      TodayCopy.healthMonitor,
      Row(children: [
        _Badge(
            color,
            Icon(s.warn ? LucideIcons.triangleAlert : LucideIcons.check,
                size: 16, color: color)),
        const SizedBox(width: S.x3 - 2),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(s.title,
                style: F.cap.copyWith(
                    color: s.ok || s.warn ? color : p.ink2,
                    fontWeight: FontWeight.w700)),
            if (s.sub.isNotEmpty)
              Text(s.sub, style: F.over.copyWith(color: p.ink2)),
          ]),
        ),
      ]),
      semantic: '${TodayCopy.healthMonitor}. ${s.title}. ${s.sub}',
      onTap: onTap,
    );
  }
}

/// The colour for the pipeline's stress level: low → stressLow, normal →
/// stressMedium (mint), elevated and high → stressHigh. Null for no level.
Color? stressLevelColor(String? level) => switch (level) {
      'low' => C.stressLow,
      'normal' => C.stressMedium,
      'elevated' || 'high' => C.stressHigh,
      _ => null,
    };

/// The level as a word ("Low", "Normal", "Elevated", "High"), sentence case.
String? stressLevelWord(AppLocalizations? l, String? level) {
  if (level == null || level.isEmpty) return null;
  final w = stressLevelLabel(l, level) ?? level;
  return w.isEmpty
      ? null
      : '${w[0].toUpperCase()}${w.substring(1).toLowerCase()}';
}

/// Last night's stress score (0–100) and the pipeline's level for it.
class StressMonitorTile extends StatelessWidget {
  final Metric stress;
  final String? level;
  final VoidCallback onTap;
  const StressMonitorTile(
      {super.key, required this.stress, this.level, required this.onTap});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    final value = stress.value?.toDouble();
    final color = (value == null ? null : stressLevelColor(level)) ?? p.ink3;
    final word = value == null
        ? TodayCopy.noStressReading
        : (stressLevelWord(l, level) ?? TodayCopy.lastNight);
    return _MonitorTile(
      TodayCopy.stressMonitor,
      Row(children: [
        _Badge(
            color,
            value == null
                ? Icon(LucideIcons.brain, size: 16, color: color)
                : Text('${value.round()}',
                    style: F.n17.copyWith(
                        color: color, fontWeight: FontWeight.w700)),
            width: 40),
        const SizedBox(width: S.x3 - 2),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(word,
                style: F.cap.copyWith(
                    color: value == null ? p.ink2 : color,
                    fontWeight: FontWeight.w700)),
            if (value != null)
              Text(TodayCopy.lastNight, style: F.over.copyWith(color: p.ink2)),
          ]),
        ),
      ]),
      semantic: '${TodayCopy.stressMonitor}. '
          '${value == null ? '' : 'Last night ${value.round()} out of 100. '}'
          '$word',
      onTap: onTap,
    );
  }
}

/// Opens the Stress screen for [v].
void openStressScreen(BuildContext c, TodayVitals v) =>
    go(c, StressScreen(vitals: v));

/// The Health monitor sheet: last night's five readings against her usual.
///
/// Drawn as the mock-up's floating card (inset 10 from the screen edges, a
/// hairline border, radius 28) rather than an edge-to-edge sheet, so the
/// barrier is the brief's near-black scrim.
Future<void> showHealthMonitorSheet(BuildContext c, TodayVitals v) =>
    showModalBottomSheet<void>(
      context: c,
      isScrollControlled: true,
      sheetAnimationStyle: sheetMotion(c),
      backgroundColor: const Color(0x00000000),
      barrierColor: C.sheetScrim,
      elevation: 0,
      builder: (s) => _HealthSheet(v),
    );

class _HealthSheet extends StatelessWidget {
  final TodayVitals v;
  const _HealthSheet(this.v);

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    // Only what last night actually produced: a reading the band could not
    // take is left out, the same set the tile counts.
    final shown = v.measured;
    String? window;
    if (v.onsetTs != null && v.wakeTs != null) {
      DateTime at(int s) => DateTime.fromMillisecondsSinceEpoch(s * 1000);
      window = TodayCopy.measuredWhileAsleep(
          formatClockOf(at(v.onsetTs!)), formatClockOf(at(v.wakeTs!)));
    }
    return SafeArea(
      minimum: const EdgeInsets.only(bottom: S.x3 - 2),
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: S.x3 - 2),
        padding: const EdgeInsets.fromLTRB(S.x4 + 2, S.x3 - 2, S.x4 + 2, S.x5),
        decoration: BoxDecoration(
          color: p.card,
          border: Border.all(color: p.track),
          borderRadius: R.rXxl,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Drag handle.
            Center(
              child: Container(
                width: 40,
                height: 5,
                margin: const EdgeInsets.only(bottom: S.x3),
                decoration: BoxDecoration(
                  color: C.sheetHandle,
                  borderRadius: R.rPill,
                ),
              ),
            ),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(TodayCopy.healthMonitor,
                          style: F.title.copyWith(color: p.ink)),
                    ),
                    const SizedBox(height: 2),
                    Text(window ?? TodayCopy.lastNight,
                        style: F.cap.copyWith(color: p.ink2)),
                  ],
                ),
              ),
              const SizedBox(width: S.x3),
              Pressable(
                onTap: () => Navigator.of(c).maybePop(),
                semanticLabel: TodayCopy.close,
                child: Container(
                  width: S.tap,
                  height: S.tap,
                  decoration:
                      BoxDecoration(shape: BoxShape.circle, color: p.card2),
                  child: Icon(LucideIcons.x, size: 16, color: p.ink),
                ),
              ),
            ]),
            const SizedBox(height: S.x3 + 2),
            if (!v.ownNight)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: S.x3),
                child: Text(TodayCopy.waitingForNight,
                    style: F.body.copyWith(color: p.ink2)),
              )
            else if (shown.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: S.x3),
                child: Text(l?.emmaHealthNotMeasured ?? TodayCopy.notMeasured,
                    style: F.body.copyWith(color: p.ink2)),
              )
            else
              for (final r in shown) _VitalRow(r),
            const SizedBox(height: S.x1 + 2),
            Text(l?.emmaHealthFootnote ?? TodayCopy.healthFootnote,
                style: F.hint.copyWith(color: p.ink3)),
          ],
        ),
      ),
    );
  }
}

class _VitalRow extends StatelessWidget {
  final VitalReading r;
  const _VitalRow(this.r);

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final side = r.side;
    final range = r.rangeText;
    final usualBase = r.usualText ??
        TodayCopy.yourUsual(
            range == null ? TodayCopy.stillLearning : r.withUnit(range));
    // A numeric reading outside her usual says which way, in words, so the
    // dot's colour is never the only signal. Skin temperature already does.
    final usual = r.verdict != null
        ? '$usualBase · ${r.verdict}'
        : side == null || side == Side.inside || r.words != null
            ? usualBase
            : '$usualBase · ${usualWord(AppLocalizations.of(c), side)}';
    // Mint inside; amber only in the direction worth watching; grey otherwise.
    final dot = side == null
        ? const Color(0x00000000)
        : side == Side.inside
            ? C.recovery
            : (r.worrying ? C.stressHigh : p.ink3);
    final value = r.measured ? r.valueText : '—';
    final asWords = r.measured && r.words != null;
    return Pressable(
      // The legacy SD row is a different quantity from the stored °C nights,
      // so it is not handed on as last night's reading.
      onTap: () => go(
          c,
          HealthTrendScreen(r.key,
              lastNight: r.unit == 'SD' ? null : (value: r.raw))),
      semanticLabel: '${r.label}. '
          '${!r.measured ? TodayCopy.notMeasuredShort : asWords ? r.valueText : '${r.valueText} ${r.unit}'}. '
          '$usual',
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: S.x3 + 2),
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: p.line)),
        ),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(r.label,
                  style: F.body
                      .copyWith(color: p.ink, fontWeight: FontWeight.w700)),
              const SizedBox(height: 2),
              Text(usual,
                  style: F.hint.copyWith(color: p.ink2)),
            ]),
          ),
          const SizedBox(width: S.x3),
          if (asWords)
            Text(value,
                style: F.body.copyWith(
                    color: r.worrying ? C.stressHigh : p.ink,
                    fontWeight: FontWeight.w700))
          else
            Text.rich(
            TextSpan(children: [
              TextSpan(
                  text: value,
                  style: F.n22.copyWith(color: r.measured ? p.ink : p.ink3)),
              if (r.measured && r.unit.isNotEmpty)
                TextSpan(
                    text: r.unit == '%' ? r.unit : ' ${r.unit}',
                    style: F.cap.copyWith(color: p.ink2)),
            ]),
          ),
          const SizedBox(width: S.x3 - 2),
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: dot,
            ),
          ),
        ]),
      ),
    );
  }
}

// ═══════════════════ live heart rate ═══════════════════

/// The live heart-rate row. Greyed last reading at rest; while [live] it shows
/// the band's reading as it arrives, in the accent colour. Selects its own
/// state off [AppState], so the 1 Hz stream repaints this row alone.
class LiveHeartRateRow extends StatelessWidget {
  final bool live;
  final VoidCallback onTap;
  const LiveHeartRateRow({super.key, required this.live, required this.onTap});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    int? now;
    int? last;
    int? lastAt;
    try {
      if (live) now = c.select<AppState, int?>((a) => a.liveHr);
      final r = c.select<AppState, (int?, int?)>(
          (a) => (a.device.liveHr, a.device.liveHrAt));
      last = r.$1;
      lastAt = r.$2;
    } catch (_) {
      // No AppState above us (golden): nothing recorded, nothing live.
    }
    final value = live ? now : last;
    final String sub;
    if (live) {
      sub = now == null ? TodayCopy.connecting : TodayCopy.liveNow;
    } else if (last != null && lastAt != null) {
      sub = TodayCopy.lastChecked(
          formatClockOf(DateTime.fromMillisecondsSinceEpoch(lastAt)));
    } else {
      sub = TodayCopy.tapForReading;
    }
    final numColor = live && now != null ? C.accent : p.ink2;
    return Surface(
      onTap: onTap,
      semanticLabel: '${TodayCopy.liveHeartRate}. '
          '${value == null ? '' : '$value bpm. '}$sub',
      pad: const EdgeInsets.symmetric(horizontal: S.x4 + 2, vertical: S.x4),
      child: Row(children: [
        Container(
          width: 40,
          height: 40,
          decoration:
              const BoxDecoration(shape: BoxShape.circle, color: C.heroFrom),
          child: const Icon(LucideIcons.activity, size: 20, color: C.accent),
        ),
        const SizedBox(width: S.x3),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(TodayCopy.liveHeartRate,
                style: F.body.copyWith(
                    color: p.ink, fontWeight: FontWeight.w700)),
            const SizedBox(height: 2),
            Text(sub, style: F.cap.copyWith(color: p.ink3)),
          ]),
        ),
        const SizedBox(width: S.x2),
        if (value != null)
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text('$value', style: F.n24.copyWith(color: numColor)),
            Text('bpm', style: F.over.copyWith(color: p.ink3)),
          ]),
        const SizedBox(width: S.x2),
        Icon(live ? LucideIcons.radio : LucideIcons.refreshCw,
            size: 20, color: C.accent),
      ]),
    );
  }
}

// ═══════════════════ workouts ═══════════════════

class TodayWorkoutsSection extends StatelessWidget {
  final List<TodayWorkout> workouts;

  /// Today's pending auto-detected workouts.
  final List<ActivitySuggestion> detected;

  /// Pending reviews not shown here (other days, naps).
  final int moreToReview;

  /// "Target strain 9.8–12.4", or null.
  final String? target;
  final VoidCallback onStart;
  final void Function(TodayWorkout) onOpen;
  final void Function(ActivitySuggestion, Activity) onLabel;
  final void Function(ActivitySuggestion?) onReview;
  final bool busy;

  const TodayWorkoutsSection({
    super.key,
    required this.workouts,
    required this.detected,
    required this.moreToReview,
    required this.onStart,
    required this.onOpen,
    required this.onLabel,
    required this.onReview,
    this.target,
    this.busy = false,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(TodayCopy.workouts, style: F.head.copyWith(color: p.ink)),
            if (target != null)
              Text(target!, style: F.cap.copyWith(color: p.ink3)),
          ]),
        ),
        Pressable(
          onTap: onStart,
          semanticLabel: TodayCopy.startWorkout,
          child: Container(
            constraints: const BoxConstraints(minHeight: S.tap),
            padding: const EdgeInsets.symmetric(horizontal: S.x4),
            decoration: BoxDecoration(
                color: p.fill(C.accent), borderRadius: R.rButton),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(LucideIcons.play, size: 14, color: p.inkOnFill),
              const SizedBox(width: S.x1 + 2),
              Text(TodayCopy.startWorkout,
                  style: F.cap.copyWith(
                      color: p.inkOnFill, fontWeight: FontWeight.w700)),
            ]),
          ),
        ),
      ]),
      const SizedBox(height: S.x3),
      for (final w in workouts) ...[
        _WorkoutCard(w, onTap: () => onOpen(w)),
        const SizedBox(height: S.x3 - 2),
      ],
      for (final s in detected) ...[
        _DetectedCard(s,
            busy: busy,
            onLabel: (a) => onLabel(s, a),
            onOther: () => onReview(s)),
        const SizedBox(height: S.x3 - 2),
      ],
      if (workouts.isEmpty && detected.isEmpty)
        Padding(
          padding: const EdgeInsets.only(left: S.x1, bottom: S.x2),
          child: Text(TodayCopy.noWorkoutsYet,
              style: F.cap.copyWith(color: p.ink3)),
        ),
      // The full review (naps too, and other days): the same card Home has
      // always shown while anything waits. It hides itself at zero.
      if (detected.isNotEmpty || moreToReview > 0)
        DetectedActivitiesCard(pendingCount: detected.length + moreToReview),
    ]);
  }
}

String _minutes(int m) => m < 60 ? '$m min' : hm(m);

class _WorkoutCard extends StatelessWidget {
  final TodayWorkout w;
  final VoidCallback onTap;
  const _WorkoutCard(this.w, {required this.onTap});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    final name = w.activity.displayName(c);
    final when =
        '${formatClockOf(w.start)} · ${_minutes(w.duration.inMinutes)}';
    return Surface(
      onTap: onTap,
      semanticLabel: '$name. $when'
          '${w.strain == null ? '' : '. ${l?.homeRingStrain ?? 'Strain'} ${displayFixed(w.strain!, 1)}'}',
      pad: const EdgeInsets.symmetric(horizontal: S.x4, vertical: S.x4 - 2),
      child: Row(children: [
        Container(
          width: S.tap,
          height: S.tap,
          decoration:
              const BoxDecoration(shape: BoxShape.circle, color: C.heroFrom),
          child: Icon(w.activity.icon, size: 22, color: C.accent),
        ),
        const SizedBox(width: S.x3 + 2),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(name,
                style: F.body.copyWith(color: p.ink, fontWeight: FontWeight.w700)),
            const SizedBox(height: 2),
            Text(when, style: F.cap.copyWith(color: p.ink2)),
          ]),
        ),
        if (w.strain != null)
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(displayFixed(w.strain!, 1),
                style: F.n24.copyWith(color: C.strain)),
            // RichText, not Text: the guides find the strain RING by the
            // words "Strain", and this unit would make that ambiguous.
            ExcludeSemantics(
              child: RichText(
                textScaler: MediaQuery.textScalerOf(c),
                text: TextSpan(
                    text: (l?.homeRingStrain ?? 'Strain').toLowerCase(),
                    style: F.over.copyWith(color: p.ink3)),
              ),
            ),
          ]),
      ]),
    );
  }
}

/// The quick labels on an auto-detected card, by catalogue key.
const _quickLabels = ['walking', 'weight_training', 'cycling'];

class _DetectedCard extends StatelessWidget {
  final ActivitySuggestion s;
  final bool busy;
  final void Function(Activity) onLabel;
  final VoidCallback onOther;
  const _DetectedCard(this.s,
      {required this.busy, required this.onLabel, required this.onOther});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final start = DateTime.fromMillisecondsSinceEpoch(s.startTs * 1000);
    final avg = (s.details['avg_bpm'] as num?)?.round();
    final guess = activityByName(s.sport);
    final line = [
      formatClockOf(start),
      _minutes(s.durationMin),
      if (avg != null) 'avg $avg bpm',
    ].join(' · ');
    final chips = <Activity>[?guess];
    for (final k in _quickLabels) {
      final a = activityByName(k);
      if (a != null && a.typeKey != guess?.typeKey) chips.add(a);
    }
    return CustomPaint(
      foregroundPainter: _DashedBorder(p.chipLine),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: S.x4, vertical: S.x4 - 2),
        decoration: BoxDecoration(color: p.card, borderRadius: R.rLg),
        foregroundDecoration: p.cardEdge(),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(TodayCopy.autoDetected, style: F.over.copyWith(color: p.ink3)),
          const SizedBox(height: S.x1),
          Text(line, style: F.body.copyWith(color: p.ink)),
          const SizedBox(height: S.x2),
          Text(
              guess == null
                  ? TodayCopy.whatWasIt
                  : TodayCopy.looksLike(guess.displayName(c)),
              style: F.cap.copyWith(color: p.ink2)),
          const SizedBox(height: S.x2),
          Wrap(spacing: S.x2, runSpacing: S.x2, children: [
            for (final a in chips)
              _Chip(a.displayName(c),
                  selected: a.typeKey == guess?.typeKey,
                  onTap: busy ? null : () => onLabel(a)),
            _Chip(TodayCopy.other, muted: true, onTap: busy ? null : onOther),
          ]),
        ]),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  final String label;
  final bool selected, muted;
  final VoidCallback? onTap;
  const _Chip(this.label,
      {this.selected = false, this.muted = false, this.onTap});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Pressable(
      onTap: onTap,
      semanticLabel: label,
      child: Container(
        constraints: const BoxConstraints(minHeight: 36),
        padding: const EdgeInsets.symmetric(horizontal: S.x3 + 2),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? C.avatarFill : const Color(0x00000000),
          border: Border.all(color: selected ? C.accent : p.chipLine),
          borderRadius: R.rPill,
        ),
        child: Text(label,
            style: F.cap.copyWith(
                color: selected ? C.accent : (muted ? p.ink2 : p.ink))),
      ),
    );
  }
}

/// A dashed rounded-rect outline, for the auto-detected card.
/// No data: guides leave it as it is.
class _DashedBorder extends CustomPainter implements GuideDecoration {
  final Color color;
  const _DashedBorder(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final rr = RRect.fromRectAndRadius(
        (Offset.zero & size).deflate(0.5), const Radius.circular(R.lg));
    final path = Path()..addRRect(rr);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (final m in path.computeMetrics()) {
      var d = 0.0;
      while (d < m.length) {
        canvas.drawPath(m.extractPath(d, d + 5), paint);
        d += 9;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorder old) => old.color != color;
}

// ═══════════════════ steps · calories · bedtime ═══════════════════

class StepsCaloriesRow extends StatelessWidget {
  final Metric steps, calories, caloriesTotal;
  final int stepGoal;
  final VoidCallback? onSteps, onCalories;

  /// The phone's step counting is switched on but iOS refuses the motion
  /// permission. The tile says so and [onOpenSettings] opens the app's page
  /// in the phone's Settings, the only place that can be changed.
  final bool stepsDenied;
  final VoidCallback? onOpenSettings;

  const StepsCaloriesRow({
    super.key,
    required this.steps,
    required this.calories,
    required this.caloriesTotal,
    required this.stepGoal,
    this.onSteps,
    this.onCalories,
    this.stepsDenied = false,
    this.onOpenSettings,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    final s = steps.value;
    final settingsButton = Pressable(
      onTap: onOpenSettings,
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: Text(TodayCopy.openSettings,
            style: F.cap.copyWith(color: C.accent, fontWeight: FontWeight.w600)),
      ),
    );
    final frac = s == null || stepGoal <= 0 ? null : (s / stepGoal).clamp(0.0, 1.0);
    Widget tile(String label, String? value, String absent, Widget under,
            VoidCallback? onTap) =>
        Surface(
          onTap: onTap,
          semanticLabel: '$label. ${value ?? absent}',
          pad: const EdgeInsets.symmetric(horizontal: S.x4, vertical: S.x4 - 2),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: F.cap.copyWith(color: p.ink2)),
            const SizedBox(height: S.x1 + 2),
            value == null
                ? Text(absent, style: F.body.copyWith(color: p.ink3))
                : Text(value, style: F.n24.copyWith(color: p.ink)),
            const SizedBox(height: S.x2),
            under,
          ]),
        );
    return IntrinsicHeight(
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(
          child: tile(
            l?.homeSteps ?? 'Steps',
            s == null ? null : thousands(s),
            stepsDenied ? TodayCopy.motionOff : TodayCopy.notRecorded,
            // Permission refused: the way to fix it, whether or not the band
            // counted a few steps in a workout. Otherwise, with no count (or
            // no goal), no progress line: "0% of 10,000" under a missing
            // count would claim zero steps.
            stepsDenied
                ? (s == null
                    ? settingsButton
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                            Text(TodayCopy.motionOff,
                                style: F.over.copyWith(color: p.ink3)),
                            settingsButton,
                          ]))
                : frac == null
                ? const SizedBox.shrink()
                : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    ClipRRect(
                      borderRadius: R.rPill,
                      child: SizedBox(
                        height: 6,
                        child: Stack(children: [
                          Container(color: p.track),
                          FractionallySizedBox(
                              widthFactor: frac,
                              child: Container(color: C.accent)),
                        ]),
                      ),
                    ),
                    const SizedBox(height: S.x1 + 2),
                    Text(
                        TodayCopy.goalPct(
                            ((s! / stepGoal) * 100).clamp(0, 999).round(),
                            thousands(stepGoal)),
                        style: F.over.copyWith(color: p.ink3)),
                  ]),
            onSteps,
          ),
        ),
        const SizedBox(width: S.x3 - 2),
        Expanded(
          // Two different quantities, each named: the big figure is ACTIVE
          // energy (the band's heart-rate estimate of what moving burned), the
          // line under it the day's total once resting burn is added. "20 kcal
          // so far · 1,122 total" read as one number contradicting the other.
          child: tile(
            l?.emmaCaloriesActiveTitle ?? TodayCopy.calories,
            calories.value == null ? null : thousands(calories.value),
            TodayCopy.noEstimate,
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(l?.emmaCaloriesActiveHint ?? TodayCopy.kcalSoFar,
                  style: F.cap.copyWith(color: p.ink2)),
              if (caloriesTotal.value != null) ...[
                const SizedBox(height: 2),
                Text(
                    l?.emmaCaloriesWithResting(
                            thousands(caloriesTotal.value)) ??
                        TodayCopy.withResting(thousands(caloriesTotal.value)),
                    style: F.over.copyWith(color: p.ink3)),
              ],
            ]),
            onCalories,
          ),
        ),
      ]),
    );
  }
}

/// Recommended bedtime (the sleep coach's) beside the band alarm.
class BedtimeAlarmCard extends StatelessWidget {
  final Metric bedtime, need;
  final DateTime? alarm;
  final VoidCallback? onTap;

  const BedtimeAlarmCard(
      {super.key,
      required this.bedtime,
      required this.need,
      this.alarm,
      this.onTap});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    final bed =
        bedtime.value == null ? TodayCopy.notYet : clock(bedtime.value);
    final alarmText = alarm == null
        ? (l?.alarmStateNotSet ?? 'Not set')
        : formatClockOf(alarm!);
    return Surface(
      onTap: onTap,
      semanticLabel: '${TodayCopy.recommendedBedtime} $bed. '
          '${l?.alarmNavTitle ?? 'Alarm'} $alarmText',
      pad: const EdgeInsets.symmetric(horizontal: S.x4 + 2, vertical: S.x4),
      child: Builder(builder: (c) {
        final stacked = bigText(c);
        final bedCol = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(TodayCopy.recommendedBedtime,
                  style: F.cap.copyWith(color: p.ink2)),
              const SizedBox(height: 2),
              Text(bed,
                  style: bedtime.value == null
                      ? F.body.copyWith(color: p.ink3)
                      : F.n24.copyWith(color: p.ink)),
              if (need.value != null)
                Text(TodayCopy.need(hm(need.value)),
                    style: F.over.copyWith(color: p.ink3)),
            ]);
        final alarmCol = Column(
            crossAxisAlignment:
                stacked ? CrossAxisAlignment.start : CrossAxisAlignment.end,
            children: [
              Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(LucideIcons.alarmClock, size: 14, color: p.ink2),
                const SizedBox(width: S.x1),
                Flexible(
                  child: Text(l?.alarmNavTitle ?? 'Alarm',
                      style: F.cap.copyWith(color: p.ink2)),
                ),
              ]),
              const SizedBox(height: 2),
              Text(alarmText,
                  style: alarm == null
                      ? F.cap.copyWith(color: p.ink3)
                      : F.n17.copyWith(color: p.ink)),
            ]);
        final icon = Container(
          width: 40,
          height: 40,
          decoration:
              BoxDecoration(shape: BoxShape.circle, color: p.wash(C.sleep)),
          child: const Icon(LucideIcons.moon, size: 20, color: C.sleep),
        );
        // At accessibility text sizes the alarm goes under the bedtime: side
        // by side they no longer fit a phone's width.
        if (stacked) {
          return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            icon,
            const SizedBox(width: S.x3 + 2),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [bedCol, const SizedBox(height: S.x3), alarmCol]),
            ),
          ]);
        }
        return Row(children: [
          icon,
          const SizedBox(width: S.x3 + 2),
          Expanded(child: bedCol),
          alarmCol,
        ]);
      }),
    );
  }
}
