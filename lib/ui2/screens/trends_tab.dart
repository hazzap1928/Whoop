// TRENDS — the EmmaFit Trends tab (09-Trends, brief spec 9).
//
// Visual only. Every figure here is drawn from series the app already stores:
// the daily recovery and strain series, time asleep, HRV and resting heart
// rate, and the newest day bundle's personal baselines. Averages are plain
// means of what is on screen; "your usual" and the verdict against it are the
// shared trend reading (trend.dart), the same one the metric screens use.
//
// The older Health screen (Overview, Explore, charts, Vitals, Labs and the
// doctor report) is kept whole and opened from the doors under the cards.

import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../data/day_label.dart';
import '../../data/local_repository.dart';
import '../../l10n/app_localizations.dart';
import '../../l10n/decimal_text.dart';
import '../guides/help_entry.dart';
import '../skeleton/guide_plot.dart' show GuidePlot;
import '../ui2.dart';
import 'emma_detail.dart';
import 'health_screen.dart' show HealthScreen;
import 'home_screen.dart'
        show
        ChartPoint,
        denseDays,
        go,
        hm,
        loadTodayNightScore,
        pointsOf,
        repoOf,
        valuesOf,
        weekdayShortName;
import 'metric_detail.dart' show detailLinkRow;

/// Copy this screen adds that has no catalogue entry yet. UK English.
class TrendsCopy {
  TrendsCopy._();
  static const title = 'Trends';
  static String lately(String? name) => name == null || name.isEmpty
      ? 'How you’ve been lately'
      : 'How you’ve been lately, $name';
  static const strainVsRecovery = 'Strain vs recovery';
  static const svrRest = 'Each day’s recovery with that day’s strain';
  static const recoveryPct = 'Recovery %';
  static const dayStrain = 'Day strain';
  static const dragDay = '· Drag to read a day';
  static const avgRecovery = 'Avg recovery';
  static const avgStrain = 'Avg strain';
  static const timeAsleep = 'Time asleep';
  static const hrv = 'HRV';
  static const restingHr = 'Resting heart rate';
  static const average = 'average';
  static const today = 'Today';
  static const within = 'Within your usual';
  static const above = 'Above your usual';
  static const below = 'Below your usual';
  static const footnote =
      'Your usual range appears after 14 nights. The 90-day view unlocks '
      'once EmmaFit has 90 days of your data.';
  static const more = 'More about your health';
  static const overviewSub = 'Last night’s readings, findings and naps';
  static const exploreSub = 'Every measure EmmaFit keeps, by body system';
  static const chartsTitle = 'Charts and consistency';
  static const chartsSub = 'Resting HR, HRV and sleep over 30 days';
  static const vitalsSub = 'Heart, breathing and oxygen, day by day';
  static const labsSub = 'Blood test results, and a report for your doctor';

  static String nDayAverage(int n) => '$n-day average';
  static String lastDays(int n) => 'Last $n days';
  static String daysAgo(int n) => '$n days ago';
  static String latest(String v) => 'Latest $v';
  static String shaded(String r) => 'Shaded: your usual $r';
  static String noReadings(int n) => 'No readings in the last $n days.';
  static String usualAfter(int have) =>
      'Your usual range appears after $kUsualMinDays nights · $have so far';
  static String over(String d) => '· $d over';
  static String under(String d) => '· $d under';
  static String svrRead(String day, String rec, String strain) =>
      '$day · Recovery $rec · Strain $strain';
}

/// What the Trends tab draws: five stored daily series, dense over the last
/// 90 calendar days, and the baselines behind HRV and resting HR.
class TrendsData {
  /// One slot per calendar day ending on [anchor], null where no value was
  /// stored. Recovery %, day strain, minutes asleep, HRV (ms), resting HR.
  final List<double?> recovery, strain, sleep, hrv, rhr;

  /// The EmmaFit sleep score (snag H2), one slot per calendar day like the
  /// others, worked out from the stored nights rather than stored itself.
  final List<double?> sleepScore;

  /// Every stored value, oldest first: what the usual range is built from.
  final List<double> sleepStored, hrvStored, rhrStored, sleepScoreStored;

  /// The newest day bundle's personal `baselines` block, or null.
  final Map<String, dynamic>? baselines;
  final String? name;

  /// The day the dense series end on. Null (a fixture) reads today.
  final DateTime? anchor;

  const TrendsData({
    this.recovery = const [],
    this.strain = const [],
    this.sleep = const [],
    this.hrv = const [],
    this.rhr = const [],
    this.sleepScore = const [],
    this.sleepStored = const [],
    this.sleepScoreStored = const [],
    this.hrvStored = const [],
    this.rhrStored = const [],
    this.baselines,
    this.name,
    this.anchor,
  });

  /// Days since the first stored value in any of the five series, today
  /// included: how much history the range switch can offer.
  int get span {
    var most = 0;
    for (final s in [recovery, strain, sleep, hrv, rhr]) {
      final i = s.indexWhere((v) => v != null);
      if (i >= 0 && s.length - i > most) most = s.length - i;
    }
    return most;
  }

  static const days = 90;

  static Future<TrendsData> load(LocalRepository repo) async {
    final anchor = DateTime.now();
    // Each series is its own read: one that fails costs its card only.
    Future<List<ChartPoint>> pts(String key) async {
      try {
        return pointsOf(await repo.getChart(key));
      } catch (_) {
        return const [];
      }
    }

    final rec = await pts('recovery');
    final strain = await pts('strain');
    final sleep = await pts('sleep');
    final hrv = await pts('hrv');
    final rhr = await pts('resting_hr');
    // One score per stored night, at the night's own noon stamp, so it lays
    // out on the same calendar as the time-asleep series.
    //
    // The newest night is scored the way Today and the Sleep tab score it
    // ([loadTodayNightScore]: the night's own time asleep and efficiency, not
    // the stored series), so "Latest" can never read 72 beside their 71.
    var scores = const <ChartPoint>[];
    try {
      final book = await SleepScoreBook.load(repo);
      (String, SleepScore)? newest;
      try {
        newest = await loadTodayNightScore(repo, book);
      } catch (_) {}
      scores = [
        for (final p in sleep)
          if (_scoreOn(book, newest,
                  dayLabelOf(DateTime.fromMillisecondsSinceEpoch(p.t * 1000)))
              case final sc?)
            (t: p.t, v: sc.score.toDouble()),
      ];
    } catch (_) {}
    Map<String, dynamic>? baselines;
    try {
      final heart = await repo.getDayHeart(todayLabel());
      if (heart['baselines'] is Map) {
        baselines = (heart['baselines'] as Map).cast<String, dynamic>();
      }
    } catch (_) {}
    String? name;
    try {
      name = (await repo.getProfile())['name']?.toString().trim();
    } catch (_) {}
    List<double?> dense(List<ChartPoint> p) => denseDays(p, days, asOf: anchor);
    return TrendsData(
      recovery: dense(rec),
      strain: dense(strain),
      sleep: dense(sleep),
      hrv: dense(hrv),
      rhr: dense(rhr),
      sleepScore: dense(scores),
      sleepStored: valuesOf(sleep),
      sleepScoreStored: valuesOf(scores),
      hrvStored: valuesOf(hrv),
      rhrStored: valuesOf(rhr),
      baselines: baselines,
      name: name == null || name.isEmpty ? null : name,
      anchor: anchor,
    );
  }
}

SleepScore? _scoreOn(
        SleepScoreBook book, (String, SleepScore)? newest, String day) =>
    newest != null && newest.$1 == day ? newest.$2 : book.scoreFor(day);

/// One metric card's definition: its series, how it reads, which way is good.
class _Metric {
  final String key, title, unit;
  final Color color;
  final bool higherBetter;
  final List<double?> dense;
  final List<double> stored;
  final String Function(double) fmt;
  const _Metric(this.key, this.title, this.unit, this.color, this.higherBetter,
      this.dense, this.stored, this.fmt);
}

class TrendsScreen extends StatefulWidget {
  /// Preloaded, for tests and the gallery. Null means read the repo.
  final TrendsData? data;

  /// The shell's selected tab. Trends re-reads every time it is shown again,
  /// on top of the data-revision reload every tab has: a figure read while the
  /// tab sat parked is not trusted to still be the night Today shows.
  final ValueListenable<ShellDomain>? selection;
  const TrendsScreen({super.key, this.data, this.selection});

  @override
  State<TrendsScreen> createState() => _TrendsScreenState();
}

class _TrendsScreenState extends State<TrendsScreen> with RevisionReload {
  TrendsData? _d;
  bool _loading = true;

  /// The chosen range; the largest offered one is used when it is not.
  int _range = 30;

  /// The day under the finger on the strain-vs-recovery chart, and on which
  /// metric card (by key) at which day.
  int? _svr;
  String? _card;
  int? _cardIdx;

  @override
  void initState() {
    super.initState();
    _d = widget.data;
    if (widget.data != null) {
      _loading = false;
      return;
    }
    widget.selection?.addListener(_onTab);
    _shown = widget.selection?.value == ShellDomain.health;
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  /// Whether Trends was the tab on screen at the last selection change.
  bool _shown = false;

  /// Coming back to Trends re-reads; a re-tap while already on it does not.
  void _onTab() {
    final now = widget.selection?.value == ShellDomain.health;
    final cameBack = now && !_shown;
    _shown = now;
    if (cameBack && revisionReloads) _load();
  }

  @override
  void didUpdateWidget(covariant TrendsScreen old) {
    super.didUpdateWidget(old);
    if (old.selection != widget.selection) {
      old.selection?.removeListener(_onTab);
      widget.selection?.addListener(_onTab);
      _shown = widget.selection?.value == ShellDomain.health;
    }
  }

  @override
  void dispose() {
    widget.selection?.removeListener(_onTab);
    super.dispose();
  }

  @override
  bool get revisionReloads => widget.data == null;

  @override
  void reload() => _load();

  Future<void> _load() async {
    final repo = repoOf(context);
    if (repo == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    final t = beginRead(#trends);
    try {
      final d = await TrendsData.load(repo);
      if (stillNewest(#trends, t)) setState(() => (_d = d, _loading = false));
    } catch (_) {
      if (stillNewest(#trends, t)) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final d = _d ?? const TrendsData();
    final span = d.span;
    final options = [for (final n in const [7, 30, 90]) if (span >= n) n];
    final n = options.isEmpty
        ? null
        : (options.contains(_range) ? _range : options.last);
    return ListView(
      padding: const EdgeInsets.fromLTRB(S.x4 + 2, S.x3, S.x4 + 2, S.x16 + S.x8),
      children: [
        _header(c, p, d, options, n),
        const SizedBox(height: S.x4),
        if (_loading && _d == null) ...[
          const SizedBox(height: S.x8),
          const Center(child: CircularProgressIndicator()),
        ] else ...[
          _strainVsRecovery(c, p, d, n),
          for (final m in _metrics(d, AppLocalizations.of(c))) ...[
            const SizedBox(height: S.x4),
            _metricCard(c, p, d, m, n),
          ],
          const SizedBox(height: S.x4),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: S.x1),
            child: Text(TrendsCopy.footnote,
                style: F.hint.copyWith(color: p.ink3, height: 1.45)),
          ),
          const SizedBox(height: S.x5),
          _more(c, p),
        ],
        const HelpEntry(topic: GuideTopic.health),
      ],
    );
  }

  List<_Metric> _metrics(TrendsData d, AppLocalizations? l) => [
        _Metric('sleep_score', l?.sleepScoreCaption ?? 'Sleep score', '',
            C.sleep, true, d.sleepScore, d.sleepScoreStored,
            (v) => '${v.round()}'),
        _Metric('sleep', TrendsCopy.timeAsleep, '', C.sleep, true, d.sleep,
            d.sleepStored, (v) => hm(v)),
        _Metric('hrv', TrendsCopy.hrv, ' ms', C.recovery, true, d.hrv,
            d.hrvStored, (v) => '${v.round()}'),
        _Metric('resting_hr', TrendsCopy.restingHr, ' bpm', C.strain, false,
            d.rhr, d.rhrStored, (v) => '${v.round()}'),
      ];

  // ── title and the 7 / 30 / 90-day switch ──────────────────────────────────
  Widget _header(
      BuildContext c, P p, TrendsData d, List<int> options, int? n) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Semantics(
        header: true,
        child: Text(TrendsCopy.title, style: F.t2.copyWith(color: p.ink)),
      ),
      const SizedBox(height: 2),
      Text(TrendsCopy.lately(d.name), style: F.cap.copyWith(color: p.ink2)),
      if (options.length >= 2) ...[
        const SizedBox(height: S.x3 + 2),
        Container(
          padding: const EdgeInsets.all(S.x1),
          decoration: BoxDecoration(color: p.card, borderRadius: R.rPill),
          child: Row(children: [
            for (final o in options)
              Expanded(
                child: Semantics(
                  selected: o == n,
                  button: true,
                  child: Pressable(
                    onTap: () => setState(() =>
                        (_range = o, _svr = null, _card = null, _cardIdx = null)),
                    semanticLabel: '$o days',
                    child: Container(
                      constraints: const BoxConstraints(minHeight: S.x10),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                          color: o == n ? C.accent : null,
                          borderRadius: R.rPill),
                      child: Text('$o days',
                          style: F.copy.copyWith(
                              fontWeight: FontWeight.w700,
                              color: o == n ? C.onAccent : p.ink2)),
                    ),
                  ),
                ),
              ),
          ]),
        ),
      ] else if (n != null) ...[
        const SizedBox(height: S.x2),
        Text(TrendsCopy.lastDays(n), style: F.hint.copyWith(color: p.ink3)),
      ],
    ]);
  }

  DateTime _anchor(TrendsData d) => d.anchor ?? DateTime.now();

  String _dayAt(TrendsData d, int n, int i) {
    final a = _anchor(d);
    return dayLabelOf(DateTime(a.year, a.month, a.day - (n - 1 - i)));
  }

  /// "Thu" for a week, "29 days ago" further back, then "Today".
  Widget _xLabels(BuildContext c, P p, TrendsData d, int n,
      {double inset = 0}) {
    final l = AppLocalizations.of(c);
    final behind = calendarDaysBetween(_anchor(d), DateTime.now());
    return ExcludeSemantics(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: inset),
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Flexible(
            child: Text(
                n <= 7
                    ? weekdayShortName(
                        DateTime.parse(_dayAt(d, n, 0)).weekday, l)
                    : TrendsCopy.daysAgo(n - 1 + behind),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: F.tick.copyWith(color: p.ink3)),
          ),
          const SizedBox(width: S.x2),
          Flexible(
            child: Text(
                behind <= 0
                    ? TrendsCopy.today
                    : shortDay(_dayAt(d, n, n - 1), l),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.right,
                style: F.tick.copyWith(color: p.ink3)),
          ),
        ]),
      ),
    );
  }

  // ── strain vs recovery ────────────────────────────────────────────────────
  Widget _strainVsRecovery(BuildContext c, P p, TrendsData d, int? n) {
    final l = AppLocalizations.of(c);
    if (n == null) {
      final span = d.span;
      return EmmaCard(
        title: TrendsCopy.strainVsRecovery,
        child: LearningNote(
          title: SleepCopy.learning(d.name),
          detail: span == 0
              ? 'Your first day with the band starts this chart. A week of '
                  'days makes the 7-day view.'
              : SleepCopy.daysSoFar(span, 7),
          have: span,
          need: 7,
          color: C.strain,
        ),
      );
    }
    final rec = d.recovery.length < n
        ? List<double?>.filled(n, null)
        : d.recovery.sublist(d.recovery.length - n);
    final str = d.strain.length < n
        ? List<double?>.filled(n, null)
        : d.strain.sublist(d.strain.length - n);
    final pick = _svr == null || _svr! >= n ? null : _svr;
    String fmtRec(double? v) => v == null ? '—' : '${v.round()}%';
    String fmtStr(double? v) => v == null ? '—' : displayFixed(v, 1);
    String says(int i) =>
        TrendsCopy.svrRead(shortDay(_dayAt(d, n, i), l), fmtRec(rec[i]), fmtStr(str[i]));
    int slot(double v) => (v * n).floor().clamp(0, n - 1);
    double? mean(List<double?> s) {
      final v = s.whereType<double>().toList();
      return v.isEmpty ? null : v.reduce((a, b) => a + b) / v.length;
    }

    final axisLeft = F.tick.copyWith(color: C.recovery);
    final axisRight = F.tick.copyWith(color: C.strain);
    Widget axis(List<String> labels, TextStyle st, CrossAxisAlignment a) =>
        ExcludeSemantics(
          child: SizedBox(
            width: S.axisGutter,
            height: S.svrPlot,
            child: Column(
              crossAxisAlignment: a,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (final s in labels)
                  FittedBox(fit: BoxFit.scaleDown, child: Text(s, style: st)),
              ],
            ),
          ),
        );

    return EmmaCard(
      title: TrendsCopy.strainVsRecovery,
      gap: S.x1,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ExcludeSemantics(
          excluding: pick != null,
          child: Text(pick == null ? TrendsCopy.svrRest : says(pick),
              maxLines: 2,
              style: F.cap.copyWith(color: pick == null ? p.ink2 : p.ink)),
        ),
        const SizedBox(height: S.x2 + 2),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          axis(const ['100', '50', '0'], axisLeft, CrossAxisAlignment.start),
          Expanded(
            child: Semantics(
              container: true,
              child: SizedBox(
                height: S.svrPlot,
                child: Scrubber(
                  value: pick == null ? null : (pick + .5) / n,
                  step: 1 / n,
                  label: TrendsCopy.strainVsRecovery,
                  describe: (v) => says(slot(v)),
                  onChanged: (v) => setState(() => _svr = slot(v)),
                  onEnd: () => setState(() => _svr = null),
                  child: CustomPaint(
                    size: Size.infinite,
                    painter: StrainRecoveryPainter(
                      recovery: rec,
                      strain: str,
                      selected: pick,
                      grid: p.line,
                      ink: p.ink,
                      bg: p.bg,
                    ),
                  ),
                ),
              ),
            ),
          ),
          axis(const ['21', '10.5', '0'], axisRight, CrossAxisAlignment.end),
        ]),
        const SizedBox(height: S.x1),
        _xLabels(c, p, d, n, inset: S.axisGutter),
        const SizedBox(height: S.x2 + 2),
        ExcludeSemantics(
          child: Wrap(
            spacing: S.x3 + 2,
            runSpacing: S.x1,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _legend(p, TrendsCopy.recoveryPct,
                  Container(
                      width: 10,
                      height: 10,
                      decoration: const BoxDecoration(
                          color: C.recovery, borderRadius: R.rBarTopThin))),
              _legend(p, TrendsCopy.dayStrain,
                  Container(
                      width: 14,
                      height: 3,
                      decoration: const BoxDecoration(
                          color: C.strain, borderRadius: R.rPill))),
              Text(TrendsCopy.dragDay, style: F.hint.copyWith(color: p.ink3)),
            ],
          ),
        ),
        const SizedBox(height: S.x3),
        EmmaTileGrid([
          _AvgTile(TrendsCopy.avgRecovery,
              mean(rec) == null ? '—' : '${mean(rec)!.round()}%', C.recovery),
          _AvgTile(TrendsCopy.avgStrain,
              mean(str) == null ? '—' : displayFixed(mean(str)!, 1), C.strain),
        ]),
      ]),
    );
  }

  Widget _legend(P p, String label, Widget swatch) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          swatch,
          const SizedBox(width: S.x1 + 2),
          Flexible(child: Text(label, style: F.hint.copyWith(color: p.ink3))),
        ],
      );

  // ── Time asleep / HRV / Resting heart rate ────────────────────────────────
  Widget _metricCard(BuildContext c, P p, TrendsData d, _Metric m, int? n) {
    final l = AppLocalizations.of(c);
    final present = m.stored;
    final latestAll = m.dense.whereType<double>().toList();

    // Under a week of history: what she has so far, and the friendly note.
    if (n == null) {
      return EmmaCard(
        title: m.title,
        trailing: latestAll.isEmpty
            ? null
            : Text(TrendsCopy.latest('${m.fmt(latestAll.last)}${m.unit}'),
                textAlign: TextAlign.right,
                style: F.cap.copyWith(color: p.ink2)),
        child: LearningNote(
          title: SleepCopy.learning(d.name),
          detail: present.isEmpty
              ? 'Your first night with the band starts this trend.'
              : SleepCopy.nightsSoFar(present.length.clamp(0, 7), 7),
          have: present.length,
          need: 7,
          color: m.color,
        ),
      );
    }

    final win = m.dense.length < n
        ? List<double?>.filled(n, null)
        : m.dense.sublist(m.dense.length - n);
    final vals = win.whereType<double>().toList();
    final head = Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Semantics(
            header: true,
            child: Text(m.title, style: F.section.copyWith(color: p.ink)),
          ),
          const SizedBox(height: S.x1),
          Text(TrendsCopy.nDayAverage(n), style: F.hint.copyWith(color: p.ink3)),
        ]),
      ),
      if (vals.isNotEmpty) ...[
        const SizedBox(width: S.x2),
        Flexible(
          child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Text.rich(
                TextSpan(children: [
                  TextSpan(
                      text: m.fmt(vals.reduce((a, b) => a + b) / vals.length),
                      style: F.n24.copyWith(color: m.color)),
                  if (m.unit.isNotEmpty)
                    TextSpan(
                        text: m.unit, style: F.cap.copyWith(color: p.ink2)),
                ]),
              ),
            ),
            Text(TrendsCopy.average, style: F.hint.copyWith(color: p.ink3)),
          ]),
        ),
      ],
    ]);

    if (vals.isEmpty) {
      return _cardShell(p, [
        head,
        const SizedBox(height: S.x2),
        Text(TrendsCopy.noReadings(n), style: F.cap.copyWith(color: p.ink2)),
      ]);
    }

    final avg = vals.reduce((a, b) => a + b) / vals.length;
    // Her usual range and the verdict: the shared trend reading. HRV and
    // resting HR use the pipeline's own baseline, sleep its stored history.
    final band = usualRangeFor(m.key, present, d.baselines);
    Widget verdict;
    if (band == null) {
      verdict = Text(
          '${SleepCopy.learning(d.name)} · ${TrendsCopy.usualAfter(present.length.clamp(0, kUsualMinDays))}',
          style: F.cap.copyWith(color: p.ink2));
    } else {
      final side = band.side(avg);
      final good = sideIsGood(side,
          higherBetter: betterDirection(m.key, higherBetter: m.higherBetter));
      final ink = good == null ? C.heroBody : (good ? C.recovery : C.stressHigh);
      final diff = side == Side.inside
          ? ''
          : side == Side.above
              ? TrendsCopy.over(_diff(m, avg - band.hi))
              : TrendsCopy.under(_diff(m, band.lo - avg));
      verdict = Semantics(
        label: [
          switch (side) {
            Side.inside => TrendsCopy.within,
            Side.above => TrendsCopy.above,
            Side.below => TrendsCopy.below,
          },
          if (diff.isNotEmpty) diff.substring(2),
        ].join(', '),
        excludeSemantics: true,
        child: Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: S.x1 + 2,
          children: [
            Text(
                switch (side) {
                  Side.inside => '→',
                  Side.above => '↑',
                  Side.below => '↓',
                },
                style: F.body.copyWith(color: ink, fontWeight: FontWeight.w700)),
            Text(
                switch (side) {
                  Side.inside => TrendsCopy.within,
                  Side.above => TrendsCopy.above,
                  Side.below => TrendsCopy.below,
                },
                style: F.cap.copyWith(color: ink, fontWeight: FontWeight.w700)),
            if (diff.isNotEmpty)
              Text(diff, style: F.cap.copyWith(color: p.ink3)),
          ],
        ),
      );
    }

    final on = _card == m.key ? _cardIdx : null;
    final idx = on == null ? null : _nearest(win, on);
    String says(int i) =>
        '${shortDay(_dayAt(d, n, i), l)} · ${win[i] == null ? (l?.metricDetailNoRecordLabel ?? 'No record') : '${m.fmt(win[i]!)}${m.unit}'}';
    final rest = TrendsCopy.latest('${m.fmt(vals.last)}${m.unit}');
    final usual = band == null
        ? null
        : TrendsCopy.shaded(
            '${m.fmt(band.lo)}–${m.fmt(band.hi)}${m.unit}');
    int slot(double v) => n < 2 ? 0 : (v * (n - 1)).round().clamp(0, n - 1);

    return _cardShell(p, [
      head,
      const SizedBox(height: S.x2 + 2),
      verdict,
      const SizedBox(height: S.x2 + 2),
      Semantics(
        container: true,
        child: SizedBox(
          height: S.sparkPlot,
          child: Scrubber(
            value: idx == null || n < 2 ? null : idx / (n - 1),
            step: n < 2 ? .05 : 1 / (n - 1),
            label: m.title,
            describe: (v) => says(_nearest(win, slot(v)) ?? slot(v)),
            onChanged: (v) =>
                setState(() => (_card = m.key, _cardIdx = slot(v))),
            onEnd: () => setState(() => (_card = null, _cardIdx = null)),
            child: CustomPaint(
              size: Size.infinite,
              painter: SparklinePainter(
                values: win,
                color: m.color,
                band: band == null ? null : (band.lo, band.hi),
                bandFill: p.usual(m.color, alpha: .10),
                cursor: idx,
                ink: p.ink,
                bg: p.bg,
              ),
            ),
          ),
        ),
      ),
      const SizedBox(height: S.x2),
      ExcludeSemantics(
        excluding: idx != null,
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: S.x2,
          runSpacing: 2,
          children: [
            Text(idx == null ? rest : says(idx),
                style: F.hint.copyWith(color: idx == null ? p.ink2 : p.ink)),
            if (usual != null)
              Text(usual, style: F.hint.copyWith(color: p.ink3)),
          ],
        ),
      ),
    ]);
  }

  /// The slot nearest [i] that holds a value, or null.
  int? _nearest(List<double?> s, int i) {
    for (var k = 0; k < s.length; k++) {
      for (final j in [i - k, i + k]) {
        if (j >= 0 && j < s.length && s[j] != null) return j;
      }
    }
    return null;
  }

  String _diff(_Metric m, double d) =>
      m.key == 'sleep' ? '${d.abs().round()} min' : '${d.abs().round()}${m.unit}';

  Widget _cardShell(P p, List<Widget> children) => GuideBox(
        card: true,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(S.x4 + 2, S.x4, S.x4 + 2, S.x4),
          decoration: BoxDecoration(color: p.card, borderRadius: R.rLg),
          foregroundDecoration: p.cardEdge(),
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children),
        ),
      );

  // ── everything the Health screen held, one tap away ───────────────────────
  Widget _more(BuildContext c, P p) {
    final l = AppLocalizations.of(c);
    final doors = <(IconData, String, String, int)>[
      (LucideIcons.heartPulse, l?.healthTabOverview ?? 'Overview',
          TrendsCopy.overviewSub, 0),
      (LucideIcons.compass, l?.healthTabExplore ?? 'Explore',
          TrendsCopy.exploreSub, 1),
      (LucideIcons.chartLine, TrendsCopy.chartsTitle, TrendsCopy.chartsSub, 2),
      (LucideIcons.activity, l?.healthTabVitals ?? 'Vitals',
          TrendsCopy.vitalsSub, 3),
      (LucideIcons.flaskConical, l?.healthTabLabs ?? 'Labs',
          TrendsCopy.labsSub, 4),
    ];
    return EmmaCard(
      title: TrendsCopy.more,
      gap: S.x2,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (var i = 0; i < doors.length; i++) ...[
          if (i > 0) const SizedBox(height: S.x2),
          detailLinkRow(c, doors[i].$1, doors[i].$2, doors[i].$3,
              () => go(c, HealthScreen(tab: doors[i].$4, pushed: true))),
        ],
      ]),
    );
  }
}

/// An average on the strain-vs-recovery card: label and a coloured figure.
class _AvgTile extends StatelessWidget {
  final String label, value;
  final Color color;
  const _AvgTile(this.label, this.value, this.color);

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Semantics(
      label: '$label $value',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.all(S.x3),
        decoration: BoxDecoration(color: p.card2, borderRadius: R.rTile),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: F.hint.copyWith(color: p.ink2)),
          const SizedBox(height: S.x1),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(value, style: F.n22.copyWith(color: color)),
          ),
        ]),
      ),
    );
  }
}

/// Recovery % as mint bars on 0–100 and day strain as a blush line on 0–21,
/// one slot per day. A missing day draws nothing for that series.
class StrainRecoveryPainter extends CustomPainter implements GuidePlot {
  @override
  Color get guideLineColor => C.strain;

  final List<double?> recovery, strain;
  final int? selected;
  final Color grid, ink, bg;

  StrainRecoveryPainter({
    required this.recovery,
    required this.strain,
    required this.selected,
    required this.grid,
    required this.ink,
    required this.bg,
  });

  @override
  void paint(Canvas cv, Size s) {
    final n = math.max(recovery.length, strain.length);
    if (n == 0) return;
    final g = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (final y in [1.0, s.height / 2, s.height - 1]) {
      cv.drawLine(Offset(0, y), Offset(s.width, y), g);
    }
    final slot = s.width / n;
    final bw = math.max(1.5, slot * (n <= 7 ? .55 : .7));
    final sel = selected;
    final bar = Paint()
      ..color = C.recovery.withValues(alpha: sel == null ? .75 : .3);
    for (var i = 0; i < recovery.length; i++) {
      final v = recovery[i];
      if (v == null) continue;
      final h = (v / 100).clamp(0.0, 1.0) * (s.height - 2);
      final x = i * slot + (slot - bw) / 2;
      final r = Rect.fromLTWH(x, s.height - 1 - h, bw, h);
      cv.drawRect(r, i == sel ? (Paint()..color = C.recovery) : bar);
    }
    double sy(double v) => s.height - 1 - (v / 21).clamp(0.0, 1.0) * (s.height - 2);
    final line = Paint()
      ..color = C.strain
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    Path? path;
    for (var i = 0; i < strain.length; i++) {
      final v = strain[i];
      if (v == null) {
        if (path != null) cv.drawPath(path, line);
        path = null;
        continue;
      }
      final o = Offset(i * slot + slot / 2, sy(v));
      if (path == null) {
        path = Path()..moveTo(o.dx, o.dy);
        // A lone day between gaps still shows as a dot.
        final lone = i + 1 >= strain.length || strain[i + 1] == null;
        if (lone) cv.drawCircle(o, 2.5, Paint()..color = C.strain);
      } else {
        path.lineTo(o.dx, o.dy);
      }
    }
    if (path != null) cv.drawPath(path, line);
    if (sel != null && sel < n) {
      final cx = sel * slot + slot / 2;
      cv.drawLine(
          Offset(cx, 0),
          Offset(cx, s.height),
          Paint()
            ..color = ink.withValues(alpha: .5)
            ..strokeWidth = 1);
      final v = sel < strain.length ? strain[sel] : null;
      if (v != null) {
        final c = Offset(cx, sy(v));
        cv.drawCircle(c, 5, Paint()..color = bg);
        cv.drawCircle(
            c,
            5,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2.5
              ..color = C.strain);
      }
    }
  }

  @override
  bool shouldRepaint(covariant StrainRecoveryPainter o) =>
      o.recovery != recovery ||
      o.strain != strain ||
      o.selected != selected ||
      o.grid != grid;
}

/// A day-by-day line with her usual range shaded behind it and the newest
/// reading dotted; gaps stay gaps. The scale fits the line and the band.
class SparklinePainter extends CustomPainter implements GuidePlot {
  @override
  Color get guideLineColor => color;

  final List<double?> values;
  final Color color;
  final (double, double)? band;
  final int? cursor;
  final Color ink, bg;

  /// The usual band's fill ([P.usual]).
  final Color bandFill;

  /// A dot on every day that has a value (the health trend screen, H4). The
  /// Trends cards leave it off and dot the newest reading only.
  final bool dots;

  /// One label per slot, drawn beside its point; null leaves a point bare.
  /// With labels the plot keeps room for them above and below the line.
  final List<String?>? labels;
  final TextStyle? labelStyle;
  final TextScaler labelScaler;

  SparklinePainter({
    required this.values,
    required this.color,
    required this.band,
    required this.bandFill,
    required this.cursor,
    required this.ink,
    required this.bg,
    this.dots = false,
    this.labels,
    this.labelStyle,
    this.labelScaler = TextScaler.noScaling,
  });

  @override
  void paint(Canvas cv, Size s) {
    final vals = values.whereType<double>().toList();
    if (vals.isEmpty) return;
    var lo = vals.reduce(math.min), hi = vals.reduce(math.max);
    final b = band;
    if (b != null) {
      lo = math.min(lo, b.$1);
      hi = math.max(hi, b.$2);
    }
    final pad = hi > lo ? (hi - lo) * .12 : math.max(1.0, hi.abs() * .1);
    lo -= pad;
    hi += pad;
    final n = values.length;
    double x(int i) => n < 2 ? s.width / 2 : i * s.width / (n - 1);
    final tags = labels;
    // Room for a label above the highest point and below the lowest.
    final padY = tags == null ? 4.0 : labelScaler.scale(11) + 12;
    double y(double v) =>
        s.height - padY - (v - lo) / (hi - lo) * (s.height - 2 * padY);

    if (b != null) {
      final top = y(b.$2), bottom = y(b.$1);
      cv.drawRect(Rect.fromLTRB(0, top, s.width, bottom),
          Paint()..color = bandFill);
      final edge = Paint()
        ..color = color.withValues(alpha: math.max(.25, bandFill.a + .15))
        ..strokeWidth = 1;
      cv.drawLine(Offset(0, top), Offset(s.width, top), edge);
      cv.drawLine(Offset(0, bottom), Offset(s.width, bottom), edge);
    }

    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    Path? path;
    for (var i = 0; i < n; i++) {
      final v = values[i];
      if (v == null) {
        if (path != null) cv.drawPath(path, line);
        path = null;
        continue;
      }
      if (path == null) {
        path = Path()..moveTo(x(i), y(v));
        final lone = i + 1 >= n || values[i + 1] == null;
        if (lone) cv.drawCircle(Offset(x(i), y(v)), 2, Paint()..color = color);
      } else {
        path.lineTo(x(i), y(v));
      }
    }
    if (path != null) cv.drawPath(path, line);

    if (dots) {
      final r = n <= 7 ? 3.5 : 2.0;
      for (var i = 0; i < n; i++) {
        final v = values[i];
        if (v != null) cv.drawCircle(Offset(x(i), y(v)), r, Paint()..color = color);
      }
    }
    for (var i = n - 1; i >= 0; i--) {
      final v = values[i];
      if (v == null) continue;
      cv.drawCircle(Offset(x(i), y(v)), 3.5, Paint()..color = color);
      break;
    }

    if (tags != null) {
      for (var i = 0; i < n && i < tags.length; i++) {
        final v = values[i];
        final text = tags[i];
        if (v == null || text == null) continue;
        final tp = TextPainter(
          text: TextSpan(text: text, style: labelStyle),
          textDirection: TextDirection.ltr,
          textScaler: labelScaler,
          maxLines: 1,
        )..layout();
        // Above the point, or below it when the line arrives from above (a
        // dip), so the label sits clear of the line.
        final prev = i > 0 ? values[i - 1] : null;
        final next = i + 1 < n ? values[i + 1] : null;
        final dip = (prev == null || prev >= v) &&
            (next == null || next >= v) &&
            (prev != null || next != null) &&
            (prev ?? next!) > v;
        var top = dip ? y(v) + 6 : y(v) - 6 - tp.height;
        if (top < 0) top = y(v) + 6;
        if (top + tp.height > s.height) top = y(v) - 6 - tp.height;
        // Edge labels may hang a little outside the plot; the caller insets it.
        final left = (x(i) - tp.width / 2)
            .clamp(-14.0, math.max(-14.0, s.width + 14 - tp.width))
            .toDouble();
        tp.paint(cv, Offset(left, top));
        tp.dispose();
      }
    }

    final ci = cursor;
    if (ci != null && ci < n && values[ci] != null) {
      final cx = x(ci);
      cv.drawLine(
          Offset(cx, 0),
          Offset(cx, s.height),
          Paint()
            ..color = ink.withValues(alpha: .5)
            ..strokeWidth = 1);
      final c = Offset(cx, y(values[ci]!));
      cv.drawCircle(c, 5, Paint()..color = bg);
      cv.drawCircle(
          c,
          5,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.5
            ..color = ink);
    }
  }

  @override
  bool shouldRepaint(covariant SparklinePainter o) =>
      o.values != values ||
      o.band != band ||
      o.bandFill != bandFill ||
      o.cursor != cursor ||
      o.color != color ||
      o.dots != dots ||
      o.labels != labels ||
      o.labelScaler != labelScaler;
}
