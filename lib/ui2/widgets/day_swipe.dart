// DAY SWIPE: a horizontal swipe as a second way to change day.
//
// Every single-day screen already has a date switcher (`DayNav`, the Sleep
// stepper). This wraps the screen's day content so a swipe does the same
// thing: finger moving right goes to the day before, finger moving left to
// the day after. The switcher stays the one source of truth; a swipe that
// settles on another day just calls [DaySwipe.onDay], which is the screen's
// own "go to this day".
//
// How it is built, and why it is not a PageView:
//
//  * ONE live copy of the screen. The screen's state (its load, its chart
//    cursors, a sleep correction in flight) is never duplicated. The pages
//    sliding in beside it are the screen's own LOADING look for that day
//    ([DaySwipe.placeholder]): the switcher with the new date over a spinner.
//    On release the live screen steps to that day through the same code the
//    arrows run, so every per-day state reads exactly as it does from the
//    switcher.
//  * Nothing but the visible day is built at rest. A neighbour exists only
//    while a finger is dragging, which also keeps guides from finding two
//    copies of a control.
//  * No Scrollable of its own, so a mostly-vertical drag belongs to the
//    page's scroll (see `SidewaysDrag`) and tests that look for the
//    screen's one scrollable still find one.
//
// Who wins a horizontal drag:
//
//  * a drag-to-read chart (`DaySwipeShield`, worn by `Scrubber`) and any
//    horizontal list: the swipe never enters the contest for that touch;
//  * the iOS back swipe: a touch that starts on the left edge of a pushed
//    screen is left to the route.

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import '../../state/prefs.dart';
import '../grammar.dart' show RenderDaySwipeShield, SidewaysDrag;
import '../theme.dart';

/// Set once the swipe hint has been shown. Kept on the phone, not in the
/// backup (see `kPrefsNotBackedUp`).
const String kDaySwipeHintSeen = 'day_swipe.hint_seen';

/// The hint under the date, the first time a screen with swiping opens.
const String kDaySwipeHintText = 'Swipe to see other days';

String _label(DateTime d) => '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

/// [day] moved by [by] calendar days (negative is earlier). Calendar
/// arithmetic, so a clock change cannot skip or repeat a day.
String daySwipeShift(String day, int by) {
  final d = DateTime.parse(day);
  return _label(DateTime(d.year, d.month, d.day + by));
}

/// Whole calendar days from [a] to [b]; negative when [b] is earlier.
int daySwipeBetween(String a, String b) {
  final x = DateTime.parse(a), y = DateTime.parse(b);
  return DateTime.utc(y.year, y.month, y.day)
      .difference(DateTime.utc(x.year, x.month, x.day))
      .inDays;
}

class DaySwipe extends StatefulWidget {
  /// The day on screen, as a 'YYYY-MM-DD' label.
  final String? day;

  /// The oldest day there is a page for: her first day of data. Null (no
  /// data yet) turns swiping off.
  final String? first;

  /// The newest day there is a page for: today, or the latest night.
  final String? last;

  /// A swipe settled on another day. The screen goes there the way its date
  /// switcher does.
  final ValueChanged<String> onDay;

  /// The day the strip is nearest to while a swipe is in flight, or null
  /// once it is back on [day]. For a header that names the day and does not
  /// slide with the page.
  final ValueChanged<String?>? onPeek;

  /// The page shown for a neighbouring day while it slides in: the screen's
  /// own loading look for that day.
  final Widget Function(BuildContext, String day) placeholder;

  /// False turns the gesture off and leaves [child] as it is.
  final bool enabled;

  /// The live screen for [day].
  final Widget child;

  const DaySwipe({
    super.key,
    required this.day,
    required this.first,
    required this.last,
    required this.onDay,
    required this.placeholder,
    required this.child,
    this.onPeek,
    this.enabled = true,
  });

  /// Whether there is any other day to swipe to between [first] and [last].
  static bool hasRange(String? first, String? last) =>
      first != null && last != null && first.compareTo(last) < 0;

  /// Counts the day changes made by swiping. [DaySwipeHint] listens, so the
  /// hint goes once she has done it.
  static final ValueNotifier<int> swipes = ValueNotifier<int>(0);

  @override
  State<DaySwipe> createState() => _DaySwipeState();
}

class _DaySwipeState extends State<DaySwipe>
    with SingleTickerProviderStateMixin {
  /// Where the strip is, in pages from [DaySwipe.day]: 1 is one day earlier
  /// fully on screen, -1 one day later.
  late final AnimationController _pos =
      AnimationController.unbounded(vsync: this)..addListener(_onMove);
  double _width = 1;
  int _ticked = 0;
  bool _dragging = false;

  /// Set while the strip is put back from inside a rebuild, where the
  /// listener must not ask for another one.
  bool _quiet = false;

  String? get _day => widget.day;

  bool get _on =>
      widget.enabled && _day != null && widget.first != null && _older + _newer > 0;

  /// How many days back, and forward, there are pages for.
  int get _older {
    final d = _day, f = widget.first;
    if (d == null || f == null) return 0;
    return daySwipeBetween(f, d).clamp(0, 100000);
  }

  int get _newer {
    final d = _day, l = widget.last;
    if (d == null || l == null) return 0;
    return daySwipeBetween(d, l).clamp(0, 100000);
  }

  void _onMove() {
    if (_quiet) return;
    final at = _pos.value.round();
    if (at != _ticked) {
      _ticked = at;
      // The same light tick a picker wheel gives, once per day passed.
      HapticFeedback.selectionClick();
      final day = _day;
      if (day != null) {
        widget.onPeek?.call(at == 0 ? null : daySwipeShift(day, -at));
      }
    }
    setState(() {});
  }

  @override
  void didUpdateWidget(DaySwipe old) {
    super.didUpdateWidget(old);
    // The switcher (or a failed load) moved the day under a swipe in flight:
    // the strip belongs to the day that was on screen, so it goes.
    if (old.day != widget.day && (_pos.value != 0 || _pos.isAnimating)) {
      _quiet = true;
      _pos.stop();
      _pos.value = 0;
      _quiet = false;
      _ticked = 0;
      _dragging = false;
    }
  }

  @override
  void dispose() {
    _pos.dispose();
    super.dispose();
  }

  /// Whether a touch may become a day swipe at all.
  bool _allows(PointerDownEvent e) {
    if (!_on) return false;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached) return false;

    // The left edge of a pushed screen is the iOS back swipe's.
    final route = ModalRoute.of(context);
    if (route is PageRoute && route.popGestureEnabled) {
      final edge = MediaQuery.maybePaddingOf(context)?.left ?? 0;
      if (e.position.dx <= edge + 28) return false;
    }

    // A chart that reads its own drag, or a horizontal list, keeps the touch.
    final hit = HitTestResult();
    WidgetsBinding.instance.hitTestInView(hit, e.position, e.viewId);
    for (final entry in hit.path) {
      final t = entry.target;
      if (identical(t, box)) break;
      if (t is RenderDaySwipeShield) return false;
      if (t is RenderViewportBase &&
          axisDirectionToAxis(t.axisDirection) == Axis.horizontal) {
        return false;
      }
    }
    return true;
  }

  void _start(DragStartDetails _) {
    _pos.stop();
    _dragging = true;
  }

  void _update(DragUpdateDetails d) {
    if (!_dragging) return;
    _pos.value = (_pos.value + d.delta.dx / _width)
        .clamp(-_newer.toDouble(), _older.toDouble());
  }

  void _end(DragEndDetails d) {
    if (!_dragging) return;
    _dragging = false;
    final v = d.primaryVelocity ?? 0;
    final p = _pos.value;
    final double to;
    if (v > 350) {
      to = p.floorToDouble() + 1;
    } else if (v < -350) {
      to = p.ceilToDouble() - 1;
    } else {
      to = p.roundToDouble();
    }
    _settle(to.clamp(-_newer.toDouble(), _older.toDouble()));
  }

  void _cancel() {
    if (!_dragging) return;
    _dragging = false;
    _settle(_pos.value.roundToDouble());
  }

  Future<void> _settle(double to) async {
    try {
      await _pos
          .animateTo(to,
              // Reduced motion: the day steps with no slide.
              duration: motion(context, Motion.slow),
              curve: Curves.easeOutCubic)
          .orCancel;
    } on TickerCanceled {
      return; // a new drag took over, or the screen went
    }
    if (!mounted || _dragging) return;
    final n = _pos.value.round();
    final from = _day;
    if (n == 0 || from == null) return;
    // Each day opens at the top.
    _scrollToTop();
    _pos.value = 0;
    _ticked = 0;
    DaySwipe.swipes.value++;
    widget.onDay(daySwipeShift(from, -n));
  }

  /// Puts the live screen's own vertical scroll back at the top.
  void _scrollToTop() {
    var done = false;
    void visit(Element e) {
      if (done) return;
      if (e is StatefulElement && e.state is ScrollableState) {
        final s = e.state as ScrollableState;
        if (axisDirectionToAxis(s.axisDirection) == Axis.vertical) {
          done = true;
          final at = s.position;
          if (at.hasPixels && at.pixels != at.minScrollExtent) {
            at.jumpTo(at.minScrollExtent);
          }
          return;
        }
      }
      e.visitChildren(visit);
    }

    context.visitChildElements(visit);
  }

  @override
  Widget build(BuildContext c) {
    final p = _pos.value;
    final day = _day;
    return LayoutBuilder(builder: (c, box) {
      if (box.maxWidth.isFinite && box.maxWidth > 0) _width = box.maxWidth;
      // The neighbours in view: at most two, and none at rest.
      final near = <int>[
        if (day != null && p != 0)
          for (final k in {p.floor(), p.ceil()})
            if (k != 0) k,
      ];
      return SidewaysDrag(
        allows: _allows,
        onStart: _start,
        onUpdate: _update,
        onEnd: _end,
        onCancel: _cancel,
        child: ClipRect(
          child: Stack(fit: StackFit.passthrough, children: [
            // Always the first child, so the live screen keeps its state.
            Transform.translate(
              offset: Offset(p * _width, 0),
              child: widget.child,
            ),
            for (final k in near)
              Positioned.fill(
                key: ValueKey<int>(k),
                child: Transform.translate(
                  offset: Offset((p - k) * _width, 0),
                  child: IgnorePointer(
                    child: ExcludeSemantics(
                      child: widget.placeholder(c, daySwipeShift(day!, -k)),
                    ),
                  ),
                ),
              ),
          ]),
        ),
      );
    });
  }
}

/// "Swipe to see other days", under the date, the first time a screen with
/// swiping opens, and never again. It goes as soon as she swipes.
///
/// Shown only when settings storage is really there: with none, "never seen"
/// cannot be told from "cannot remember", and the hint would come back on
/// every open.
class DaySwipeHint extends StatefulWidget {
  /// Shown whatever has been seen, and marks nothing: the gallery's copy.
  final bool always;
  const DaySwipeHint({super.key, this.always = false});

  @override
  State<DaySwipeHint> createState() => _DaySwipeHintState();
}

class _DaySwipeHintState extends State<DaySwipeHint> {
  bool _show = false;
  int _swipesAtOpen = 0;

  @override
  void initState() {
    super.initState();
    if (widget.always) {
      _show = true;
    } else if (Prefs.loaded && !Prefs.getBool(kDaySwipeHintSeen, false)) {
      _show = true;
      _swipesAtOpen = DaySwipe.swipes.value;
      Prefs.setBool(kDaySwipeHintSeen, true);
      DaySwipe.swipes.addListener(_onSwipe);
    }
  }

  void _onSwipe() {
    if (_show && mounted && DaySwipe.swipes.value != _swipesAtOpen) {
      setState(() => _show = false);
    }
  }

  @override
  void dispose() {
    DaySwipe.swipes.removeListener(_onSwipe);
    super.dispose();
  }

  @override
  Widget build(BuildContext c) {
    if (!_show) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: S.x1, bottom: S.x2),
      child: Text(
        kDaySwipeHintText,
        textAlign: TextAlign.center,
        style: F.hint.copyWith(color: P.of(c).ink3),
      ),
    );
  }
}
