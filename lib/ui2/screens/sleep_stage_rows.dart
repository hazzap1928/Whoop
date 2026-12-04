// The four sleep-stage rows on the Sleep tab (snag H3).
//
// Visual only: every figure is handed in by the screen. Two states:
//
//   * durations: each bar is filled to the stage's share of the night, with
//     her usual range (middle half of her own recent nights) as a shaded band
//     once there is enough history;
//   * timeline: tap a stage and every bar becomes the night from start to end,
//     with each row's own stage marked where it happened: the tapped stage in
//     its colour, the others grey. Tap it again to go back.

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../skeleton/guide_plot.dart' show GuideDecoration, GuidePlot;
import '../ui2.dart';
import 'home_screen.dart' show hm;

/// One stage's row: its minutes and, when there is enough history, the middle
/// half of her own nights for that stage, in minutes.
class StageRowData {
  final SleepStage stage;
  final String name;
  final double minutes;
  final Color color;
  final ({double lo, double hi})? usual;
  const StageRowData(this.stage, this.name, this.minutes, this.color,
      {this.usual});
}

/// Whole-number shares of [xs] that add up to exactly 100 (largest remainder),
/// so four rows never read 101% or 99% between them.
List<int> stagePercents(List<double> xs) {
  final total = xs.fold<double>(0, (a, b) => a + math.max(0, b));
  if (total <= 0) return [for (final _ in xs) 0];
  final raw = [for (final x in xs) math.max(0, x) / total * 100];
  final out = [for (final r in raw) r.floor()];
  var left = 100 - out.fold<int>(0, (a, b) => a + b);
  final order = [for (var i = 0; i < xs.length; i++) i]
    ..sort((a, b) => (raw[b] - out[b]).compareTo(raw[a] - out[a]));
  for (final i in order) {
    if (left <= 0) break;
    out[i]++;
    left--;
  }
  return out;
}

class SleepStageRows extends StatelessWidget {
  final List<StageRowData> rows;

  /// The night's stage samples, evenly spaced from start to end, null where
  /// the band was not recording. Empty: no timeline, and the rows do not tap.
  final List<SleepStage?> timeline;

  /// The tapped stage, or null for the durations view.
  final SleepStage? selected;
  final ValueChanged<SleepStage?> onSelect;

  const SleepStageRows({
    super.key,
    required this.rows,
    this.timeline = const [],
    this.selected,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    final total = rows.fold<double>(0, (a, r) => a + r.minutes);
    final pcts = stagePercents([for (final r in rows) r.minutes]);
    final showUsual =
        selected == null && rows.any((r) => r.usual != null) && total > 0;
    final canTap = timeline.isNotEmpty;

    // A Wrap, not a Row: at large text sizes the total drops under the key
    // rather than running off the card.
    final header = Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: S.x3,
      runSpacing: S.x1,
      children: [
        if (showUsual)
          Row(mainAxisSize: MainAxisSize.min, children: [
            ExcludeSemantics(
              child: SizedBox(
                width: 16,
                height: 10,
                child: CustomPaint(painter: _BandSwatch(p)),
              ),
            ),
            const SizedBox(width: S.x2),
            Flexible(
              child: Text(l?.sleepStagesUsualRange ?? 'Your usual range',
                  style: F.cap.copyWith(color: p.ink3)),
            ),
          ])
        else
          const SizedBox.shrink(),
        Text.rich(
          TextSpan(children: [
            TextSpan(
                text: '${l?.sleepStagesDuration ?? 'Duration'}  ',
                style: F.cap.copyWith(color: p.ink3)),
            TextSpan(
                text: hm(total),
                style:
                    F.n17.copyWith(color: p.ink, fontWeight: FontWeight.w700)),
          ]),
        ),
      ],
    );

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      header,
      const SizedBox(height: S.x2),
      for (var i = 0; i < rows.length; i++)
        _row(c, p, l, rows[i], pcts[i], total, canTap, showUsual),
    ]);
  }

  Widget _row(BuildContext c, P p, AppLocalizations? l, StageRowData r,
      int pct, double total, bool canTap, bool showUsual) {
    final on = selected == r.stage;
    final timelineMode = selected != null && canTap;
    final duration = hm(r.minutes);
    final selector = ExcludeSemantics(
      child: AnimatedContainer(
        duration: motion(c, Motion.fast),
        width: 22,
        height: 22,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: on ? r.color : p.ink3, width: 1.5),
        ),
        alignment: Alignment.center,
        child: on
            ? Container(
                width: 12,
                height: 12,
                decoration:
                    BoxDecoration(color: r.color, shape: BoxShape.circle))
            : null,
      ),
    );
    final bar = SizedBox(
      height: 10,
      child: AnimatedSwitcher(
        duration: motion(c, Motion.base),
        child: CustomPaint(
          key: ValueKey(timelineMode ? 'tl-$selected' : 'dur'),
          size: Size.infinite,
          painter: timelineMode
              ? _TimelineBar(timeline, r.stage, on ? r.color : _grey(p), p)
              : _DurationBar(
                  share: total <= 0 ? 0 : r.minutes / total,
                  color: r.color,
                  usual: showUsual && r.usual != null && total > 0
                      ? (r.usual!.lo / total, r.usual!.hi / total)
                      : null,
                  p: p,
                ),
        ),
      ),
    );
    final body = Padding(
      padding: const EdgeInsets.symmetric(vertical: S.x2),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        // The name takes what is left and wraps; the figure sits hard
        // against the right edge and shrinks rather than overflow at very
        // large text, never wider than 45% of the row.
        LayoutBuilder(
          builder: (c, box) => Row(children: [
            if (canTap) ...[selector, const SizedBox(width: S.x2 + 2)],
            Expanded(
              child: Text.rich(TextSpan(children: [
                TextSpan(
                    text: r.name,
                    style: F.copy.copyWith(
                        color: p.ink,
                        fontWeight: on ? FontWeight.w700 : FontWeight.w500)),
                TextSpan(
                    text: '  $pct%', style: F.cap.copyWith(color: p.ink3)),
              ])),
            ),
            const SizedBox(width: S.x2),
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: box.maxWidth * .45),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Text(duration,
                    maxLines: 1,
                    softWrap: false,
                    style: F.n14.copyWith(color: p.ink)),
              ),
            ),
          ]),
        ),
        const SizedBox(height: S.x2 - 2),
        ExcludeSemantics(child: bar),
      ]),
    );
    final label = l?.sleepStagesRowLabel(r.name, '$pct%', duration) ??
        '${r.name}, $pct% of the night, $duration';
    if (!canTap) {
      return Semantics(label: label, excludeSemantics: true, child: body);
    }
    void tap() => onSelect(on ? null : r.stage);
    // The row speaks as one node with its own tap, so the screen reader hears
    // "Light, 41% of the night, 3h 43m, selected" rather than three fragments.
    return Semantics(
      button: true,
      selected: on,
      label: label,
      hint: on
          ? (l?.sleepStagesHintBack ?? 'Shows the durations again')
          : (l?.sleepStagesHintShow ?? 'Shows when it happened in the night'),
      onTap: tap,
      excludeSemantics: true,
      child: Pressable(onTap: tap, child: body),
    );
  }

  static Color _grey(P p) => p.ink3.withValues(alpha: .55);
}

/// The shaded band's colour: a wash of the page ink, so it reads over both the
/// empty track and a stage's colour.
Color _bandFill(P p) => p.ink.withValues(alpha: p.dark ? .22 : .16);
Color _bandEdge(P p) => p.ink2;

class _BandSwatch extends CustomPainter implements GuideDecoration {
  final P p;
  _BandSwatch(this.p);
  @override
  void paint(Canvas cv, Size s) {
    final r = RRect.fromRectAndRadius(Offset.zero & s, const Radius.circular(2));
    cv.drawRRect(r, Paint()..color = p.track);
    cv.drawRRect(r, Paint()..color = _bandFill(p));
    final edge = Paint()
      ..color = _bandEdge(p)
      ..strokeWidth = 1.5;
    cv.drawLine(Offset(.75, 0), Offset(.75, s.height), edge);
    cv.drawLine(Offset(s.width - .75, 0), Offset(s.width - .75, s.height), edge);
  }

  @override
  bool shouldRepaint(covariant _BandSwatch o) => o.p.dark != p.dark;
}

/// Filled to [share] of the width, with the usual range (fractions of the same
/// width) laid over it.
class _DurationBar extends CustomPainter implements GuidePlot {
  @override
  Color get guideLineColor => color;
  final double share;
  final Color color;
  final (double, double)? usual;
  final P p;
  _DurationBar(
      {required this.share, required this.color, this.usual, required this.p});

  @override
  void paint(Canvas cv, Size s) {
    if (s.width <= 0) return;
    final rad = Radius.circular(s.height / 2);
    final whole = RRect.fromRectAndRadius(Offset.zero & s, rad);
    cv.save();
    cv.clipRRect(whole);
    cv.drawRect(Offset.zero & s, Paint()..color = p.track);
    final w = s.width * share.clamp(0.0, 1.0);
    if (w > 0) {
      cv.drawRRect(
          RRect.fromRectAndRadius(
              Rect.fromLTWH(0, 0, math.max(w, s.height), s.height), rad),
          Paint()..color = color);
    }
    cv.restore();
    if (usual case (final lo, final hi)) {
      final x0 = s.width * lo.clamp(0.0, 1.0);
      final x1 = math.max(s.width * hi.clamp(0.0, 1.0), x0 + 3);
      cv.drawRect(Rect.fromLTRB(x0, -2, x1, s.height + 2),
          Paint()..color = _bandFill(p));
      final edge = Paint()
        ..color = _bandEdge(p)
        ..strokeWidth = 1.5;
      cv.drawLine(Offset(x0, -2), Offset(x0, s.height + 2), edge);
      cv.drawLine(Offset(x1, -2), Offset(x1, s.height + 2), edge);
    }
  }

  @override
  bool shouldRepaint(covariant _DurationBar o) =>
      o.share != share ||
      o.color != color ||
      o.usual != usual ||
      o.p.dark != p.dark;
}

/// The night from start to end: an empty track where the band was recording,
/// nothing where it was not, and a block wherever this row's [stage] was.
class _TimelineBar extends CustomPainter implements GuidePlot {
  @override
  Color get guideLineColor => color;
  final List<SleepStage?> samples;
  final SleepStage stage;
  final Color color;
  final P p;
  _TimelineBar(this.samples, this.stage, this.color, this.p);

  @override
  void paint(Canvas cv, Size s) {
    final n = samples.length;
    if (n == 0 || s.width <= 0) return;
    final rad = const Radius.circular(2);
    void runs(bool Function(SleepStage?) hit, Paint paint, double minW) {
      var i = 0;
      while (i < n) {
        if (!hit(samples[i])) {
          i++;
          continue;
        }
        var j = i;
        while (j + 1 < n && hit(samples[j + 1])) {
          j++;
        }
        final x0 = s.width * i / n, x1 = s.width * (j + 1) / n;
        cv.drawRRect(
            RRect.fromRectAndRadius(
                Rect.fromLTWH(x0, 0, math.max(x1 - x0, minW), s.height), rad),
            paint);
        i = j + 1;
      }
    }

    runs((x) => x != null, Paint()..color = p.track, 0);
    runs((x) => x == stage, Paint()..color = color, 2);
  }

  @override
  bool shouldRepaint(covariant _TimelineBar o) =>
      o.samples != samples ||
      o.stage != stage ||
      o.color != color ||
      o.p.dark != p.dark;
}
