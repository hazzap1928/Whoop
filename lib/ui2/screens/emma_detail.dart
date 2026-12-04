// EmmaFit Sleep (06-Sleep) and Recovery (07-RecoveryDetail) building blocks.
//
// Visual only: every number these draw is handed in by the screen, which
// reads it from the stored day bundles, series and rollups. Nothing here
// computes a metric, and an absent value is never drawn as a number.

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../l10n/app_localizations.dart';
import '../skeleton/guide_plot.dart' show GuideDecoration;
import '../ui2.dart';
import 'home_screen.dart' show monthShortName, weekdayShortName;
import 'metric_detail.dart' show chooseDay;

/// Copy these two screens add that has no catalogue entry yet. UK English,
/// like [TodayCopy]; kept in one place so it can move into the ARB files.
class SleepCopy {
  SleepCopy._();
  static const ofYourNeed = 'of your need';
  static const ofDefault = 'of an 8h default';
  static const asleep = 'Asleep';
  static const yourNeed = 'Your need';
  static const target = 'Target';
  static const defaultUntilLearned = 'default until your need is learned';
  static const throughTheNight = 'Through the night';
  static const stagesThroughTheNight = 'Sleep stages through the night';
  static const dragHypnogram =
      'Drag along the chart to see your stage at any moment';
  static const quality = 'Sleep quality';
  static const efficiency = 'Efficiency';
  static const asleepInBed = 'asleep while in bed';
  static const asleepWatched = 'asleep of the time we watched';
  static const wakeUps = 'Wake-ups';
  static const longest = 'Longest stretch';
  static const unbroken = 'unbroken sleep';
  static const consistency = 'Consistency';
  static const bodyClock = 'Body clock regularity';
  static const tonight = 'Tonight';
  static const recommendedBedtime = 'recommended bedtime';
  static const bandAlarm = 'Band alarm';
  /// Follows "Band alarm " mid-sentence, so lower case. The standalone
  /// "Not set" label (Today's Alarm chip) is `alarmStateNotSet`.
  static const alarmNotSetInline = 'not set';
  static const alarmNotSet = 'Tap to choose a wake-up time';
  static const buzzes = 'buzzes on your wrist';
  static const lastNights = 'Last 7 nights';
  static const legendNeed = 'Your need';
  static const legendUsual = 'Your usual';
  static const dragNight = 'Drag to read a night';
  static const noSleep = 'No sleep recorded';
  static const previousNight = 'Previous night';
  static const nextNight = 'Next night';
  static const lastNight = 'Last night';
  static const more = 'More about this night';

  /// Under the wake-up count: the time awake in all, or what counts as one.
  static String wakeUpsHint(String? awake) =>
      awake == null ? 'of 5 min or longer' : '$awake awake in total';
  static String inBed(String h) => '$h in bed';
  static String asleepReadout(String h) => '$h asleep';
  static String avg(String h) => 'Avg $h';
  static String pctOfNeed(int pct) => '$pct% of need';
  static String smartFrom(String t) => 'smart wake from $t';

  /// The friendly first-week line. [name] is left out when unknown.
  static String learning(String? name) => name == null || name.isEmpty
      ? 'Still learning your normal'
      : 'Still learning your normal, $name';
  static String nightsSoFar(int have, int need) =>
      '$have of $need nights so far. A few more nights needed.';
  static String daysSoFar(int have, int need) =>
      '$have of $need days so far. A few more days needed.';
}

/// A card on these screens: surface, radius 20, the mock-ups' 16 × 18 inset,
/// an optional title with a right-hand readout, then [child].
class EmmaCard extends StatelessWidget {
  final String? title;

  /// What a screen reader calls the card, when [title] alone would collide
  /// with a chart of the same name further down.
  final String? semanticTitle;

  /// Right of the title: a readout, a toggle or a caption.
  final Widget? trailing;
  final Widget child;
  final double gap;
  final Gradient? gradient;
  final BorderRadius radius;
  const EmmaCard({
    super.key,
    this.title,
    this.semanticTitle,
    this.trailing,
    required this.child,
    this.gap = S.x3,
    this.gradient,
    this.radius = R.rLg,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return GuideBox(
      card: true,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(S.x4 + 2, S.x4, S.x4 + 2, S.x4),
        decoration: BoxDecoration(
            color: gradient == null ? p.card : null,
            gradient: gradient,
            borderRadius: radius),
        foregroundDecoration: p.cardEdge(radius),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (title != null) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: Semantics(
                    header: true,
                    label: semanticTitle,
                    excludeSemantics: semanticTitle != null,
                    child: Text(title!, style: F.section.copyWith(color: p.ink)),
                  ),
                ),
                if (trailing != null) ...[
                  const SizedBox(width: S.x2),
                  Flexible(child: trailing!),
                ],
              ],
            ),
            SizedBox(height: gap),
          ],
          child,
        ]),
      ),
    );
  }
}

/// A right-aligned readout beside a card title: muted at rest, full ink
/// while a finger is on the chart.
class ChartReadout extends StatelessWidget {
  final String text;
  final bool active;
  const ChartReadout(this.text, {super.key, this.active = false});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    // At rest this speaks the summary; while a finger is on the chart the
    // slider speaks the reading, so this is its print form only.
    return ExcludeSemantics(excluding: active, child: Text(text,
        textAlign: TextAlign.right,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: F.cap.copyWith(color: active ? p.ink : p.ink2)));
  }
}

/// The 160 pt hero ring: [frac] of a lap in [color] on the track, with the
/// big number and a caption inside. A null [frac] draws the track alone and
/// [value] is then the words for the absence.
class HeroRing extends StatelessWidget {
  final double? frac;
  final Color color;
  final String value;
  final String? suffix;
  final String caption;
  final bool muted;
  const HeroRing({
    super.key,
    required this.frac,
    required this.color,
    required this.value,
    this.suffix,
    required this.caption,
    this.muted = false,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final ink = muted ? p.ink3 : color;
    final number = frac != null;
    return Semantics(
      label: '$value${suffix ?? ''} $caption',
      excludeSemantics: true,
      child: SizedBox(
        width: S.heroRing,
        height: S.heroRing,
        child: Stack(alignment: Alignment.center, children: [
          CustomPaint(
            size: const Size.square(S.heroRing),
            painter: Ring(frac ?? 0, ink, p.track,
                stroke: S.heroRingStroke, solid: true, t: animate(c, 1)),
          ),
          Padding(
            padding: const EdgeInsets.all(S.heroRingStroke + S.x3),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text(value,
                        style: number
                            ? F.n44.copyWith(color: ink)
                            : F.head.copyWith(color: p.ink2)),
                    if (number && suffix != null)
                      Text(suffix!, style: F.n22.copyWith(color: ink)),
                  ],
                ),
                const SizedBox(height: S.x1),
                Text(caption, style: F.cap.copyWith(color: p.ink2)),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}

/// One figure on a card: a 12 label, a Space Grotesk value and a hint.
class EmmaTile extends StatelessWidget {
  final String label, value;
  final String? suffix, hint;
  final VoidCallback? onTap;

  /// On the hero the tile is the card colour; inside a card it is raised.
  final bool raised;
  const EmmaTile(this.label, this.value,
      {super.key, this.suffix, this.hint, this.onTap, this.raised = true});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Pressable(
      onTap: onTap,
      semanticLabel:
          '$label $value${suffix ?? ''}${hint == null ? '' : ', $hint'}',
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(S.x3),
        decoration: BoxDecoration(
            color: raised ? p.card2 : p.card,
            borderRadius: raised ? R.rTile : R.rTileHero),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: F.hint.copyWith(color: p.ink2)),
          const SizedBox(height: S.x1),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(value, style: F.n22.copyWith(color: p.ink)),
                if (suffix != null)
                  Text(suffix!, style: F.n14.copyWith(color: p.ink2)),
              ],
            ),
          ),
          if (hint != null)
            Text(hint!, style: F.hint.copyWith(color: p.ink3)),
        ]),
      ),
    );
  }
}

/// Tiles two across with 10 pt gaps; one across at large text.
class EmmaTileGrid extends StatelessWidget {
  final List<Widget> children;
  const EmmaTileGrid(this.children, {super.key});

  @override
  Widget build(BuildContext c) {
    const gap = S.x2 + 2;
    if (bigText(c)) {
      return Column(children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) const SizedBox(height: gap),
          children[i],
        ],
      ]);
    }
    return Column(children: [
      for (var i = 0; i < children.length; i += 2) ...[
        if (i > 0) const SizedBox(height: gap),
        IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(child: children[i]),
            const SizedBox(width: gap),
            Expanded(
                child: i + 1 < children.length
                    ? children[i + 1]
                    : const SizedBox.shrink()),
          ]),
        ),
      ],
    ]);
  }
}

/// The first-week state: "Still learning your normal, Emma" and how far
/// along. Drawn where a chart, a usual range or a comparison will go.
class LearningNote extends StatelessWidget {
  final String title;
  final String detail;

  /// Nights or days so far and how many the view needs; the bar is hidden
  /// when [need] is null.
  final int have;
  final int? need;
  final Color color;

  /// Inside a card the note is a plain row; on its own it is a raised panel.
  final bool inset;
  const LearningNote({
    super.key,
    required this.title,
    required this.detail,
    this.have = 0,
    this.need,
    this.color = C.sleep,
    this.inset = true,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final n = need;
    final body = Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Container(
        width: S.x8,
        height: S.x8,
        decoration: BoxDecoration(color: p.wash(color), shape: BoxShape.circle),
        child: Icon(LucideIcons.sprout, size: 16, color: p.on(color)),
      ),
      const SizedBox(width: S.x3),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title,
              style: F.body.copyWith(color: p.ink, fontWeight: FontWeight.w700)),
          const SizedBox(height: 2),
          Text(detail, style: F.cap.copyWith(color: p.ink2, height: 1.45)),
          if (n != null && n > 0) ...[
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
                      widthFactor: (have / n).clamp(0.0, 1.0),
                      child: ColoredBox(color: color),
                    ),
                  ),
                ]),
              ),
            ),
          ],
        ]),
      ),
    ]);
    return Semantics(
      container: true,
      label: '$title. $detail',
      excludeSemantics: true,
      child: inset
          ? Container(
              padding: const EdgeInsets.all(S.x3),
              decoration: BoxDecoration(color: p.card2, borderRadius: R.rTile),
              child: body,
            )
          : body,
    );
  }
}

/// A 44 pt round arrow on the card colour. Null [onTap] greys it out.
class RoundArrow extends StatelessWidget {
  final bool forward;
  final String label;
  final VoidCallback? onTap;
  const RoundArrow(
      {super.key, required this.forward, required this.label, this.onTap});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Pressable(
      onTap: onTap,
      semanticLabel: label,
      child: Container(
        width: S.tap,
        height: S.tap,
        decoration: BoxDecoration(color: p.card, shape: BoxShape.circle),
        foregroundDecoration: p.cardEdgeCircle,
        child: Icon(
            forward ? LucideIcons.chevronRight : LucideIcons.chevronLeft,
            size: 20,
            color: onTap == null ? C.arrowDisabled : p.ink),
      ),
    );
  }
}

/// "Wed 2 → Thu 3 Dec": the evening before [day] to the morning of [day].
/// The month is said once when both ends share it.
String nightSpan(String? day, [AppLocalizations? l]) {
  final d = day == null ? null : DateTime.tryParse(day);
  if (d == null) return '';
  final e = DateTime(d.year, d.month, d.day - 1);
  String wd(DateTime x) => weekdayShortName(x.weekday, l);
  final m = monthShortName(d.month, l);
  return e.month == d.month
      ? '${wd(e)} ${e.day} → ${wd(d)} ${d.day} $m'
      : '${wd(e)} ${e.day} ${monthShortName(e.month, l)} → ${wd(d)} ${d.day} $m';
}

/// "Thu 3 Dec" for a 'YYYY-MM-DD' label.
String shortDay(String? day, [AppLocalizations? l]) {
  final d = day == null ? null : DateTime.tryParse(day);
  if (d == null) return '';
  return '${weekdayShortName(d.weekday, l)} ${d.day} ${monthShortName(d.month, l)}';
}

/// The Sleep header (06-Sleep): previous / title and the night / next. Like
/// [DayNav] it walks [days] (newest first, only nights that derived), the
/// forward arrow is off on the newest, and tapping the title opens the
/// calendar.
class NightStepperHeader extends StatelessWidget {
  final String title, sub;

  /// The night shown, as a 'YYYY-MM-DD' label.
  final String? day;
  final List<String> days;
  final ValueChanged<String> onDay;

  /// False while a step is loading: the arrows wait for it.
  final bool enabled;
  const NightStepperHeader({
    super.key,
    required this.title,
    required this.sub,
    required this.day,
    required this.days,
    required this.onDay,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final i = days.indexOf(day ?? '');
    // days is newest first: the OLDER night is further down the list.
    final older = days.isEmpty
        ? null
        : (i < 0 ? days.first : (i + 1 < days.length ? days[i + 1] : null));
    final newer = i > 0 ? days[i - 1] : null;
    final middle = Column(mainAxisSize: MainAxisSize.min, children: [
      Semantics(
        header: true,
        child: Text(title,
            textAlign: TextAlign.center,
            style: F.t2.copyWith(color: p.ink)),
      ),
      if (sub.isNotEmpty) ...[
        const SizedBox(height: 2),
        Text(sub,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: F.cap.copyWith(color: p.ink2)),
      ],
    ]);
    return GuideBox(
      child: Row(children: [
        RoundArrow(
            forward: false,
            label: SleepCopy.previousNight,
            onTap: older == null || !enabled ? null : () => onDay(older)),
        const SizedBox(width: S.x2),
        Expanded(
          child: days.length < 2
              ? middle
              : Pressable(
                  onTap: () async {
                    final picked = await chooseDay(c, days, day);
                    if (picked != null && picked != day) onDay(picked);
                  },
                  semanticLabel: '$title, $sub',
                  child: middle),
        ),
        const SizedBox(width: S.x2),
        RoundArrow(
            forward: true,
            label: SleepCopy.nextNight,
            onTap: newer == null || !enabled ? null : () => onDay(newer)),
      ]),
    );
  }
}

/// One stage under the hypnogram: dot, name, a bar as long as its share of
/// the biggest stage, and its figure (a range, or a single figure for Awake).
class StageTotalRow extends StatelessWidget {
  final String name, value;
  final Color color;
  final double share;
  const StageTotalRow(this.name, this.value, this.color, this.share,
      {super.key});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final dot = Container(
        width: 10,
        height: 10,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle));
    final bar = ClipRRect(
      borderRadius: R.rPill,
      child: SizedBox(
        height: S.x2,
        child: Stack(children: [
          Positioned.fill(child: ColoredBox(color: p.track)),
          Positioned.fill(
            child: FractionallySizedBox(
                alignment: Alignment.centerLeft,
                widthFactor: share.clamp(0.0, 1.0),
                child: ColoredBox(color: color)),
          ),
        ]),
      ),
    );
    final valueText = FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerRight,
      child: Text(value,
          maxLines: 1,
          softWrap: false,
          textAlign: TextAlign.right,
          style: F.n14.copyWith(color: p.ink)),
    );
    return Semantics(
      label: '$name $value',
      excludeSemantics: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 36),
        child: bigText(c)
            ? Padding(
                padding: const EdgeInsets.symmetric(vertical: S.x1),
                child: Row(children: [
                  dot,
                  const SizedBox(width: S.x2),
                  Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(name, style: F.copy.copyWith(color: p.ink)),
                          valueText,
                        ]),
                  ),
                ]),
              )
            : Row(children: [
                dot,
                const SizedBox(width: S.x2),
                SizedBox(
                    width: 58,
                    child: Text(name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: F.copy.copyWith(color: p.ink))),
                const SizedBox(width: S.x2),
                Expanded(child: bar),
                const SizedBox(width: S.x2),
                SizedBox(width: S.stageValueCol, child: valueText),
              ]),
      ),
    );
  }
}

/// A small coloured dot and a line of text: legends and status lines.
class DotLine extends StatelessWidget {
  final Color color;
  final String text;
  final Color? ink;
  const DotLine(this.color, this.text, {super.key, this.ink});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: const EdgeInsets.only(top: 5),
        child: Container(
            width: S.x2,
            height: S.x2,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
      ),
      const SizedBox(width: S.x2),
      Expanded(
          child: Text(text, style: F.cap.copyWith(color: ink ?? p.ink2))),
    ]);
  }
}

/// The 7 / 30 days switch (07-RecoveryDetail). Only the [options] that have
/// enough history are offered; with one option it is a plain caption.
class RangeToggle extends StatelessWidget {
  final List<int> options;
  final int selected;
  final ValueChanged<int> onSelect;
  final Color color;
  final Color onColor;
  const RangeToggle({
    super.key,
    required this.options,
    required this.selected,
    required this.onSelect,
    this.color = C.recovery,
    this.onColor = C.onRecovery,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(color: p.card2, borderRadius: R.rPill),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        for (final o in options)
          Semantics(
            selected: o == selected,
            button: true,
            child: Pressable(
              onTap: () => onSelect(o),
              semanticLabel: '$o days',
              child: Container(
                constraints: const BoxConstraints(minWidth: 56, minHeight: 36),
                padding: const EdgeInsets.symmetric(horizontal: S.x3),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                    color: o == selected ? color : null,
                    borderRadius: R.rPill),
                child: Text('$o days',
                    style: F.cap.copyWith(
                        fontWeight: FontWeight.w700,
                        color: o == selected ? onColor : p.ink2)),
              ),
            ),
          ),
      ]),
    );
  }
}

/// A row of bars drawn as boxes, with an optional shaded band and a dashed
/// reference line, on a 0…[max] scale. A null value is a missing day: no bar.
/// The caller wraps it in a [Scrubber] for drag-to-read.
class BarRow extends StatelessWidget {
  final List<double?> values;
  final double max;
  final double height;
  final Color Function(int i, double v) colorOf;

  /// The bar under the finger, or null; every other bar is dimmed.
  final int? selected;

  /// The bar drawn at full strength at rest (the newest one).
  final int? emphasis;
  final (double, double)? band;
  final Color bandFill, bandEdge;
  final double? line;
  final double gap;
  final BorderRadius barRadius;
  const BarRow({
    super.key,
    required this.values,
    required this.max,
    required this.height,
    required this.colorOf,
    this.selected,
    this.emphasis,
    this.band,
    this.bandFill = C.sleepBand,
    this.bandEdge = C.sleepBandEdge,
    this.line,
    this.gap = S.x3,
    this.barRadius = R.rBarTop,
  });

  double _y(double v) => height - (v / max).clamp(0.0, 1.0) * height;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final b = band;
    return ExcludeSemantics(
      child: SizedBox(
        height: height,
        child: Stack(children: [
          if (b != null)
            Positioned(
              left: 0,
              right: 0,
              top: _y(b.$2),
              height: (_y(b.$1) - _y(b.$2)).clamp(1.0, height),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: bandFill,
                  border: Border.symmetric(
                      horizontal: BorderSide(color: bandEdge)),
                ),
              ),
            ),
          Positioned.fill(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: gap > S.x2 ? S.x1 : 0),
              child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                for (var i = 0; i < values.length; i++) ...[
                  if (i > 0) SizedBox(width: gap),
                  Expanded(
                    child: values[i] == null
                        ? const SizedBox.shrink()
                        : Opacity(
                            opacity: selected == null
                                ? (emphasis == null || emphasis == i ? 1 : .75)
                                : (selected == i ? 1 : .35),
                            child: Container(
                              height: (height - _y(values[i]!)).clamp(2.0, height),
                              decoration: BoxDecoration(
                                  color: colorOf(i, values[i]!),
                                  borderRadius: barRadius),
                            ),
                          ),
                  ),
                ],
              ]),
            ),
          ),
          if (line != null)
            Positioned(
              left: 0,
              right: 0,
              top: _y(line!),
              child: CustomPaint(
                  size: const Size(double.infinity, 2),
                  painter: _Dashed(p.ink3)),
            ),
        ]),
      ),
    );
  }
}

/// No data: guides leave it as it is.
class _Dashed extends CustomPainter implements GuideDecoration {
  final Color color;
  _Dashed(this.color);

  @override
  void paint(Canvas cv, Size s) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.5;
    for (var x = 0.0; x < s.width; x += 7) {
      cv.drawLine(Offset(x, 0), Offset((x + 4).clamp(0, s.width), 0), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _Dashed o) => o.color != color;
}

/// The dashed-line swatch for a legend.
class DashSwatch extends StatelessWidget {
  const DashSwatch({super.key});

  @override
  Widget build(BuildContext c) => SizedBox(
      width: 14,
      height: 2,
      child: CustomPaint(painter: _Dashed(P.of(c).ink3)));
}

/// One input on Recovery's "What drove it" (07-RecoveryDetail): name and
/// last night's value, a strip with her usual range shaded and a dot for last
/// night, "Your usual: …", and which side of it, with the points it moved.
/// Without a usual range yet the strip is left out rather than guessed.
class RecoveryDriverRow extends StatelessWidget {
  final String name, value;
  final String? unit;

  /// Her usual range and the strip's own scale; null while still learning.
  final ({double lo, double hi, double min, double max, double at})? strip;
  final String usual;
  final String effect;
  final Color effectColor, dotColor;
  final bool first;
  const RecoveryDriverRow({
    super.key,
    required this.name,
    required this.value,
    this.unit,
    this.strip,
    required this.usual,
    required this.effect,
    required this.effectColor,
    required this.dotColor,
    this.first = false,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final s = strip;
    double f(double v) =>
        s == null || s.max <= s.min ? .5 : ((v - s.min) / (s.max - s.min)).clamp(0.0, 1.0);
    return Semantics(
      container: true,
      label: '$name ${unit == null ? value : '$value $unit'}. $usual'
          '${effect.isEmpty ? '' : '. $effect'}',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: S.x3),
        decoration: BoxDecoration(
            border: first
                ? null
                : Border(top: BorderSide(color: p.line))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
            Expanded(
              child: Text(name,
                  style: F.body.copyWith(
                      color: p.ink, fontWeight: FontWeight.w700)),
            ),
            const SizedBox(width: S.x2),
            Text(value,
                style: unit == null && double.tryParse(value) == null
                    ? F.body.copyWith(color: p.ink, fontWeight: FontWeight.w700)
                    : F.n20.copyWith(color: p.ink)),
            if (unit != null)
              Text(' $unit', style: F.hint.copyWith(color: p.ink2)),
          ]),
          if (s != null) ...[
            const SizedBox(height: S.x2),
            SizedBox(
              height: S.strip,
              child: LayoutBuilder(builder: (c, box) {
                final w = box.maxWidth;
                final lo = f(s.lo) * w, hi = f(s.hi) * w;
                return Stack(clipBehavior: Clip.none, children: [
                  Positioned(
                    left: 0,
                    right: 0,
                    top: 5,
                    height: 4,
                    child: DecoratedBox(
                        decoration: BoxDecoration(
                            color: p.track, borderRadius: R.rPill)),
                  ),
                  Positioned(
                    left: lo,
                    width: (hi - lo).clamp(4.0, w),
                    top: 3,
                    height: S.x2,
                    child: const DecoratedBox(
                        decoration: BoxDecoration(
                            color: C.recoveryUsual, borderRadius: R.rPill)),
                  ),
                  Positioned(
                    left: (f(s.at) * w - S.strip / 2).clamp(0.0, w - S.strip),
                    top: 0,
                    width: S.strip,
                    height: S.strip,
                    child: Container(
                      decoration: BoxDecoration(
                        color: dotColor,
                        shape: BoxShape.circle,
                        border: Border.all(color: p.card, width: 2),
                      ),
                    ),
                  ),
                ]);
              }),
            ),
          ],
          const SizedBox(height: S.x2),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: S.x2,
            runSpacing: 2,
            children: [
              Text(usual, style: F.hint.copyWith(color: p.ink3)),
              if (effect.isNotEmpty)
                Text(effect,
                    style: F.hint.copyWith(
                        color: effectColor, fontWeight: FontWeight.w700)),
            ],
          ),
        ]),
      ),
    );
  }
}

/// A door card: an icon in a raised circle, a title over a line, and a
/// chevron (07-RecoveryDetail's "Last night's sleep").
class LinkCard extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String title, sub;
  final VoidCallback? onTap;
  const LinkCard({
    super.key,
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.sub,
    this.onTap,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Pressable(
      onTap: onTap,
      semanticLabel: '$title. $sub',
      child: GuideBox(
        card: true,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: S.x4 + 2, vertical: S.x3 + 2),
          decoration: BoxDecoration(color: p.card, borderRadius: R.rLg),
          foregroundDecoration: p.cardEdge(),
          child: Row(children: [
            Container(
              width: S.x10,
              height: S.x10,
              decoration: BoxDecoration(color: p.card2, shape: BoxShape.circle),
              child: Icon(icon, size: 20, color: iconColor),
            ),
            const SizedBox(width: S.x3),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title,
                    style: F.body.copyWith(
                        color: p.ink, fontWeight: FontWeight.w700)),
                Text(sub, style: F.hint.copyWith(color: p.ink2)),
              ]),
            ),
            Icon(LucideIcons.chevronRight, size: 18, color: p.ink2),
          ]),
        ),
      ),
    );
  }
}

/// The recovery band as a pill: a dot and the band's name on its wash.
class BandPill extends StatelessWidget {
  final String label;
  final Color color;
  const BandPill(this.label, this.color, {super.key});

  @override
  Widget build(BuildContext c) => Container(
        padding: const EdgeInsets.symmetric(horizontal: S.x3 + 2, vertical: 6),
        decoration: BoxDecoration(
            color: color.withValues(alpha: .14), borderRadius: R.rPill),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Container(
              width: S.x2,
              height: S.x2,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
          const SizedBox(width: S.x2),
          Flexible(
            child: Text(label,
                style:
                    F.copy.copyWith(color: color, fontWeight: FontWeight.w700)),
          ),
        ]),
      );
}
