// HEALTH TREND — one trend screen per Health monitor metric (snag H4).
//
// Resting heart rate, HRV, breathing rate, blood oxygen and skin temperature
// each open this screen: last night's value, the period's average and its
// change against the period before, one sentence against her usual range,
// and the Trends tab's line (SparklinePainter) with a point per day.
//
// Visual only. Every figure is read from the stored nightly series and the
// day bundle's baselines; the usual range is the one the Health monitor
// draws (trend.dart, skin_temp_text.dart). A night with no value is a gap.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../compute/onehz_pipeline.dart'
    show kGen4SkinTempDevMinNights, kSkinTempDevSettledNights;
import '../../data/day_label.dart';
import '../../data/local_repository.dart';
import '../../l10n/app_localizations.dart';
import '../../l10n/decimal_text.dart';
import '../../state/units_controller.dart';
import '../ui2.dart';
import 'advanced.dart';
import 'emma_detail.dart' show EmmaCard, shortDay;
import 'home_screen.dart'
    show
        ChartPoint,
        denseDays,
        go,
        monthShortName,
        pointsOf,
        repoOf,
        unitsNow,
        weekdayShortName;
import 'investigate.dart';
import 'metric_detail.dart'
    show MetricDetail, detailLinkRow, detailScaffold, investigateRow, specOf;
import 'today_cards.dart' show VitalReading;
import 'trends_tab.dart' show SparklinePainter;

/// The Health monitor's metrics: the ones that open [HealthTrendScreen].
const kHealthTrendKeys = {'resting_hr', 'hrv', 'resp_rate', 'spo2', 'skin_temp'};

/// The screen a metric row opens: the trend screen for a Health monitor
/// metric, the shared metric screen for everything else.
Widget metricScreenFor(String key) => kHealthTrendKeys.contains(key)
    ? HealthTrendScreen(key)
    : MetricDetail(key);

/// Copy this screen adds. UK English, like the Today and Trends copy.
class HealthTrendCopy {
  HealthTrendCopy._();
  static const lastNight = 'Last night';
  static const notMeasured = 'Not measured last night';
  static const average = 'Average';
  static const periods = ['Week', 'Month', '6 months'];
  static const earlier = 'Earlier';
  static const later = 'Later';
  static const firstNight =
      'Your first night with the band starts this trend.';
  static const _previous = ['week', 'month', '6 months'];
  static const _now = ['this week', 'this month', 'over these 6 months'];
  static const _then = ['that week', 'that month', 'over those 6 months'];

  static String usualAfter(int need, int have) =>
      'Your usual range appears after $need nights ($have so far)';
  static String onlyDays(int n) =>
      n == 1 ? 'Only 1 day so far' : 'Only $n days so far';
  static String change(String diff, int period) =>
      '$diff vs previous ${_previous[period]}';
  static String noChange(int period) =>
      'No change vs previous ${_previous[period]}';
  static String noReadings(int period, bool current) =>
      'No readings ${(current ? _now : _then)[period]}';
  static String shaded(String range, bool early) =>
      'Shaded: your usual $range${early ? ' · $kSkinTempEarly' : ''}';

  /// "A little above your usual this week".
  static String sentence(Side side, bool little, int period, bool current) {
    final where = (current ? _now : _then)[period];
    return switch (side) {
      Side.inside => 'Within your usual $where',
      Side.above => '${little ? 'A little above' : 'Above'} your usual $where',
      Side.below => '${little ? 'A little below' : 'Below'} your usual $where',
    };
  }
}

/// What the trend screen draws: one metric's stored nights and the baselines
/// behind its usual range.
class HealthTrendData {
  /// Every stored night, oldest first, in the stored unit (°C for skin
  /// temperature). Dated, so a missing night stays a gap.
  final List<ChartPoint> points;

  /// The newest day bundle's personal `baselines` block, or null.
  final Map<String, dynamic>? baselines;

  /// The day the periods count back from. Null reads today.
  final DateTime? anchor;

  const HealthTrendData({
    this.points = const [],
    this.baselines,
    this.anchor,
  });

  static Future<HealthTrendData> load(LocalRepository repo, String key) async {
    final chart = await repo.getChart(specOf(key).chartKey);
    return HealthTrendData(
      points: pointsOf(chart),
      baselines: await baselinesOn(repo, key, todayLabel()),
    );
  }

  /// The baselines as the bundle of [day] holds them; null for a metric the
  /// pipeline keeps none for, or when that day cannot be read.
  static Future<Map<String, dynamic>?> baselinesOn(
      LocalRepository repo, String key, String day) async {
    if (!kBaselineKeyOf.containsKey(key)) return null;
    try {
      final b = (await repo.getDayHeart(day))['baselines'];
      return b is Map ? b.cast<String, dynamic>() : null;
    } catch (_) {
      return null;
    }
  }
}

/// Her usual range for [key] as it stood on [end], with how many nights it
/// rests on. The same rules the Health monitor uses: the pipeline's baseline
/// for resting heart rate, HRV and breathing rate; her own earlier nights for
/// blood oxygen and skin temperature. [early] marks a range drawn from fewer
/// than 14 nights (skin temperature shows one from its fourth night).
({UsualRange? band, bool early, int have, int need}) healthTrendUsual(
  String key,
  List<ChartPoint> points,
  DateTime end,
  Map<String, dynamic>? baselines,
) {
  final upTo = [
    for (final p in points)
      if (calendarDaysBetween(
              DateTime.fromMillisecondsSinceEpoch(p.t * 1000), end) >=
          0)
        p.v,
  ];
  final prior = math.max(0, upTo.length - 1);
  final baseKey = kBaselineKeyOf[key];
  if (baseKey != null) {
    final block = baselines?[baseKey];
    final n = block is Map ? (block['n_valid'] as num?)?.toInt() : null;
    return (
      band: UsualRange.fromBaseline(block),
      early: false,
      have: (n ?? upTo.length).clamp(0, kUsualMinDays),
      need: kUsualMinDays,
    );
  }
  if (key == 'skin_temp') {
    final band = skinTempUsualRange(upTo);
    return (
      band: band,
      early: band != null && prior < kSkinTempDevSettledNights,
      have: prior.clamp(0, kGen4SkinTempDevMinNights),
      need: kGen4SkinTempDevMinNights,
    );
  }
  return (
    band: usualRangeFor(key, upTo, null),
    early: false,
    have: prior.clamp(0, kUsualMinDays),
    need: kUsualMinDays,
  );
}

class HealthTrendScreen extends StatefulWidget {
  final String metricKey;

  /// Preloaded, for tests. Null means read the repo.
  final HealthTrendData? data;

  /// Last night's reading as the Health monitor row showed it, so the two
  /// agree. Null reads the stored night dated today.
  final ({double? value})? lastNight;

  const HealthTrendScreen(this.metricKey,
      {super.key, this.data, this.lastNight});

  @override
  State<HealthTrendScreen> createState() => _HealthTrendScreenState();
}

class _HealthTrendScreenState extends State<HealthTrendScreen> {
  static const _windows = [7, 30, 182];

  HealthTrendData? _d;
  bool _loading = true;
  bool _failed = false;
  int _loadGen = 0;

  /// Week / Month / 6 months, and how many periods back from the current one.
  int _period = 0;
  int _offset = 0;

  /// The day under the finger, as a slot in the period.
  int? _pick;

  /// Baselines read for an earlier period's last day, by day label.
  final Map<String, Map<String, dynamic>?> _asOf = {};

  @override
  void initState() {
    super.initState();
    if (widget.data != null) {
      _d = widget.data;
      _loading = false;
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    if (!mounted) return;
    final gen = ++_loadGen;
    final repo = repoOf(context);
    if (repo == null) {
      setState(() => _loading = false);
      return;
    }
    try {
      final d = await HealthTrendData.load(repo, widget.metricKey);
      if (!mounted || gen != _loadGen) return;
      setState(() => (_d = d, _loading = false, _failed = false));
    } catch (_) {
      if (!mounted || gen != _loadGen) return;
      setState(() => (_loading = false, _failed = true));
    }
  }

  DateTime get _today {
    final a = _d?.anchor ?? DateTime.now();
    return DateTime(a.year, a.month, a.day);
  }

  DateTime _endOf(int offset) {
    final t = _today;
    return DateTime(t.year, t.month, t.day - offset * _windows[_period]);
  }

  /// Moves to another period, and reads the baselines of its last day when
  /// it is an earlier one (the range as it stood then).
  void _show({int? period, required int offset}) {
    setState(() {
      if (period != null) _period = period;
      _offset = offset;
      _pick = null;
    });
    final repo = widget.data == null ? repoOf(context) : null;
    final day = dayLabelOf(_endOf(offset));
    if (offset == 0 ||
        repo == null ||
        !kBaselineKeyOf.containsKey(widget.metricKey) ||
        _asOf.containsKey(day)) {
      return;
    }
    HealthTrendData.baselinesOn(repo, widget.metricKey, day).then((b) {
      if (mounted) setState(() => _asOf[day] = b);
    });
  }

  // ── how this metric reads ────────────────────────────────────────────────
  String _title(AppLocalizations? l) => switch (widget.metricKey) {
        'resting_hr' => l?.healthRowRestingHr ?? 'Resting heart rate',
        'hrv' => l?.healthRowHrv ?? 'HRV',
        'resp_rate' => l?.healthRowRespRate ?? 'Respiratory rate',
        'spo2' => l?.wearableRowSpo2 ?? 'Blood oxygen',
        _ => l?.healthRowSkinTemp ?? 'Skin temperature',
      };

  String _unit(UnitsController? u) => switch (widget.metricKey) {
        'resting_hr' => 'bpm',
        'hrv' => 'ms',
        'resp_rate' => 'br/min',
        'spo2' => '%',
        _ => skinTempUnit(u),
      };

  int get _places =>
      widget.metricKey == 'resp_rate' || widget.metricKey == 'skin_temp'
          ? 1
          : 0;

  String _fmt(double v, UnitsController? u) => widget.metricKey == 'skin_temp'
      ? skinTempNumber(v, u)
      : displayFixed(v, _places);

  /// [text] with the unit, no space before a percent sign.
  String _withUnit(String text, UnitsController? u) =>
      _unit(u) == '%' ? '$text%' : '$text ${_unit(u)}';

  /// The change between two averages, signed, in the metric's unit; null
  /// when it rounds to nothing.
  String? _delta(double d, UnitsController? u) {
    final shown = widget.metricKey == 'skin_temp'
        ? (u?.tempDeltaValue(d) ?? d)
        : d;
    final scale = math.pow(10, _places);
    if ((shown.abs() * scale).round() == 0) return null;
    return _withUnit(
        '${shown < 0 ? '−' : '+'}${displayFixed(shown.abs(), _places)}', u);
  }

  String _rangeText(DateTime a, DateTime b, AppLocalizations? l) {
    String md(DateTime d) => '${d.day} ${monthShortName(d.month, l)}';
    if (a.year != b.year) return '${md(a)} ${a.year} – ${md(b)} ${b.year}';
    final year = b.year == DateTime.now().year ? '' : ' ${b.year}';
    return a.month == b.month
        ? '${a.day} – ${md(b)}$year'
        : '${md(a)} – ${md(b)}$year';
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    final u = unitsNow(c);
    final d = _d ?? const HealthTrendData();
    final key = widget.metricKey;
    final title = _title(l);

    if (_failed) {
      return detailScaffold(c, title, [
        const SizedBox(height: S.x2),
        StatusCard(
          l?.wellnessLoadFailedTitle ?? 'This could not be read',
          l?.homeLoadFailedBody ??
              'The stored day failed to load. Nothing was deleted — this is a '
                  'read that went wrong, not missing data.',
          fix: l?.homeTryAgain ?? 'Try again',
          icon: LucideIcons.databaseZap,
          onFix: () {
            setState(() => (_loading = true, _failed = false));
            _load();
          },
        ),
      ]);
    }
    if (_loading) {
      return detailScaffold(c, title, const [
        SizedBox(height: S.x12),
        Center(child: CircularProgressIndicator()),
      ]);
    }

    final win = _windows[_period];
    final end = _endOf(_offset);
    final start = DateTime(end.year, end.month, end.day - (win - 1));
    final series = denseDays(d.points, win, asOf: end);
    final vals = series.whereType<double>().toList();
    final before = denseDays(d.points, win,
            asOf: DateTime(start.year, start.month, start.day - 1))
        .whereType<double>()
        .toList();
    double mean(List<double> v) => v.reduce((a, b) => a + b) / v.length;

    DateTime dayOf(ChartPoint pt) =>
        DateTime.fromMillisecondsSinceEpoch(pt.t * 1000);
    final first = d.points.isEmpty ? null : dayOf(d.points.first);
    final history =
        first == null ? 0 : calendarDaysBetween(first, _today) + 1;
    final canBack = first != null && calendarDaysBetween(first, start) > 0;

    // Last night: the Health monitor's own reading when it sent one.
    final double? last;
    if (widget.lastNight != null) {
      last = widget.lastNight!.value;
    } else {
      double? found;
      for (final pt in d.points.reversed) {
        final behind = calendarDaysBetween(dayOf(pt), _today);
        if (behind == 0) found = pt.v;
        if (behind >= 0) break;
      }
      last = found;
    }

    final usual = healthTrendUsual(
        key,
        d.points,
        end,
        _offset == 0
            ? d.baselines
            : (_asOf[dayLabelOf(end)] ?? d.baselines));
    final band = usual.band;

    return detailScaffold(c, title, [
      const SizedBox(height: S.x2),
      // ── last night ──
      Semantics(
        label: last == null
            ? HealthTrendCopy.notMeasured
            : '${HealthTrendCopy.lastNight}: ${_withUnit(_fmt(last, u), u)}',
        excludeSemantics: true,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(HealthTrendCopy.lastNight.toUpperCase(),
              style: F.over.copyWith(color: p.ink3)),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text.rich(TextSpan(children: [
              TextSpan(
                  text: last == null ? '—' : _fmt(last, u),
                  style: F.n48.copyWith(color: last == null ? p.ink3 : p.ink)),
              if (last != null)
                TextSpan(
                    text: _unit(u) == '%' ? '%' : ' ${_unit(u)}',
                    style: F.body.copyWith(color: p.ink2)),
            ])),
          ),
          if (last == null)
            Text(HealthTrendCopy.notMeasured,
                style: F.cap.copyWith(color: p.ink2)),
        ]),
      ),
      const SizedBox(height: S.x4),
      _switch(p),
      const SizedBox(height: S.x3),
      _nav(p, _rangeText(start, end, l), canBack),
      const SizedBox(height: S.x3),
      EmmaCard(
        child: d.points.isEmpty
            ? Text(HealthTrendCopy.firstNight,
                style: F.cap.copyWith(color: p.ink2))
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (vals.isEmpty)
                    Text(HealthTrendCopy.noReadings(_period, _offset == 0),
                        style: F.body.copyWith(color: p.ink2))
                  else
                    ..._reading(c, p, l, u, series, vals,
                        before.isEmpty ? null : mean(before), usual, end),
                  if (_period > 0 && _offset == 0 && history < win) ...[
                    const SizedBox(height: S.x2),
                    Text(HealthTrendCopy.onlyDays(history),
                        style: F.hint.copyWith(color: p.ink3)),
                  ],
                  if (band == null) ...[
                    const SizedBox(height: S.x2),
                    Text(HealthTrendCopy.usualAfter(usual.need, usual.have),
                        style: F.hint.copyWith(color: p.ink2)),
                  ],
                ],
              ),
      ),
      if (key == 'skin_temp') ...[
        const SizedBox(height: S.x4),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: S.x1),
          child: Text(kSkinTempExplainer,
              style: F.hint.copyWith(color: p.ink3, height: 1.45)),
        ),
      ],
      const SizedBox(height: S.x5),
      if (key == 'hrv') ...[
        detailLinkRow(
            c,
            LucideIcons.heartPulse,
            l?.healthAdvancedLinkTitle ?? 'Advanced charts',
            l?.healthAdvancedLinkSub ??
                'Beat-to-beat detail and sleep timing, for the curious',
            () => go(c, const AdvancedScreen())),
        const SizedBox(height: S.x3),
      ],
      investigateRow(c, () => go(c, Investigate(key))),
    ]);
  }

  // ── Week / Month / 6 months ──────────────────────────────────────────────
  Widget _switch(P p) => Container(
        padding: const EdgeInsets.all(S.x1),
        decoration: BoxDecoration(color: p.card, borderRadius: R.rPill),
        child: Row(children: [
          for (var i = 0; i < _windows.length; i++)
            Expanded(
              child: Semantics(
                selected: i == _period,
                button: true,
                child: Pressable(
                  onTap: () => _show(period: i, offset: 0),
                  semanticLabel: HealthTrendCopy.periods[i],
                  child: Container(
                    constraints: const BoxConstraints(minHeight: S.x10),
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(horizontal: S.x2),
                    decoration: BoxDecoration(
                        color: i == _period ? C.accent : null,
                        borderRadius: R.rPill),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(HealthTrendCopy.periods[i],
                          style: F.copy.copyWith(
                              fontWeight: FontWeight.w700,
                              color: i == _period ? C.onAccent : p.ink2)),
                    ),
                  ),
                ),
              ),
            ),
        ]),
      );

  // ── back · the date range · forward ──────────────────────────────────────
  Widget _nav(P p, String range, bool canBack) {
    Widget arrow(IconData icon, String label, VoidCallback? onTap) => Opacity(
          opacity: onTap == null ? .35 : 1,
          child: Semantics(
            enabled: onTap != null,
            child: Pressable(
              onTap: onTap,
              semanticLabel: label,
              child: Container(
                width: S.tap,
                height: S.tap,
                decoration:
                    BoxDecoration(shape: BoxShape.circle, color: p.card),
                child: Icon(icon, size: 18, color: p.ink),
              ),
            ),
          ),
        );
    return Row(children: [
      arrow(LucideIcons.chevronLeft, HealthTrendCopy.earlier,
          canBack ? () => _show(offset: _offset + 1) : null),
      Expanded(
        child: Text(range,
            textAlign: TextAlign.center,
            style: F.body.copyWith(color: p.ink, fontWeight: FontWeight.w700)),
      ),
      arrow(LucideIcons.chevronRight, HealthTrendCopy.later,
          _offset > 0 ? () => _show(offset: _offset - 1) : null),
    ]);
  }

  // ── average, change, the sentence and the chart ──────────────────────────
  List<Widget> _reading(
    BuildContext c,
    P p,
    AppLocalizations? l,
    UnitsController? u,
    List<double?> series,
    List<double> vals,
    double? previous,
    ({UsualRange? band, bool early, int have, int need}) usual,
    DateTime end,
  ) {
    final n = series.length;
    final avg = vals.reduce((a, b) => a + b) / vals.length;
    final band = usual.band;

    String? change;
    if (previous != null) {
      final diff = _delta(avg - previous, u);
      change = diff == null
          ? HealthTrendCopy.noChange(_period)
          : HealthTrendCopy.change(diff, _period);
    }

    // The period against her usual. Amber only on the side worth watching.
    Widget? sentence;
    if (band != null) {
      final side = band.side(avg);
      final past = side == Side.above ? avg - band.hi : band.lo - avg;
      final worrying = side == VitalReading.worrySide[widget.metricKey];
      sentence = Text(
          HealthTrendCopy.sentence(
              side, past <= (band.hi - band.lo) / 2, _period, _offset == 0),
          style: F.body.copyWith(
              color: worrying ? C.stressHigh : p.ink,
              fontWeight: FontWeight.w600));
    }

    // A label on every day of a week; on longer periods the highest, the
    // lowest and the newest reading only.
    final labels = List<String?>.filled(n, null);
    if (n <= 7) {
      for (var i = 0; i < n; i++) {
        if (series[i] != null) labels[i] = _fmt(series[i]!, u);
      }
    } else {
      int? hi, lo, newest;
      for (var i = 0; i < n; i++) {
        final v = series[i];
        if (v == null) continue;
        if (hi == null || v > series[hi]!) hi = i;
        if (lo == null || v < series[lo]!) lo = i;
        newest = i;
      }
      for (final i in {?hi, ?lo, ?newest}) {
        labels[i] = _fmt(series[i]!, u);
      }
    }

    String dayAt(int i) =>
        dayLabelOf(DateTime(end.year, end.month, end.day - (n - 1 - i)));
    String says(int i) => '${shortDay(dayAt(i), l)} · '
        '${series[i] == null ? (l?.metricDetailNoRecordLabel ?? 'No record') : _withUnit(_fmt(series[i]!, u), u)}';
    int slot(double v) => (v * (n - 1)).round().clamp(0, n - 1);
    final pick = _pick == null || _pick! >= n ? null : _pick;
    final scaler = MediaQuery.textScalerOf(c).clamp(maxScaleFactor: 1.4);
    final tick = F.tick.copyWith(color: p.ink3);

    return [
      Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.end,
        spacing: S.x3,
        runSpacing: S.x1,
        children: [
          Semantics(
            label: '${HealthTrendCopy.average} ${_withUnit(_fmt(avg, u), u)}',
            excludeSemantics: true,
            child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(HealthTrendCopy.average,
                      style: F.hint.copyWith(color: p.ink3)),
                  Text.rich(TextSpan(children: [
                    TextSpan(
                        text: _fmt(avg, u),
                        style: F.n24.copyWith(color: p.ink)),
                    TextSpan(
                        text: _unit(u) == '%' ? '%' : ' ${_unit(u)}',
                        style: F.cap.copyWith(color: p.ink2)),
                  ])),
                ]),
          ),
          if (change != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 3),
              child: Text(change, style: F.cap.copyWith(color: p.ink2)),
            ),
        ],
      ),
      if (sentence != null) ...[
        const SizedBox(height: S.x3),
        sentence,
      ],
      const SizedBox(height: S.x3),
      Semantics(
        container: true,
        child: Padding(
          // Room for the first and last point's labels.
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: SizedBox(
            height: 170,
            child: Scrubber(
              value: pick == null ? null : pick / (n - 1),
              step: 1 / (n - 1),
              label: _title(l),
              describe: (v) => says(slot(v)),
              onChanged: (v) => setState(() => _pick = slot(v)),
              onEnd: () => setState(() => _pick = null),
              child: CustomPaint(
                size: Size.infinite,
                painter: SparklinePainter(
                  values: series,
                  color: C.accent,
                  band: band == null ? null : (band.lo, band.hi),
                  bandFill: p.usual(C.accent, alpha: .10),
                  cursor: pick,
                  ink: p.ink,
                  bg: p.bg,
                  dots: n <= 30,
                  labels: labels,
                  labelStyle: F.tick
                      .copyWith(color: p.ink, fontWeight: FontWeight.w700),
                  labelScaler: scaler,
                ),
              ),
            ),
          ),
        ),
      ),
      const SizedBox(height: S.x1),
      ExcludeSemantics(
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: n <= 7
              ? [
                  // 28 wide, so each name centres under its point.
                  for (var i = 0; i < n; i++)
                    SizedBox(
                      width: 28,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                            weekdayShortName(
                                DateTime.parse(dayAt(i)).weekday, l),
                            style: tick),
                      ),
                    ),
                ]
              : [
                  Flexible(
                      child: Text(shortDay(dayAt(0), l),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: tick)),
                  const SizedBox(width: S.x2),
                  Flexible(
                      child: Text(shortDay(dayAt(n - 1), l),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.right,
                          style: tick)),
                ],
        ),
      ),
      if (pick != null || band != null) ...[
        const SizedBox(height: S.x2),
        Text(
            pick != null
                ? says(pick)
                : HealthTrendCopy.shaded(
                    _withUnit('${_fmt(band!.lo, u)}–${_fmt(band.hi, u)}', u),
                    usual.early),
            style: F.hint.copyWith(color: pick != null ? p.ink : p.ink3)),
      ],
    ];
  }
}
