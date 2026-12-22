import '../../l10n/presentation_text.dart';
// READINESS — the one composite, taken apart.
//
// Two producers meet on this screen and the copy says so rather than blending
// them: the headline number is the weighted composite, and the breakdown is a
// parallel percentile view of the same four inputs. Presenting the second as
// if it decomposed the first would be a small lie that is very hard to catch.

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:openstrap_analytics/onehz.dart' show readinessCompositeMinBaseline;

import '../../compute/findings.dart' show kReadinessEasyBelow, kReadinessGoodFrom;
import '../../compute/onehz_pipeline.dart'
    show readinessInputShortfallNote, readinessUnstableBaselineNote;
import '../../data/day_label.dart';
import '../../data/db.dart';
import '../../data/local_repository.dart';
import '../../l10n/app_localizations.dart';
import '../../models/metric.dart';
import '../../models/payloads.dart' show todayHeadlineOf;
import '../../state/app_state.dart';
import '../activity/emma_widgets.dart' show RoundBackButton;
import '../ui2.dart';
import 'driver_breakdown.dart' show driverAbsenceCard;
import 'emma_detail.dart';
import '../../state/units_controller.dart';
import 'home_screen.dart';
import 'investigate.dart';
import 'metric_detail.dart';
import 'sleep_detail.dart' show SleepDetail;
import '../../compute/early_estimates.dart' show EarlyFigure;
import 'today_cards.dart' show TodayCopy, TodayVitals;
import '../widgets/day_swipe.dart';

/// The need [today]'s settled night was judged against: the sleep score
/// book's need for that night ([SleepScoreBook.needFor]), the same figure Home's
/// sleep ring and the Sleep tab's hero read. Null when there is no settled
/// night or no need was learned for it (the ring then says "of the 8 h
/// default").
num? lastNightNeedFor(Map<String, dynamic> today, SleepScoreBook book) {
  final sl = today['sleep'];
  if (overnightMetric(today, sl is Map ? sl['duration_min'] : null).value ==
      null) {
    return null;
  }
  final status = today['status'] as Map?;
  final night = status?['overnight_day']?.toString() ??
      status?['today_day']?.toString();
  return night == null ? null : book.needFor(night);
}

class ReadinessData {
  final Metric readiness;
  final List<Map<String, dynamic>> breakdown;
  final int inputsUsed;

  /// `readiness_absent_diag` off the stored bundle — per input `{value,
  /// baseline_n}` plus the composite's own `note`. Produced on
  /// EVERY day readiness comes back absent, and until now its only destination
  /// was a Firebase breadcrumb: the app told its developer why the number was
  /// missing and never told the person looking at the gap.
  ///
  /// Null when readiness scored, which is the same fact as the number existing.
  final Map<String, dynamic>? absentDiag;

  /// The last night that scored, when that is NOT today's.
  ///
  /// It is no longer the source of the number above — [overnightMetric]
  /// refuses an older night, so the headline is today's or it is absent, and
  /// the screen no longer wears a date in its nav bar claiming otherwise. What
  /// is left is coverage: naming the night the data stops at, inside the
  /// absence.
  final String? heldOverNight;

  /// DENSE — one slot per calendar day, `null` where no score was stored. The
  /// chart under it is dated, and `seriesOf` (values only) cannot date
  /// anything: a five-point series from five scattered weeks used to be drawn
  /// as five consecutive days.
  final List<double?> series;

  /// The calendar day [series] ends on: the day it was densified, not the day
  /// it is drawn. A screen left open across midnight keeps dating its scores
  /// with the days they are from. Null (a fixture) reads the day it is drawn.
  final DateTime? anchor;

  /// `todayHeadlineOf` off the same `getToday()`: the state and update note
  /// Home shows beside this number.
  final Map<String, dynamic> head;

  /// Why `getInsights()` withheld the cross-day rollup, or null when it did
  /// not (`staleReasonOf`). A withheld rollup is why the breakdown is empty,
  /// and "takes about two weeks of nights" is the wrong reason to give then.
  final Map<String, dynamic>? insightsStale;

  bool get provisional => head['recovery_state'] == 'provisional';

  /// The past day this was read for, or null for today. Set only by
  /// [loadForDay].
  final String? day;

  /// Last night's HRV, resting heart rate, breathing rate and skin
  /// temperature against her usual ranges: the same readings and baselines
  /// the Health monitor sheet shows (today only).
  final TodayVitals vitals;

  /// Last night's time asleep and the need LAST NIGHT was judged against
  /// ([lastNightNeedFor]: the same need as Home's sleep ring and the Sleep
  /// tab's hero), for the link to the Sleep tab (today only). Never tonight's
  /// need: that one belongs to bedtime and the sleep plan.
  final Metric sleepMin;
  final num? needMin;

  /// Her name from the profile, or null.
  final String? name;

  /// The first-fortnight EARLY ESTIMATE (`compute/early_estimates.dart`),
  /// set only while [readiness] is absent because her baseline is still
  /// filling, and only for a settled night. Never stored.
  final EarlyFigure? early;

  const ReadinessData({
    this.early,
    this.day,
    this.head = const {},
    this.readiness = Metric.empty,
    this.breakdown = const [],
    this.inputsUsed = 0,
    this.heldOverNight,
    this.series = const [],
    this.anchor,
    this.absentDiag,
    this.insightsStale,
    this.vitals = TodayVitals.empty,
    this.sleepMin = Metric.empty,
    this.needMin,
    this.name,
  });

  /// The most nights any input has towards its usual, from the absence
  /// diagnostic: how far the first fortnight has got. Null when there is no
  /// diagnostic or every input already has its nights.
  int? get learningNights {
    final diag = absentDiag;
    if (diag == null) return null;
    var most = 0;
    var short = false;
    for (final k in const ['hrv', 'rhr', 'resp', 'temp']) {
      final e = diag[k];
      if (e is! Map) continue;
      final n = (e['baseline_n'] as num?)?.toInt() ?? 0;
      if (n > most) most = n;
      if (n < readinessCompositeMinBaseline) short = true;
    }
    return short ? most : null;
  }

  /// A past day, as Home's day switcher shows it: the stored score for
  /// [date] and that day's own absence diagnostic. No breakdown — the
  /// percentile view only exists in today's insights, and borrowing today's
  /// would put this morning's ranking under last Tuesday's number.
  static Future<ReadinessData> loadForDay(
      LocalRepository repo, String date) async {
    final overview = await repo.getDayOverview(date);
    final chart = await repo.getChart('recovery');
    final readiness = metricOf(overview['readiness']);
    final anchor = DateTime.now();
    return ReadinessData(
      day: date,
      readiness: readiness,
      series: denseDays(pointsOf(chart), 90),
      anchor: anchor,
      absentDiag: readiness.value != null
          ? null
          : await LocalDb.readinessAbsentDiag(date),
    );
  }

  static Future<ReadinessData> load(LocalRepository repo,
      [UnitsController? units]) async {
    final today = await repo.getToday();
    final cd = await repo.getInsights();
    final chart = await repo.getChart('recovery');

    final daily = today['daily'];
    final gb = cd['readiness_glassbox'];
    final todayDay = (today['status'] as Map?)?['today_day']?.toString();

    // The readings behind the inputs, the same way Home's Health monitor
    // reads them. Extras: a failed read leaves the rows out, never the score.
    var vitals = TodayVitals.empty;
    try {
      Map<String, dynamic>? heart;
      if (todayDay != null) heart = await repo.getDayHeart(todayDay);
      final rhr = overnightMetric(
          today, daily is Map ? daily['resting_hr'] : null);
      vitals = await TodayVitals.load(
          repo, today, rhr, null, heart, null, units);
    } catch (_) {}
    final sleep = today['sleep'];
    num? lastNightNeed;
    try {
      lastNightNeed = lastNightNeedFor(
          today, await SleepScoreBook.load(repo, insights: cd));
    } catch (_) {}
    String? name;
    try {
      name = (await repo.getProfile())['name']?.toString().trim();
    } catch (_) {}
    final v = envValue(gb) ?? const <String, dynamic>{};
    final bd = v['breakdown'];

    // Same rule as Home: a provisional night shows its own number, greyed.
    final head = todayHeadlineOf(today);
    final readiness = head['recovery_state'] == 'provisional'
        ? metricOf(daily is Map ? daily['readiness_provisional'] : null)
        : overnightMetric(
            today, daily is Map ? daily['readiness'] : null);

    return ReadinessData(
      head: head,
      readiness: readiness,
      // Same gate as Home: only in place of an absent score on today's own
      // settled night, never beside a provisional one.
      early: readiness.value == null &&
              head['recovery_state'] != 'provisional' &&
              staleOvernightNote(today) == null &&
              daily is Map
          ? EarlyFigure.fromJson(daily['readiness_early'])
          : null,
      // `narrative` and the glass-box `score` are DELIBERATELY not read. Both
      // belong to the deprecated percentile score, which bands at 70/40 while
      // the headline composite bands at 61/37/26 (see `readinessBand`) —
      // printing its verdict under the ring put "You're ready" directly
      // beneath "45 · Take it easy". The
      // breakdown below IS worth keeping; it is a parallel ranking of the same
      // four inputs, and the footer now says so.
      breakdown: [
        for (final e in (bd is List ? bd : const []))
          if (e is Map) e.cast<String, dynamic>(),
      ],
      inputsUsed: (v['inputs_used'] as num?)?.toInt() ?? 0,
      insightsStale: staleReasonOf(cd),
      heldOverNight: heldOverNightOf(today),
      series: denseDays(pointsOf(chart), 90),
      anchor: DateTime.now(),
      vitals: vitals,
      sleepMin: overnightMetric(
          today, sleep is Map ? sleep['duration_min'] : null),
      needMin: lastNightNeed,
      name: name == null || name.isEmpty ? null : name,
      // Only read when there is nothing to explain away — a scored day has no
      // diag in its bundle anyway, and this is one more day_result decode.
      //
      // TODAY'S DAY, never the held-over one. The held-over night usually
      // scored fine, so its diagnostic explains an absence that is not the one
      // on screen: it would list four measured inputs under a card saying the
      // number is missing. A day with no bundle has no diag and this comes back
      // null, which is correct — the note on the metric is the reason then.
      absentDiag: readiness.value != null
          ? null
          : await LocalDb.readinessAbsentDiag(
              (today['status'] as Map?)?['today_day']?.toString()),
    );
  }
}

class ReadinessDetail extends StatefulWidget {
  final ReadinessData? data;

  /// The day to read, as a local label. Null means today.
  final String? day;
  const ReadinessDetail({super.key, this.data, this.day});

  @override
  State<ReadinessDetail> createState() => _ReadinessDetailState();
}

class _ReadinessDetailState extends State<ReadinessDetail> {
  ReadinessData? _d;
  bool _loading = true;

  /// The history slot under the finger, or null.
  int? _pick;

  /// The trend's range: 7 or 30 days, whichever has enough history.
  int _range = 7;

  /// The day being shown, as a label; null is today. Starts as the caller's
  /// and moves with a swipe.
  String? _day;

  /// The day a swipe in flight is nearest to, for the header; null at rest.
  String? _peek;

  /// Every derived day, newest first: how far back a swipe can go.
  List<String> _days = const [];

  // A second swipe can start a load before the first has finished; only the
  // newest may paint.
  int _loadToken = 0;

  @override
  void initState() {
    super.initState();
    _day = widget.day ?? widget.data?.day;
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
    final units = unitsNow(context);
    if (repo == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    // The days a swipe can reach, read once. A failed read costs the swipe,
    // never the screen.
    var days = _days;
    if (days.isEmpty) {
      try {
        days = await repo.availableDays();
      } catch (_) {}
    }
    try {
      final day = _day;
      final d = day == null || day == todayLabel()
          ? await ReadinessData.load(repo, units)
          : await ReadinessData.loadForDay(repo, day);
      if (mounted && token == _loadToken) {
        setState(() => (_d = d, _days = days, _loading = false));
      }
    } catch (_) {
      if (mounted && token == _loadToken) {
        setState(() => (_days = days, _loading = false));
      }
    }
  }

  /// Another day, from a swipe or the switcher. The day on screen goes with the step, so it
  /// never sits under the new date while the new one loads.
  void _goDay(String day) {
    setState(() {
      _day = day == todayLabel() ? null : day;
      _peek = null;
      _d = null;
      _pick = null;
      _loading = true;
    });
    _load();
  }

  /// Whether there is another day to swipe to. Not on a preloaded fixture,
  /// which has no repo to read another day from.
  bool get _swipes =>
      widget.data == null &&
      DaySwipe.hasRange(_days.isEmpty ? null : _days.last, todayLabel());

  static const _side = S.x4 + 2;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    final d = _d ?? const ReadinessData();
    final v = d.readiness.value;
    final band = readinessBand(v, l);
    final today = d.day == null;

    final body = <Widget>[
      // The same switcher as Day strain; a swipe and it move the one day.
      if (_swipes) ...dayNavRow(_day ?? todayLabel(), _days, _goDay),
      if (_swipes) const DaySwipeHint(),
      if (_loading && _d == null) ...[
        const SizedBox(height: S.x8),
        const Center(child: CircularProgressIndicator()),
      ] else ...[
        _hero(c, p, d, v, band),

        // Not scored, and not because she is new: the pipeline's own reason
        // and the per-input record, exactly as before.
        if (v == null && _learning(d) == null) ...[
          const SizedBox(height: S.x3),
          _absentReason(c, p, d),
        ] else if (v == null && d.absentDiag != null)
          // Still learning: the friendly note above carries the reason; the
          // per-input record stays, as the pipeline's own account.
          Section(l?.readinessDetailWhatWasMissing ?? 'What was missing',
              _absence(c, p, d.absentDiag!)),

        // ── What drove it: today's four inputs ──
        // The rollup was withheld: why the points are missing.
        if (today && v != null && d.breakdown.isEmpty && d.insightsStale != null) ...[
          const SizedBox(height: S.x4),
          driverAbsenceCard(c, stale: d.insightsStale, onSync: syncOf(c)),
        ],
        if (today && (d.vitals.rows.isNotEmpty || d.breakdown.isNotEmpty)) ...[
          const SizedBox(height: S.x4),
          _drivers(c, p, d),
        ] else if (today && v != null && d.breakdown.isEmpty && d.insightsStale == null) ...[
          const SizedBox(height: S.x4),
          StatusCard(
            l?.readinessDetailNoBreakdownTitle ?? 'No breakdown yet',
            l?.readinessDetailNoBreakdownBody ??
                'Ranking each input against your own history takes '
                    'about two weeks of nights.',
            icon: LucideIcons.listTree,
          ),
        ],

        // ── Sleep is not an input: a door to the Sleep tab ──
        if (today) ...[
          const SizedBox(height: S.x4),
          _sleepLink(c, d),
        ],

        // ── Trend ──
        const SizedBox(height: S.x4),
        _trend(c, p, d),

        const SizedBox(height: S.x5),
        // A past day opened from Home carries its day into Nerd stats.
        investigateRow(c, () => go(c, Investigate('readiness', day: d.day))),
      ],
    ];

    return Scaffold(
      backgroundColor: p.page,
      body: SafeArea(
        // The header stays put above the scroll, as on Day strain: it names
        // the day, and the day's page slides under it on a swipe.
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(_side, S.x3, _side, 0),
            child: _header(c, p, d),
          ),
          Expanded(
            child: DaySwipe(
              day: _day ?? todayLabel(),
              first: _days.isEmpty ? null : _days.last,
              last: todayLabel(),
              enabled: _swipes,
              onDay: _goDay,
              onPeek: (day) => setState(() => _peek = day),
              placeholder: (c, day) => Padding(
                padding: const EdgeInsets.fromLTRB(_side, S.x4, _side, 0),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ...dayNavRow(day, _days, (_) {}),
                      const SizedBox(height: S.x8),
                      const Center(child: CircularProgressIndicator()),
                    ]),
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(_side, S.x4, _side, S.x8),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: body),
              ),
            ),
          ),
        ]),
      ),
    );
  }

  /// How many nights the first fortnight has got to, while recovery is not
  /// scored because it is still learning her usual: the per-input record, or
  /// 0 when nothing has ever scored and there is no record yet. Null once
  /// that is not the reason.
  int? _learning(ReadinessData d) => d.heldOverNight != null
      ? null
      : d.learningNights ??
          (d.absentDiag == null && d.series.every((x) => x == null) ? 0 : null);

  /// Back (to Today), "Recovery" and the day, no tab bar (07-RecoveryDetail).
  Widget _header(BuildContext c, P p, ReadinessData d) {
    final l = AppLocalizations.of(c);
    final day = _peek ?? _day ?? d.day ?? todayLabel();
    return Row(children: [
      const RoundBackButton(),
      Expanded(
        child: Column(children: [
          Semantics(
            header: true,
            child: Text(l?.readinessDetailTitle ?? 'Recovery',
                style: F.body.copyWith(
                    color: p.ink, fontWeight: FontWeight.w700)),
          ),
          // The switcher below names the day when it is showing.
          if (!_swipes || _days.length < 2)
            Text(prettyDay(day, l), style: F.hint.copyWith(color: p.ink2)),
        ]),
      ),
      const SizedBox(width: S.tap),
    ]);
  }

  /// The mint ring with the score, the band pill and one line. Not scored in
  /// her first fortnight: the ring's track and the friendly learning note.
  Widget _hero(BuildContext c, P p, ReadinessData d, num? v,
      ({String label, Color color, int tier}) band) {
    final l = AppLocalizations.of(c);
    final learning = v == null ? _learning(d) : null;
    final early = v == null ? d.early : null;
    final line = v == null ? '' : TodayCopy.recoveryLine(band.tier);
    return GuideBox(
      card: true,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(S.x5, S.x6, S.x5, S.x6),
        decoration: const BoxDecoration(
            gradient: C.recoveryHeroGradient, borderRadius: R.rXxl),
        child: Column(children: [
          HeroRing(
            frac: early != null
                ? (early.value / 100).clamp(0.0, 1.0)
                : v == null
                ? null
                : d.readiness.normalized(100),
            color: early != null
                ? readinessBand(early.value, l).color
                : band.color,
            // An early estimate wears the provisional figure's muted ink.
            muted: d.provisional || early != null,
            value: early != null
                ? '${early.value.round()}'
                : v == null
                ? (learning != null
                    ? 'Learning'
                    : (l?.homeReadinessNotScored ?? 'Not scored'))
                : '${v.round()}',
            suffix: '%',
            caption: l?.readinessDetailTitle ?? 'Recovery',
          ),
          if (v != null) ...[
            const SizedBox(height: S.x3 + 2),
            BandPill(band.label, d.provisional ? p.ink3 : band.color),
          ],
          if (early != null) ...[
            const SizedBox(height: S.x2),
            Text(TodayCopy.earlyNight(early.step, early.need),
                textAlign: TextAlign.center,
                style: F.cap.copyWith(color: p.ink3)),
          ],
          if (recoveryStateLine(d.head, l) case final note?) ...[
            const SizedBox(height: S.x2),
            Text(note,
                textAlign: TextAlign.center,
                style: F.cap.copyWith(color: p.ink3)),
          ],
          if (line.isNotEmpty) ...[
            const SizedBox(height: S.x3 + 2),
            Text(line,
                textAlign: TextAlign.center,
                style: F.copy.copyWith(color: C.heroBody)),
          ],
          if (learning != null || early != null) ...[
            const SizedBox(height: S.x4),
            LearningNote(
              title: SleepCopy.learning(d.name),
              detail: early != null
                  ? TodayCopy.earlyRecoveryBody
                  : learning == 0
                  ? 'Recovery appears once EmmaFit knows your usual HRV, '
                      'resting heart rate and breathing, which takes about '
                      'two weeks of nights. Wear your band tonight to start.'
                  : [
                      'Night $learning of $readinessCompositeMinBaseline.',
                      // The pipeline's own reason, said once, here.
                      if (needMessageFromNote(d.readiness.note) ??
                              recoveryShortfallText(l, d.absentDiag)
                          case final why?)
                        why.endsWith('.') ? why : '$why.',
                      'Recovery appears once EmmaFit knows your usual HRV, '
                          'resting heart rate and breathing.',
                    ].join(' '),
              have: learning ?? early!.step - 1,
              need: readinessCompositeMinBaseline,
              color: C.recovery,
            ),
          ],
        ]),
      ),
    );
  }

  /// The pipeline's reason for a missing score, and what was missing.
  Widget _absentReason(BuildContext c, P p, ReadinessData d) {
    final l = AppLocalizations.of(c);
    final diagReason = recoveryShortfallText(l, d.absentDiag) ??
        readinessUnstableBaselineNote(d.absentDiag?['note']?.toString());
    final note = d.readiness.note;
    final bannerShowsDiag = d.heldOverNight == null &&
        (needMessageFromNote(note) != null || whyFromNote(note) == null);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      StatusCard.forMetric(
              l?.readinessDetailNotScoredTitle ?? 'Recovery is not scored',
              d.readiness,
              why: diagReason ?? '',
              gap: d.heldOverNight == null
                  ? null
                  : (l?.readinessDetailLastNightScored(
                          prettyDay(d.heldOverNight, l)) ??
                      'The last night scored was '
                          '${prettyDay(d.heldOverNight, l)}.')) ??
          const SizedBox.shrink(),
      if (d.absentDiag != null)
        Section(
            l?.readinessDetailWhatWasMissing ?? 'What was missing',
            _absence(c, p, d.absentDiag!,
                fallbackReason: bannerShowsDiag ? null : diagReason)),
    ]);
  }

  /// "What drove it": the four real inputs, last night against her usual,
  /// with the points each moved its ranking. Sleep is not one of them.
  Widget _drivers(BuildContext c, P p, ReadinessData d) {
    final l = AppLocalizations.of(c);
    // Vital key → the breakdown's own short name.
    const order = {
      'hrv': 'hrv',
      'resting_hr': 'rhr',
      'resp_rate': 'resp',
      'skin_temp': 'temp',
    };
    // Higher is better for HRV, lower for resting heart rate; breathing and
    // skin temperature have no better side.
    const better = {'hrv': true, 'resting_hr': false};
    final byKey = {for (final r in d.vitals.rows) r.key: r};
    final ranked = <String, Map<String, dynamic>>{
      for (final b in d.breakdown) b['label'].toString(): b,
    };
    final rows = <Widget>[];
    var anyBand = false;
    for (final e in order.entries) {
      final r = byKey[e.key];
      final b = ranked[e.value];
      if (r == null && b == null) continue;
      final band = r?.band;
      if (band != null) anyBand = true;
      final side = r?.side;
      final used = b?['used'] == true;
      final num? pts = used ? (b?['weighted_contribution'] as num?) : null;
      final good = better[e.key];
      // Last night against her usual: the reading's own side when there is
      // one, else the ranking's (inside or past its smallest real change).
      final sideWord = switch (side) {
        Side.inside => 'Within usual',
        Side.above => 'Above usual',
        Side.below => 'Below usual',
        null => used
            ? (b?['past_mdc'] == true ? 'Outside usual' : 'Within usual')
            : r != null && r.measured
                ? TodayCopy.stillLearning
                // Not measured: the row's value already says so, once.
                : '',
      };
      final ptsText = pts == null
          ? ''
          : ' · ${pts >= 0 ? '+' : '−'}${pts.abs().toStringAsFixed(1)} pts';
      final goodNews = side == null || side == Side.inside
          ? null
          : good == null
              ? false
              : (side == Side.above) == good;
      final dot = side == Side.inside
          ? p.ink
          : (pts != null ? pts >= 0 : (goodNews ?? false))
              ? C.recovery
              : C.stressHigh;
      final effColor = pts != null
          ? (pts >= 1
              ? C.recovery
              : pts <= -1
                  ? C.stressHigh
                  : p.ink2)
          : goodNews == null
              ? p.ink2
              : goodNews
                  ? C.recovery
                  : C.stressHigh;
      ({double lo, double hi, double min, double max, double at})? strip;
      final raw = r?.raw;
      if (band != null && raw != null) {
        final w = (band.hi - band.lo).abs();
        final pad = w <= 0 ? 1.0 : w * .9;
        var lo = band.lo - pad, hi = band.hi + pad;
        if (raw < lo) lo = raw - pad * .2;
        if (raw > hi) hi = raw + pad * .2;
        strip = (lo: band.lo, hi: band.hi, min: lo, max: hi, at: raw);
      }
      final usual = [
        if (band != null)
          r!.usualText ?? TodayCopy.yourUsual(r.withUnit(r.rangeText!))
        else
          // A reading with its own wording for the wait (skin temperature:
          // "2 more nights to compare with your usual") says that instead.
          (r?.words == null ? r?.usualText : null) ??
              TodayCopy.yourUsual(
                  'still learning ($kUsualMinDays nights needed)'),
        // PE-1: the HRV ranked here was the wearable's own readings.
        if (b?['source'] == 'device_rmssd')
          l?.readinessDetailFromDeviceReadings ??
              "from your device's own readings",
      ].join(' · ');
      final measured = r != null && r.measured;
      rows.add(RecoveryDriverRow(
        first: rows.isEmpty,
        name: driverLabel(e.value, l),
        value: r?.valueText ?? TodayCopy.notMeasuredShort,
        unit: measured && r.words == null ? r.unit : null,
        strip: strip,
        usual: usual,
        effect: '$sideWord$ptsText',
        effectColor: effColor,
        dotColor: dot,
      ));
    }
    return EmmaCard(
      title: 'What drove it',
      trailing: Text('vs your usual · last night',
          textAlign: TextAlign.right,
          style: F.hint.copyWith(color: p.ink3)),
      gap: S.x1,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (!anyBand && d.breakdown.isEmpty) ...[
          const SizedBox(height: S.x2),
          LearningNote(
            title: SleepCopy.learning(d.name),
            detail: 'Your usual ranges appear after $kUsualMinDays nights. '
                'Until then these are last night’s readings.',
            color: C.recovery,
          ),
          const SizedBox(height: S.x1),
        ],
        ...rows,
        const SizedBox(height: S.x1),
        Text(
          'Recovery weighs HRV most, then resting heart rate, breathing rate '
          'and skin temperature. Points show how far each input moved its '
          'ranking against your own history: a parallel view of the same '
          'inputs, so they don’t add up exactly to your score.',
          style: F.hint.copyWith(color: p.ink3, height: 1.45),
        ),
      ]),
    );
  }

  /// "Last night's sleep … → Sleep tab". Sleep is not a recovery input, so
  /// it is a door, not a driver.
  Widget _sleepLink(BuildContext c, ReadinessData d) {
    final asleep = d.sleepMin.value;
    final String sub;
    if (asleep == null) {
      sub = 'No night scored yet';
    } else {
      final m = sleepRingModel(durationMin: asleep, needMin: d.needMin);
      sub = '${hm(asleep)} · ${m.pct}% '
          '${m.targetIsDefault ? SleepCopy.ofDefault : SleepCopy.ofYourNeed}';
    }
    return LinkCard(
      icon: LucideIcons.moon,
      iconColor: C.sleep,
      title: 'Last night’s sleep',
      sub: sub,
      onTap: () => _openSleepTab(c),
    );
  }

  /// Back to the shell and over to the Sleep tab (the shell's own nav
  /// request), or the Sleep screen pushed when there is no shell (tests).
  void _openSleepTab(BuildContext c) {
    AppState? app;
    try {
      app = c.read<AppState>();
    } catch (_) {}
    if (app == null) {
      go(c, const SleepDetail());
      return;
    }
    Navigator.of(c).popUntil((r) => r.isFirst);
    app.navRequest.value = 1;
  }

  /// Recovery trend: 7 / 30 days, bars in their band's colour over the Steady
  /// band; drag to read a day. A view is offered once there are that many
  /// days since her first score; before 7, the learning note.
  Widget _trend(BuildContext c, P p, ReadinessData d) {
    final l = AppLocalizations.of(c);
    final first = d.series.indexWhere((v) => v != null);
    final span = first < 0 ? 0 : d.series.length - first;
    final scored = d.series.whereType<double>().length;
    final options = [for (final n in const [7, 30]) if (span >= n) n];
    if (options.isEmpty) {
      return EmmaCard(
        title: 'Recovery trend',
        child: LearningNote(
          title: SleepCopy.learning(d.name),
          detail: scored == 0
              ? 'Your first recovery score starts the trend. A week of '
                  'scores makes the 7-day view.'
              : SleepCopy.daysSoFar(span, 7),
          have: span,
          need: 7,
          color: C.recovery,
        ),
      );
    }
    final n = options.contains(_range) ? _range : options.first;
    final win = d.series.sublist(d.series.length - n);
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
      return '$day · ${v.round()}% · ${readinessBand(v, l).label}';
    }

    final present = win.whereType<double>().toList();
    final readout = pick != null
        ? says(pick)
        : present.isEmpty
            ? ''
            : 'Average ${(present.reduce((a, b) => a + b) / present.length).round()}% '
                'over ${present.length == n ? '$n days' : '${present.length} scored days'}';
    int slot(double v) => (v * n).floor().clamp(0, n - 1);

    return EmmaCard(
      title: 'Recovery trend',
      trailing: options.length < 2
          ? null
          : Align(
              alignment: Alignment.centerRight,
              child: RangeToggle(
                options: options,
                selected: n,
                onSelect: (o) => setState(() => (_range = o, _pick = null)),
              ),
            ),
      gap: S.x2 + 2,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        // One line whatever it says, so selecting a day never moves the
        // bars under the finger. The slider speaks it in full.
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
        Semantics(container: true, child: Scrubber(
          value: pick == null ? null : (pick + .5) / n,
          step: 1 / n,
          label: l?.readinessDetailTitle ?? 'Recovery',
          describe: (v) => says(slot(v)),
          onChanged: (v) => setState(() => _pick = slot(v)),
          onEnd: () => setState(() => _pick = null),
          child: BarRow(
            values: win,
            max: 100,
            height: S.trendPlot,
            selected: pick,
            emphasis: n - 1,
            gap: n <= 7 ? S.x3 : 3,
            barRadius: n <= 7 ? R.rBarTop : R.rBarTopThin,
            band: (kReadinessEasyBelow.toDouble(), kReadinessGoodFrom.toDouble()),
            bandFill: C.recoveryBand,
            bandEdge: C.recoveryBandEdge,
            colorOf: (_, v) => readinessBand(v, l).color,
          ),
        )),
        const SizedBox(height: S.x1),
        ExcludeSemantics(
          child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Text(
                n <= 7
                    ? weekdayShortName(DateTime.parse(dayAt(0)).weekday, l)
                    : '${n - 1 + behind} days ago',
                style: F.tick.copyWith(color: p.ink3)),
            Text(
                behind <= 0
                    ? (l?.readinessDetailToday ?? 'Today')
                    : shortDay(dayAt(n - 1), l),
                style: F.tick.copyWith(color: p.ink3)),
          ]),
        ),
        const SizedBox(height: S.x2),
        Wrap(spacing: S.x3, runSpacing: S.x1, children: [
          for (final (label, color) in [
            (
              '${l?.homeReadinessGoodToGo ?? 'Good to go'} / '
                  '${l?.homeReadinessSteady ?? 'Steady'}',
              C.bandGood
            ),
            (l?.homeReadinessTakeItEasy ?? 'Take it easy', C.bandEasy),
            (l?.homeReadinessRestToday ?? 'Rest today', C.bandRest),
          ])
            Row(mainAxisSize: MainAxisSize.min, children: [
              Container(
                  width: S.x2,
                  height: S.x2,
                  decoration:
                      BoxDecoration(color: color, shape: BoxShape.circle)),
              const SizedBox(width: S.x1 + 1),
              Flexible(
                  child: Text(label, style: F.hint.copyWith(color: p.ink3))),
            ]),
        ]),
        const SizedBox(height: S.x2),
        Text(
            'Shaded band: Steady (${kReadinessEasyBelow.round()}–'
            '${(kReadinessGoodFrom - 1).round()}%). Drag across the bars to '
            'read a day.',
            style: F.hint.copyWith(color: p.ink3)),
      ]),
    );
  }

  /// The pipeline's own absence diagnostic, one row per input: did last night
  /// produce this input, and how many of your own nights are behind it
  /// against the floor every input needs ([readinessCompositeMinBaseline]).
  /// The genuine "why" sentence lives ONLY in the banner above this section
  /// now (built from the same [readinessInputShortfallNote] off the same
  /// [diag]) — this used to repeat a second copy of it here, which read as
  /// the screen saying the same thing twice.
  /// [fallbackReason] is non-null ONLY in the one case the banner above this
  /// section does not already show the diagnostic reason itself: a held-over
  /// night (the `gap` sentence replaces `why:`), or a prose note on the
  /// metric that `StatusCard.forMetric` prefers over it. Null in the ordinary case — the banner
  /// already said it once, and repeating it here is the exact duplication a
  /// prior pass of this same PR removed.
  Widget _absence(
    BuildContext c,
    P p,
    Map<String, dynamic> diag, {
    String? fallbackReason,
  }) {
    final l = AppLocalizations.of(c);
    final rows = <(String, String)>[];
    for (final k in const ['hrv', 'rhr', 'resp', 'temp']) {
      final e = diag[k];
      if (e is! Map) continue;
      final n = (e['baseline_n'] as num?)?.toInt() ?? 0;
      rows.add((
        driverLabel(k, l),
        '${e['value'] == true ? (l?.readinessDetailMeasured ?? 'Measured') : (l?.readinessDetailNotMeasured ?? 'Not measured')} · '
            '${l?.readinessDetailNightsOfTarget(n, readinessCompositeMinBaseline) ?? '$n of $readinessCompositeMinBaseline nights'}',
      ));
    }

    if (rows.isEmpty) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Surface(
        pad: const EdgeInsets.symmetric(horizontal: S.x4),
        child: Column(
          // Explicit, not the default `center`: each row's inner Column
          // shrink-wraps to its own (narrow) text width, same as every row
          // in `_breakdown` below it — the difference is that `_breakdown`'s
          // rows are a `Row` (fills the full width by default regardless of
          // the parent's alignment), so only this Column needed the
          // alignment said out loud for the two sections to actually match.
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < rows.length; i++) ...[
              if (i > 0) Divider(color: p.line, height: 1),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: S.x3),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(rows[i].$1, style: F.body.copyWith(color: p.ink)),
                      Text(rows[i].$2,
                          style: F.over.copyWith(color: p.ink3)),
                    ]),
              ),
            ],
          ],
          ),
        ),
        if (fallbackReason != null) ...[
          const SizedBox(height: S.x3),
          Text(
            presentationText(l, fallbackReason),
            style: F.cap.copyWith(color: p.ink3, height: 1.5),
          ),
        ],
      ],
    );
  }
}

/// The recovery "not scored" reason for the screens, in her words.
///
/// The pipeline's sentence for a night that produced too few usable inputs is
/// "Needs more consistently measured nights", which reads as "keep waiting"
/// when her usual ranges are already learned and the cause is LAST NIGHT'S
/// readings (snag S5). In that one case this says how many readings recovery
/// needs and how many came through, from the same stored diagnostic
/// (`need_inputs:have=H,need=N`). Every other case is the pipeline's own
/// sentence, unchanged. Wording only: nothing here decides whether to score.
String? recoveryShortfallText(
  AppLocalizations? l,
  Map<String, dynamic>? diag, {
  String metricName = 'readiness',
}) {
  final base = readinessInputShortfallNote(diag, metricName: metricName);
  if (diag == null) return base;
  final m = RegExp(r'^need_inputs:have=(\d+),need=(\d+)')
      .firstMatch('${diag['note']}');
  if (m == null) return base;
  final have = int.parse(m.group(1)!), need = int.parse(m.group(2)!);
  // Still learning (no input has its fourteen nights yet): the pipeline's
  // "Needs N more nights" is the true cause, so it stands.
  final learned = [
    for (final k in const ['hrv', 'rhr', 'resp'])
      (diag[k] is Map ? (diag[k]['baseline_n'] as num?)?.toInt() : null) ?? 0,
  ].any((n) => n >= readinessCompositeMinBaseline);
  if (!learned || have >= need) return base;
  if (base != null && !base.startsWith('Needs more consistently')) return base;
  return l?.emmaRecoveryInputsShort(need, have) ??
      'Recovery needs $need overnight readings, and last night gave $have.';
}
