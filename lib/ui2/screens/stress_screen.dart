// STRESS — the EmmaFit Stress screen.
//
// Two measures, both EmmaFit estimates and neither a medical one:
//
//   * TODAY, 0–3 (snag H5c): our own daytime level, built in the app layer by
//     `day_stress_model.dart` from the day's heart rate against her usual
//     resting heart rate, with exercise left out. The engine deliberately
//     publishes no daytime stress (DerivationEngine._daytimeHrv says why);
//     this one is ours, leans on heart rate rather than daytime wrist HRV, and
//     is labelled as an estimate. Drawn by `stress_day.dart`: a gauge, the day
//     line with sleep shaded, and the time in each level.
//   * LAST NIGHT, 0–100: the engine's Baevsky stress index over the night's
//     sleep beats, with its level, and the stored nights over 7 or 30 days.
//
// When the daytime level can't be worked out yet (under two band nights, no
// data today), the screen is the nightly score plus today's plain heart-rate
// and still-minute HRV charts, with no gauge or level.
//
// A reading that does not exist is hidden or "—", never a sample number.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../data/day_label.dart';
import '../../data/local_repository.dart';
import '../../l10n/app_localizations.dart';
import '../../state/clock_format.dart' show formatClockOf;
import '../skeleton/guide_plot.dart' show GuidePlot;
import '../ui2.dart';
import 'home_screen.dart'
    show ChartPoint, denseDays, derivingOf, go, pointsOf, repoOf;
import 'metric_detail.dart' show MetricDetail, detailScaffold;
import 'stress_day.dart';
import 'today_cards.dart' show TodayVitals, stressLevelColor, stressLevelWord;

/// Copy for this screen. UK English, one place, ready to move into the ARBs.
class StressCopy {
  StressCopy._();
  static const title = 'Stress';
  static const lastNight = 'Last night';
  static const noReading = 'No stress reading last night';
  static const noReadingBody =
      'Stress is read from your heartbeat while you sleep. '
      'Wear your band overnight and it will appear here after the morning sync.';
  static const waiting = 'Waiting for last night';
  static const trend = 'Your nights';
  static const days7 = '7 days';
  static const days30 = '30 days';
  static const usualBand = 'Shaded = your usual range';
  static const learning = 'Your usual range appears after 14 nights.';
  static const dragHint = 'Drag along the chart to read a night.';
  static const today = 'Today';
  static const todaySub =
      'Your heart while awake, against your own baselines. '
      'This is not a stress score.';
  static const heartRate = 'Heart rate';
  static const hrvStill = 'HRV while still';
  static const hrvStillSub =
      'Only minutes when you were still. Daytime HRV usually sits below '
      'your overnight range.';
  static const restingLine = 'Dashed line = your resting heart rate';
  static const overnightBand = 'Shaded = your usual overnight HRV';
  static const moreDetail = 'All stress details';
  static const note =
      "EmmaFit's own estimate of how settled your body was overnight, from "
      'your heartbeat while you slept, compared with your usual. '
      'Not a medical measure.';
  static const dayNote =
      "EmmaFit estimate, not a medical measure. Today's level compares your "
      'heart rate, and your heart rate variability when you are still, with '
      'your usual resting levels. Exercise is left out. Last night is read '
      'from your heartbeat while you slept.';

  static String measuredWhileAsleep(String from, String to) =>
      'Last night · measured while you slept, $from – $to';
  static String usualRange(String lo, String hi) => 'Your usual: $lo–$hi';

  /// One line for the message card, keyed only by the pipeline's own level.
  static String message(String? level) => switch (level) {
    'low' => 'Your body looked calm and settled overnight.',
    'normal' => 'A typical night for your body. Nothing stands out.',
    'elevated' =>
      'Your body was a little more wound up than usual overnight. '
          'An easier evening might help.',
    'high' =>
      'Your body showed more tension than usual overnight. '
          'Go gently today if you can.',
    _ => '',
  };
}

// ═══════════════════ data ═══════════════════

class StressData {
  /// Stored nightly scores, oldest first.
  final List<ChartPoint> history;
  final UsualRange? band;

  /// Today's waking heart rate (per minute) and still-minute HRV (5-min bins).
  final List<ChartPoint> hrToday;
  final List<ChartPoint> hrvToday;
  final double? restingUsual;
  final UsualRange? hrvBand;

  /// Today's 0–3 level, or null when it can't be worked out yet.
  final DayStressView? day;

  const StressData({
    this.day,
    this.history = const [],
    this.band,
    this.hrToday = const [],
    this.hrvToday = const [],
    this.restingUsual,
    this.hrvBand,
  });

  static Future<StressData> load(LocalRepository repo, TodayVitals v) async {
    Future<T?> soft<T>(Future<T> Function() f) async {
      try {
        return await f();
      } catch (_) {
        return null;
      }
    }

    final history = pointsOf(await soft(() => repo.getChart('stress')));
    final band = usualRangeFor('stress', [for (final p in history) p.v], null);

    // Today's own calendar day, from local midnight, and never the sleep
    // window: that is last night's, already in the score above.
    final now = DateTime.now();
    final midnight =
        DateTime(now.year, now.month, now.day).millisecondsSinceEpoch ~/ 1000;
    final from = math.max(midnight, v.ownNight ? (v.wakeTs ?? 0) : 0);
    final heart = await soft(() => repo.getDayHeart(todayLabel(now)));

    final hr = <ChartPoint>[];
    final curve = heart?['hr'];
    if (curve is List) {
      for (final e in curve) {
        if (e is Map && e['t'] is num && e['v'] is num) {
          final t = (e['t'] as num).round();
          final bpm = (e['v'] as num).toDouble();
          if (t >= from && bpm > 0) hr.add((t: t, v: bpm));
        }
      }
    }
    final hrv = <ChartPoint>[];
    final dh = heart?['daytime_hrv'];
    final tl = dh is Map ? dh['timeline'] : null;
    if (tl is List) {
      for (final e in tl) {
        if (e is Map && e['t'] is num && e['rmssd'] is num) {
          final t = (e['t'] as num).round();
          if (t >= midnight) hrv.add((t: t, v: (e['rmssd'] as num).toDouble()));
        }
      }
    }
    final baselines = heart?['baselines'] is Map
        ? (heart!['baselines'] as Map).cast<String, dynamic>()
        : null;
    return StressData(
      day: await soft<DayStressView?>(
          () => DayStressBook.load(repo, now: now)),
      history: history,
      band: band,
      hrToday: hr,
      hrvToday: hrv,
      restingUsual: UsualRange.fromBaseline(baselines?['resting_hr'])?.usual,
      hrvBand: usualRangeFor('hrv', const [], baselines),
    );
  }
}

// ═══════════════════ screen ═══════════════════

class StressScreen extends StatefulWidget {
  final TodayVitals vitals;
  const StressScreen({super.key, required this.vitals});

  @override
  State<StressScreen> createState() => _StressScreenState();
}

class _StressScreenState extends State<StressScreen> {
  StressData? _d;
  bool _started = false;
  bool _wasDeriving = false;
  int _days = 7;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _load();
  }

  void _load() {
    final repo = repoOf(context);
    if (repo == null) {
      _d = const StressData();
      return;
    }
    StressData.load(repo, widget.vitals).then(
      (d) {
        if (mounted) setState(() => _d = d);
      },
      onError: (_) {
        if (mounted && _d == null) setState(() => _d = const StressData());
      },
    );
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final v = widget.vitals;
    final d = _d;
    // New band data has landed and been worked through: read today again, so
    // the level keeps up while the screen stays open.
    final deriving = derivingOf(c);
    if (_wasDeriving && !deriving) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _load();
      });
    }
    _wasDeriving = deriving;
    final day = d?.day;
    final l = AppLocalizations.of(c);
    return detailScaffold(c, StressCopy.title, [
      if (day != null) ...[
        DayStressGauge(day),
        const SizedBox(height: S.x5),
        DayStressChart(day),
        const SizedBox(height: S.x3),
        DayStressTotalsCard(day),
        const SizedBox(height: S.x6),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: S.x4),
          child: Text(
            l?.dayStressNightHeading ?? StressCopy.lastNight,
            style: F.head.copyWith(color: p.ink),
          ),
        ),
        const SizedBox(height: S.x3),
      ],
      _Hero(v),
      if (StressCopy.message(v.stressLevel).isNotEmpty) ...[
        const SizedBox(height: S.x3),
        _MessageCard(StressCopy.message(v.stressLevel)),
      ],
      const SizedBox(height: S.x4),
      if (d == null)
        const Padding(
          padding: EdgeInsets.all(S.x8),
          child: Center(child: CircularProgressIndicator.adaptive()),
        )
      else ...[
        _TrendCard(
          history: d.history,
          band: d.band,
          days: _days,
          onDays: (n) => setState(() => _days = n),
        ),
        if (day == null && (d.hrToday.isNotEmpty || d.hrvToday.isNotEmpty)) ...[
          const SizedBox(height: S.x6),
          // Inset by the cards' own padding, so the heading starts where the
          // card titles below it start instead of on the cards' outer edge.
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: S.x4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(StressCopy.today, style: F.head.copyWith(color: p.ink)),
                const SizedBox(height: S.x1),
                Text(StressCopy.todaySub,
                    style: F.cap.copyWith(color: p.ink2)),
              ],
            ),
          ),
          const SizedBox(height: S.x3),
          if (d.hrToday.isNotEmpty)
            _DayCard(
              title: StressCopy.heartRate,
              unit: 'bpm',
              points: d.hrToday,
              color: C.accent,
              refLine: d.restingUsual,
              legend: d.restingUsual == null ? null : StressCopy.restingLine,
            ),
          if (d.hrToday.isNotEmpty && d.hrvToday.isNotEmpty)
            const SizedBox(height: S.x3),
          if (d.hrvToday.isNotEmpty)
            _DayCard(
              title: StressCopy.hrvStill,
              sub: StressCopy.hrvStillSub,
              unit: 'ms',
              points: d.hrvToday,
              color: C.sleep,
              band: d.hrvBand,
              dots: true,
              legend: d.hrvBand == null ? null : StressCopy.overnightBand,
            ),
        ],
      ],
      const SizedBox(height: S.x5),
      Surface(
        onTap: () => go(c, const MetricDetail('stress')),
        semanticLabel: StressCopy.moreDetail,
        child: Row(
          children: [
            Expanded(
              child: Text(
                StressCopy.moreDetail,
                style: F.body.copyWith(color: p.ink),
              ),
            ),
            Icon(LucideIcons.chevronRight, size: 16, color: p.ink3),
          ],
        ),
      ),
      const SizedBox(height: S.x4),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(LucideIcons.info, size: 14, color: p.ink3),
          ),
          const SizedBox(width: S.x2),
          Expanded(
            child: Text(
              day == null
                  ? StressCopy.note
                  : (l?.dayStressNote ?? StressCopy.dayNote),
              style: F.hint.copyWith(color: p.ink3),
            ),
          ),
        ],
      ),
    ]);
  }
}

// ═══════════════════ hero ═══════════════════

class _Hero extends StatelessWidget {
  final TodayVitals v;
  const _Hero(this.v);

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    final score = v.stress.value?.toDouble();
    String sub = StressCopy.lastNight;
    if (v.onsetTs != null && v.wakeTs != null) {
      DateTime at(int s) => DateTime.fromMillisecondsSinceEpoch(s * 1000);
      sub = StressCopy.measuredWhileAsleep(
        formatClockOf(at(v.onsetTs!)),
        formatClockOf(at(v.wakeTs!)),
      );
    }
    if (!v.ownNight || score == null) {
      return Surface(
        pad: const EdgeInsets.all(S.x5),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              v.ownNight ? StressCopy.noReading : StressCopy.waiting,
              style: F.head.copyWith(color: p.ink),
            ),
            const SizedBox(height: S.x2),
            Text(
              StressCopy.noReadingBody,
              style: F.cap.copyWith(color: p.ink2),
            ),
          ],
        ),
      );
    }
    final color = stressLevelColor(v.stressLevel) ?? p.ink2;
    final word = stressLevelWord(l, v.stressLevel);
    final band = v.stressBand;
    return Surface(
      semanticLabel:
          'Stress last night ${score.round()} out of 100'
          '${word == null ? '' : ', $word'}',
      pad: const EdgeInsets.fromLTRB(S.x5, S.x5, S.x5, S.x5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(sub, style: F.cap.copyWith(color: p.ink2)),
          const SizedBox(height: S.x3),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '${score.round()}',
                style: F.n64.copyWith(color: p.ink),
              ),
              const SizedBox(width: S.x2),
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text('/ 100', style: F.cap.copyWith(color: p.ink3)),
              ),
              const Spacer(),
              if (word != null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: S.x3,
                    vertical: S.x1 + 2,
                  ),
                  decoration: BoxDecoration(
                    color: p.wash(color),
                    borderRadius: R.rPill,
                  ),
                  child: Text(
                    word,
                    style: F.cap.copyWith(
                      color: color,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: S.x4),
          _ScaleBar(score: score, band: band, color: color),
          const SizedBox(height: S.x2),
          Text(
            band == null
                ? StressCopy.learning
                : StressCopy.usualRange(
                    '${band.lo.round()}',
                    '${band.hi.round()}',
                  ),
            style: F.hint.copyWith(color: p.ink2),
          ),
        ],
      ),
    );
  }
}

/// A plain 0–100 track: her usual range shaded, last night's score marked.
/// Not a gauge of levels: the level is the pipeline's own word, shown above.
class _ScaleBar extends StatelessWidget {
  final double score;
  final UsualRange? band;
  final Color color;
  const _ScaleBar({required this.score, this.band, required this.color});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return ExcludeSemantics(
      child: SizedBox(
        height: 14,
        child: LayoutBuilder(
          builder: (c, box) {
            final w = box.maxWidth;
            double x(double v) => (v.clamp(0, 100) / 100) * w;
            final b = band;
            return Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned(
                  left: 0,
                  right: 0,
                  top: 4,
                  height: 6,
                  child: Container(
                    decoration: BoxDecoration(
                      color: p.track,
                      borderRadius: R.rPill,
                    ),
                  ),
                ),
                if (b != null)
                  Positioned(
                    left: x(b.lo),
                    width: math.max(2, x(b.hi) - x(b.lo)),
                    top: 4,
                    height: 6,
                    child: Container(
                      decoration: BoxDecoration(
                        color: p.ink3.withValues(alpha: .45),
                        borderRadius: R.rPill,
                      ),
                    ),
                  ),
                Positioned(
                  left: x(score) - 7,
                  top: 0,
                  width: 14,
                  height: 14,
                  child: Container(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: color,
                      border: Border.all(color: p.card, width: 2),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _MessageCard extends StatelessWidget {
  final String text;
  const _MessageCard(this.text);

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: S.x4 + 2, vertical: S.x4),
      decoration: const BoxDecoration(
        gradient: C.heroGradient,
        borderRadius: R.rLg,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 2),
            child: Icon(LucideIcons.sparkles, size: 18, color: C.accentSoft),
          ),
          const SizedBox(width: S.x3),
          Expanded(
            child: Text(
              text,
              style: F.body.copyWith(color: p.ink, height: 1.4),
            ),
          ),
        ],
      ),
    );
  }
}

// ═══════════════════ nightly trend ═══════════════════

class _TrendCard extends StatefulWidget {
  final List<ChartPoint> history;
  final UsualRange? band;
  final int days;
  final ValueChanged<int> onDays;
  const _TrendCard({
    required this.history,
    this.band,
    required this.days,
    required this.onDays,
  });

  @override
  State<_TrendCard> createState() => _TrendCardState();
}

class _TrendCardState extends State<_TrendCard> {
  int? _sel;

  @override
  void didUpdateWidget(covariant _TrendCard old) {
    super.didUpdateWidget(old);
    if (old.days != widget.days) _sel = null;
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final n = widget.days;
    final vals = denseDays(widget.history, n);
    final any = vals.any((v) => v != null);
    final today = DateTime.now();
    DateTime dayAt(int i) =>
        DateTime(today.year, today.month, today.day - (n - 1 - i));
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    String dateText(DateTime d) => '${d.day} ${months[d.month - 1]}';

    final sel = _sel;
    final selVal = sel == null ? null : vals[sel];
    final readout = sel == null
        ? StressCopy.dragHint
        : selVal == null
        ? '${dateText(dayAt(sel))} · no reading'
        : '${dateText(dayAt(sel))} · ${selVal.round()}';

    return Surface(
      pad: const EdgeInsets.fromLTRB(S.x4, S.x4, S.x4, S.x4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  StressCopy.trend,
                  style: F.head.copyWith(color: p.ink),
                ),
              ),
              _DaysToggle(days: n, onDays: widget.onDays),
            ],
          ),
          const SizedBox(height: S.x2),
          Text(
            readout,
            style: F.cap.copyWith(
              color: sel == null ? p.ink3 : p.ink,
              fontWeight: sel == null ? FontWeight.w400 : FontWeight.w700,
            ),
          ),
          const SizedBox(height: S.x3),
          if (!any)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: S.x6),
              child: Center(
                child: Text(
                  'No nights with a stress reading yet.',
                  style: F.cap.copyWith(color: p.ink3),
                ),
              ),
            )
          else
            Builder(
              builder: (c) {
                int at(double f) => (f * (n - 1)).round().clamp(0, n - 1);
                return Scrubber(
                  value: _sel == null || n < 2 ? null : _sel! / (n - 1),
                  onChanged: (f) {
                    final i = at(f);
                    if (i != _sel) setState(() => _sel = i);
                  },
                  label: 'Stress, last $n nights',
                  step: n < 2 ? 1 : 1 / (n - 1),
                  describe: (f) {
                    final i = at(f);
                    final v = vals[i];
                    return '${dateText(dayAt(i))}, '
                        '${v == null ? 'no reading' : v.round()}';
                  },
                  child: ExcludeSemantics(
                    child: SizedBox(
                      height: 150,
                      width: double.infinity,
                      child: CustomPaint(
                        painter: _NightsPainter(
                          vals: vals,
                          band: widget.band,
                          sel: _sel,
                          grid: p.line,
                          bandFill: p.ink3.withValues(alpha: .16),
                          line: p.ink2,
                          selLine: p.ink3,
                          bg: p.card,
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          const SizedBox(height: S.x2),
          Row(
            children: [
              Text(dateText(dayAt(0)), style: F.over.copyWith(color: p.ink3)),
              const Spacer(),
              Text('Today', style: F.over.copyWith(color: p.ink3)),
            ],
          ),
          const SizedBox(height: S.x2),
          Text(
            widget.band == null ? StressCopy.learning : StressCopy.usualBand,
            style: F.hint.copyWith(color: p.ink3),
          ),
        ],
      ),
    );
  }
}

class _DaysToggle extends StatelessWidget {
  final int days;
  final ValueChanged<int> onDays;
  const _DaysToggle({required this.days, required this.onDays});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    Widget chip(int n, String label) {
      final on = days == n;
      return Pressable(
        onTap: () => onDays(n),
        semanticLabel: label,
        child: Container(
          constraints: const BoxConstraints(minHeight: 32),
          padding: const EdgeInsets.symmetric(horizontal: S.x3),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: on ? C.avatarFill : p.card2,
            borderRadius: R.rPill,
          ),
          child: Text(
            label,
            style: F.cap.copyWith(
              color: on ? C.accent : p.ink2,
              fontWeight: on ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ),
      );
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        chip(7, StressCopy.days7),
        const SizedBox(width: S.x1 + 2),
        chip(30, StressCopy.days30),
      ],
    );
  }
}

/// Nightly scores on a 0–100 axis over her shaded usual range. One dot colour:
/// the level colours belong to the pipeline's own level word, which the stored
/// series does not carry per night. Missing nights are breaks, not joins.
class _NightsPainter extends CustomPainter implements GuidePlot {
  @override
  Color get guideLineColor => line;
  final List<double?> vals;
  final UsualRange? band;
  final int? sel;
  final Color grid, bandFill, line, selLine, bg;
  _NightsPainter({
    required this.vals,
    this.band,
    this.sel,
    required this.grid,
    required this.bandFill,
    required this.line,
    required this.selLine,
    required this.bg,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const pad = 8.0;
    final h = size.height - pad * 2;
    final n = vals.length;
    double x(int i) => n == 1 ? size.width / 2 : i * size.width / (n - 1);
    double y(double v) => pad + h * (1 - v.clamp(0, 100) / 100);

    final g = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (final v in const [0.0, 50.0, 100.0]) {
      canvas.drawLine(Offset(0, y(v)), Offset(size.width, y(v)), g);
    }
    final b = band;
    if (b != null) {
      canvas.drawRect(
        Rect.fromLTRB(0, y(b.hi), size.width, y(b.lo)),
        Paint()..color = bandFill,
      );
    }
    if (sel != null) {
      canvas.drawLine(
        Offset(x(sel!), 0),
        Offset(x(sel!), size.height),
        Paint()
          ..color = selLine
          ..strokeWidth = 1,
      );
    }
    final stroke = Paint()
      ..color = line.withValues(alpha: .6)
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    Path? path;
    for (var i = 0; i < n; i++) {
      final v = vals[i];
      if (v == null) {
        if (path != null) canvas.drawPath(path, stroke);
        path = null;
        continue;
      }
      final o = Offset(x(i), y(v));
      path == null
          ? path = (Path()..moveTo(o.dx, o.dy))
          : path.lineTo(o.dx, o.dy);
    }
    if (path != null) canvas.drawPath(path, stroke);

    final r = n > 14 ? 3.0 : 4.5;
    for (var i = 0; i < n; i++) {
      final v = vals[i];
      if (v == null) continue;
      final o = Offset(x(i), y(v));
      final big = i == sel;
      canvas.drawCircle(o, (big ? r + 2 : r) + 1.5, Paint()..color = bg);
      canvas.drawCircle(o, big ? r + 2 : r, Paint()..color = C.accent);
    }
  }

  @override
  bool shouldRepaint(covariant _NightsPainter o) =>
      o.vals != vals || o.band != band || o.sel != sel;
}

// ═══════════════════ today: heart rate and still HRV ═══════════════════

class _DayCard extends StatefulWidget {
  final String title;
  final String? sub;
  final String unit;
  final List<ChartPoint> points;
  final Color color;
  final double? refLine;
  final UsualRange? band;
  final bool dots;
  final String? legend;
  const _DayCard({
    required this.title,
    this.sub,
    required this.unit,
    required this.points,
    required this.color,
    this.refLine,
    this.band,
    this.dots = false,
    this.legend,
  });

  @override
  State<_DayCard> createState() => _DayCardState();
}

class _DayCardState extends State<_DayCard> {
  int? _sel;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final pts = widget.points;
    final t0 = pts.first.t, t1 = pts.last.t;
    final vs = [for (final q in pts) q.v];
    var lo = vs.reduce(math.min), hi = vs.reduce(math.max);
    if (widget.refLine != null) {
      lo = math.min(lo, widget.refLine!);
      hi = math.max(hi, widget.refLine!);
    }
    final b = widget.band;
    if (b != null) {
      lo = math.min(lo, b.lo);
      hi = math.max(hi, b.hi);
    }
    final span = math.max(hi - lo, 1.0);
    lo -= span * .1;
    hi += span * .1;
    String clock(int t) =>
        formatClockOf(DateTime.fromMillisecondsSinceEpoch(t * 1000));

    final sel = _sel;
    final readout = sel == null
        ? null
        : '${clock(pts[sel].t)} · ${pts[sel].v.round()} ${widget.unit}';
    final latest = pts.last;

    return Surface(
      pad: const EdgeInsets.all(S.x4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Text(
                  widget.title,
                  style: F.body.copyWith(
                    color: p.ink,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: '${(sel == null ? latest : pts[sel]).v.round()}',
                      style: F.n22.copyWith(color: p.ink),
                    ),
                    TextSpan(
                      text: ' ${widget.unit}',
                      style: F.cap.copyWith(color: p.ink2),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            readout ?? 'Latest ${clock(latest.t)} · press and hold to read',
            style: F.hint.copyWith(color: p.ink3),
          ),
          if (widget.sub != null) ...[
            const SizedBox(height: S.x1),
            Text(
              widget.sub!,
              style: F.hint.copyWith(color: p.ink2),
            ),
          ],
          const SizedBox(height: S.x3),
          Builder(
            builder: (c) {
              int at(double f) {
                final t = t0 + (t1 - t0) * f.clamp(0.0, 1.0);
                var best = 0;
                for (var i = 1; i < pts.length; i++) {
                  if ((pts[i].t - t).abs() < (pts[best].t - t).abs()) best = i;
                }
                return best;
              }

              return Scrubber(
                value: _sel == null || t1 == t0
                    ? null
                    : (pts[_sel!].t - t0) / (t1 - t0),
                onChanged: (f) {
                  final i = at(f);
                  if (i != _sel) setState(() => _sel = i);
                },
                hold: true,
                onEnd: () => setState(() => _sel = null),
                label: '${widget.title} today',
                describe: (f) {
                  final q = pts[at(f)];
                  return '${clock(q.t)}, ${q.v.round()} ${widget.unit}';
                },
                child: ExcludeSemantics(
                  child: SizedBox(
                    height: 110,
                    width: double.infinity,
                    child: CustomPaint(
                      painter: _DayPainter(
                        pts: pts,
                        lo: lo,
                        hi: hi,
                        color: widget.color,
                        refLine: widget.refLine,
                        band: b,
                        dots: widget.dots,
                        sel: _sel,
                        grid: p.line,
                        bandFill: p.ink3.withValues(alpha: .16),
                        refColor: p.ink2,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: S.x2),
          Row(
            children: [
              Text(clock(t0), style: F.over.copyWith(color: p.ink3)),
              const Spacer(),
              Text(clock(t1), style: F.over.copyWith(color: p.ink3)),
            ],
          ),
          if (widget.legend != null) ...[
            const SizedBox(height: S.x2),
            Text(
              widget.legend!,
              style: F.hint.copyWith(color: p.ink3),
            ),
          ],
        ],
      ),
    );
  }
}

class _DayPainter extends CustomPainter implements GuidePlot {
  @override
  Color get guideLineColor => color;
  final List<ChartPoint> pts;
  final double lo, hi;
  final Color color, grid, bandFill, refColor;
  final double? refLine;
  final UsualRange? band;
  final bool dots;
  final int? sel;
  _DayPainter({
    required this.pts,
    required this.lo,
    required this.hi,
    required this.color,
    required this.grid,
    required this.bandFill,
    required this.refColor,
    this.refLine,
    this.band,
    this.dots = false,
    this.sel,
  });

  /// A gap longer than this between two points is drawn as a break.
  static const _gapSec = 15 * 60;

  @override
  void paint(Canvas canvas, Size size) {
    final t0 = pts.first.t, t1 = pts.last.t;
    double x(int t) =>
        t1 == t0 ? size.width / 2 : (t - t0) / (t1 - t0) * size.width;
    double y(double v) => size.height * (1 - (v - lo) / (hi - lo));

    final g = Paint()
      ..color = grid
      ..strokeWidth = 1;
    canvas.drawLine(Offset(0, size.height), Offset(size.width, size.height), g);
    final b = band;
    if (b != null) {
      canvas.drawRect(
        Rect.fromLTRB(0, y(b.hi), size.width, y(b.lo)),
        Paint()..color = bandFill,
      );
    }
    final r = refLine;
    if (r != null) {
      final dash = Paint()
        ..color = refColor
        ..strokeWidth = 1.2;
      for (var dx = 0.0; dx < size.width; dx += 8) {
        canvas.drawLine(
          Offset(dx, y(r)),
          Offset(math.min(dx + 4, size.width), y(r)),
          dash,
        );
      }
    }
    if (sel != null) {
      final sx = x(pts[sel!].t);
      canvas.drawLine(
        Offset(sx, 0),
        Offset(sx, size.height),
        Paint()
          ..color = refColor.withValues(alpha: .6)
          ..strokeWidth = 1,
      );
    }
    if (dots) {
      for (var i = 0; i < pts.length; i++) {
        final q = pts[i];
        canvas.drawCircle(
          Offset(x(q.t), y(q.v)),
          i == sel ? 5 : 3,
          Paint()..color = color,
        );
      }
      return;
    }
    final stroke = Paint()
      ..color = color
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    var path = Path()..moveTo(x(pts.first.t), y(pts.first.v));
    for (var i = 1; i < pts.length; i++) {
      final o = Offset(x(pts[i].t), y(pts[i].v));
      if (pts[i].t - pts[i - 1].t > _gapSec) {
        canvas.drawPath(path, stroke);
        path = Path()..moveTo(o.dx, o.dy);
      } else {
        path.lineTo(o.dx, o.dy);
      }
    }
    canvas.drawPath(path, stroke);
    if (sel != null) {
      final q = pts[sel!];
      canvas.drawCircle(Offset(x(q.t), y(q.v)), 5, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(covariant _DayPainter o) =>
      o.pts != pts || o.sel != sel || o.lo != lo || o.hi != hi;
}
