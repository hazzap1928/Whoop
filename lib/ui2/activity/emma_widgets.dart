// EmmaFit workout pieces — design/mockups/03-StartWorkout-and-Live.html and
// 04-WorkoutSummary.html, behaviour per DESIGN_BRIEF spec sections 3 and 4.
//
// Presentation only. Every value comes in from the caller (the live feed or a
// stored ActivityResult); nothing here measures, derives or stores anything,
// and an absent value is hidden or reads "—", never a stand-in number.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../state/clock_format.dart' show formatClockOf;
import '../grammar.dart';
import '../skeleton/guide_plot.dart' show GuidePlot;
import '../theme.dart';

/// EmmaFit workout copy (UK English, her name used sparingly).
class WorkoutCopy {
  WorkoutCopy._();
  static const startWorkout = 'Start workout';
  static const whatAreYouDoing = 'What are you doing?';
  static const bandReady = 'Band connected · heart rate ready';
  static const bandNotConnected = 'Band not connected · no live heart rate';
  static const noBand = 'No band paired · no live heart rate';
  static const gpsTitle = 'Track route with GPS';
  static const gpsSub = 'For outdoor runs, walks and rides';
  static const gpsWalkSub = 'Walks always record a route when location is on';
  static String gpsIndoor(String indoor) => 'Off records it as $indoor';
  static String start(String what) => 'Start $what';
  static const moreOptions = 'More options';
  static const moreOptionsSub = 'Privacy, intervals and ghost races';
  static const recording = 'Recording';
  static const paused = 'Paused';
  static const gpsOn = 'GPS on';
  static const gpsOff = 'GPS off';
  static const gpsSearching = 'GPS searching';
  static const elapsed = 'Elapsed';
  static const heartRate = 'Heart rate';
  static const strain = 'Strain';
  static const calories = 'Calories';
  static const distance = 'Distance';
  static const steps = 'Steps';
  static const maxHr = 'Max HR';
  static const avgHr = 'Avg HR';
  static const pace = 'Pace';
  static const pause = 'Pause';
  static const resume = 'Resume';
  static const stop = 'Stop';
  static const holdHint =
      'Hold Stop to finish · your summary appears straight away';
  static const holdToFinish = 'Hold to finish';
  static const zoneBarLabel = 'Time in each zone so far';
  static const workoutComplete = 'Workout complete';
  static const workout = 'Workout';
  static const wellDone = 'Well done, Emma';
  static const workoutStrain = 'Workout strain';
  static const noStrain = 'No strain score';
  static const hrZones = 'Heart rate zones';
  static const tapZone = 'Tap a zone to highlight it';
  static const dragHint =
      'Drag along the graph to see your heart rate at any moment';
  static const share = 'Share';
  static const done = 'Done';
  static const moreStats = 'More stats';

  /// Absent values read as words, never a bare dash (stage 2 rule).
  static const notYet = 'Not yet';
  static const notScored = 'Not scored';
  static String avg(int bpm) => 'Avg $bpm bpm';
  static String highlighted(int z) => 'Z$z highlighted';
  static String zone(int z) => 'Zone $z';
  static String zoneShort(int z) => 'Z$z';
  static String minutes(num m) => '${m.round()} min';
}

/// Zone 1–5 for [bpm] against the five lower edges, 0 below zone 1, null when
/// the edges are unknown (then the line cannot honestly be zone-coloured).
int? zoneOfBpm(double bpm, List<num>? lower) {
  if (lower == null || lower.length != 5) return null;
  var z = 0;
  for (var i = 0; i < 5; i++) {
    if (bpm >= lower[i]) z = i + 1;
  }
  return z;
}

/// The brief's blush → rose ramp; zone 0 (below zone 1) reads as muted ink.
Color zoneColour(P p, int? z) =>
    z == null ? C.accent : (z <= 0 ? p.ink3 : C.zones[z.clamp(1, 5) - 1]);

/// "32 min" / "1 h 05 min".
String workoutLength(Duration d) {
  final m = (d.inSeconds / 60).round();
  if (m < 60) return '$m min';
  return '${m ~/ 60} h ${(m % 60).toString().padLeft(2, '0')} min';
}

// ═══════════════════ small pieces ═══════════════════

/// The 44 pt round back control the mock-ups put top left.
class RoundBackButton extends StatelessWidget {
  final VoidCallback? onTap;
  final String label;
  const RoundBackButton({super.key, this.onTap, this.label = 'Back'});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Pressable(
      semanticLabel: label,
      onTap: onTap ?? () => Navigator.maybePop(c),
      child: Container(
        width: S.tap,
        height: S.tap,
        decoration: BoxDecoration(color: p.card, shape: BoxShape.circle),
        foregroundDecoration: p.cardEdgeCircle,
        child: Icon(LucideIcons.chevronLeft, size: 20, color: p.ink),
      ),
    );
  }
}

/// One stat tile: label, a Space Grotesk value, and an optional unit line.
class WorkoutStatTile extends StatelessWidget {
  final String label;

  /// Null when there is nothing measured yet: the tile then reads
  /// [WorkoutCopy.notYet] in words, never a dash or a zero.
  final String? value;
  final String? unit;
  final Color? valueColor;

  /// The live tiles carry their unit inline at 24; the summary's sit under
  /// a 22 value, as in the two mock-ups.
  final bool inlineUnit;

  const WorkoutStatTile(
    this.label,
    this.value, {
    super.key,
    this.unit,
    this.valueColor,
    this.inlineUnit = false,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final style = (inlineUnit ? F.n24 : F.n22).copyWith(
      color: valueColor ?? p.ink,
    );
    final v = value;
    if (v == null) {
      return Semantics(
        label: '$label ${WorkoutCopy.notYet}',
        excludeSemantics: true,
        child: Container(
          constraints: BoxConstraints(minHeight: inlineUnit ? 70 : 0),
          padding: const EdgeInsets.symmetric(
            horizontal: S.x3,
            vertical: S.x3 + 2,
          ),
          decoration: BoxDecoration(color: p.card, borderRadius: R.rLg),
          foregroundDecoration: p.cardEdge(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: F.hint.copyWith(color: p.ink2),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: S.x1 + 2),
              Text(WorkoutCopy.notYet, style: F.cap.copyWith(color: p.ink3)),
            ],
          ),
        ),
      );
    }
    return Semantics(
      label: '$label ${unit == null ? v : '$v $unit'}',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: S.x3,
          vertical: S.x3 + 2,
        ),
        decoration: BoxDecoration(color: p.card, borderRadius: R.rLg),
        foregroundDecoration: p.cardEdge(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: F.hint.copyWith(color: p.ink2),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: S.x1),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: inlineUnit && unit != null
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Text(v, style: style),
                        Text(' $unit', style: F.cap.copyWith(color: p.ink2)),
                      ],
                    )
                  : Text(v, style: style),
            ),
            if (!inlineUnit && unit != null)
              Text(unit!, style: F.hint.copyWith(color: p.ink2)),
          ],
        ),
      ),
    );
  }
}

/// Tiles three across with 10 pt gaps; wraps to two across at big text.
class WorkoutTileGrid extends StatelessWidget {
  final List<Widget> children;
  const WorkoutTileGrid(this.children, {super.key});

  @override
  Widget build(BuildContext c) {
    if (children.isEmpty) return const SizedBox.shrink();
    const gap = S.x2 + 2;
    final cols = bigText(c) ? 2 : 3;
    return LayoutBuilder(
      builder: (_, box) {
        final w = (box.maxWidth - gap * (cols - 1)) / cols;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [for (final t in children) SizedBox(width: w, child: t)],
        );
      },
    );
  }
}

/// The live screen's time-in-zone strip: five rounded segments sized by
/// minutes. Nothing is drawn before any minute is banked.
class ZoneTimeBar extends StatelessWidget {
  final List<double> minutes;
  const ZoneTimeBar(this.minutes, {super.key});

  @override
  Widget build(BuildContext c) {
    final total = minutes.length == 5
        ? minutes.fold<double>(0, (a, v) => a + (v.isFinite && v > 0 ? v : 0))
        : 0.0;
    if (total <= 0) return const SizedBox.shrink();
    final spoken = [
      for (var i = 0; i < 5; i++)
        '${WorkoutCopy.zone(i + 1)} ${WorkoutCopy.minutes(minutes[i])}',
    ].join(', ');
    return Semantics(
      label: '${WorkoutCopy.zoneBarLabel}: $spoken',
      excludeSemantics: true,
      child: SizedBox(
        height: 10,
        child: Row(
          children: [
            for (var i = 0; i < 5; i++)
              if (minutes[i].isFinite && minutes[i] > 0)
                Expanded(
                  flex: math.max(1, (minutes[i] / total * 1000).round()),
                  child: Padding(
                    padding: EdgeInsets.only(
                      left: i == 0 ? 0 : S.x1 / 2,
                      right: S.x1 / 2,
                    ),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: C.zones[i],
                        borderRadius: R.rPill,
                      ),
                    ),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}

/// A filled pill in the zone's own colour.
class ZonePill extends StatelessWidget {
  final int zone;
  const ZonePill(this.zone, {super.key});

  @override
  Widget build(BuildContext c) => Container(
    padding: const EdgeInsets.symmetric(horizontal: S.x3 + 2, vertical: S.x2),
    decoration: BoxDecoration(
      color: C.zones[zone.clamp(1, 5) - 1],
      borderRadius: R.rPill,
    ),
    child: Text(
      WorkoutCopy.zone(zone),
      style: F.body.copyWith(color: C.onAccent, fontWeight: FontWeight.w700),
    ),
  );
}

enum PillTone { accent, surface, light }

/// The mock-ups' full-width pill buttons: Start (accent), Pause/Share
/// (surface), Stop (light).
class WorkoutPillButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onTap;
  final PillTone tone;
  final double height;

  /// The accessible name when it should differ from [label] (Start's is the
  /// plain localized "Start", which the guide finds it by).
  final String? semanticLabel;

  const WorkoutPillButton(
    this.label, {
    super.key,
    this.icon,
    this.onTap,
    this.tone = PillTone.accent,
    this.height = 52,
    this.semanticLabel,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final (bg, fg) = switch (tone) {
      PillTone.accent => (C.accent, C.onAccent),
      PillTone.surface => (p.card, p.ink),
      PillTone.light => (p.ink, p.bg),
    };
    return Pressable(
      onTap: onTap,
      semanticLabel: semanticLabel ?? label,
      child: Opacity(
        opacity: onTap == null ? .5 : 1,
        child: Container(
          constraints: BoxConstraints(minHeight: height),
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: S.x4),
          alignment: Alignment.center,
          decoration: BoxDecoration(color: bg, borderRadius: R.rPill),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 16, color: fg),
                const SizedBox(width: S.x2),
              ],
              Flexible(
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  style: F.head.copyWith(color: fg),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Stop: hold for [Motion.hold] to finish. The fill sweeps across the pill
/// while held; a short tap only says to hold.
class HoldStopButton extends StatelessWidget {
  final VoidCallback onFinish;
  final VoidCallback? onTooShort;

  /// The accessible name. The live guide finds the control by it.
  final String semanticLabel;
  final double height;

  const HoldStopButton({
    super.key,
    required this.onFinish,
    this.onTooShort,
    this.semanticLabel = 'Finish session',
    this.height = 64,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return HoldPressable(
      semanticLabel: semanticLabel,
      semanticHint: WorkoutCopy.holdToFinish,
      onHeld: onFinish,
      onTooShort: onTooShort,
      builder: (_, t) => ClipRRect(
        borderRadius: R.rPill,
        child: Container(
          height: height,
          color: p.ink,
          child: Stack(
            children: [
              Positioned.fill(
                child: FractionallySizedBox(
                  alignment: Alignment.centerLeft,
                  widthFactor: t,
                  child: const ColoredBox(color: C.accent),
                ),
              ),
              Center(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(LucideIcons.square, size: 14, color: p.bg),
                    const SizedBox(width: S.x2),
                    Text(WorkoutCopy.stop, style: F.head.copyWith(color: p.bg)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ═══════════════════ summary: HR line coloured by zone ═══════════════════

/// The summary's heart-rate card (spec 4): the per-minute line coloured by
/// zone, drag along it for time · bpm · zone, and [selectedZone] dims every
/// other zone's part of the line.
class ZoneHrCard extends StatefulWidget {
  /// Per-minute mean HR, dense, null where nothing was recorded.
  final List<double?> hr;
  final List<num>? lowerBpm;
  final DateTime start;
  final Duration duration;
  final int? selectedZone;
  final String? note;

  const ZoneHrCard({
    super.key,
    required this.hr,
    required this.start,
    required this.duration,
    this.lowerBpm,
    this.selectedZone,
    this.note,
  });

  @override
  State<ZoneHrCard> createState() => _ZoneHrCardState();
}

class _ZoneHrCardState extends State<ZoneHrCard> {
  int? _idx;

  int get _n => widget.hr.length;

  /// The reading nearest [i] that exists — a dropout has no value to read.
  int? _nearest(int i) {
    for (var d = 0; d < _n; d++) {
      for (final j in [i - d, i + d]) {
        if (j >= 0 && j < _n && widget.hr[j] != null) return j;
      }
    }
    return null;
  }

  String _timeAt(int i) =>
      formatClockOf(widget.start.add(Motion.tick * (60 * i)));

  String _read(int i) {
    final v = widget.hr[i]!;
    final z = zoneOfBpm(v, widget.lowerBpm);
    return [
      _timeAt(i),
      '${v.round()} bpm',
      if (z != null) z == 0 ? 'below Z1' : WorkoutCopy.zoneShort(z),
    ].join(' · ');
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final vals = widget.hr.whereType<double>().toList();
    final avg = vals.isEmpty
        ? null
        : (vals.reduce((a, b) => a + b) / vals.length).round();
    final sel = widget.selectedZone;
    final idx = _idx;
    final readout = idx != null
        ? _read(idx)
        : sel != null
        ? WorkoutCopy.highlighted(sel)
        : (avg == null ? '' : WorkoutCopy.avg(avg));
    final end = widget.start.add(widget.duration);
    final mid = widget.start.add(widget.duration ~/ 2);
    return Container(
      padding: const EdgeInsets.fromLTRB(S.x4 + 2, S.x4, S.x4 + 2, S.x4),
      decoration: BoxDecoration(color: p.card, borderRadius: R.rLg),
      foregroundDecoration: p.cardEdge(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    WorkoutCopy.heartRate,
                    style: F.head.copyWith(color: p.ink),
                  ),
                ),
              ),
              Flexible(
                child: Text(
                  readout,
                  textAlign: TextAlign.right,
                  style: F.cap.copyWith(color: idx != null ? p.ink : p.ink2),
                ),
              ),
            ],
          ),
          const SizedBox(height: S.x3),
          SizedBox(
            height: 140,
            child: Scrubber(
              value: idx == null || _n < 2 ? null : idx / (_n - 1),
              label: WorkoutCopy.heartRate,
              step: _n < 2 ? .05 : 1 / (_n - 1),
              describe: (f) {
                final i = _nearest((f * (_n - 1)).round());
                return i == null ? '' : _read(i);
              },
              onChanged: (f) =>
                  setState(() => _idx = _nearest((f * (_n - 1)).round())),
              child: CustomPaint(
                size: Size.infinite,
                painter: _ZoneLinePainter(
                  hr: widget.hr,
                  lower: widget.lowerBpm,
                  selected: sel,
                  cursor: idx,
                  grid: p.line,
                  ink: p.ink,
                  bg: p.bg,
                  below: p.ink3,
                ),
              ),
            ),
          ),
          const SizedBox(height: S.x2),
          DefaultTextStyle(
            style: F.over.copyWith(color: p.ink3, letterSpacing: 0),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              // The midpoint drops out at accessibility text sizes, where
              // three clock times no longer fit one line.
              children: [
                Flexible(child: Text(formatClockOf(widget.start))),
                if (!bigText(c)) Flexible(child: Text(formatClockOf(mid))),
                Flexible(
                    child: Text(formatClockOf(end), textAlign: TextAlign.right)),
              ],
            ),
          ),
          const SizedBox(height: S.x2 + 2),
          Text(WorkoutCopy.dragHint, style: F.hint.copyWith(color: p.ink3)),
          if (widget.note != null) ...[
            const SizedBox(height: S.x1),
            Text(widget.note!, style: F.hint.copyWith(color: p.ink3)),
          ],
        ],
      ),
    );
  }
}

class _ZoneLinePainter extends CustomPainter implements GuidePlot {
  @override
  Color get guideLineColor => C.accent;
  final List<double?> hr;
  final List<num>? lower;
  final int? selected, cursor;
  final Color grid, ink, bg, below;

  _ZoneLinePainter({
    required this.hr,
    required this.lower,
    required this.selected,
    required this.cursor,
    required this.grid,
    required this.ink,
    required this.bg,
    required this.below,
  });

  @override
  void paint(Canvas cv, Size s) {
    final g = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (final f in const [.25, .5, .75]) {
      cv.drawLine(Offset(0, s.height * f), Offset(s.width, s.height * f), g);
    }
    final vals = hr.whereType<double>();
    if (hr.length < 2 || vals.isEmpty) return;
    var lo = vals.reduce(math.min), hi = vals.reduce(math.max);
    lo = (lo / 10).floor() * 10 - 5;
    hi = (hi / 10).ceil() * 10 + 5;
    final n = hr.length - 1;
    double x(int i) => i * s.width / n;
    double y(double v) => s.height - 8 - (v - lo) * (s.height - 16) / (hi - lo);
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < n; i++) {
      final a = hr[i], b = hr[i + 1];
      if (a == null || b == null) continue;
      final z = zoneOfBpm((a + b) / 2, lower);
      final colour = z == null ? C.accent : (z == 0 ? below : C.zones[z - 1]);
      line.color = selected == null || selected == z ? colour : C.zoneDim;
      cv.drawLine(Offset(x(i), y(a)), Offset(x(i + 1), y(b)), line);
    }
    // A lone reading between two gaps has no segment; mark it as a dot.
    for (var i = 0; i <= n; i++) {
      final v = hr[i];
      if (v == null) continue;
      final lonely =
          (i == 0 || hr[i - 1] == null) && (i == n || hr[i + 1] == null);
      if (!lonely) continue;
      final z = zoneOfBpm(v, lower);
      final colour = z == null ? C.accent : (z == 0 ? below : C.zones[z - 1]);
      cv.drawCircle(
        Offset(x(i), y(v)),
        2,
        Paint()..color = selected == null || selected == z ? colour : C.zoneDim,
      );
    }
    final ci = cursor;
    if (ci != null && ci <= n && hr[ci] != null) {
      final cx = x(ci);
      cv.drawLine(
        Offset(cx, 0),
        Offset(cx, s.height),
        Paint()
          ..color = ink.withValues(alpha: .5)
          ..strokeWidth = 1,
      );
      final c = Offset(cx, y(hr[ci]!));
      cv.drawCircle(c, 5.5, Paint()..color = bg);
      cv.drawCircle(
        c,
        5.5,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5
          ..color = ink,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _ZoneLinePainter o) =>
      o.hr != hr ||
      o.lower != lower ||
      o.selected != selected ||
      o.cursor != cursor ||
      o.grid != grid ||
      o.ink != ink;
}

/// Zones Z5 → Z1 with minutes and bars. Tapping one highlights it on the
/// heart-rate line ([onSelect] with its number); tapping it again clears.
class ZoneBarsCard extends StatelessWidget {
  /// Five, Z1..Z5.
  final List<double> minutes;
  final int? selected;
  final ValueChanged<int?> onSelect;
  final String? footnote;

  const ZoneBarsCard(
    this.minutes, {
    super.key,
    this.selected,
    required this.onSelect,
    this.footnote,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final top = minutes.fold<double>(0, (a, v) => v.isFinite && v > a ? v : a);
    return Container(
      padding: const EdgeInsets.fromLTRB(S.x4 + 2, S.x4, S.x4 + 2, S.x3),
      decoration: BoxDecoration(color: p.card, borderRadius: R.rLg),
      foregroundDecoration: p.cardEdge(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.end,
            spacing: S.x2,
            children: [
              Semantics(
                header: true,
                child: Text(
                  WorkoutCopy.hrZones,
                  style: F.head.copyWith(color: p.ink),
                ),
              ),
              Text(WorkoutCopy.tapZone, style: F.hint.copyWith(color: p.ink3)),
            ],
          ),
          const SizedBox(height: S.x1),
          for (final z in const [5, 4, 3, 2, 1])
            _zoneRow(p, z, minutes.length == 5 ? minutes[z - 1] : 0, top),
          if (footnote != null) ...[
            const SizedBox(height: S.x2),
            Text(footnote!, style: F.hint.copyWith(color: p.ink3)),
          ],
        ],
      ),
    );
  }

  Widget _zoneRow(P p, int z, double mins, double top) {
    final on = selected == z;
    final faded = selected != null && !on;
    final m = mins.isFinite ? mins : 0.0;
    return Semantics(
      selected: on,
      child: Pressable(
        semanticLabel: '${WorkoutCopy.zone(z)}, ${WorkoutCopy.minutes(m)}',
        onTap: () => onSelect(on ? null : z),
        child: Opacity(
          opacity: faded ? .45 : 1,
          child: Container(
            constraints: const BoxConstraints(minHeight: S.tap),
            padding: const EdgeInsets.symmetric(horizontal: S.x2),
            decoration: BoxDecoration(
              color: on ? C.zoneRowSelected : null,
              borderRadius: R.rMd,
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 30,
                  child: Text(
                    WorkoutCopy.zoneShort(z),
                    style: F.cap.copyWith(
                      color: p.ink2,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: S.x2 + 2),
                Expanded(
                  child: Container(
                    height: 10,
                    alignment: Alignment.centerLeft,
                    decoration: BoxDecoration(
                      color: p.track,
                      borderRadius: R.rPill,
                    ),
                    child: FractionallySizedBox(
                      widthFactor: top <= 0 ? 0 : (m / top).clamp(0.0, 1.0),
                      child: Container(
                        decoration: BoxDecoration(
                          color: C.zones[z - 1],
                          borderRadius: R.rPill,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: S.x2 + 2),
                SizedBox(
                  width: 56,
                  child: Text(
                    WorkoutCopy.minutes(m),
                    textAlign: TextAlign.right,
                    style: F.cap.copyWith(color: p.ink),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
