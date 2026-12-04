// STRESS, TODAY — the daytime 0–3 level on the Stress screen (snag H5c): the
// gauge, the through-the-day chart with sleep shaded, and the time in each
// level. The numbers come from [DayStressBook]; everything here only draws.
//
// EmmaFit's own colours, type and cards. The layout idea (gauge, day line,
// totals) is shared with other stress monitors; nothing else is.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../l10n/app_localizations.dart';
import '../../l10n/decimal_text.dart' show displayFixed;
import '../../state/clock_format.dart' show formatClockOf;
import '../skeleton/guide_plot.dart' show GuidePlot, GuideRing;
import '../ui2.dart';
import 'home_screen.dart' show hm;

Color dayStressColor(DayStressLevel l) => switch (l) {
      DayStressLevel.low => C.stressLow,
      DayStressLevel.medium => C.stressMedium,
      DayStressLevel.high => C.stressHigh,
    };

String dayStressWord(AppLocalizations? l, DayStressLevel v) => switch (v) {
      DayStressLevel.low => l?.dayStressLow ?? 'Low',
      DayStressLevel.medium => l?.dayStressMedium ?? 'Medium',
      DayStressLevel.high => l?.dayStressHigh ?? 'High',
    };

/// The whole hour nearest the middle of [t0]…[t1] (epoch seconds, local
/// time), for the chart's middle axis label. Null when no whole hour sits in
/// the middle half of the span, where a label would crowd an end label.
int? dayStressMidHour(int t0, int t1) {
  if (t1 <= t0) return null;
  final m = DateTime.fromMillisecondsSinceEpoch((t0 + (t1 - t0) ~/ 2) * 1000);
  final hour = DateTime(m.year, m.month, m.day, m.hour + (m.minute >= 30 ? 1 : 0));
  final t = hour.millisecondsSinceEpoch ~/ 1000;
  final margin = (t1 - t0) ~/ 4;
  return t >= t0 + margin && t <= t1 - margin ? t : null;
}

String _clock(int t) =>
    formatClockOf(DateTime.fromMillisecondsSinceEpoch(t * 1000));

String _level(double v) => displayFixed(v, 1);

// ═══════════════════ today, together ═══════════════════

/// The gauge, the day chart and the totals, wired so that pressing and
/// dragging along the chart moves the gauge to that moment (snag H7). On
/// release the gauge goes back to the current reading.
class DayStressToday extends StatefulWidget {
  final DayStressView view;
  const DayStressToday(this.view, {super.key});

  @override
  State<DayStressToday> createState() => _DayStressTodayState();
}

class _DayStressTodayState extends State<DayStressToday> {
  DayStressBin? _scrub;

  @override
  Widget build(BuildContext c) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DayStressGauge(widget.view, scrub: _scrub),
          const SizedBox(height: S.x5),
          DayStressChart(
            widget.view,
            onScrub: (b) {
              if (b != _scrub) setState(() => _scrub = b);
            },
          ),
          const SizedBox(height: S.x3),
          DayStressTotalsCard(widget.view),
        ],
      );
}

// ═══════════════════ gauge ═══════════════════

/// The hero: where she is now on 0–3, or, while [scrub] is set, at that
/// moment of the day.
class DayStressGauge extends StatelessWidget {
  final DayStressView view;

  /// The block being read off the chart, or null for the current reading.
  final DayStressBin? scrub;
  const DayStressGauge(this.view, {super.key, this.scrub});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    final now = view.now;
    final b = scrub;
    final level = b?.shown ?? now.level;
    final fresh = b == null ? now.kind == DayStressNowKind.reading : b.scored;
    final lv = level == null ? null : dayStressLevelOf(level);
    final time = b != null
        ? _clock(b.t)
        : now.at == null
            ? ''
            : _clock(now.at!);

    final String word, sub;
    final Color wordColor;
    if (b != null) {
      if (b.scored) {
        word = dayStressWord(l, lv!);
        wordColor = dayStressColor(lv);
        sub = b.asleep
            ? (l?.dayStressAsleepAt(time) ?? 'Asleep · $time')
            : (l?.dayStressAt(time) ?? 'At $time');
      } else {
        word = l?.dayStressActive ?? 'Active';
        wordColor = p.ink2;
        sub = l?.dayStressNotScoredAt(time) ?? 'Not scored · $time';
      }
    } else {
      switch (now.kind) {
        case DayStressNowKind.reading:
          word = dayStressWord(l, lv!);
          wordColor = dayStressColor(lv);
          sub = l?.dayStressNow(time) ?? 'Now · $time';
        case DayStressNowKind.active:
          word = l?.dayStressActive ?? 'Active';
          wordColor = p.ink2;
          sub = level == null
              ? (l?.dayStressActiveNoReading ??
                  'Moving or winding down. No reading yet today.')
              : (l?.dayStressActiveSub(_level(level), time) ??
                  'Moving or winding down. '
                      'Last reading ${_level(level)} at $time.');
        case DayStressNowKind.stale:
          word = dayStressWord(l, lv!);
          wordColor = p.ink2;
          sub = l?.dayStressStale(time) ?? 'Last reading · $time';
        case DayStressNowKind.none:
          word = l?.dayStressNone ?? 'No reading yet today';
          wordColor = p.ink2;
          sub = '';
      }
    }

    return Semantics(
      container: true,
      label: level == null
          ? word
          : (l?.dayStressSemantics(_level(level), word) ??
              'Stress ${_level(level)} out of 3, $word'),
      child: ExcludeSemantics(
        child: Column(
          children: [
            const SizedBox(height: S.x2),
            SizedBox(
              width: 260,
              height: 150,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: CustomPaint(
                      painter: _GaugePainter(
                        level: level,
                        dim: !fresh,
                        knob: p.ink,
                        knobFill: p.bg,
                      ),
                    ),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: Text(
                      level == null ? '–' : _level(level),
                      textAlign: TextAlign.center,
                      style:
                          F.n64.copyWith(color: fresh ? p.ink : p.ink2),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: S.x2),
            Text(
              word,
              textAlign: TextAlign.center,
              style: F.body.copyWith(
                color: wordColor,
                fontWeight: FontWeight.w700,
              ),
            ),
            if (sub.isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(
                sub,
                textAlign: TextAlign.center,
                style: F.cap.copyWith(color: p.ink2),
              ),
            ],
            if (view.learning) ...[
              const SizedBox(height: S.x1),
              Text(
                l?.dayStressLearning ?? 'Still learning your usual',
                textAlign: TextAlign.center,
                style: F.hint.copyWith(color: p.ink3),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _GaugePainter extends CustomPainter implements GuideRing {
  @override
  Color get guideLineColor => C.stressMedium;
  final double? level;
  final bool dim;
  final Color knob, knobFill;
  _GaugePainter({
    required this.level,
    required this.dim,
    required this.knob,
    required this.knobFill,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 14.0;
    final r = math.min(size.width / 2, size.height) - stroke;
    final centre = Offset(size.width / 2, size.height - stroke / 2 - 3);
    final rect = Rect.fromCircle(center: centre, radius: r);
    // Three equal arcs over the top half, a small gap between them.
    const gap = .05;
    const third = math.pi / 3;
    const colors = [C.stressLow, C.stressMedium, C.stressHigh];
    for (var i = 0; i < 3; i++) {
      final a0 = math.pi + i * third + (i == 0 ? 0 : gap / 2);
      final a1 = math.pi + (i + 1) * third - (i == 2 ? 0 : gap / 2);
      canvas.drawArc(
        rect,
        a0,
        a1 - a0,
        false,
        Paint()
          ..color = colors[i].withValues(alpha: dim ? .55 : 1)
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..strokeCap = i == 1 ? StrokeCap.butt : StrokeCap.round,
      );
    }
    final v = level;
    if (v == null) return;
    final a = math.pi + (v.clamp(0, 3) / 3) * math.pi;
    final at = centre + Offset(math.cos(a), math.sin(a)) * r;
    canvas.drawCircle(at, 11, Paint()..color = knobFill);
    canvas.drawCircle(
      at,
      11,
      Paint()
        ..color = knob.withValues(alpha: dim ? .6 : 1)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4,
    );
  }

  @override
  bool shouldRepaint(covariant _GaugePainter o) =>
      o.level != level || o.dim != dim || o.knob != knob;
}

// ═══════════════════ through the day ═══════════════════

class DayStressChart extends StatefulWidget {
  final DayStressView view;

  /// Called with the block under the finger while she presses and drags, and
  /// with null when she lets go.
  final ValueChanged<DayStressBin?>? onScrub;
  const DayStressChart(this.view, {super.key, this.onScrub});

  @override
  State<DayStressChart> createState() => _DayStressChartState();
}

/// What a haptic tick marks: the reading's word changes as the finger moves.
Object _tickKey(DayStressBin b) =>
    b.scored ? dayStressLevelOf(b.level!) : #notScored;

class _DayStressChartState extends State<DayStressChart> {
  int? _sel;

  @override
  void didUpdateWidget(covariant DayStressChart old) {
    super.didUpdateWidget(old);
    if (old.view != widget.view) _sel = null;
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    final day = widget.view.day;
    final bins = day.bins;
    final t0 = day.dayStart;
    final t1 = math.max(day.dayEnd, t0 + kDayStressBinSec);
    final asleepWord = l?.dayStressLegendAsleep ?? 'Asleep';
    final activeWord = l?.dayStressLegendActive ?? 'Active, not scored';

    String describe(DayStressBin b) {
      final v = b.level;
      final what = v == null
          ? activeWord
          : '${_level(v)} ${dayStressWord(l, dayStressLevelOf(v))}'
              '${b.asleep ? ' · $asleepWord' : ''}';
      return '${_clock(b.t)} · $what';
    }

    int at(double f) {
      final t = t0 + (t1 - t0) * f.clamp(0.0, 1.0);
      var best = 0;
      for (var i = 1; i < bins.length; i++) {
        if ((bins[i].t - t).abs() < (bins[best].t - t).abs()) best = i;
      }
      return best;
    }

    final sel = _sel != null && _sel! < bins.length ? _sel : null;
    final title = l?.dayStressChartTitle ?? 'Today';
    return Surface(
      pad: const EdgeInsets.all(S.x4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: F.body.copyWith(color: p.ink, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 2),
          Text(
            sel == null
                ? (l?.dayStressChartHint ??
                    'Press and hold to read any moment')
                : describe(bins[sel]),
            style: F.hint.copyWith(color: sel == null ? p.ink3 : p.ink2),
          ),
          const SizedBox(height: S.x3),
          if (bins.isEmpty)
            const SizedBox(height: _kChartHeight)
          else
            Scrubber(
              value: sel == null ? null : (bins[sel].t - t0) / (t1 - t0),
              onChanged: (f) {
                final i = at(f);
                if (i == _sel) return;
                final was = _sel == null ? null : bins[_sel!];
                // A light tick as the hold starts and whenever the reading
                // crosses into another level (or into an active stretch).
                if (was == null || _tickKey(was) != _tickKey(bins[i])) {
                  HapticFeedback.selectionClick();
                }
                setState(() => _sel = i);
                widget.onScrub?.call(bins[i]);
              },
              hold: true,
              onEnd: () {
                setState(() => _sel = null);
                widget.onScrub?.call(null);
              },
              label: title,
              describe: (f) => describe(bins[at(f)]),
              child: ExcludeSemantics(
                child: SizedBox(
                  height: _kChartHeight,
                  width: double.infinity,
                  child: CustomPaint(
                    painter: _DayStressPainter(
                      day: day,
                      t0: t0,
                      t1: t1,
                      sel: sel,
                      grid: p.line,
                      faded: p.ink3,
                      guide: p.ink2,
                      dotFill: p.card,
                      bandOff: l?.dayStressBandOff ?? 'Band off',
                    ),
                  ),
                ),
              ),
            ),
          const SizedBox(height: S.x2),
          // Scaled down rather than wrapped, so three clock times still fit
          // one line at the largest text sizes.
          // The ends are the chart's own edges. The middle label is the whole
          // hour nearest the midpoint, set where that hour falls on the axis,
          // rather than the midpoint's own odd time ("12:00", not "11:47").
          Builder(builder: (c) {
            Widget label(int t) => FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(_clock(t),
                      style: F.over.copyWith(color: p.ink3)),
                );
            final mid = dayStressMidHour(t0, t1);
            return Stack(children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(child: label(t0)),
                  Flexible(child: label(t1)),
                ],
              ),
              if (mid != null)
                Positioned.fill(
                  child: Align(
                    alignment:
                        FractionalOffset((mid - t0) / (t1 - t0), 0),
                    child: label(mid),
                  ),
                ),
            ]);
          }),
          const SizedBox(height: S.x3),
          Wrap(
            spacing: S.x4,
            runSpacing: S.x1,
            children: [
              _Key(
                swatch: Container(
                  width: 18,
                  height: 12,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: C.sleep.withValues(alpha: _kSleepFill),
                    borderRadius: R.rSm,
                  ),
                  child: const Icon(LucideIcons.moon, size: 9, color: C.sleep),
                ),
                text: asleepWord,
              ),
              _Key(
                swatch: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(LucideIcons.activity, size: 11, color: p.ink3),
                    const SizedBox(width: 3),
                    Container(
                      width: 12,
                      height: 2,
                      color: p.ink3.withValues(alpha: _kFadedAlpha),
                    ),
                  ],
                ),
                text: activeWord,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

const double _kChartHeight = 150;

/// The lane above the plot that carries the moon and activity markers.
const double _kMarkLane = 18;

const double _kSleepFill = .16;
const double _kFadedAlpha = .55;

class _Key extends StatelessWidget {
  final Widget swatch;
  final String text;
  const _Key({required this.swatch, required this.text});

  @override
  Widget build(BuildContext c) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          swatch,
          const SizedBox(width: 6),
          Flexible(
            child: Text(text, style: F.hint.copyWith(color: P.of(c).ink2)),
          ),
        ],
      );
}

class _DayStressPainter extends CustomPainter implements GuidePlot {
  @override
  Color get guideLineColor => C.stressMedium;
  final DayStress day;
  final int t0, t1;
  final int? sel;
  final Color grid, faded, guide, dotFill;
  final String bandOff;
  _DayStressPainter({
    required this.day,
    required this.t0,
    required this.t1,
    required this.grid,
    required this.faded,
    required this.guide,
    required this.dotFill,
    required this.bandOff,
    this.sel,
  });

  /// An icon in the marker lane, at the size of the [F.over] type step.
  void _icon(Canvas canvas, IconData icon, Offset centre, Color color) {
    final tp = TextPainter(
      text: TextSpan(
        text: String.fromCharCode(icon.codePoint),
        style: F.over.copyWith(
          fontFamily: icon.fontFamily,
          package: icon.fontPackage,
          fontFamilyFallback: const [],
          height: 1,
          letterSpacing: 0,
          color: color,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, centre - Offset(tp.width / 2, tp.height / 2));
  }

  @override
  void paint(Canvas canvas, Size size) {
    const w = kDayStressBinSec;
    final bins = day.bins;
    const top = _kMarkLane + 4;
    double x(num t) => (t - t0) / (t1 - t0) * size.width;
    double y(double v) => size.height - v / 3 * (size.height - top);

    // Runs of adjacent blocks passing [test], as [from, to) in epoch seconds.
    List<(int, int)> runs(bool Function(DayStressBin) test) {
      final out = <(int, int)>[];
      int? from, to;
      for (final b in bins) {
        if (test(b)) {
          if (from != null && b.t - to! > w) {
            out.add((from, to + w));
            from = null;
          }
          from ??= b.t;
          to = b.t;
        } else if (from != null) {
          out.add((from, to! + w));
          from = null;
        }
      }
      if (from != null) out.add((from, to! + w));
      return out;
    }

    // Sleep: a shaded band the full height, a firmer edge along its top and
    // a moon in the marker lane.
    for (final (a, b) in runs((b) => b.asleep)) {
      final l = x(a), r = math.min(x(b), size.width);
      canvas.drawRect(Rect.fromLTRB(l, _kMarkLane, r, size.height),
          Paint()..color = C.sleep.withValues(alpha: _kSleepFill));
      canvas.drawRRect(
        RRect.fromLTRBR(l, _kMarkLane, r, _kMarkLane + 2,
            const Radius.circular(1)),
        Paint()..color = C.sleep.withValues(alpha: .7),
      );
      if (r - l >= 16) {
        _icon(canvas, LucideIcons.moon, Offset((l + r) / 2, _kMarkLane / 2),
            C.sleep);
      }
    }

    // Band off: a light label over a long gap.
    for (final g in dayStressBandOffGaps(day)) {
      final l = x(g.from), r = math.min(x(g.to), size.width);
      final tp = TextPainter(
        text: TextSpan(
            text: bandOff, style: F.over.copyWith(color: faded)),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();
      if (tp.width + 4 > r - l) continue;
      tp.paint(canvas,
          Offset((l + r - tp.width) / 2, (top + size.height - tp.height) / 2));
    }

    final g = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (final v in const [0.0, 1.0, 2.0, 3.0]) {
      canvas.drawLine(Offset(0, y(v)), Offset(size.width, y(v)), g);
    }

    // Activity markers over active spells (not their cool-downs), skipping
    // one that would crowd the last.
    double? lastMark;
    for (final (a, b) in runs((b) => b.active)) {
      final mx = (x(a) + math.min(x(b), size.width)) / 2;
      if (lastMark != null && mx - lastMark < 14) continue;
      lastMark = mx;
      _icon(canvas, LucideIcons.activity, Offset(mx, _kMarkLane / 2), faded);
    }

    // The line. A block is drawn at its middle. Scored neighbours join in the
    // level's colour; an active or cooling block, or a short hole while the
    // band was on, joins faded; the band being off breaks it.
    Offset pt(DayStressBin b) => Offset(x(b.t + w / 2), y(b.shown));
    final fade = Paint()
      ..color = faded.withValues(alpha: _kFadedAlpha)
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    var joinedPrev = false;
    for (var i = 0; i < bins.length; i++) {
      final b = bins[i];
      final join = i + 1 < bins.length
          ? dayStressJoin(day, i)
          : DayStressJoin.broken;
      switch (join) {
        case DayStressJoin.solid:
          final n = bins[i + 1];
          final mid = (b.level! + n.level!) / 2;
          canvas.drawLine(
            pt(b),
            pt(n),
            Paint()
              ..color = dayStressColor(dayStressLevelOf(mid))
              ..strokeWidth = 2.2
              ..strokeCap = StrokeCap.round,
          );
        case DayStressJoin.faded:
          canvas.drawLine(pt(b), pt(bins[i + 1]), fade);
        case DayStressJoin.broken:
          if (!joinedPrev) {
            // A lone block still shows.
            canvas.drawCircle(
                pt(b),
                1.6,
                b.scored
                    ? (Paint()
                      ..color = dayStressColor(dayStressLevelOf(b.level!)))
                    : fade);
          }
      }
      joinedPrev = join != DayStressJoin.broken;
    }

    final s = sel;
    if (s != null) {
      final b = bins[s];
      final sx = x(b.t + w / 2);
      canvas.drawLine(
        Offset(sx, _kMarkLane),
        Offset(sx, size.height),
        Paint()
          ..color = guide.withValues(alpha: .7)
          ..strokeWidth = 1,
      );
      final v = b.shown;
      canvas.drawCircle(Offset(sx, y(v)), 5, Paint()..color = dotFill);
      canvas.drawCircle(
        Offset(sx, y(v)),
        5,
        Paint()
          ..color = b.scored ? dayStressColor(dayStressLevelOf(v)) : faded
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _DayStressPainter o) =>
      o.day != day ||
      o.sel != sel ||
      o.t1 != t1 ||
      o.grid != grid ||
      o.bandOff != bandOff;
}

// ═══════════════════ time in each level ═══════════════════

class DayStressTotalsCard extends StatelessWidget {
  final DayStressView view;
  const DayStressTotalsCard(this.view, {super.key});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    final t = view.totals;
    final u = view.typical;

    Widget bar(DayStressTotals d, double height, double alpha) {
      if (d.scoredMin == 0) {
        return Container(
          height: height,
          decoration: BoxDecoration(color: p.track, borderRadius: R.rPill),
        );
      }
      Widget seg(int min, Color color) => min == 0
          ? const SizedBox.shrink()
          : Expanded(
              flex: min,
              child: Container(
                height: height,
                margin: const EdgeInsets.symmetric(horizontal: 2),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: alpha),
                  borderRadius: R.rPill,
                ),
              ),
            );
      return Row(
        children: [
          seg(d.lowMin, C.stressLow),
          seg(d.mediumMin, C.stressMedium),
          seg(d.highMin, C.stressHigh),
        ],
      );
    }

    Widget col(int min, int? usual, DayStressLevel lv) => Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  min == 0 ? '0' : hm(min),
                  style: F.n22.copyWith(color: p.ink),
                ),
              ),
              const SizedBox(height: S.x1),
              Text(
                dayStressWord(l, lv),
                style: F.hint.copyWith(
                  color: dayStressColor(lv),
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (usual != null)
                Text(
                  l?.dayStressUsual(usual == 0 ? '0' : hm(usual)) ??
                      'usual ${usual == 0 ? '0' : hm(usual)}',
                  style: F.hint.copyWith(color: p.ink3),
                ),
            ],
          ),
        );

    return Surface(
      pad: const EdgeInsets.all(S.x4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l?.dayStressTotalsTitle ?? 'Time in each level today',
            style: F.body.copyWith(color: p.ink, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 2),
          Text(
            u == null
                ? (l?.dayStressTotalsSub ?? "While awake. Sleep isn't counted.")
                : (l?.dayStressTotalsSubUsual ??
                    'While awake, against your usual by this time of day.'),
            style: F.hint.copyWith(color: p.ink3),
          ),
          const SizedBox(height: S.x3),
          bar(t, 10, 1),
          if (u != null) ...[
            const SizedBox(height: S.x1 + 2),
            bar(u, 5, .5),
          ],
          const SizedBox(height: S.x3),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              col(t.lowMin, u?.lowMin, DayStressLevel.low),
              const SizedBox(width: S.x2),
              col(t.mediumMin, u?.mediumMin, DayStressLevel.medium),
              const SizedBox(width: S.x2),
              col(t.highMin, u?.highMin, DayStressLevel.high),
            ],
          ),
          if (t.activeMin > 0) ...[
            const SizedBox(height: S.x3),
            Text(
              l?.dayStressActiveTotal(hm(t.activeMin)) ??
                  'Active, left out: ${hm(t.activeMin)}',
              style: F.hint.copyWith(color: p.ink2),
            ),
          ],
        ],
      ),
    );
  }
}
