// Start workout — the pick step of design/mockups/03-StartWorkout-and-Live.html
// (DESIGN_BRIEF spec 3).
//
// Ten tiles mapped onto the catalogue's existing sport types, the band's real
// connection state, a GPS switch and one big Start. Nothing new is recorded:
// Start opens the session exactly as the setup screen does (host.onStart,
// then the draft, then the live screen for that activity).
//
// THE GPS SWITCH CHOOSES A SPORT TYPE, it does not add a recording mode. A
// route is recorded for the types in `kRouteTypeKeys` and for nothing else,
// so "off" starts the catalogue's indoor sibling (Run → Treadmill, Cycle →
// Indoor bike). Walk has no indoor sibling, so its switch is shown on and
// locked rather than offering an "off" the app would ignore.

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../l10n/app_localizations.dart';
import '../../state/prefs.dart';
import '../app_shell.dart';
import '../grammar.dart';
import '../guides/help_entry.dart';
import '../theme.dart';
import 'catalogue.dart';
import 'emma_widgets.dart';
import 'live.dart';
import 'picker.dart';
import 'setup.dart';

/// One tile: its label and note, and the catalogue entries it starts.
class StartPick {
  final String id, label, note;

  /// The catalogue name started with GPS on (or the only one).
  final String activity;

  /// The catalogue name started with GPS off, when there is one.
  final String? indoor;

  const StartPick(this.id, this.label, this.note, this.activity, [this.indoor]);
}

const kStartPicks = <StartPick>[
  StartPick('run', 'Run', 'Outdoor or treadmill', 'Running', 'Treadmill'),
  StartPick('walk', 'Walk', 'Steps + route', 'Walking'),
  StartPick('strength', 'Strength', 'Weights, gym', 'Weight training'),
  StartPick('hiit', 'HIIT', 'Circuits, classes', 'HIIT'),
  StartPick('cycle', 'Cycle', 'Outdoor or spin', 'Cycling', 'Indoor bike'),
  StartPick('yoga', 'Yoga', 'Flow, stretch', 'Yoga'),
  StartPick('pilates', 'Pilates', 'Mat or reformer', 'Pilates'),
  StartPick('swim', 'Swim', 'Pool lengths', 'Swimming'),
  StartPick('tennis', 'Tennis', 'Racket sports', 'Tennis'),
  StartPick('other', 'Other', 'Anything else', 'General workout'),
];

class StartWorkoutScreen extends StatefulWidget {
  final double? weightKg;
  final ActivityHost host;

  /// Opens past workouts, this week and training load. Set when this is the
  /// Workout tab; null when pushed from Today, which lists its own workouts.
  final VoidCallback? onHistory;

  const StartWorkoutScreen({
    super.key,
    this.weightKg,
    this.host = ActivityHost.none,
    this.onHistory,
  });

  @override
  State<StartWorkoutScreen> createState() => _StartWorkoutScreenState();
}

class _StartWorkoutScreenState extends State<StartWorkoutScreen> {
  String _chosen = 'run';
  bool _gps = true;
  bool _starting = false;
  bool _refused = false;

  StartPick get _pick => kStartPicks.firstWhere((p) => p.id == _chosen);

  /// The catalogue entry Start will open, after the GPS switch.
  Activity get _activity {
    final p = _pick;
    final name = !_gps && p.indoor != null ? p.indoor! : p.activity;
    return activityByName(name)!;
  }

  bool get _gpsRelevant =>
      _pick.indoor != null || (activityByName(_pick.activity)?.gps ?? false);

  Future<void> _start() async {
    if (_starting) return;
    final a = _activity;
    setState(() => _starting = true);
    final start = widget.host.onStart;
    final ok = start == null || await start(a);
    if (!mounted) return;
    setState(() {
      _starting = false;
      _refused = !ok;
    });
    if (!ok) return;
    // Same defaults the setup screen opens with: the last interval plan, or
    // 45/30/8, and the saved buzz preference.
    final interval = a.track == Track.interval;
    final plan = interval
        ? (parseIntervalPlan(Prefs.getString(Prefs.intervalLast, '')) ??
              (45, 30, 8))
        : null;
    if (start != null) {
      LiveDraft.begin(
        a,
        private: a.private,
        weightKg: widget.weightKg,
        workSec: plan?.$1,
        restSec: plan?.$2,
        rounds: plan?.$3,
      );
    }
    await Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => liveFor(
          a,
          private: a.private,
          weightKg: widget.weightKg,
          host: widget.host,
          intervalWorkSec: plan?.$1,
          intervalRestSec: plan?.$2,
          intervalRounds: plan?.$3,
          intervalBuzz: interval
              ? Prefs.getBool(Prefs.intervalBuzz, true)
              : null,
        ),
      ),
    );
  }

  void _resume() {
    final d = LiveDraft.current;
    final a = d == null ? null : activityByName(d.activityKey);
    if (a == null) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => liveFor(
          a,
          private: d!.private,
          weightKg: d.weightKg,
          host: widget.host,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    final host = widget.host;
    final (dot, band) = host.bandConnected
        ? (C.recovery, WorkoutCopy.bandReady)
        : host.bandPaired
        ? (C.stressHigh, WorkoutCopy.bandNotConnected)
        : (p.ink3, WorkoutCopy.noBand);
    return Scaffold(
      backgroundColor: p.page,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(S.x4 + 2, S.x3, S.x4 + 2, S.x8),
          children: [
            Row(
              children: [
                // Back → Today (spec 3): a pop when pushed from Today, a tab
                // switch when this is the Workout tab.
                SizedBox(
                  width: _sideSlot,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: RoundBackButton(
                      label: 'Back to Today',
                      onTap: () {
                        if (Navigator.of(c).canPop()) {
                          Navigator.of(c).pop();
                        } else {
                          AppShell.select(c, ShellDomain.today);
                        }
                      },
                    ),
                  ),
                ),
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      WorkoutCopy.startWorkout,
                      textAlign: TextAlign.center,
                      style: F.head.copyWith(color: p.ink),
                    ),
                  ),
                ),
                // The header's empty right slot in the mock-up holds the
                // door to past workouts when this is the Workout tab.
                SizedBox(
                  width: _sideSlot,
                  child: widget.onHistory == null
                      ? null
                      : Align(
                          alignment: Alignment.centerRight,
                          child: Pressable(
                            onTap: widget.onHistory,
                            child: Text(
                              l?.workoutTabHistory ?? 'History',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: F.cap.copyWith(
                                color: C.accent,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                ),
              ],
            ),
            const SizedBox(height: S.x4),
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: S.x3 + 2,
                vertical: S.x2 + 2,
              ),
              decoration: BoxDecoration(color: p.card, borderRadius: R.rMd),
              child: Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: dot,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: S.x2),
                  Expanded(
                    child: Text(band, style: F.cap.copyWith(color: p.ink2)),
                  ),
                ],
              ),
            ),
            const SizedBox(height: S.x2 + 2),
            // The door to the full catalogue, up top so it is in view on
            // arrival.
            Wrap(
              spacing: S.x2,
              runSpacing: S.x2,
              children: [
                _chip(
                  p,
                  LucideIcons.search,
                  l?.activityPickerTitle ?? 'Choose activity',
                  () => Navigator.of(c).push(
                    MaterialPageRoute(
                      builder: (_) => ActivityPicker(
                        weightKg: widget.weightKg,
                        host: widget.host,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: S.x5),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Text(
                WorkoutCopy.whatAreYouDoing,
                style: F.body.copyWith(
                  color: p.ink,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(height: S.x4),
            _grid(c, p),
            if (_gpsRelevant) ...[const SizedBox(height: S.x4), _gpsRow(p)],
            if (_refused) ...[
              const SizedBox(height: S.x4),
              StatusCard(
                'A session is already running',
                'Only one can be live at a time.',
                fix: LiveDraft.current == null
                    ? ''
                    : 'Open the running session',
                onFix: LiveDraft.current == null ? null : _resume,
                icon: LucideIcons.circleAlert,
              ),
            ],
            const SizedBox(height: S.x6),
            WorkoutPillButton(
              WorkoutCopy.start(_pick.label),
              icon: LucideIcons.play,
              height: 60,
              onTap: _starting ? null : _start,
            ),
            const SizedBox(height: S.x6),
            _link(
              p,
              LucideIcons.slidersHorizontal,
              WorkoutCopy.moreOptions,
              WorkoutCopy.moreOptionsSub,
              () => Navigator.of(c).push(
                MaterialPageRoute(
                  builder: (_) => ActivitySetup(
                    _activity,
                    weightKg: widget.weightKg,
                    host: widget.host,
                  ),
                ),
              ),
            ),
            // Every tab ends with the way into its guides; the old Workout
            // screen carried this one.
            if (widget.onHistory != null) ...[
              const SizedBox(height: S.x6),
              const HelpEntry(topic: GuideTopic.activity),
            ],
          ],
        ),
      ),
    );
  }

  /// Width of each header side, so the title stays centred.
  static const _sideSlot = S.tap + S.x8;

  Widget _chip(P p, IconData icon, String label, VoidCallback onTap) =>
      Pressable(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: S.tap),
          padding: const EdgeInsets.symmetric(horizontal: S.x3 + 2),
          decoration: BoxDecoration(color: p.card, borderRadius: R.rPill),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 15, color: p.ink2),
              const SizedBox(width: S.x2),
              Flexible(
                child: Text(label, style: F.cap.copyWith(color: p.ink)),
              ),
            ],
          ),
        ),
      );

  Widget _grid(BuildContext c, P p) {
    const gap = S.x2 + 2;
    final cols = bigText(c) ? 1 : 2;
    return LayoutBuilder(
      builder: (_, box) {
        final w = (box.maxWidth - gap * (cols - 1)) / cols;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final pick in kStartPicks)
              SizedBox(width: w, child: _tile(p, pick)),
          ],
        );
      },
    );
  }

  Widget _tile(P p, StartPick pick) {
    final on = pick.id == _chosen;
    return Semantics(
      selected: on,
      child: Pressable(
        semanticLabel: '${pick.label}, ${pick.note}',
        onTap: () => setState(() {
          _chosen = pick.id;
          _refused = false;
        }),
        child: Container(
          width: double.infinity,
          constraints: const BoxConstraints(minHeight: 64),
          padding: const EdgeInsets.symmetric(
            horizontal: S.x3 + 2,
            vertical: S.x2 + 2,
          ),
          decoration: BoxDecoration(
            color: on ? C.avatarFill : p.card,
            borderRadius: R.rLg,
            border: Border.all(color: on ? C.accent : p.card, width: 2),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                pick.label,
                style: F.body.copyWith(
                  color: p.ink,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(pick.note, style: F.hint.copyWith(color: p.ink2)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _gpsRow(P p) {
    final indoor = _pick.indoor;
    final locked = indoor == null; // Walk: always a route type
    final on = locked || _gps;
    final sub = locked
        ? WorkoutCopy.gpsWalkSub
        : _gps
        ? WorkoutCopy.gpsSub
        : WorkoutCopy.gpsIndoor(indoor);
    return Pressable(
      semanticLabel: '${WorkoutCopy.gpsTitle}, ${on ? 'On' : 'Off'}',
      onTap: locked ? null : () => setState(() => _gps = !_gps),
      child: Container(
        constraints: const BoxConstraints(minHeight: S.tap),
        padding: const EdgeInsets.symmetric(
          horizontal: S.x3 + 2,
          vertical: S.x3,
        ),
        decoration: BoxDecoration(color: p.card, borderRadius: R.rLg),
        foregroundDecoration: p.cardEdge(),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    WorkoutCopy.gpsTitle,
                    style: F.body.copyWith(color: p.ink),
                  ),
                  Text(sub, style: F.hint.copyWith(color: p.ink2)),
                ],
              ),
            ),
            const SizedBox(width: S.x3),
            Opacity(
              opacity: locked ? .6 : 1,
              child: AnimatedContainer(
                duration: motion(context, Motion.base),
                width: 44,
                height: 26,
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: on ? C.accent : p.track,
                  borderRadius: R.rPill,
                ),
                child: AnimatedAlign(
                  duration: motion(context, Motion.base),
                  alignment: on ? Alignment.centerRight : Alignment.centerLeft,
                  child: Container(
                    width: 20,
                    height: 20,
                    decoration: BoxDecoration(
                      color: on ? C.onAccent : p.ink2,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _link(
    P p,
    IconData icon,
    String title,
    String sub,
    VoidCallback onTap,
  ) => Pressable(
    semanticLabel: title,
    onTap: onTap,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: S.x3 + 2, vertical: S.x3),
      decoration: BoxDecoration(color: p.card, borderRadius: R.rLg),
      foregroundDecoration: p.cardEdge(),
      child: Row(
        children: [
          Icon(icon, size: 18, color: p.ink2),
          const SizedBox(width: S.x3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: F.body.copyWith(color: p.ink)),
                Text(sub, style: F.hint.copyWith(color: p.ink3)),
              ],
            ),
          ),
          Icon(LucideIcons.chevronRight, size: 16, color: p.ink3),
        ],
      ),
    ),
  );
}
