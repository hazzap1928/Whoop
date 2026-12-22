// backup_service.dart — when the private backup runs, and what Settings says.
//
// Completely separate from band sync. It LISTENS for "results changed" (the
// signal every band sync and every recalculation already ends with) and for
// the app coming to the front, and starts a run in the background. Nothing
// here is awaited by the UI or the Bluetooth path, and a run never throws.
//
//   * The backup contacts nothing until she has tapped "Yes, back up" (or
//     turned the switch on in Settings). Not the sign-in, not the run log.
//     (Harry, the AI coach, has his own switch and is on by default: if she
//     uses him first, he makes the shared anonymous sign-in. That sends no
//     band data to the backup. See supabase_gateway.dart.)
//   * Off stops uploads straight away, including a run already under way.
//     Nothing is deleted.
//   * One run at a time. Automatic runs are at most [kBackupMinGap] apart.

import 'dart:async';
import 'dart:io';

import 'package:clock/clock.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/widgets.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

import '../compute/derivation_engine.dart' show kAlgoVersion;
import '../data/db.dart';
import '../data/local_repository.dart';
import '../state/app_state.dart';
import '../state/prefs.dart';
import '../ui2/sleep_score_book.dart';
import 'backup_config.dart';
import 'backup_engine.dart';
import 'backup_progress.dart';
import 'backup_reader.dart';
import 'backup_remote.dart';

const Duration kBackupMinGap = Duration(minutes: 5);

/// How long a run may take inside an iOS background wake.
const Duration kBackupBackgroundBudget = Duration(seconds: 20);

/// "Not now" is asked again once, this long after the first time.
const Duration kBackupAskAgainAfter = Duration(days: 3);

enum BackupPhase { notSetUp, off, waiting, history, backedUp }

@immutable
class BackupStatus {
  final BackupPhase phase;
  final int percent;
  final DateTime? at;
  const BackupStatus(this.phase, {this.percent = 0, this.at});

  /// The line under "Private backup" in Settings.
  String label([DateTime? now]) {
    switch (phase) {
      case BackupPhase.notSetUp:
        return "Backup isn't set up in this build";
      case BackupPhase.off:
        return 'Off';
      case BackupPhase.waiting:
        return 'Waiting for internet';
      case BackupPhase.history:
        return 'Backing up history: $percent%';
      case BackupPhase.backedUp:
        final d = (now ?? clock.now()).difference(at!);
        String n(int v, String unit) => '$v $unit${v == 1 ? '' : 's'} ago';
        if (d.inMinutes < 1) return 'Backed up just now';
        if (d.inHours < 1) return 'Backed up ${n(d.inMinutes, 'minute')}';
        if (d.inDays < 1) return 'Backed up ${n(d.inHours, 'hour')}';
        return 'Backed up ${n(d.inDays, 'day')}';
    }
  }
}

// ── consent ────────────────────────────────────────────────────────────────

const _kEnabled = 'backup.enabled';
const _kAnswered = 'backup.answered';
const _kAskCount = 'backup.ask_count';
const _kAskedAt = 'backup.asked_at_ms';

/// Whether the one-time question should be shown now. Pure, so the rule is a
/// test: never before a band is paired, never in a build with no backup,
/// never once she has answered or used the Settings switch; after "Not now",
/// once more [kBackupAskAgainAfter] later, then never.
bool shouldAskBackupConsent({
  required bool configured,
  required bool paired,
  required bool answered,
  required int askCount,
  required int askedAtMs,
  required DateTime now,
}) {
  if (!configured || !paired || answered) return false;
  if (askCount == 0) return true;
  if (askCount > 1) return false;
  return now.millisecondsSinceEpoch - askedAtMs >=
      kBackupAskAgainAfter.inMilliseconds;
}

class BackupService with WidgetsBindingObserver {
  BackupService._();
  static final BackupService instance = BackupService._();

  BackupConfig config = BackupConfig.fromBuild;
  late final ValueNotifier<BackupStatus> status = ValueNotifier(BackupStatus(
      configured ? BackupPhase.off : BackupPhase.notSetUp));

  AppState? _app;
  BackupEngine? _engine;
  BackupProgressStore? _store;
  Future<void>? _running;
  Timer? _later;
  DateTime? _lastRun;
  bool _offline = false;
  int _percent = 0;
  BackupProgress? _progress;

  bool get configured => config.isSet;
  bool get enabled => configured && Prefs.getBool(_kEnabled, false);

  /// Called once the app is up. Never throws, never blocks.
  void start(AppState app) {
    if (_app != null) return;
    _app = app;
    _refreshStatus();
    if (!configured) return;
    app.insightsRevision.addListener(() => kick('results'));
    WidgetsBinding.instance.addObserver(this);
    unawaited(_loadProgress().then((_) => kick('open')));
  }

  /// Bumped each time the app comes to the front (the consent question
  /// listens, so "ask again after 3 days" does not wait for a cold start).
  final ValueNotifier<int> resumed = ValueNotifier(0);

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    resumed.value++;
    kick('resume');
  }

  // ── consent ──────────────────────────────────────────────────────────────

  bool shouldAskConsent({required bool paired}) => shouldAskBackupConsent(
        configured: configured,
        paired: paired,
        answered: Prefs.getBool(_kAnswered, false),
        askCount: Prefs.getInt(_kAskCount, 0),
        askedAtMs: Prefs.getInt(_kAskedAt, 0),
        now: clock.now(),
      );

  /// "Yes, back up" (true) or "Not now" (false) on the consent screen.
  void answerConsent(bool yes) {
    if (yes) {
      setEnabled(true);
    } else {
      Prefs.setInt(_kAskCount, Prefs.getInt(_kAskCount, 0) + 1);
      Prefs.setInt(_kAskedAt, clock.now().millisecondsSinceEpoch);
    }
  }

  /// The Settings switch. Using it either way is an answer: she is not asked
  /// again.
  void setEnabled(bool on) {
    if (!configured) return;
    Prefs.setBool(_kAnswered, true);
    Prefs.setBool(_kEnabled, on);
    _refreshStatus();
    if (on) kick('switched on', force: true);
  }

  // ── running ──────────────────────────────────────────────────────────────

  /// Ask for a run. Returns at once.
  void kick(String trigger, {bool force = false}) {
    if (!enabled || _running != null) return;
    final last = _lastRun;
    final wait = last == null || force
        ? Duration.zero
        : kBackupMinGap - clock.now().difference(last);
    _later?.cancel();
    if (wait > Duration.zero) {
      _later = Timer(wait, () => kick(trigger));
      return;
    }
    unawaited(_run(trigger, force: force));
  }

  /// For the iOS background task: one short run, awaited so the task does not
  /// end under it. Safe to call when the backup is off or not set up.
  Future<void> runInBackground() async {
    if (!enabled) return;
    // The budget stops the run between batches; the timeout is the backstop
    // for a single request that hangs, so the wake always ends on time.
    await (_running ?? _run('background', budget: kBackupBackgroundBudget))
        .timeout(kBackupBackgroundBudget + const Duration(seconds: 5),
            onTimeout: () {});
  }

  Future<void> _run(String trigger, {bool force = false, Duration? budget}) {
    final done = () async {
      try {
        final report = await _engineFor()
            .run(trigger: trigger, force: force, budget: budget);
        _offline = report.offline;
        debugPrint('[backup] $trigger: sent ${report.sent} '
            'in ${report.durationMs} ms'
            '${report.errors.isEmpty ? '' : ' errors ${report.errors}'}');
        await _loadProgress();
      } catch (e) {
        debugPrint('[backup] run failed (ignored): $e');
      } finally {
        _lastRun = clock.now();
        _running = null;
        _refreshStatus();
      }
    }();
    _running = done;
    _refreshStatus();
    return done;
  }

  BackupProgressStore _storeFor() =>
      _store ??= FileBackupProgressStore(() async => File(
          '${(await getApplicationSupportDirectory()).path}/private_backup.json'));

  Future<void> _loadProgress() async {
    try {
      _progress = await _storeFor().load();
    } catch (_) {}
    _refreshStatus();
  }

  BackupEngine _engineFor() => _engine ??= BackupEngine(
        reader: BackupReader(
            db: () => LocalDb.instance, algoVersion: kAlgoVersion),
        remote: SupabaseBackupRemote(),
        store: _storeFor(),
        enabled: () => enabled,
        online: _online,
        sleepScores: _sleepScores,
        appFacts: _appFacts,
        onProgress: (f) {
          _percent = (f * 100).floor();
          _refreshStatus();
        },
      );

  static Future<bool> _online() async {
    try {
      final r = await Connectivity().checkConnectivity();
      return r.any((c) => c != ConnectivityResult.none);
    } catch (_) {
      return true; // cannot tell: let the request itself find out
    }
  }

  Future<Map<String, Map<String, Object?>>> _sleepScores() async {
    final LocalRepository? repo = _app?.repo;
    if (repo == null) return const {};
    final book = await SleepScoreBook.load(repo);
    final out = <String, Map<String, Object?>>{};
    for (final day in book.asleep.keys) {
      final s = book.scoreFor(day);
      if (s == null) continue;
      out[day] = {
        'score': s.score,
        'estimate': s.estimate,
        'asleep_min': s.asleepMin,
        'need_min': s.needMin,
        'need_is_default': s.needIsDefault,
        'parts': {for (final p in s.parts) p.kind.name: p.value},
      };
    }
    return out;
  }

  static final _errorLine =
      RegExp('fail|error|exception|quarantin|timed out', caseSensitive: false);
  static final _uuid = RegExp(r'[0-9A-Fa-f]{8}-[0-9A-Fa-f-]{27}');

  Future<Map<String, Object?>> _appFacts() async {
    final info = await PackageInfo.fromPlatform();
    return {
      'app_version': info.version,
      'app_build': info.buildNumber,
      'os': '${Platform.operatingSystem} ${Platform.operatingSystemVersion}',
      // The newest band-sync / engine lines that report a problem. Lines from
      // the coach, the journal, Apple Health and GPS are never included.
      'app_errors': [
        for (final l in (_app?.logLines ?? const <String>[])
            .where((l) =>
                _errorLine.hasMatch(l) &&
                !RegExp(r'^\[(ai|coach|journal|health|gps|cycle)',
                        caseSensitive: false)
                    .hasMatch(l))
            .take(10))
          _short(l.replaceAll(_uuid, '<id>')),
      ],
    };
  }

  static String _short(String s) => s.length > 200 ? s.substring(0, 200) : s;

  void _refreshStatus() {
    final p = _progress;
    final BackupStatus s;
    if (!configured) {
      s = const BackupStatus(BackupPhase.notSetUp);
    } else if (!enabled) {
      s = const BackupStatus(BackupPhase.off);
    } else if (_offline) {
      s = const BackupStatus(BackupPhase.waiting);
    } else if (p != null && p.backfillDone && p.lastSuccessMs != null) {
      s = BackupStatus(BackupPhase.backedUp,
          at: DateTime.fromMillisecondsSinceEpoch(p.lastSuccessMs!));
    } else {
      s = BackupStatus(BackupPhase.history, percent: _percent);
    }
    status.value = s;
  }
}
