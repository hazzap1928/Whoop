// STRESS, TODAY — the daytime 0–3 level on the Stress screen (snag H5c): the
// gauge, the through-the-day chart with sleep shaded, and the time in each
// level. The numbers come from [DayStressBook]; everything here only draws.
//
// EmmaFit's own colours, type and cards. The layout idea (gauge, day line,
// totals) is shared with other stress monitors; nothing else is.

import 'dart:math' as math;

import 'package:flutter/material.dart';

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

String _clock(int t) =>
    formatClockOf(DateTime.fromMillisecondsSinceEpoch(t * 1000));

String _level(double v) => displayFixed(v, 1);

// ═══════════════════ gauge ═══════════════════

/// The hero: where she is now on 0–3.
class DayStressGauge extends StatelessWidget {
  final DayStressView view;
  const DayStressGauge(this.view, {super.key});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    final now = view.now;
    final level = now.level;
    final fresh = now.kind == DayStressNowKind.reading;
    final lv = level == null ? null : dayStressLevelOf(level);
    final time = now.at == null ? '' : _clock(now.at!);

    final String word, sub;
    final Color wordColor;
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
                          F.n64.copyWith(color: fresh ? p.ink : p.ink3),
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
          ..color = colors[i].withValues(alpha: dim ? .45 : 1)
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
  const DayStressChart(this.view, {super.key});

  @override
  State<DayStressChart> createState() => _DayStressChartState();
}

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
            const SizedBox(height: 130)
          else
            Scrubber(
              value: sel == null ? null : (bins[sel].t - t0) / (t1 - t0),
              onChanged: (f) {
                final i = at(f);
                if (i != _sel) setState(() => _sel = i);
              },
              hold: true,
              onEnd: () => setState(() => _sel = null),
              label: title,
              describe: (f) => describe(bins[at(f)]),
              child: ExcludeSemantics(
                child: SizedBox(
                  height: 130,
                  width: double.infinity,
                  child: CustomPaint(
                    painter: _DayStressPainter(
                      bins: bins,
                      t0: t0,
                      t1: t1,
                      sel: sel,
                      grid: p.line,
                      active: p.ink3.withValues(alpha: .14),
                      guide: p.ink2,
                      dotFill: p.card,
                    ),
                  ),
                ),
              ),
            ),
          const SizedBox(height: S.x2),
          // Scaled down rather than wrapped, so three clock times still fit
          // one line at the largest text sizes.
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (final t in [t0, t0 + (t1 - t0) ~/ 2, t1])
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(_clock(t),
                        style: F.over.copyWith(color: p.ink3)),
                  ),
                ),
            ],
          ),
          const SizedBox(height: S.x3),
          Wrap(
            spacing: S.x4,
            runSpacing: S.x1,
            children: [
              _Key(C.sleep.withValues(alpha: .35), asleepWord),
              _Key(p.ink3.withValues(alpha: .35), activeWord),
            ],
          ),
        ],
      ),
    );
  }
}

class _Key extends StatelessWidget {
  final Color color;
  final String text;
  const _Key(this.color, this.text);

  @override
  Widget build(BuildContext c) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 14,
            height: 10,
            decoration: BoxDecoration(
              color: color,
              borderRadius: R.rSm,
            ),
          ),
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
  final List<DayStressBin> bins;
  final int t0, t1;
  final int? sel;
  final Color grid, active, guide, dotFill;
  _DayStressPainter({
    required this.bins,
    required this.t0,
    required this.t1,
    required this.grid,
    required this.active,
    required this.guide,
    required this.dotFill,
    this.sel,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const w = kDayStressBinSec;
    const top = 6.0;
    double x(num t) => (t - t0) / (t1 - t0) * size.width;
    double y(double v) => size.height - v / 3 * (size.height - top);

    // Sleep and active spells, as runs of adjacent blocks.
    void shade(bool Function(DayStressBin) test, Color color) {
      int? from, to;
      void flush() {
        if (from != null) {
          canvas.drawRect(
            Rect.fromLTRB(x(from!), 0, math.min(x(to! + w), size.width),
                size.height),
            Paint()..color = color,
          );
        }
        from = null;
      }

      for (final b in bins) {
        if (test(b)) {
          if (from != null && b.t - to! > w) flush();
          from ??= b.t;
          to = b.t;
        } else {
          flush();
        }
      }
      flush();
    }

    shade((b) => b.asleep, C.sleepBand);
    shade((b) => !b.scored, active);

    final g = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (final v in const [0.0, 1.0, 2.0, 3.0]) {
      canvas.drawLine(Offset(0, y(v)), Offset(size.width, y(v)), g);
    }

    // The line, each stretch in the colour of its level. A block is drawn at
    // its middle; a gap or an unscored block breaks the line.
    Offset pt(DayStressBin b) => Offset(x(b.t + w / 2), y(b.level!));
    for (var i = 0; i < bins.length; i++) {
      final b = bins[i];
      if (!b.scored) continue;
      final prev = i > 0 ? bins[i - 1] : null;
      final next = i + 1 < bins.length ? bins[i + 1] : null;
      final joinsPrev = prev != null && prev.scored && b.t - prev.t == w;
      final joinsNext = next != null && next.scored && next.t - b.t == w;
      if (joinsNext) {
        final mid = (b.level! + next.level!) / 2;
        canvas.drawLine(
          pt(b),
          pt(next),
          Paint()
            ..color = dayStressColor(dayStressLevelOf(mid))
            ..strokeWidth = 2.2
            ..strokeCap = StrokeCap.round,
        );
      } else if (!joinsPrev) {
        // A lone block still shows.
        canvas.drawCircle(pt(b), 1.6,
            Paint()..color = dayStressColor(dayStressLevelOf(b.level!)));
      }
    }

    final s = sel;
    if (s != null) {
      final b = bins[s];
      final sx = x(b.t + w / 2);
      canvas.drawLine(
        Offset(sx, 0),
        Offset(sx, size.height),
        Paint()
          ..color = guide.withValues(alpha: .6)
          ..strokeWidth = 1,
      );
      final v = b.level;
      if (v != null) {
        canvas.drawCircle(Offset(sx, y(v)), 5, Paint()..color = dotFill);
        canvas.drawCircle(
          Offset(sx, y(v)),
          5,
          Paint()
            ..color = dayStressColor(dayStressLevelOf(v))
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.5,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DayStressPainter o) =>
      o.bins != bins || o.sel != sel || o.t1 != t1;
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
