// Profile.
//
// Reached from the avatar in every tab's header, never a tab of its own — the
// shell has four destinations and the type system says so.
//
// The reference design had a Premium badge and a Following/Followers pair.
// Both are gone, and not for lack of screen space: there is no account and no
// social graph, so a follower count would have to be invented and a premium
// tier would have to be sold. What replaces them is what this app actually
// knows — how much it has measured, and from what.

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';

import '../../l10n/app_localizations.dart';
import '../../backup/backup_service.dart';
import '../../state/app_state.dart';
import '../../state/locale_controller.dart';
import '../ui2.dart';
import '../guides/guide_catalogue.dart' show bandGenerationOf;
import '../guides/help_screen.dart' show HelpScreen;
import '../screens/home_screen.dart'
    show envValue, hm, lowBattery, overnightMetric;
import '../../data/auto_backup.dart' show BackupCadence;
import '../../data/local_repository.dart' show kDefaultStepGoal;
import '../../health/health_export.dart' show HealthLinkState;
import '../../l10n/date_text.dart' show localizedDate;
import '../../state/clock_format.dart' show formatClockMinute;
import '../../state/units_controller.dart';
import '../activity/emma_widgets.dart' show RoundBackButton;
import '../activity/zones.dart' show ZonesData, ZonesDetail;
import 'alarm.dart' show AlarmScreen;
import 'health_store.dart' show HealthStoreScreen;
import '../../ai/briefing.dart' show currentBriefingPeriod;
import '../screens/ai_briefing.dart' show AiBriefingScreen;
import '../screens/coach.dart' show CoachScreen, CoachSetup, coachReady, coachReadyNow;
import '../screens/day_timeline.dart' show DayTimelineScreen;
import '../../l10n/display_text.dart';
import 'connected_apps.dart';
import 'data.dart';
import 'devices.dart';
import 'settings.dart';

// ══════════════════ shared list furniture ══════════════════

/// One row in a settings list. Shared by all three profile screens.
class SetRow extends StatelessWidget {
  final IconData? icon;
  final Color color;
  final String title, sub, value;
  final bool danger, chevron;
  final VoidCallback? onTap;

  /// Replaces the value and chevron (e.g. a [Switch]).
  final Widget? trailing;

  /// A brand mark in place of [icon] — Lucide has no GitHub/Discord/Reddit
  /// logo, and a generic glyph standing in for one of those is worse than
  /// the extra param. Sized and tinted the same as the [Icon] it replaces.
  final Widget Function(Color tint)? glyph;

  const SetRow(IconData this.icon, this.color, this.title,
      {super.key,
      this.sub = '',
      this.value = '',
      this.danger = false,
      this.chevron = true,
      this.trailing,
      this.onTap})
      : glyph = null;

  const SetRow.brand(this.glyph, this.color, this.title,
      {super.key,
      this.sub = '',
      this.value = '',
      this.danger = false,
      this.chevron = true,
      this.onTap})
      : icon = null,
        trailing = null;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final accent = danger ? C.red : color;
    return Pressable(
      onTap: onTap,
      semanticLabel: sub.isEmpty ? title : '$title. $sub',
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: S.x3),
        child: Row(children: [
          Container(
            width: 32,
            height: 32,
            alignment: Alignment.center,
            decoration:
                BoxDecoration(color: p.wash(accent), borderRadius: R.rSm),
            child: glyph != null
                ? glyph!(p.on(accent))
                : Icon(icon, size: 16, color: p.on(accent)),
          ),
          const SizedBox(width: S.x3),
          Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title,
                  style: F.body.copyWith(color: danger ? p.on(C.red) : p.ink)),
              if (value.isNotEmpty && bigText(c))
                Text(value,
                    style: F.cap.copyWith(
                        color: p.ink3, fontWeight: FontWeight.w600)),
              if (sub.isNotEmpty)
                Text(sub, style: F.over.copyWith(color: p.ink3)),
            ]),
          ),
          // THE ROW RULE (see MetricRow): the title is the only flexible part,
          // so every value in a settings list ends on one right edge. Two flex
          // children would split the width by ratio and break that column.
          // The value moves UNDER the title at accessibility sizes instead —
          // "2026-08-16 04:12" is arbitrary-length, and at 3.1× it pushed
          // itself and the chevron off the right of every settings screen.
          if (trailing != null) ...[
            const SizedBox(width: S.x2),
            trailing!,
          ],
          if (trailing == null && value.isNotEmpty && !bigText(c)) ...[
            const SizedBox(width: S.x2),
            Text(value, style: F.cap.copyWith(color: p.ink3)),
          ],
          if (trailing == null && chevron && !danger) ...[
            const SizedBox(width: S.x2),
            Icon(LucideIcons.chevronRight, size: 17, color: p.ink3),
          ],
        ]),
      ),
    );
  }
}

/// A titled card of [SetRow]s, hairline-separated.
Widget settingsGroup(BuildContext c, String title, List<Widget> rows) {
  final p = P.of(c);
  return Section(
    title,
    Surface(
      pad: const EdgeInsets.symmetric(horizontal: S.x4),
      child: Column(children: [
        for (var i = 0; i < rows.length; i++) ...[
          rows[i],
          if (i < rows.length - 1) Divider(color: p.line, height: 1),
        ],
      ]),
    ),
  );
}

/// Push a screen, keeping the enclosing domain accent. Returns when it pops,
/// so a caller whose own numbers the pushed screen can change is able to
/// re-read them.
Future<void> goto(BuildContext c, Widget w) =>
    Navigator.of(c).push(MaterialPageRoute<void>(builder: (_) => w));

/// The one way into the profile stack. [ProfileAvatar] calls this. Profile is
/// the Me tab now, so inside the shell this switches tabs; with no shell above
/// (a pushed route, a golden) it pushes the screen as before.
void openProfile(BuildContext c) {
  if (!AppShell.select(c, ShellDomain.me)) goto(c, const ProfileHome());
}

/// The way into Profile, in the top-right of every tab. It used to be a gear
/// on Home only, so four tabs out of five had no road to devices, battery,
/// export or settings.
class ProfileAvatar extends StatelessWidget {
  /// The tab's own accent, so the avatar reads as part of the header it sits
  /// in.
  final Color accent;
  const ProfileAvatar({super.key, this.accent = C.domHome});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    String? name;
    try {
      name = c.select<AppState, String?>((a) => a.user?['name'] as String?);
    } catch (_) {
      // No AppState above us (goldens): the plain glyph.
    }
    final initial = (name ?? '').trim();
    return Pressable(
      semanticLabel:
          AppLocalizations.of(c)?.homeProfileSettings ?? 'Profile and settings',
      onTap: () => openProfile(c),
      child: Container(
        width: 40,
        height: 40,
        alignment: Alignment.center,
        decoration: BoxDecoration(shape: BoxShape.circle, color: p.fill(accent)),
        child: initial.isEmpty
            ? Icon(LucideIcons.user, size: 18, color: p.inkOnFill)
            : ExcludeSemantics(
                child: Text(initial.characters.first.toUpperCase(),
                    style: F.body.copyWith(
                        color: p.inkOnFill, fontWeight: FontWeight.w600)),
              ),
      ),
    );
  }
}

/// Display name for a language code, sourced from a small hardcoded table.
/// Add a row here when a contributor's `app_<code>.arb` lands — nothing else
/// to touch; the picker below only ever offers what [AppLocalizations]
/// actually has translations for.
const Map<String, String> _kLanguageNames = {
  'en': 'English',
  'es': 'Español',
  'fr': 'Français',
  'de': 'Deutsch',
  'zh': '中文',
  'hi': 'हिन्दी',
  'ru': 'Русский',
  'th': 'ไทย',
};

/// The language row, for Settings > Advanced (EmmaFit moves it there).
String languageLabel(BuildContext c, String? code) => _languageLabel(c, code);
Future<void> pickLanguage(BuildContext c) => _pickLanguage(c);

String _languageLabel(BuildContext c, String? code) => code == null
    ? (AppLocalizations.of(c)?.languageSystemDefault ?? 'System default')
    : (_kLanguageNames[code] ?? code);

Future<void> _pickLanguage(BuildContext c) async {
  final p = P.of(c);
  final ctrl = c.read<LocaleController>();
  final options = <String?>[null, ...AppLocalizations.supportedLocales.map((l) => l.languageCode)];
  await showModalBottomSheet<void>(
    context: c,
    backgroundColor: p.card,
    showDragHandle: true,
    // The default sheet is capped at 9/16 of the screen; with seven languages
    // the list overflowed it. Lift the cap and scroll if it still doesn't fit.
    isScrollControlled: true,
    useSafeArea: true, // a full-height sheet must not reach under the status bar
    builder: (sheet) => SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final code in options)
              ListTile(
                title: Text(_languageLabel(sheet, code), style: F.body.copyWith(color: p.ink)),
                trailing: ctrl.code == code
                    ? Icon(LucideIcons.check, size: 18, color: p.on(C.blue))
                    : null,
                onTap: () async {
                  await ctrl.setCode(code);
                  if (sheet.mounted) Navigator.of(sheet).pop();
                },
              ),
          ],
        ),
      ),
    ),
  );
}

/// Human-readable byte size. No dependency for four lines of arithmetic.
String formatBytes(int b) {
  if (b < 1024) return '$b B';
  const units = ['KB', 'MB', 'GB', 'TB'];
  var v = b / 1024;
  var i = 0;
  while (v >= 1024 && i < units.length - 1) {
    v /= 1024;
    i++;
  }
  return '${v < 10 ? v.toStringAsFixed(1) : v.round()} ${units[i]}';
}

// ══════════════════ 1 · PROFILE HOME (the Me tab) ══════════════════
//
// EmmaFit mock-up 05 (design/DESIGN_BRIEF.md spec 5): avatar, About you,
// Heart rate, Goals, Optional, Band & data, then every door the old Profile
// had, kept under More settings.
//
// NOTHING HERE STORES ANYTHING NEW. Every value is read from where the app
// already keeps it, and every edit goes through the screen or writer that
// already owns the field:
//   About you     → the AppState profile map, edited on [EditProfile]
//                   (units, typo traps and the Health import live there).
//   Heart rate    → last night's resting rate, read exactly as Today's Health
//                   monitor reads it (`getToday`, gated by [overnightMetric]),
//                   and the zone ceiling from `getZones()`; [ZonesDetail] is
//                   where the zones are set.
//   Daily steps   → profile `step_goal`, the same 500–100,000 bound as the
//                   steps screen's goal editor.
//   Sleep need    → the sleep coach's COMPUTED need, read-only. (It is learned,
//                   and `sleep.need_min` is a hardcoded 480 that must never be
//                   shown as hers.)
//   Wake-up time  → today's slot in the band alarm schedule, set on
//                   [AlarmScreen].
//   Cycle, units  → `AppState.cycleTrackingEnabled`, [UnitsController].
//   Band & data   → device battery, last data from the band, the health-store
//                   export switch, and the automatic local backup.
//
// The mock-up's date of birth is shown as Age, because age is what the app
// stores; and there is no Save button, because each row saves through its own
// editor.

/// EmmaFit Profile copy (UK English).
class ProfileCopy {
  static const aboutYou = 'About you';
  static const heartRate = 'Heart rate';
  static const goals = 'Goals';
  static const optional = 'Optional';
  static const bandAndData = 'Band & data';
  static const moreSettings = 'More settings';

  static const age = 'Age';
  static const sex = 'Sex';
  static const sexSub = 'Used for calorie and heart-rate maths';
  static const height = 'Height';
  static const weight = 'Weight';
  static const notSet = 'Not set';

  static const restingHr = 'Resting heart rate';
  static const restingHrSub = "From last night's sleep";
  static const maxHr = 'Max heart rate';
  static const maxHrAuto = 'Sets your zones · auto from age';
  static const maxHrMeasured = 'Sets your zones · measured by your band';
  static const maxHrManual = 'Sets your zones · your own zones';
  static const maxHrNone = 'Add your age to set your zones';

  static const dailySteps = 'Daily steps';
  static const sleepNeed = 'Sleep need';
  static const sleepNeedSub = 'Learned from your nights';
  static const wakeUp = 'Usual wake-up time';
  static const wakeUpSub = "Today's band alarm";
  static const off = 'Off';
  static const notYet = 'Not yet';
  static const never = 'Never';
  static const noBand = 'No band';
  static const unknown = 'Unknown';

  static const cycle = 'Cycle tracking';
  static const cycleSub = 'Log your cycle alongside your data';
  static const units = 'Units';
  static const metric = 'Metric (cm, kg, km)';
  static const imperial = 'Imperial (in, lb, mi)';

  static const battery = 'Band battery';
  static const charging = 'charging';
  static const lastSynced = 'Last synced';
  static String healthSub(String store) =>
      'Sleep, heart rate and workouts go to $store';
  static const connected = 'Connected';
  static const needsPermission = 'Needs permission';
  static const on = 'On';
  static const backup = 'Phone backup';
  static const privateBackup = 'Private backup';
  static const backupSub = 'A copy of your data, kept on this phone';
  static String backupLast(String when) => 'Last copy $when';
  static const failed = 'Failed';

  static const stepGoalTitle = 'Daily step goal';
  static const stepGoalBad =
      'A step goal of 500–100,000 is a real one. Nothing was saved.';
  static const cancel = 'Cancel';
  static const save = 'Save';
}

/// What the profile screen reads once per open, and again after every screen
/// it pushes.
///
/// The workouts / records / days / sessions counters are gone with the tile
/// that displayed them. They cost a `getRecords()` and a whole year-of-workouts
/// query on every open, so leaving the fields behind would have kept paying for
/// numbers nobody reads.
class ProfileStats {
  final String? name;
  final int sources;
  final int? storageBytes;

  /// The stored profile map (age, sex, height_cm, weight_kg). A missing key is
  /// "Not set", never a default.
  final Map<String, dynamic> body;

  /// Last night's resting HR, the same reading Today's Health monitor shows
  /// (Snag S10). It used to be `getZones()`'s 28-day median, which that call
  /// leaves null unless BOTH zone anchors were measured, so on an unstamped
  /// strap Me said "Not yet" for good beside Today's 45 bpm. Null is absent
  /// ("Not yet").
  final int? restingHr;

  /// The zone ceiling, as `getZones()` serves it. Null is "Not set".
  final int? maxHr;

  /// `tanaka` (age estimate) · `observed`/`karvonen` (measured) · `manual`.
  final String? maxHrSource;

  /// The step goal in use (the stored one, or the app default Today uses).
  final int? stepGoal;

  /// The sleep coach's computed need, minutes. Null while it has not learned
  /// one.
  final int? sleepNeedMin;

  const ProfileStats({
    this.name,
    this.sources = 0,
    this.storageBytes,
    this.body = const {},
    this.restingHr,
    this.maxHr,
    this.maxHrSource,
    this.stepGoal,
    this.sleepNeedMin,
  });
}

/// The live state the profile shows: watched, so a battery level or a sync
/// that lands while the screen is open shows up on it. Null in goldens, where
/// every row it feeds is left empty.
class ProfileLive {
  final (double, bool)? battery;
  final DateTime? lastSync;
  final bool hasBand;

  /// Today's slot in the band alarm schedule; null when there is none.
  final ({int hour, int minute, bool enabled})? wakeToday;
  final bool cycleTracking;
  final String healthStore;
  final bool healthOn;
  final HealthLinkState healthState;
  final BackupCadence backup;
  final DateTime? lastBackup;
  final bool backupFailed;

  const ProfileLive({
    this.battery,
    this.lastSync,
    this.hasBand = false,
    this.wakeToday,
    this.cycleTracking = false,
    this.healthStore = 'Apple Health',
    this.healthOn = false,
    this.healthState = HealthLinkState.unknown,
    this.backup = BackupCadence.off,
    this.lastBackup,
    this.backupFailed = false,
  });

  static ProfileLive of(AppState app) {
    final now = DateTime.now();
    final slot = app.alarmSchedule
        .where((e) => e.weekday == now.weekday - 1)
        .firstOrNull;
    final pct = app.device.batteryPct;
    final charging = app.device.charging;
    return ProfileLive(
      // Both or neither, as on Today's pill.
      battery: pct == null || charging == null ? null : (pct, charging),
      lastSync: app.lastDataAt,
      hasBand: app.isPaired,
      wakeToday: slot == null
          ? null
          : (hour: slot.hour, minute: slot.minute, enabled: slot.enabled),
      cycleTracking: app.cycleTrackingEnabled,
      healthStore: app.healthStoreName,
      healthOn: app.healthSyncEnabled,
      healthState: app.healthState,
      backup: app.backupCadence,
      lastBackup: app.lastBackupAt,
      backupFailed: app.lastBackupError != null,
    );
  }
}

class ProfileHome extends StatefulWidget {
  /// True when this is the Me tab: back switches to Today instead of popping.
  final bool asTab;
  const ProfileHome({super.key, this.asTab = false});

  @override
  State<ProfileHome> createState() => _ProfileHomeState();
}

class _ProfileHomeState extends State<ProfileHome> with RevisionReload {
  /// Me is a tab the shell keeps alive, so a value read once stayed as it was
  /// at launch: Sleep need read "Not yet" here after the night that first
  /// produced a learned need, while the Sleep tab (which re-reads) showed it.
  /// Both read the same `sleep_coach.need`; this re-reads it on the same
  /// signal the Sleep tab uses.
  @override
  void reload() {
    if (!mounted) return;
    setState(() {
      _stats = _load();
    });
  }

  /// Re-read after every screen this one pushes. It used to be a single
  /// `late final` Future, so pairing a band from My sources (which auto-pops
  /// straight back here) left the row reading "0 sources", and an import or a
  /// reset left Storage on the old size until the screen was left and
  /// re-entered.
  late Future<ProfileStats> _stats = _load();

  Future<ProfileStats> _load() async {
    final app = context.read<AppState>();
    final repo = app.repo;
    final sources = liveSources(app).length;
    final body = Map<String, dynamic>.from(app.user ?? const {});
    final name = body['name'] as String?;
    if (repo == null) {
      return ProfileStats(name: name, sources: sources, body: body);
    }
    // Each read on its own: one that throws leaves its rows empty rather
    // than blanking the screen.
    int? bytes;
    ZonesData? zones;
    int? stepGoal;
    int? needMin;
    int? restingHr;
    try {
      bytes = await app.dataFileBytes();
    } catch (_) {}
    try {
      zones = await ZonesData.load(repo);
    } catch (_) {}
    try {
      final today = await repo.getToday();
      final daily = today['daily'];
      restingHr =
          overnightMetric(today, daily is Map ? daily['resting_hr'] : null)
              .value
              ?.round();
    } catch (_) {}
    try {
      stepGoal = ((await repo.getProfile())['step_goal'] as num?)?.toInt();
    } catch (_) {}
    try {
      final coach = (await repo.getInsights())['sleep_coach'];
      final need = envValue(coach is Map ? coach['need'] : null);
      final sec = need?['need_sec'] as num?;
      needMin = sec == null ? null : (sec / 60).round();
    } catch (_) {}
    return ProfileStats(
      name: name,
      sources: sources,
      storageBytes: bytes,
      body: body,
      restingHr: restingHr,
      maxHr: zones?.maxHr,
      maxHrSource: zones?.source,
      stepGoal: stepGoal,
      sleepNeedMin: needMin,
    );
  }

  Future<void> _open(BuildContext c, Widget w) async {
    await goto(c, w);
    // A block body, not `=>`: the arrow form returns the assigned Future, which
    // setState asserts against (debug builds throw and skip the rebuild).
    if (!mounted) return;
    setState(() {
      _stats = _load();
    });
  }

  Future<void> _editStepGoal(BuildContext c, int? current) async {
    final picked = await askStepGoal(c, current ?? kDefaultStepGoal);
    if (picked == null || !mounted) return;
    await context.read<AppState>().updateProfile({'step_goal': picked});
    if (!mounted) return;
    setState(() {
      _stats = _load();
    });
  }

  /// Name, sources and the About-you values live on [AppState], which this
  /// screen already watches. Reading them only inside [_load] froze them until
  /// the next data revision or pushed screen, so a weight imported or a source
  /// paired elsewhere stayed old here; take them from the watched state.
  static ProfileStats? _withLive(ProfileStats? s, AppState app) => s == null
      ? null
      : ProfileStats(
          name: app.user?['name'] as String?,
          sources: liveSources(app).length,
          storageBytes: s.storageBytes,
          body: Map<String, dynamic>.from(app.user ?? const {}),
          restingHr: s.restingHr,
          maxHr: s.maxHr,
          maxHrSource: s.maxHrSource,
          stepGoal: s.stepGoal,
          sleepNeedMin: s.sleepNeedMin,
        );

  @override
  Widget build(BuildContext c) {
    final app = c.watch<AppState>();
    final units = c.watch<UnitsController>();
    return FutureBuilder<ProfileStats>(
      future: _stats,
      builder: (c, snap) => ProfileHomeView(
        stats: _withLive(snap.data, app),
        live: ProfileLive.of(app),
        units: units,
        asTab: widget.asTab,
        onBack: widget.asTab
            ? () => AppShell.select(c, ShellDomain.today)
            : () => Navigator.of(c).maybePop(),
        onAbout: () => _open(c, const EditProfile()),
        onHeartRate: () => _open(c, const ZonesDetail()),
        onStepGoal: () => _editStepGoal(c, snap.data?.stepGoal),
        onWake: () => _open(c, const AlarmScreen()),
        onToggleCycle: () =>
            app.setCycleTrackingEnabled(!app.cycleTrackingEnabled),
        onToggleUnits: () => units.setSystem(
          units.isImperial ? UnitSystem.metric : UnitSystem.imperial,
        ),
        onHealth: () => _open(c, const HealthStoreScreen()),
        onBackup: () => _open(c, const DataScreen()),
        // coachReadyNow: a tap handler must read, not watch.
        onCoachChat: () => _open(
          c,
          coachReadyNow(c) ? const CoachScreen() : const CoachSetup(),
        ),
        onBriefing: () => _open(
          c,
          AiBriefingScreen(period: currentBriefingPeriod(DateTime.now())),
        ),
        onBreakdown: () => _open(c, const DayTimelineScreen()),
        onDevices: () => _open(c, const MyDevices()),
        onSettings: () => _open(c, const MoreSettings()),
        onExport: () => _open(c, const DataScreen()),
        onCoach: () => _open(c, const ConnectedApps()),
        onHelp: () => _open(
          c,
          HelpScreen(band: bandGenerationOf(c.read<AppState>().paired)),
        ),
      ),
    );
  }
}

/// Ask for a daily step goal, bounded as the steps screen bounds it. Null when
/// cancelled or refused (a refusal says why and saves nothing).
Future<int?> askStepGoal(BuildContext c, int current) async {
  final p = P.of(c);
  final ctl = TextEditingController(text: '$current');
  final typed = await showDialog<String>(
    context: c,
    builder: (d) => AlertDialog(
      backgroundColor: p.card,
      shape: const RoundedRectangleBorder(borderRadius: R.rLg),
      title: Text(
        ProfileCopy.stepGoalTitle,
        style: F.head.copyWith(color: p.ink),
      ),
      content: TextField(
        controller: ctl,
        autofocus: true,
        keyboardType: TextInputType.number,
        style: F.n24.copyWith(color: p.ink),
        cursorColor: C.accent,
        decoration: InputDecoration(
          suffixText: 'steps',
          suffixStyle: F.body.copyWith(color: p.ink2),
          enabledBorder: UnderlineInputBorder(
            borderSide: BorderSide(color: p.line),
          ),
          focusedBorder: const UnderlineInputBorder(
            borderSide: BorderSide(color: C.accent),
          ),
        ),
        onSubmitted: (v) => Navigator.of(d).pop(v),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(d).pop(),
          child: Text(
            ProfileCopy.cancel,
            style: F.body.copyWith(color: p.ink2),
          ),
        ),
        TextButton(
          onPressed: () => Navigator.of(d).pop(ctl.text),
          child: Text(
            ProfileCopy.save,
            style: F.body.copyWith(
              color: C.accent,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    ),
  );
  ctl.dispose();
  if (typed == null) return null;
  final v = int.tryParse(typed.replaceAll(RegExp(r'[,\s.]'), ''));
  if (v == null || v < 500 || v > 100000) {
    if (c.mounted) {
      ScaffoldMessenger.of(
        c,
      ).showSnackBar(const SnackBar(content: Text(ProfileCopy.stepGoalBad)));
    }
    return null;
  }
  return v;
}

/// "8h 35m" / "45m": the same form the Sleep and Today screens print.
String hoursMinutes(int minutes) => hm(minutes);

/// "10,000".
String groupThousands(int v) {
  final s = '$v';
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return b.toString();
}

class ProfileHomeView extends StatelessWidget {
  /// Null while the profile is still being read — the numbers are absent, not
  /// zero, and a zero rendered during a load is a wrong number on screen.
  final ProfileStats? stats;

  /// Live band / app state. Null (goldens) leaves the rows it feeds empty.
  final ProfileLive? live;

  /// Display units for height and weight. Null is metric, as stored.
  final UnitsController? units;

  final VoidCallback? onBack,
      onAbout,
      onHeartRate,
      onStepGoal,
      onWake,
      onToggleCycle,
      onToggleUnits,
      onHealth,
      onBackup;
  final VoidCallback? onDevices, onSettings, onExport, onCoach, onHelp;

  /// The doors that used to sit on Today (the coach chip, the briefing row and
  /// "Breakdown of your day"). Null hides the row.
  final VoidCallback? onCoachChat, onBriefing, onBreakdown;

  /// Rendered as the Me tab.
  final bool asTab;

  const ProfileHomeView({
    super.key,
    this.stats,
    this.live,
    this.units,
    this.asTab = false,
    this.onBack,
    this.onAbout,
    this.onHeartRate,
    this.onStepGoal,
    this.onWake,
    this.onToggleCycle,
    this.onToggleUnits,
    this.onHealth,
    this.onBackup,
    this.onCoachChat,
    this.onBriefing,
    this.onBreakdown,
    this.onDevices,
    this.onCoach,
    this.onSettings,
    this.onExport,
    this.onHelp,
  });

  static String _sexLabel(AppLocalizations? l, Object? sex) =>
      switch ('${sex ?? ''}'.toLowerCase()) {
        'm' || 'male' => l?.settingsSexMale ?? 'Male',
        'f' || 'female' => l?.settingsSexFemale ?? 'Female',
        'other' ||
        'nonbinary' => l?.settingsSexPreferNotToSay ?? 'Prefer not to say',
        _ => ProfileCopy.notSet,
      };

  static String _when(BuildContext c, DateTime at) {
    final now = DateTime.now();
    final time = formatClockMinute(at.hour * 60 + at.minute);
    final sameDay =
        at.year == now.year && at.month == now.month && at.day == now.day;
    if (sameDay) return time;
    final code = AppLocalizations.of(c)?.localeName ?? 'en';
    return '${localizedDate(at, code, pattern: 'd MMM')}, $time';
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    final s = stats;
    final lv = live;
    final u = units ?? UnitsController.seed(UnitSystem.metric);
    final body = s?.body ?? const <String, dynamic>{};
    // Nothing while a read is in flight (an empty value draws nothing), and a
    // word — never a bare dash — for a value that is absent: "Not yet" for
    // what is learned, "Not set" for what she types.
    const loading = '';
    String loaded(String? v) => s == null ? loading : (v ?? ProfileCopy.notSet);

    final age = (body['age'] as num?)?.round();
    final heightCm = body['height_cm'] as num?;
    final weightKg = body['weight_kg'] as num?;

    final maxSub = switch (s?.maxHrSource) {
      'tanaka' => ProfileCopy.maxHrAuto,
      'manual' => ProfileCopy.maxHrManual,
      'observed' || 'karvonen' => ProfileCopy.maxHrMeasured,
      _ =>
        s != null && s.maxHr == null && age == null
            ? ProfileCopy.maxHrNone
            : ProfileCopy.maxHrAuto,
    };

    final battery = lv?.battery;
    final wake = lv?.wakeToday;

    final (String healthValue, Color healthColour) = lv == null
        ? (loading, p.ink2)
        : !lv.healthOn
        ? (ProfileCopy.off, p.ink2)
        : switch (lv.healthState) {
            HealthLinkState.ready => (ProfileCopy.connected, C.recovery),
            HealthLinkState.needsPermission ||
            HealthLinkState.notInstalled ||
            HealthLinkState.needsUpdate => (
              ProfileCopy.needsPermission,
              C.stressHigh,
            ),
            _ => (ProfileCopy.on, p.ink2),
          };

    final (String backupValue, Color backupColour) = lv == null
        ? (loading, p.ink2)
        : lv.backup == BackupCadence.off
        ? (ProfileCopy.off, p.ink2)
        : lv.backupFailed
        ? (ProfileCopy.failed, C.stressHigh)
        : (ProfileCopy.on, C.recovery);

    return Scaffold(
      backgroundColor: p.page,
      body: SafeArea(
        child: Column(
          children: [
            // ── header: back · Profile · balance — pinned, so the way back is
            // always one tap away on a long page ──
            Padding(
              padding: const EdgeInsets.fromLTRB(
                S.x4 + 2,
                S.x2,
                S.x4 + 2,
                S.x2,
              ),
              child: Row(
                children: [
                  RoundBackButton(
                    onTap: onBack,
                    label: asTab ? (l?.tabToday ?? 'Today') : 'Back',
                  ),
                  Expanded(
                    child: Text(
                      l?.profileTitle ?? 'Profile',
                      textAlign: TextAlign.center,
                      style: F.head.copyWith(color: p.ink),
                    ),
                  ),
                  const SizedBox(width: S.tap),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                  S.x4 + 2,
                  S.x3,
                  S.x4 + 2,
                  S.x10,
                ),
                children: [
                  // ── avatar ──
                  Center(child: MeAvatar(name: s?.name)),
                  if ((s?.name ?? '').trim().isNotEmpty) ...[
                    const SizedBox(height: S.x3),
                    Text(
                      s!.name!.trim(),
                      textAlign: TextAlign.center,
                      style: F.t2.copyWith(color: p.ink),
                    ),
                  ],
                  const SizedBox(height: S.x2),

                  ProfileGroup(ProfileCopy.aboutYou, [
                    ProfileRow(
                      ProfileCopy.age,
                      value: s == null
                          ? loading
                          : age == null
                          ? ProfileCopy.notSet
                          : '$age',
                      onTap: onAbout,
                    ),
                    ProfileRow(
                      ProfileCopy.sex,
                      sub: ProfileCopy.sexSub,
                      value: s == null ? loading : _sexLabel(l, body['sex']),
                      onTap: onAbout,
                    ),
                    ProfileRow(
                      ProfileCopy.height,
                      value: loaded(u.height(heightCm)),
                      onTap: onAbout,
                    ),
                    ProfileRow(
                      ProfileCopy.weight,
                      value: loaded(
                        weightKg == null ? null : u.weight(weightKg),
                      ),
                      onTap: onAbout,
                    ),
                  ]),

                  ProfileGroup(ProfileCopy.heartRate, [
                    ProfileRow(
                      ProfileCopy.restingHr,
                      sub: ProfileCopy.restingHrSub,
                      value: s == null
                          ? loading
                          : s.restingHr == null
                          ? ProfileCopy.notYet
                          : '${s.restingHr} bpm',
                      numeric: true,
                      onTap: onHeartRate,
                    ),
                    ProfileRow(
                      ProfileCopy.maxHr,
                      sub: maxSub,
                      value: s == null
                          ? loading
                          : s.maxHr == null
                          ? ProfileCopy.notSet
                          : '${s.maxHr} bpm',
                      numeric: true,
                      onTap: onHeartRate,
                    ),
                  ]),

                  ProfileGroup(ProfileCopy.goals, [
                    ProfileRow(
                      ProfileCopy.dailySteps,
                      value: s?.stepGoal == null
                          ? loading
                          : groupThousands(s!.stepGoal!),
                      numeric: true,
                      onTap: s == null ? null : onStepGoal,
                    ),
                    ProfileRow(
                      ProfileCopy.sleepNeed,
                      sub: ProfileCopy.sleepNeedSub,
                      value: s == null
                          ? loading
                          : s.sleepNeedMin == null
                          ? ProfileCopy.notYet
                          : hoursMinutes(s.sleepNeedMin!),
                      numeric: true,
                    ),
                    if (lv?.hasBand ?? false)
                      ProfileRow(
                        ProfileCopy.wakeUp,
                        sub: ProfileCopy.wakeUpSub,
                        value: wake == null
                            ? ProfileCopy.off
                            : wake.enabled
                            ? formatClockMinute(wake.hour * 60 + wake.minute)
                            : ProfileCopy.off,
                        numeric: wake?.enabled ?? false,
                        onTap: onWake,
                      ),
                  ]),

                  ProfileGroup(ProfileCopy.optional, [
                    ProfileRow(
                      ProfileCopy.cycle,
                      sub: ProfileCopy.cycleSub,
                      toggled: lv?.cycleTracking ?? false,
                      onTap: lv == null ? null : onToggleCycle,
                    ),
                    ProfileRow(
                      ProfileCopy.units,
                      value: u.isImperial
                          ? ProfileCopy.imperial
                          : ProfileCopy.metric,
                      onTap: onToggleUnits,
                    ),
                  ]),

                  ProfileGroup(ProfileCopy.bandAndData, [
                    ProfileRow(
                      ProfileCopy.battery,
                      value: lv == null
                          ? loading
                          : battery == null
                          ? (lv.hasBand
                                ? ProfileCopy.unknown
                                : ProfileCopy.noBand)
                          : '${battery.$1.round()}%'
                                '${battery.$2 ? ' · ${ProfileCopy.charging}' : ''}',
                      valueColour: battery == null
                          ? null
                          : lowBattery(battery.$1, battery.$2)
                          ? C.recording
                          : C.recovery,
                      numeric: true,
                      onTap: onDevices,
                    ),
                    ProfileRow(
                      ProfileCopy.lastSynced,
                      value: lv == null
                          ? loading
                          : lv.lastSync == null
                          ? ProfileCopy.never
                          : _when(c, lv.lastSync!),
                      numeric: true,
                    ),
                    ProfileRow(
                      lv?.healthStore ?? 'Apple Health',
                      sub: ProfileCopy.healthSub(
                        lv?.healthStore ?? 'Apple Health',
                      ),
                      value: healthValue,
                      valueColour: healthColour,
                      onTap: onHealth,
                    ),
                    ProfileRow(
                      ProfileCopy.backup,
                      sub:
                          lv?.lastBackup == null ||
                              lv!.backup == BackupCadence.off
                          ? ProfileCopy.backupSub
                          : ProfileCopy.backupLast(_when(c, lv.lastBackup!)),
                      value: backupValue,
                      valueColour: backupColour,
                      onTap: onBackup,
                    ),
                    // The copy sent to the real Harry's private database (lib/backup/).
                    // Its own switch; the status line is the backup's own.
                    ValueListenableBuilder<BackupStatus>(
                      valueListenable: BackupService.instance.status,
                      builder: (_, s, _) {
                        final svc = BackupService.instance;
                        return ProfileRow(
                          ProfileCopy.privateBackup,
                          sub: s.label(),
                          toggled: svc.enabled,
                          onTap: svc.configured
                              ? () => svc.setEnabled(!svc.enabled)
                              : null,
                        );
                      },
                    ),
                  ]),

                  // ── every door the old Profile had ──
                  ProfileGroup(ProfileCopy.moreSettings, [
                    Builder(
                      builder: (c) {
                        return SetRow(
                          LucideIcons.watch,
                          C.blue,
                          l?.profileMyDevices ?? 'My devices',
                          sub: s == null
                              ? ''
                              : l?.profileSourcesCount(s.sources) ??
                                    '${s.sources} source${s.sources == 1 ? '' : 's'}',
                          onTap: onDevices,
                        );
                      },
                    ),
                    // THE ONLY DOOR TO THE COACH'S SETUP (via Connected apps): Home's
                    // sparkles button is gated on `coachReady`, so on a fresh install
                    // there is no other icon to find it behind.
                    // EmmaFit: Connected apps, Briefing and the coach are
                    // hidden until the coach is set up for Emma. Connected
                    // apps stays reachable from Settings > Advanced.
                    if (!kEmmaSimpleSettings) ...[
                    Builder(
                      builder: (c) => SetRow(
                        LucideIcons.plug,
                        C.purple,
                        uiText(c, 'Connected apps'),
                        sub: uiText(
                          c,
                          'AI coach, intervals.icu, weather, calendar, Hue',
                        ),
                        onTap: onCoach,
                      ),
                    ),
                    if (onBriefing != null)
                      SetRow(
                        LucideIcons.sparkles,
                        C.accent,
                        l?.homeBriefingTitle ?? 'Briefing',
                        onTap: onBriefing,
                      ),
                    if (onCoachChat != null)
                      Builder(
                        builder: (c) => SetRow(
                          LucideIcons.messageCircle,
                          C.accent,
                          coachReady(c)
                              ? (l?.homeAskCoach ?? 'Ask the coach')
                              : (l?.homeCoachSetUpChip ?? 'Set up the coach'),
                          onTap: onCoachChat,
                        ),
                      ),
                    ],
                    if (onBreakdown != null)
                      SetRow(
                        LucideIcons.chartGantt,
                        C.sleep,
                        l?.homeBreakdownTitle ?? 'Breakdown of your day',
                        sub: l?.homeBreakdownSubtitle ?? 'Hour by hour',
                        onTap: onBreakdown,
                      ),
                    SetRow(
                      LucideIcons.download,
                      C.green,
                      l?.profileExportRow ?? 'Export and backup',
                      sub:
                          l?.profileExportRowSub ??
                          'Spreadsheets, a full copy, and bringing history in',
                      onTap: onExport,
                    ),
                    SetRow(
                      LucideIcons.database,
                      C.green,
                      l?.profileStorage ?? 'Storage',
                      value: s?.storageBytes == null
                          ? ''
                          : formatBytes(s!.storageBytes!),
                      chevron: false,
                    ),
                    // EmmaFit: Language lives in Settings > Advanced.
                    if (!kEmmaSimpleSettings)
                    Builder(
                      builder: (c) => SetRow(
                        LucideIcons.languages,
                        C.blue,
                        AppLocalizations.of(c)?.profileLanguage ?? 'Language',
                        sub: _languageLabel(
                          c,
                          c.watch<LocaleController>().code,
                        ),
                        onTap: () => _pickLanguage(c),
                      ),
                    ),
                    SetRow(
                      LucideIcons.circleHelp,
                      C.blue,
                      l?.profileHelpRow ?? 'Help',
                      onTap: onHelp,
                    ),
                    SetRow(
                      LucideIcons.settings,
                      C.n500,
                      l?.profileSettingsRow ?? 'Settings',
                      sub:
                          l?.profileSettingsRowSub ??
                          'Band, app, data, privacy and advanced',
                      onTap: onSettings,
                    ),
                    // EmmaFit: the OpenStrap community rows (GitHub, Reddit,
                    // Discord, Sponsor) are hidden, not deleted. The source
                    // link lives in Settings > About as "Open source".
                    if (kShowCommunityLinks) ...[
                    SetRow.brand(
                      brandGlyph('assets/icons/github.svg'),
                      C.n500,
                      l?.profileGithubTitle ?? 'GitHub',
                      sub:
                          l?.profileGithubSub ??
                          'Please star and show your support — it helps '
                              'the project grow',
                      onTap: () => open3rdPartyLink(kGithubUrl),
                    ),
                    SetRow.brand(
                      brandGlyph('assets/icons/reddit.svg'),
                      C.orange,
                      l?.profileRedditTitle ?? 'Reddit',
                      sub:
                          l?.profileRedditSub ??
                          'Join r/OpenStrap — post your achievements, '
                              'questions, anything',
                      onTap: () => open3rdPartyLink(kRedditUrl),
                    ),
                    SetRow.brand(
                      brandGlyph('assets/icons/discord.svg'),
                      C.indigo,
                      l?.profileDiscordTitle ?? 'Discord',
                      sub:
                          l?.profileDiscordSub ??
                          'Hang out with other users and the people '
                              'building this',
                      onTap: () => open3rdPartyLink(kDiscordUrl),
                    ),
                    SetRow(
                      LucideIcons.heartHandshake,
                      C.pink,
                      l?.profileSponsorTitle ?? 'Sponsor',
                      sub:
                          l?.profileSponsorSub ??
                          'This is a free, open-source project — '
                              'sponsoring keeps it going',
                      onTap: () => open3rdPartyLink(kSponsorUrl),
                    ),
                    ],
                  ]),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The big Profile avatar: her initial in a blush-ringed circle, or — once
/// there is one — an image (her Memoji) in the same circle.
class MeAvatar extends StatelessWidget {
  final String? name;

  /// Drawn instead of the initial when set. Nothing supplies one yet.
  final ImageProvider? image;
  final double size;
  const MeAvatar({super.key, this.name, this.image, this.size = 104});

  @override
  Widget build(BuildContext c) {
    final initial = (name ?? '').trim();
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: C.avatarFill,
          border: Border.all(color: C.accent, width: 3),
          image: image == null
              ? null
              : DecorationImage(image: image!, fit: BoxFit.cover),
        ),
        child: image != null
            ? null
            : initial.isEmpty
            ? Icon(LucideIcons.user, size: size * .38, color: C.accent)
            : Text(
                initial.characters.first.toUpperCase(),
                style: F.n40.copyWith(color: C.accent),
              ),
      ),
    );
  }
}

/// A mock-up 05 group: a small uppercase heading over one card of rows,
/// hairline-separated.
class ProfileGroup extends StatelessWidget {
  final String title;
  final List<Widget> rows;
  const ProfileGroup(this.title, this.rows, {super.key});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Padding(
      padding: const EdgeInsets.only(top: S.x5 - 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(2, 0, 2, S.x2),
            child: Semantics(
              header: true,
              child: Text(
                title.toUpperCase(),
                style: F.cap.copyWith(
                  color: p.ink2,
                  fontWeight: FontWeight.w700,
                  letterSpacing: .52,
                ),
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: S.x4),
            decoration: BoxDecoration(
              color: p.card,
              borderRadius: const BorderRadius.all(Radius.circular(18)),
            ),
            foregroundDecoration: p.cardEdge(
                const BorderRadius.all(Radius.circular(18))),
            child: Column(
              children: [
                for (var i = 0; i < rows.length; i++) ...[
                  rows[i],
                  if (i < rows.length - 1) Divider(color: p.line, height: 1),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// One mock-up 05 row: label (+ hint) on the left, the value on the right.
/// [toggled] non-null draws a pill switch instead of a value.
class ProfileRow extends StatelessWidget {
  final String title;
  final String? sub, value;
  final Color? valueColour;
  final bool? toggled;

  /// Space Grotesk for the value: the brief puts every number in it.
  final bool numeric;
  final VoidCallback? onTap;

  const ProfileRow(
    this.title, {
    super.key,
    this.sub,
    this.value,
    this.valueColour,
    this.toggled,
    this.numeric = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final big = bigText(c);
    final on = toggled;
    final v = (value ?? '').isEmpty ? null : value;
    final valueStyle = (numeric ? F.n17 : F.body).copyWith(
      color: valueColour ?? p.ink2,
    );
    final valueText = v == null
        ? null
        : Text(v, style: valueStyle, textAlign: TextAlign.end);
    final state = on == null ? v : (on ? 'On' : 'Off');
    return Pressable(
      onTap: onTap,
      semanticLabel: [title, sub, state].whereType<String>().join('. '),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 52),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: S.x2 + 2),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(title, style: F.body.copyWith(color: p.ink)),
                    if (sub != null)
                      Text(sub!, style: F.hint.copyWith(color: p.ink3)),
                    // At accessibility sizes the value moves under the
                    // label, as SetRow's does, rather than off the edge.
                    if (big && valueText != null) ...[
                      const SizedBox(height: 2),
                      Text(v!, style: valueStyle),
                    ],
                  ],
                ),
              ),
              if (on != null) ...[
                const SizedBox(width: S.x3),
                _PillSwitch(on: on),
              ] else if (!big && valueText != null) ...[
                const SizedBox(width: S.x3),
                // Not a Flexible: beside the Expanded label that split the
                // row in half and left the value (and its chevron) stranded
                // short of the right edge. The label takes what the value
                // does not need; a long value wraps within half the screen.
                ConstrainedBox(
                  constraints: BoxConstraints(
                      maxWidth: MediaQuery.sizeOf(c).width * .5),
                  child: valueText,
                ),
              ],
              // Every value ends at the same right-hand line: a row that
              // opens nothing keeps the chevron's slot empty rather than
              // letting its value run 22 px further right than its neighbours'.
              if (on == null && onTap != null) ...[
                const SizedBox(width: S.x1 + 2),
                Icon(LucideIcons.chevronRight, size: 16, color: p.ink3),
              ] else if (on == null && !big && valueText != null)
                const SizedBox(width: S.x1 + 2 + 16),
            ],
          ),
        ),
      ),
    );
  }
}

class _PillSwitch extends StatelessWidget {
  final bool on;
  const _PillSwitch({required this.on});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return AnimatedContainer(
      duration: motion(c, Motion.base),
      width: 44,
      height: 26,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: on ? C.accent : p.track,
        borderRadius: R.rPill,
      ),
      child: AnimatedAlign(
        duration: motion(c, Motion.base),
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
    );
  }
}
