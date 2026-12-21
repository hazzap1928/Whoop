// DAY STRAIN — when the day's effort actually happened.
//
// `getDayStrain` was fully implemented and called by nothing. Everything drawn
// here was already computed and persisted: `series.strain_curve` (one point per
// WAKE MINUTE), the zone minutes, and `max_hr_used` — the ceiling the pipeline
// actually integrated against, printed rather than laundered into the score.
//
// The CURVE leads. The 0–21 is a summary of the curve, not the other way round:
// two days can land on the same number with completely different shapes, and
// the shape is the thing you can act on.
//
// What this screen deliberately does NOT draw:
//   * CTL/ATL/TSB. That is a fortnight of history and it already has a card one
//     tap away on the Workout tab. A day screen repeating it is noise.
//   * the resting heart rate TRIMP was anchored on. `getDayHeart`'s
//     `resting_hr` is now that same nocturnal number (`scalars.rhr` no longer
//     falls back to daytime HR), so it COULD be printed — it just does not earn
//     a line on a day screen whose subject is the curve. Naming the input in a
//     sentence is enough.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../data/day_label.dart';
import '../../data/local_repository.dart';
import '../../l10n/app_localizations.dart';
import '../../l10n/decimal_text.dart';
import '../../models/activity_suggestion.dart';
import '../../models/metric.dart' show whyFromNote;
import '../../state/clock_format.dart' show formatClock, formatClockOf;
import '../../theme/theme_switcher.dart' show themedRoute;
import '../screens/detected_activities.dart' show DetectedActivitiesScreen;
import '../screens/emma_detail.dart';
import '../screens/home_screen.dart'
    show
        asOfText,
        clockOfTs,
        denseDays,
        hm,
        metricOf,
        pointsOf,
        repoOf,
        thousands,
        unitsOf,
        weekdayShortName;
import '../screens/metric_detail.dart' show dayNavRow;
import '../widgets/day_swipe.dart';
import '../../compute/early_estimates.dart' show EarlyFigure;
import '../screens/today_cards.dart' show TodayCopy;
import '../screens/workout_screen.dart'
    show TodayWorkout, loadTodaysWorkouts, openTodayWorkout;
import '../skeleton/guide_plot.dart' show GuideDecoration, GuidePlot;
import '../ui2.dart';
import 'catalogue.dart' show activityByName, zonesWhy;
import 'zones.dart' show ZonesDetail;

/// Below this the day is not comparable to a full one and the screen says so.
/// Wear coverage is a percentage of the whole day, so a normal night off the
/// wrist already costs ~30 points — this is "most of the waking day", not
/// "nearly all of it".
const _lowCoveragePct = 60;

/// The trace, the score, and everything needed to say what the score is made
/// of. Every field is nullable: a day the band never saw renders its absence.
class DayStrainData {
  /// The local day the curve actually came from. `getDayStrain` falls back to
  /// the last settled bundle while today is still deriving, so this is read off
  /// the curve's own timestamps rather than off the label we asked for.
  final DateTime? day;

  /// One slot per minute of [day], null where nothing was recorded. A compacted
  /// curve under a 00:00–24:00 axis draws a sync gap as though it were measured.
  final List<double?> curve;

  final double? strain;

  /// The first-days EARLY ESTIMATE (`compute/early_estimates.dart`), set
  /// only while [strain] is absent because her quiet waking level is still
  /// being learnt. Worked out on load and never stored.
  final EarlyFigure? early;

  /// True while the hero shows [early] in place of an absent [strain].
  bool get showsEarly => strain == null && early != null;

  /// Five zone minutes, or null when the day banked no split.
  final List<int>? zoneMin;

  /// The HR ceiling the pipeline integrated against — `max_hr_used`, the same
  /// number the maths saw.
  final num? maxHrUsed;

  /// TS-04 — which anchors THIS day's zone bars were binned on: 'karvonen'
  /// (observed ceiling + measured resting HR), 'observed' (measured ceiling
  /// only) or 'tanaka' (the age estimate). The bar's footnote states what the
  /// bar IS, rather than what it usually is.
  final String? zoneSource;
  final num? zoneMaxHr;

  /// The five lower zone edges, in bpm, of the set this day was binned with.
  final List<num>? zoneLowerBpm;

  final int? peakHr, wornMin, coveragePct;

  /// When [wornMin] and [coveragePct] were last computed, if an earlier
  /// derive's wear was carried forward (#450). Null when they are current.
  final int? wearAsOf;

  /// WHY the day has no strain, as the bundle said it — never a sentence
  /// written on this screen. Null means nothing came back with the absence, and
  /// the screen then says exactly that.
  final String? note;

  /// The days that derived, NEWEST FIRST, for the day stepper. Empty when the
  /// screen was handed its data (goldens) or the list could not be read; with
  /// fewer than two the stepper draws nothing.
  final List<String> days;

  /// The day's steps and active calories off the same strain bundle Home's
  /// Steps + Calories row reads, and her step goal. Null when not stored.
  final num? steps, calories;
  final int stepGoal;

  /// DENSE day strain, one slot per calendar day ending on [anchor], null
  /// where no day stored one: the 7 / 30-day trend. Empty when unread.
  final List<double?> history;
  final DateTime? anchor;

  /// Her name from the profile, for the first-week note.
  final String? name;

  const DayStrainData({
    this.day,
    this.curve = const [],
    this.strain,
    this.early,
    this.zoneMin,
    this.maxHrUsed,
    this.zoneSource,
    this.zoneMaxHr,
    this.zoneLowerBpm,
    this.peakHr,
    this.wornMin,
    this.coveragePct,
    this.wearAsOf,
    this.note,
    this.days = const [],
    this.steps,
    this.calories,
    this.stepGoal = kDefaultStepGoal,
    this.history = const [],
    this.anchor,
    this.name,
  });

  bool get hasCurve => curve.any((v) => v != null);

  /// The local label of the day this screen shows (today when [day] is null).
  String get shownDay => day == null ? todayLabel() : dayLabelOf(day!);

  /// Lays the curve's epoch-second points onto the fixed 00:00–24:00 axis,
  /// one slot per WALL-CLOCK minute of the first point's local day.
  ///
  /// The slot is the local `hour * 60 + minute`, not minutes elapsed since
  /// midnight: a fall-back day is 1500 minutes long and a spring-forward day
  /// 1380, so elapsed minutes pushed everything after the transition an hour
  /// off the axis labels, and on fall-back cut 23:00–24:00 — the end of a
  /// cumulative curve, which left the trace short of the day strain printed
  /// under it. On the repeated hour the later sample wins (points arrive in
  /// time order), which is the right one for a running total.
  static (DateTime?, List<double?>) gridCurve(List<(int, double)> pts) {
    if (pts.isEmpty) return (null, const <double?>[]);
    final first = DateTime.fromMillisecondsSinceEpoch(pts.first.$1 * 1000);
    final day = DateTime(first.year, first.month, first.day);
    final out = List<double?>.filled(1440, null);
    for (final p in pts) {
      final t = DateTime.fromMillisecondsSinceEpoch(p.$1 * 1000);
      if (t.year != day.year || t.month != day.month || t.day != day.day) {
        continue;
      }
      out[t.hour * 60 + t.minute] = p.$2;
    }
    return (day, out);
  }

  /// [forDay] is the label the caller is looking at; null means today. Home's
  /// day switcher passes it, so a past day's strain ring opens that day's
  /// curve rather than today's.
  ///
  /// [days] is the stepper's list from an earlier load; passing it skips
  /// re-reading every derived day on each step.
  static Future<DayStrainData> load(LocalRepository repo,
      {String? forDay, List<String>? days}) async {
    final asked = forDay ?? todayLabel();
    // The stepper's days, read beside the strain rather than before it. A
    // failed read costs the stepper, never the screen.
    Future<List<String>> readDays() async {
      if (days != null) return days;
      try {
        return await repo.availableDays();
      } catch (_) {
        return const [];
      }
    }

    final daysRead = readDays();
    final s = await repo.getDayStrain(asked);
    final stepDays = await daysRead;

    // Extras for the EmmaFit layout (08-StrainDetail): the stored strain
    // series for the trend, her name and step goal. A failed read costs its
    // card, never the screen.
    var history = const <double?>[];
    final anchor = DateTime.now();
    try {
      history = denseDays(pointsOf(await repo.getChart('strain')), 90,
          asOf: anchor);
    } catch (_) {}
    String? name;
    var stepGoal = kDefaultStepGoal;
    try {
      final profile = await repo.getProfile();
      name = profile['name']?.toString().trim();
      stepGoal = (profile['step_goal'] as num?)?.toInt() ?? kDefaultStepGoal;
    } catch (_) {}
    if (name != null && name.isEmpty) name = null;

    if (s.isEmpty) {
      return DayStrainData(
          // A day with no record at all (the band was off) is still the day
          // asked for: without this it read as today.
          day: asked == todayLabel() ? null : DateTime.tryParse(asked),
          days: stepDays,
          history: history,
          anchor: anchor,
          name: name,
          stepGoal: stepGoal);
    }

    final pts = <(int, double)>[
      for (final e in (s['curve'] as List? ?? const []))
        if (e is Map && e['t'] is num && e['v'] is num)
          ((e['t'] as num).toInt(), (e['v'] as num).toDouble()),
    ];

    final (day, grid) = gridCurve(pts);

    // Wear for THE DAY THE CURVE CAME FROM, not the day we asked for — both
    // reads fall back the same way, so asking for the resolved label is what
    // keeps the coverage figure and the trace describing one day.
    //
    // Read even when there is NO curve, which it did not used to be. Whether
    // the band saw the day is what decides if "wear the band through the day"
    // is an instruction or an insult, and a day with no strain is exactly the
    // day that question gets asked on.
    Map<String, dynamic> wear = const {};
    try {
      wear = await repo.getDayWear(day == null ? asked : dayLabelOf(day));
    } catch (_) {
      wear = const {};
    }

    final z = s['zones'];
    final zoneMin = z is Map &&
            [for (var i = 1; i <= 5; i++) z['z$i']].every((v) => v is num)
        ? [for (var i = 1; i <= 5; i++) (z['z$i'] as num).toInt()]
        : null;

    final hr = s['hr'];
    return DayStrainData(
      // A past day with a record but no curve is still that day, not today.
      day: day ?? (asked == todayLabel() ? null : DateTime.tryParse(asked)),
      curve: grid,
      strain: (s['strain'] as num?)?.toDouble(),
      early: s['strain'] is num ? null : EarlyFigure.fromJson(s['strain_early']),
      zoneMin: zoneMin,
      maxHrUsed: s['max_hr_used'] as num?,
      zoneSource: s['zone_source'] as String?,
      zoneMaxHr: s['zone_max_hr'] as num?,
      zoneLowerBpm: switch (s['zone_lower_bpm']) {
        final List e when e.length == 5 && e.every((v) => v is num) =>
          e.cast<num>(),
        _ => null,
      },
      peakHr: hr is Map ? (hr['max'] as num?)?.toInt() : null,
      wornMin: (wear['worn_min'] as num?)?.toInt(),
      coveragePct: (wear['coverage_pct'] as num?)?.toInt(),
      wearAsOf: (wear['as_of'] as num?)?.toInt(),
      // The headline absence's reason, at the top level of the payload — the
      // same string as `absent.strain`.
      note: s['note'] as String?,
      days: stepDays,
      steps: metricOf(s['steps']).value,
      calories: metricOf(s['calories']).value,
      stepGoal: stepGoal,
      history: history,
      anchor: anchor,
      name: name,
    );
  }
}


/// Copy the Strain screen adds that has no catalogue entry yet. UK English,
/// kept in one place so it can move into the ARB files.
class StrainCopy {
  StrainCopy._();
  static const dayStrainScale = 'Day strain · 0–21';
  static const noStrainYet = 'No strain yet';
  static const peakHr = 'Peak heart rate';
  static const bandWorn = 'Band worn';
  static const throughTheDay = 'Through the day';
  static const curveLabel = 'Strain through the day';
  static const curveFootnote =
      'Workouts are shaded (auto-detected ones dashed). Strain counts your '
      'waking minutes and can ease a little when you rest. Drag to read any '
      'moment.';
  static const todaysWorkouts = 'Today’s workouts';
  static const workouts = 'Workouts';
  static const zonesTitle = 'Time in heart-rate zones';
  static const today = 'today';
  static const activeCalories = 'Active calories';
  static const kcalSoFar = 'kcal so far';
  static const kcal = 'kcal';
  static const steps = 'Steps';
  static const trend = 'Strain trend';
  static const todaySoFar = 'Today (so far)';
  static const dragBars = 'Drag across the bars to read a day.';
  static const activity = 'Activity';

  static String updated(String t) => 'Today · updated $t';

  /// "31 min" under an hour, "2h 48m" from one (08-StrainDetail).
  static String zoneMinutes(int m) => m >= 60 ? hm(m) : '$m min';
  static String now(String v) => 'Now $v';
  static String dayTotal(String v) => 'Day total $v';
  static String ofGoal(String g) => 'of $g';
  static String wornAsOf(String t) => 'as of $t';
  static String average(String v, int n, int scored) =>
      'Average $v over ${scored == n ? '$n days' : '$scored days with strain'}';
  static String usualBand(String lo, String hi) =>
      'Shaded band: your usual $lo–$hi.';
}

class DayStrainDetail extends StatefulWidget {
  /// Preloaded, for goldens. Null means read the repo on open.
  final DayStrainData? data;

  /// The day to read, as a local label. Null means today.
  final String? day;
  const DayStrainDetail({super.key, this.data, this.day});

  @override
  State<DayStrainDetail> createState() => _DayStrainDetailState();
}

class _DayStrainDetailState extends State<DayStrainDetail> {
  DayStrainData? _d;
  bool _loading = true;

  /// The day being shown, as a label; null is today. Starts as the caller's
  /// and moves with the stepper.
  String? _day;

  /// The day whose data `_d` holds. A step that cannot be read returns here,
  /// not to the day the stepper named before it, which may itself have been
  /// overtaken before it loaded.
  String? _shownDay;

  // A quick second tap on the stepper starts a second load; the first can
  // finish last and must not paint the old day under the new label.
  int _loadToken = 0;

  /// The shown day's saved sessions and still-unlabelled auto-detected bouts:
  /// the shading on the curve and the workouts list. Read beside the strain,
  /// so a failed read costs the list and never the screen.
  List<TodayWorkout> _workouts = const [];
  List<ActivitySuggestion> _detected = const [];
  double? _weightKg;

  /// The curve minute and the trend day under the finger, or null.
  int? _minute;
  int? _pick;

  /// The trend's range: 7 or 30 days, whichever has enough history.
  int _range = 7;

  @override
  void initState() {
    super.initState();
    _day = widget.day;
    _shownDay = widget.day;
    if (widget.data != null) {
      _d = widget.data;
      _loading = false;
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final token = ++_loadToken;
    final repo = repoOf(context);
    if (repo == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    try {
      final day = _day;
      // The stepper's list doesn't change between steps; reuse it unless the
      // first read came back empty.
      final known = _d?.days;
      final d = await DayStrainData.load(repo,
          forDay: day, days: known == null || known.isEmpty ? null : known);
      if (mounted && token == _loadToken) {
        setState(() => (_d = d, _shownDay = day, _loading = false,
            _minute = null));
        _loadWorkouts(repo, d.shownDay, token);
      }
    } catch (_) {
      // A step that could not be read stays on the day whose data is still
      // on screen, so the stepper never names a day the curve is not.
      if (mounted && token == _loadToken) {
        setState(() => (_day = _shownDay, _loading = false));
      }
    }
  }

  /// The sessions and auto-detected bouts of [day], the way Today reads
  /// them. Each read is an extra: a failure leaves its part out.
  Future<void> _loadWorkouts(LocalRepository repo, String day, int token) async {
    final at = DateTime.tryParse(day);
    if (at == null) return;
    List<TodayWorkout> w = const [];
    List<ActivitySuggestion> pending = const [];
    double? weight;
    try {
      w = await loadTodaysWorkouts(repo, now: at);
    } catch (_) {}
    try {
      pending = await repo.pendingActivities();
    } catch (_) {}
    try {
      weight = ((await repo.getProfile())['weight_kg'] as num?)?.toDouble();
    } catch (_) {}
    final mine = [
      for (final s in pending)
        if (s.kind == ActivityKind.workout &&
            todayLabel(DateTime.fromMillisecondsSinceEpoch(s.startTs * 1000)) ==
                day)
          s,
    ]..sort((a, b) => a.startTs.compareTo(b.startTs));
    if (!mounted || token != _loadToken) return;
    setState(() => (_workouts = w, _detected = mine, _weightKg = weight));
  }

  void _goDay(String day) {
    setState(() {
      _day = day;
      _loading = true;
      _workouts = const [];
      _detected = const [];
      _minute = null;
    });
    _load();
  }

  bool get _isToday => (_d?.shownDay ?? todayLabel()) == todayLabel();

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    final d = _d ?? const DayStrainData();
    final busy = _loading;

    final body = <Widget>[
      ...dayNavRow(_day ?? d.shownDay, d.days, _goDay),
      if (_swipes(d)) const DaySwipeHint(),
      // While a step loads, the previous day's curve must not sit under
      // the new day's name.
      if (busy) ...[
        const SizedBox(height: S.x8),
        const Center(child: CircularProgressIndicator()),
      ] else ...[
        _hero(c, p, l, d),
        if (d.coveragePct != null && d.coveragePct! < _lowCoveragePct) ...[
          const SizedBox(height: S.x3),
          StatusCard(
            l?.dayStrainLowCoverageTitle(d.coveragePct!) ??
                'The band saw ${d.coveragePct}% of this day',
            l?.dayStrainLowCoverageBody ??
                'Strain is a total over the minutes that were recorded, so a '
                    'partly-worn day reads lower than a full one and the two '
                    'are not comparable.',
            icon: LucideIcons.watch,
          ),
        ],
        // While an early estimate stands in for the strain, the hero already
        // says what this day is: no "No strain trace" card under it. A trace
        // the day does have is still drawn.
        if (d.hasCurve || !d.showsEarly) ...[
          const SizedBox(height: S.x4),
          _curve(c, p, l, d),
        ],
        if (_workouts.isNotEmpty || _detected.isNotEmpty) ...[
          const SizedBox(height: S.x4),
          _workoutsCard(c, p, l),
        ],
        if (_zones(c, p, l, d) case final z?) ...[
          const SizedBox(height: S.x4),
          z,
        ],
        if (d.calories != null || d.steps != null) ...[
          const SizedBox(height: S.x4),
          _caloriesSteps(c, p, d),
        ],
        const SizedBox(height: S.x4),
        _trend(c, p, l, d),
        Section(l?.dayStrainInputsSection ?? 'What this is made of',
            _inputs(p, l, d)),
      ],
    ];

    // The header stays put above the scroll, as on every detail screen: it is
    // the page's chrome, and a guide scrolling to its target keeps it usable.
    return Scaffold(
      backgroundColor: p.page,
      body: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(S.x4 + 2, S.x2, S.x4 + 2, S.x2),
            child: _header(c, p, d),
          ),
          Expanded(
            // A swipe is a second way to step the day: it lands in [_goDay],
            // the same as the arrows above.
            child: DaySwipe(
              day: _day ?? d.shownDay,
              first: d.days.isEmpty ? null : d.days.last,
              last: todayLabel(),
              enabled: _swipes(d),
              onDay: _goDay,
              placeholder: (c, day) => ListView(
                physics: const NeverScrollableScrollPhysics(),
                padding: _pagePad,
                children: [
                  ...dayNavRow(day, d.days, (_) {}),
                  const SizedBox(height: S.x8),
                  const Center(child: CircularProgressIndicator()),
                ],
              ),
              child: ListView(padding: _pagePad, children: body),
            ),
          ),
        ]),
      ),
    );
  }

  static const _pagePad = EdgeInsets.fromLTRB(S.x4 + 2, S.x2, S.x4 + 2, S.x8);

  /// Whether there is another day to swipe to. Not on a preloaded fixture,
  /// which has no repo to read another day from.
  bool _swipes(DayStrainData d) =>
      widget.data == null &&
      DaySwipe.hasRange(d.days.isEmpty ? null : d.days.last, todayLabel());

  /// Back (to Today), "Strain" and when it was last updated, no tab bar.
  Widget _header(BuildContext c, P p, DayStrainData d) {
    final l = AppLocalizations.of(c);
    final last = _lastMinute(d);
    // The stepper names a past day itself; the header only does without one.
    final String sub;
    if (_isToday) {
      sub = last == null
          ? (l?.readinessDetailToday ?? 'Today')
          : StrainCopy.updated(_clock(last));
    } else {
      sub = d.days.length >= 2 ? '' : shortDay(d.shownDay, l);
    }
    // "Day strain", not the mock-up's "Strain": the guides anchor Today's
    // ring on the exact word "Strain", and this header must not read as it.
    // A NavBar, so guides keep the back arrow lit as page chrome.
    return NavBar(l?.dayStrainTitle ?? 'Day strain', sub: sub, round: true);
  }

  /// The newest recorded minute of the curve, or null.
  int? _lastMinute(DayStrainData d) {
    for (var i = d.curve.length - 1; i >= 0; i--) {
      if (d.curve[i] != null) return i;
    }
    return null;
  }

  String _clock(int minute) => formatClock(minute ~/ 60, minute % 60);

  // ── the blush ring, peak heart rate, band worn ─────────────────────────────
  Widget _hero(BuildContext c, P p, AppLocalizations? l, DayStrainData d) {
    final s = d.strain;
    final early = s == null ? d.early : null;
    final tiles = <Widget>[
      if (d.peakHr != null)
        EmmaTile(StrainCopy.peakHr, '${d.peakHr}',
            suffix: ' bpm', raised: false),
      if (d.wornMin != null)
        EmmaTile(StrainCopy.bandWorn, hm(d.wornMin),
            // #450: a carried figure says where it stops, or a frozen
            // morning reads as the whole day so far.
            hint: d.wearAsOf == null
                ? null
                : StrainCopy.wornAsOf(asOfText(d.wearAsOf!, d.shownDay, l)),
            raised: false),
    ];
    return GuideBox(
      card: true,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(S.x5, S.x6, S.x5, S.x5),
        decoration: const BoxDecoration(
            gradient: C.strainHeroGradient, borderRadius: R.rXxl),
        child: Column(children: [
          HeroRing(
            frac: s != null
                ? (s / 21).clamp(0.0, 1.0)
                : early == null
                ? null
                : (early.value / 21).clamp(0.0, 1.0),
            color: C.strain,
            // An early estimate wears the provisional figure's muted ink.
            muted: s == null && early != null,
            value: s != null
                ? displayFixed(s, 1)
                : early != null
                ? displayFixed(early.value, 1)
                : StrainCopy.noStrainYet,
            caption: StrainCopy.dayStrainScale,
          ),
          if (early != null) ...[
            const SizedBox(height: S.x2),
            Text(TodayCopy.earlyDay(early.step, early.need),
                textAlign: TextAlign.center,
                style: F.cap.copyWith(color: p.ink3)),
            const SizedBox(height: S.x2),
            Text(TodayCopy.earlyStrainBody,
                textAlign: TextAlign.center,
                style: F.copy.copyWith(color: C.heroBody)),
          ],
          if (tiles.isNotEmpty) ...[
            const SizedBox(height: S.x3 + 2),
            EmmaTileGrid(tiles),
          ],
        ]),
      ),
    );
  }

  // ── the stored curve, with the day's workouts shaded ───────────────────────
  Widget _curve(BuildContext c, P p, AppLocalizations? l, DayStrainData d) {
    if (!d.hasCurve) return _noTrace(l, d);
    final spans = _spans(c);
    final last = _lastMinute(d)!;
    final m = _minute;
    String read(int i) {
      final v = d.curve[i]!;
      final inside = [
        for (final s in spans)
          if (i >= s.from && i <= s.to) s.label,
      ];
      return [
        _clock(i),
        'strain ${displayFixed(v, 1)}',
        if (inside.isNotEmpty) inside.first,
      ].join(' · ');
    }

    final rest = _isToday
        ? StrainCopy.now(displayFixed(d.curve[last]!, 1))
        : StrainCopy.dayTotal(displayFixed(d.curve[last]!, 1));
    int? nearest(double f) {
      final want = (f * 1439).round();
      for (var k = 0; k < 1440; k++) {
        for (final j in [want - k, want + k]) {
          if (j >= 0 && j < 1440 && d.curve[j] != null) return j;
        }
      }
      return null;
    }

    final big = bigText(c);
    return EmmaCard(
      title: StrainCopy.throughTheDay,
      semanticTitle: StrainCopy.curveLabel,
      trailing: ChartReadout(m == null ? rest : read(m), active: m != null),
      gap: S.x2 + 2,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Semantics(
          container: true,
          child: SizedBox(
            height: S.strainCurve,
            child: Scrubber(
              value: m == null ? null : m / 1439,
              step: 15 / 1439,
              label: StrainCopy.curveLabel,
              describe: (f) {
                final i = nearest(f);
                return i == null ? '' : read(i);
              },
              onChanged: (f) => setState(() => _minute = nearest(f)),
              onEnd: () => setState(() => _minute = null),
              child: CustomPaint(
                size: Size.infinite,
                painter: StrainDayPainter(
                  curve: d.curve,
                  spans: spans,
                  cursor: m,
                  now: _isToday ? last : null,
                  grid: p.line,
                  tick: p.ink3,
                  ink: p.ink,
                  bg: p.bg,
                  labelStyle: F.tick.copyWith(fontWeight: FontWeight.w700),
                  tickStyle: F.tick.copyWith(color: p.ink3),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: S.x1),
        ExcludeSemantics(
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (final t in big
                  ? const ['00:00', '12:00', '24:00']
                  : const ['00:00', '06:00', '12:00', '18:00', '24:00'])
                Flexible(
                  child: Text(t,
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.fade,
                      style: F.tick.copyWith(color: p.ink3)),
                ),
            ],
          ),
        ),
        const SizedBox(height: S.x2),
        Text(StrainCopy.curveFootnote,
            style: F.hint.copyWith(color: p.ink3, height: 1.45)),
      ]),
    );
  }

  /// The day's workouts as minute spans on the 00:00–24:00 axis.
  List<StrainSpan> _spans(BuildContext c) {
    int minuteOf(DateTime t) => t.hour * 60 + t.minute;
    final day = _d?.shownDay;
    bool onDay(DateTime t) => day == null || todayLabel(t) == day;
    return [
      for (final w in _workouts)
        if (onDay(w.start))
          StrainSpan(
            minuteOf(w.start),
            onDay(w.end) ? minuteOf(w.end) : 1439,
            w.activity.displayName(c),
          ),
      for (final s in _detected)
        StrainSpan(
          minuteOf(DateTime.fromMillisecondsSinceEpoch(s.startTs * 1000)),
          onDay(DateTime.fromMillisecondsSinceEpoch(s.endTs * 1000))
              ? minuteOf(DateTime.fromMillisecondsSinceEpoch(s.endTs * 1000))
              : 1439,
          activityByName(s.sport)?.displayName(c) ?? StrainCopy.activity,
          auto: true,
        ),
    ];
  }

  /// No trace for the day: the bundle's reason, or none.
  Widget _noTrace(AppLocalizations? l, DayStrainData d) {
    // THE BUNDLE'S REASON, or none. This card used to state one — "it needs a
    // resting heart rate from a scored night and a day the band was on your
    // wrist" — and it printed that on a day with a scored night (RHR 56.8)
    // and 89 % wear, because the sentence was written here rather than
    // handed over. A cause the screen did not receive is a guess.
    final why = whyFromNote(d.note, unit: 'days');
    // And "wear the band" is only an instruction on a day the band did not
    // see. Offered on a day it was on the wrist all along it is worse than
    // no button, because the user spends trust doing it.
    final saw = (d.wornMin ?? 0) > 0 || (d.coveragePct ?? 0) > 0;
    // A day CAN carry a strain with no trace behind it: `backfillStrainScale`
    // rescales the stored headline onto the current scale and DROPS the
    // per-minute curve, which cannot be rescaled with it. The absence is the
    // TRACE, so that is what the card is allowed to name.
    final s = d.strain;
    return StatusCard(
      s == null
          ? (l?.dayStrainNoTraceTitle ?? 'No strain trace for this day')
          : (l?.dayStrainNoMinuteTraceTitle ??
              'No minute-by-minute trace for this day'),
      s == null
          ? why ??
              (l?.dayStrainNoReasonBody ??
                  'Nothing recorded says why this day produced no strain.')
          : (l?.dayStrainScoredNoTraceBody(displayFixed(s, 1)) ??
              'The day strain is ${displayFixed(s, 1)}. The waking minutes '
                  'it was built from are not stored for this day.'),
      fix: (s == null && !saw)
          ? (l?.dayStrainWearBandFix ?? 'Wear your device through the day')
          : '',
      icon: LucideIcons.trendingUp,
    );
  }

  // ── today's workouts ───────────────────────────────────────────────────────
  Widget _workoutsCard(BuildContext c, P p, AppLocalizations? l) {
    final u = unitsOf(c);
    String distance(double m) {
      final v = u == null ? m / 1000 : u.distanceValue(m);
      return '${displayFixed(v, 1)} ${u?.distanceUnit ?? 'km'}';
    }

    final rows = <(DateTime, Widget)>[
      for (final w in _workouts)
        (
          w.start,
          _WorkoutRow(
            icon: w.activity.icon,
            name: w.activity.displayName(c),
            line: [
              '${formatClockOf(w.start)} – ${formatClockOf(w.end)}',
              hm(w.duration.inMinutes),
              if (w.distanceM != null && w.distanceM! > 0)
                distance(w.distanceM!),
            ].join(' · '),
            strain: w.strain == null ? null : displayFixed(w.strain!, 1),
            onTap: () async {
              await openTodayWorkout(c, w, weightKg: _weightKg);
              if (mounted) _reloadWorkouts();
            },
          ),
        ),
      for (final s in _detected)
        (
          DateTime.fromMillisecondsSinceEpoch(s.startTs * 1000),
          _WorkoutRow(
            auto: true,
            icon: activityByName(s.sport)?.icon ?? LucideIcons.activity,
            name: activityByName(s.sport)?.displayName(c) ??
                StrainCopy.activity,
            line: [
              '${clockOfTs(s.startTs)} – ${clockOfTs(s.endTs)}',
              hm(s.durationMin),
            ].join(' · '),
            onTap: () async {
              await Navigator.of(c).push(themedRoute<void>(
                  (_) => DetectedActivitiesScreen(focusId: s.id),
                  name: 'DetectedActivitiesScreen'));
              if (mounted) _reloadWorkouts();
            },
          ),
        ),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    return EmmaCard(
      title: _isToday ? StrainCopy.todaysWorkouts : StrainCopy.workouts,
      gap: S.x1,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (var i = 0; i < rows.length; i++) ...[
          if (i > 0) Divider(color: p.line, height: 1),
          rows[i].$2,
        ],
      ]),
    );
  }

  void _reloadWorkouts() {
    final repo = repoOf(context);
    final d = _d;
    if (repo == null || d == null) return;
    _loadWorkouts(repo, d.shownDay, _loadToken);
  }

  // ── where the effort sat ───────────────────────────────────────────────────
  Widget? _zones(BuildContext c, P p, AppLocalizations? l, DayStrainData d) {
    final z = d.zoneMin;
    if (z == null) return null;
    final top = z.fold<int>(0, (a, b) => b > a ? b : a);
    if (top <= 0) return null;
    final lower = d.zoneLowerBpm;
    String edge(int i) {
      if (lower == null) return '';
      final lo = lower[i].round();
      return i == 4 ? '$lo+ bpm' : '$lo–${lower[i + 1].round() - 1} bpm';
    }

    final why = zonesWhy(d.zoneSource, d.zoneMaxHr, l);
    return EmmaCard(
      title: StrainCopy.zonesTitle,
      trailing: Text(_isToday ? StrainCopy.today : shortDay(d.shownDay, l),
          textAlign: TextAlign.right,
          style: F.hint.copyWith(color: p.ink3)),
      gap: S.x1,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final i in const [4, 3, 2, 1, 0])
          _ZoneDayRow(
            label: 'Z${i + 1}',
            spoken: [
              'Zone ${i + 1}',
              if (edge(i).isNotEmpty) edge(i),
              StrainCopy.zoneMinutes(z[i]),
            ].join(', '),
            minutes: StrainCopy.zoneMinutes(z[i]),
            share: z[i] / top,
            color: C.zones[i],
          ),
        if (why.isNotEmpty) ...[
          const SizedBox(height: S.x2),
          Text(why, style: F.hint.copyWith(color: p.ink3, height: 1.45)),
        ],
        const SizedBox(height: S.x1),
        // Progressive disclosure: the ceiling, the edges in bpm and the
        // 28-day distribution are all one tap behind this link.
        Align(
          alignment: Alignment.centerLeft,
          child: Pressable(
            onTap: () => Navigator.of(context)
                .push(MaterialPageRoute(builder: (_) => const ZonesDetail())),
            semanticLabel: l?.dayStrainHowSet ?? 'How these are set',
            child: Container(
              constraints: const BoxConstraints(minHeight: S.tap),
              alignment: Alignment.centerLeft,
              child: Text(l?.dayStrainHowSet ?? 'How these are set',
                  style: F.cap.copyWith(
                      color: C.accent, fontWeight: FontWeight.w700)),
            ),
          ),
        ),
      ]),
    );
  }

  // ── active calories and steps ──────────────────────────────────────────────
  Widget _caloriesSteps(BuildContext c, P p, DayStrainData d) {
    final steps = d.steps;
    final goal = d.stepGoal;
    return EmmaTileGrid([
      if (d.calories != null)
        _FigureTile(
          label: StrainCopy.activeCalories,
          value: thousands(d.calories),
          hint: _isToday ? StrainCopy.kcalSoFar : StrainCopy.kcal,
        ),
      if (steps != null)
        _FigureTile(
          label: StrainCopy.steps,
          value: thousands(steps),
          progress: goal > 0 ? (steps / goal).clamp(0.0, 1.0).toDouble() : null,
          hint: goal > 0 ? StrainCopy.ofGoal(thousands(goal)) : null,
        ),
    ]);
  }

  // ── 7 / 30 days ────────────────────────────────────────────────────────────
  Widget _trend(BuildContext c, P p, AppLocalizations? l, DayStrainData d) {
    final series = d.history;
    final first = series.indexWhere((v) => v != null);
    final span = first < 0 ? 0 : series.length - first;
    final scored = series.whereType<double>().length;
    final options = [for (final n in const [7, 30]) if (span >= n) n];
    if (options.isEmpty) {
      return EmmaCard(
        title: StrainCopy.trend,
        child: LearningNote(
          title: SleepCopy.learning(d.name),
          detail: scored == 0
              ? 'Your first full day of strain starts the trend. A week of '
                  'days makes the 7-day view.'
              : SleepCopy.daysSoFar(span, 7),
          have: span,
          need: 7,
          color: C.strain,
        ),
      );
    }
    final n = options.contains(_range) ? _range : options.first;
    final win = series.sublist(series.length - n);
    final pick = _pick == null || _pick! >= n ? null : _pick;
    final anchor = d.anchor ?? DateTime.now();
    final behind = calendarDaysBetween(anchor, DateTime.now());
    String dayAt(int i) => dayLabelOf(
        DateTime(anchor.year, anchor.month, anchor.day - (n - 1 - i)));
    String says(int i) {
      final v = win[i];
      final day = shortDay(dayAt(i), l);
      if (v == null) {
        return '$day · ${l?.metricDetailNoRecordLabel ?? 'No record'}';
      }
      return '$day · strain ${displayFixed(v, 1)}';
    }

    final present = win.whereType<double>().toList();
    final readout = pick != null
        ? says(pick)
        : present.isEmpty
            ? ''
            : StrainCopy.average(
                displayFixed(present.reduce((a, b) => a + b) / present.length, 1),
                n,
                present.length);
    int slot(double v) => (v * n).floor().clamp(0, n - 1);
    // Her usual, the shared trend reading's own range: abstains under two
    // weeks of days.
    final band = usualRangeFor('strain', series.whereType<double>().toList(), null);

    return EmmaCard(
      title: StrainCopy.trend,
      trailing: options.length < 2
          ? null
          : Align(
              alignment: Alignment.centerRight,
              child: RangeToggle(
                options: options,
                selected: n,
                color: C.strain,
                onColor: C.onAccent,
                onSelect: (o) => setState(() => (_range = o, _pick = null)),
              ),
            ),
      gap: S.x2 + 2,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ExcludeSemantics(
          excluding: pick != null,
          child: SizedBox(
            height: MediaQuery.textScalerOf(c).scale(F.cap.fontSize!) *
                F.cap.height!,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(readout.isEmpty ? ' ' : readout,
                  maxLines: 1,
                  style: F.cap.copyWith(color: pick == null ? p.ink2 : p.ink)),
            ),
          ),
        ),
        const SizedBox(height: S.x2),
        Semantics(
          container: true,
          child: Scrubber(
            value: pick == null ? null : (pick + .5) / n,
            step: 1 / n,
            label: StrainCopy.trend,
            describe: (v) => says(slot(v)),
            onChanged: (v) => setState(() => _pick = slot(v)),
            onEnd: () => setState(() => _pick = null),
            child: BarRow(
              values: win,
              max: 21,
              height: S.strainBars,
              selected: pick,
              emphasis: n - 1,
              gap: n <= 7 ? S.x3 : 3,
              barRadius: n <= 7 ? R.rBarTop : R.rBarTopThin,
              band: band == null ? null : (band.lo, band.hi),
              bandFill: C.strainBand,
              bandEdge: C.strainBandEdge,
              colorOf: (_, _) => C.strain,
            ),
          ),
        ),
        const SizedBox(height: S.x1),
        ExcludeSemantics(
          child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: Text(
                      n <= 7
                          ? weekdayShortName(
                              DateTime.parse(dayAt(0)).weekday, l)
                          : '${n - 1 + behind} days ago',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: F.tick.copyWith(color: p.ink3)),
                ),
                const SizedBox(width: S.x2),
                Flexible(
                  child: Text(
                      behind <= 0
                          ? StrainCopy.todaySoFar
                          : shortDay(dayAt(n - 1), l),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.right,
                      style: F.tick.copyWith(color: p.ink3)),
                ),
              ]),
        ),
        const SizedBox(height: S.x2),
        Text(
            [
              band == null
                  ? usualNeedsDaysText(l, scored)
                  : StrainCopy.usualBand(
                      displayFixed(band.lo, 1), displayFixed(band.hi, 1)),
              StrainCopy.dragBars,
            ].join(' '),
            style: F.hint.copyWith(color: p.ink3)),
      ]),
    );
  }

  // ── the inputs, named ──────────────────────────────────────────────────────
  Widget _inputs(P p, AppLocalizations? l, DayStrainData d) {
    final max = d.maxHrUsed;
    return Surface(
      elevation: 0,
      color: p.card2,
      child: Text(
        [
          l?.dayStrainInputsBase ??
              'How hard your heart worked while awake, by minutes in each heart-rate zone, on a 0–21 scale.',
          if (max != null)
            l?.dayStrainInputsMaxHr(max.round()) ??
                'It was integrated against an assumed maximum of '
                    '${max.round()} bpm — estimated from your age and your strap, '
                    'not measured.',
          // Said out loud because the zone bar above can now be banded on a
          // MEASURED ceiling while this number is still the age estimate, and
          // two different ceilings on one screen with nothing saying so is
          // exactly the defect TS-03a removed.
          if (max != null && d.zoneSource != null && d.zoneSource != 'tanaka')
            l?.dayStrainInputsMeasuredCeilingNote ??
                'The zone bar uses your measured maximum. Strain does not, so the strain scores you have already seen stay the same.',
          l?.dayStrainInputsRhrAnchor ??
              'The other anchor is your resting heart rate from the night before, '
                  'so a night the band missed moves the whole day.',
        ].join(' '),
        style: F.cap.copyWith(color: p.ink3, height: 1.5),
      ),
    );
  }
}

/// One workout on the day: icon well (dashed when auto-detected), name, the
/// times, and its strain when it has one.
class _WorkoutRow extends StatelessWidget {
  final IconData icon;
  final String name, line;
  final String? strain;
  final bool auto;
  final VoidCallback onTap;
  const _WorkoutRow({
    required this.icon,
    required this.name,
    required this.line,
    required this.onTap,
    this.strain,
    this.auto = false,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final tint = auto ? C.zone2 : C.strain;
    return Pressable(
      onTap: onTap,
      semanticLabel: [
        name,
        if (auto) TodayCopy.autoDetected.toLowerCase(),
        line,
        if (strain != null) 'strain $strain',
      ].join('. '),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: S.x12 + S.x2),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: S.x2),
          child: Row(children: [
            CustomPaint(
              foregroundPainter: auto ? _DashedCircle(p.ink3) : null,
              child: Container(
                width: S.x10,
                height: S.x10,
                decoration: BoxDecoration(
                    color: auto ? null : C.avatarFill, shape: BoxShape.circle),
                child: Icon(icon, size: 20, color: tint),
              ),
            ),
            const SizedBox(width: S.x3),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text.rich(
                  TextSpan(children: [
                    TextSpan(text: name),
                    if (auto)
                      TextSpan(
                          text: ' · ${TodayCopy.autoDetected}',
                          style: F.over.copyWith(color: p.ink3)),
                  ]),
                  style: F.body.copyWith(
                      color: p.ink, fontWeight: FontWeight.w700),
                ),
                Text(line, style: F.hint.copyWith(color: p.ink2)),
              ]),
            ),
            if (strain != null) ...[
              const SizedBox(width: S.x2),
              Text(strain!, style: F.n20.copyWith(color: tint)),
            ],
          ]),
        ),
      ),
    );
  }
}

/// A dashed ring round an auto-detected workout's icon.
class _DashedCircle extends CustomPainter implements GuideDecoration {
  final Color color;
  const _DashedCircle(this.color);

  @override
  void paint(Canvas cv, Size s) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    final r = s.shortestSide / 2 - .75;
    const dashes = 16;
    for (var i = 0; i < dashes; i++) {
      final a = i * 2 * math.pi / dashes;
      cv.drawArc(Rect.fromCircle(center: s.center(Offset.zero), radius: r), a,
          math.pi / dashes, false, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _DashedCircle o) => o.color != color;
}

/// One zone's day total: label, bar against the biggest zone, minutes.
class _ZoneDayRow extends StatelessWidget {
  final String label, spoken, minutes;
  final double share;
  final Color color;
  const _ZoneDayRow({
    required this.label,
    required this.spoken,
    required this.minutes,
    required this.share,
    required this.color,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Semantics(
      label: spoken,
      excludeSemantics: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 36),
        child: Row(children: [
          SizedBox(
            width: S.x8 - 2,
            child: Text(label,
                style: F.cap.copyWith(
                    color: C.heroBody, fontWeight: FontWeight.w700)),
          ),
          const SizedBox(width: S.x2 + 2),
          Expanded(
            child: ClipRRect(
              borderRadius: R.rPill,
              child: SizedBox(
                height: S.x2 + 2,
                child: Stack(children: [
                  Positioned.fill(child: ColoredBox(color: p.track)),
                  Positioned.fill(
                    child: FractionallySizedBox(
                      alignment: Alignment.centerLeft,
                      widthFactor: share.clamp(0.0, 1.0),
                      child: ColoredBox(color: color),
                    ),
                  ),
                ]),
              ),
            ),
          ),
          const SizedBox(width: S.x2 + 2),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: S.x16),
            child: Text(minutes,
                textAlign: TextAlign.right,
                style: F.n14.copyWith(color: p.ink)),
          ),
        ]),
      ),
    );
  }
}

/// Active calories / Steps: label, big figure, an optional goal bar, hint.
class _FigureTile extends StatelessWidget {
  final String label, value;
  final String? hint;
  final double? progress;
  const _FigureTile(
      {required this.label, required this.value, this.hint, this.progress});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Semantics(
      label: '$label $value${hint == null ? '' : ', $hint'}',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.fromLTRB(S.x4, S.x3 + 2, S.x4, S.x3 + 2),
        decoration: BoxDecoration(color: p.card, borderRadius: R.rLg),
        foregroundDecoration: p.cardEdge(),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: F.cap.copyWith(color: p.ink2)),
          const SizedBox(height: S.x1 + 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(value, style: F.n24.copyWith(color: p.ink)),
          ),
          if (progress != null) ...[
            const SizedBox(height: S.x2),
            ClipRRect(
              borderRadius: R.rPill,
              child: SizedBox(
                height: 6,
                child: Stack(children: [
                  Positioned.fill(child: ColoredBox(color: p.track)),
                  Positioned.fill(
                    child: FractionallySizedBox(
                      alignment: Alignment.centerLeft,
                      widthFactor: progress!,
                      child: const ColoredBox(color: C.strain),
                    ),
                  ),
                ]),
              ),
            ),
            const SizedBox(height: S.x1 + 2),
          ],
          if (hint != null) Text(hint!, style: F.hint.copyWith(color: p.ink3)),
        ]),
      ),
    );
  }
}

/// A workout on the day curve: its minutes on the 00:00–24:00 axis and the
/// name drawn over its shading. Auto-detected ones are lighter and dashed.
@immutable
class StrainSpan {
  final int from, to;
  final String label;
  final bool auto;
  const StrainSpan(this.from, this.to, this.label, {this.auto = false});
}

/// The stored strain curve on a fixed 0–[axisMax] scale and a 00:00–24:00
/// axis: gridlines at 7 and 14, workouts shaded, the wash under the line,
/// the newest minute marked, and the cursor while a finger is on it. A null
/// minute is a gap, never a zero.
class StrainDayPainter extends CustomPainter implements GuidePlot {
  @override
  Color get guideLineColor => C.strain;

  final List<double?> curve;
  final List<StrainSpan> spans;
  final int? cursor, now;
  final Color grid, tick, ink, bg;
  final TextStyle labelStyle, tickStyle;

  /// The whole scale the header names, so two days compare by eye.
  final double axisMax;

  StrainDayPainter({
    required this.curve,
    required this.spans,
    required this.cursor,
    required this.now,
    required this.grid,
    required this.tick,
    required this.ink,
    required this.bg,
    required this.labelStyle,
    required this.tickStyle,
    this.axisMax = 21,
  });

  @override
  void paint(Canvas cv, Size s) {
    const top = 8.0;
    final n = curve.length < 2 ? 1440 : curve.length;
    double x(num m) => m / (n - 1) * s.width;
    double y(double v) =>
        s.height - 1 - (v / axisMax).clamp(0.0, 1.0) * (s.height - 1 - top);

    // Workouts behind everything.
    for (final sp in spans) {
      final r = Rect.fromLTRB(x(sp.from), 0, x(sp.to.clamp(sp.from + 1, n - 1)),
          s.height);
      cv.drawRect(r, Paint()..color = sp.auto ? C.strainAuto : C.strainWorkout);
      if (sp.auto) {
        final edge = Paint()
          ..color = C.strainAutoEdge
          ..strokeWidth = 1;
        for (final ex in [r.left, r.right]) {
          for (var yy = 0.0; yy < s.height; yy += 6) {
            cv.drawLine(Offset(ex, yy), Offset(ex, math.min(yy + 3, s.height)),
                edge);
          }
        }
      }
      final tp = TextPainter(
        text: TextSpan(
            text: sp.label,
            style: labelStyle.copyWith(color: sp.auto ? C.zone2 : C.strain)),
        textDirection: TextDirection.ltr,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: math.max(0, s.width - r.left - 2));
      tp.paint(cv, Offset(r.left + 2, 4));
    }

    // Gridlines at 7 and 14, and the floor, with their values.
    final g = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (final v in [7.0, 14.0]) {
      cv.drawLine(Offset(0, y(v)), Offset(s.width, y(v)), g);
      final tp = TextPainter(
        text: TextSpan(text: v.round().toString(), style: tickStyle),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(cv, Offset(s.width - tp.width - 2, y(v) - tp.height - 1));
    }
    cv.drawLine(Offset(0, s.height - 1), Offset(s.width, s.height - 1), g);

    // The curve, one run of recorded minutes at a time.
    final line = Paint()
      ..color = C.strain
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final area = Paint()..color = C.strainArea;
    int? runStart;
    Path? path;
    void close(int end) {
      final pth = path;
      final st = runStart;
      if (pth == null || st == null) return;
      final fill = Path.from(pth)
        ..lineTo(x(end), s.height - 1)
        ..lineTo(x(st), s.height - 1)
        ..close();
      cv.drawPath(fill, area);
      cv.drawPath(pth, line);
      if (st == end) {
        cv.drawCircle(Offset(x(st), y(curve[st]!)), 1.5, Paint()..color = C.strain);
      }
    }

    for (var i = 0; i < curve.length; i++) {
      final v = curve[i];
      if (v == null) {
        if (runStart != null) close(i - 1);
        runStart = null;
        path = null;
        continue;
      }
      if (runStart == null) {
        runStart = i;
        path = Path()..moveTo(x(i), y(v));
      } else {
        path!.lineTo(x(i), y(v));
      }
    }
    if (runStart != null) close(curve.length - 1);

    final at = now;
    if (at != null && at < curve.length && curve[at] != null) {
      cv.drawCircle(Offset(x(at), y(curve[at]!)), 4, Paint()..color = C.strain);
    }

    final ci = cursor;
    if (ci != null && ci < curve.length && curve[ci] != null) {
      final cx = x(ci);
      cv.drawLine(
          Offset(cx, 0),
          Offset(cx, s.height),
          Paint()
            ..color = ink.withValues(alpha: .5)
            ..strokeWidth = 1);
      final c = Offset(cx, y(curve[ci]!));
      cv.drawCircle(c, 5.5, Paint()..color = bg);
      cv.drawCircle(
          c,
          5.5,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.5
            ..color = ink);
    }
  }

  @override
  bool shouldRepaint(covariant StrainDayPainter o) =>
      o.curve != curve ||
      o.spans.length != spans.length ||
      o.cursor != cursor ||
      o.now != now ||
      o.grid != grid ||
      o.ink != ink;
}
