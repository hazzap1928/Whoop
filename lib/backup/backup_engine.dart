// backup_engine.dart — one backup run, start to finish.
//
// A run NEVER throws: every step is caught, written into the run's report
// and (when it can be) into the remote run log. Nothing here is awaited by
// the UI or the Bluetooth path; the service starts a run and lets it go.
//
// Order of a run:
//   1. Off, or no internet → stop, nothing is contacted.
//   2. Sign in (anonymous, kept between runs).
//   3. Read the real Harry's remote off-switch. False → upload nothing.
//   4. Heart-rate minutes, then workouts, then days and sleeps: oldest
//      first, in batches of at most [kBackupBatchRows] rows. After each
//      batch lands, what it covered is saved, so a run that is cut short
//      picks up exactly where it stopped and nothing is sent twice.
//   5. One row in the remote run log, whether or not anything was uploaded.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:clock/clock.dart';

import '../data/day_label.dart';
import 'backup_guard.dart';
import 'backup_progress.dart';
import 'backup_reader.dart';
import 'backup_remote.dart';

const int kBackupBatchRows = 500;

/// A day's stored result is ~100 KB, so a batch of days is also capped by
/// size long before it reaches 500 rows.
const int kBackupBatchBytes = 1500000;

/// A day that is still being recalculated changes on every band sync. It is
/// re-sent at most this often; the finished day always goes straight away.
const Duration kBackupOpenDayGap = Duration(minutes: 30);

class BackupRunReport {
  final String trigger;
  BackupRunReport(this.trigger);

  /// Why nothing was contacted: 'off' or 'offline'. Null when the run ran.
  String? skipped;
  bool offline = false;
  bool? remoteEnabled;
  bool logged = false;
  String? stopped;
  final Map<String, int> sent = {
    'hr_minute': 0,
    'day': 0,
    'sleep': 0,
    'workout': 0,
  };
  final Map<String, int> bytes = {'hr_minute': 0, 'records': 0};
  int dayPayloadBytes = 0, dayPayloadMax = 0;
  int privateWorkouts = 0, droppedFields = 0, pendingLeft = 0;
  final List<String> errors = [];
  int durationMs = 0;

  bool get ok => skipped == null && errors.isEmpty && stopped == null;

  void fail(String where, Object e) {
    final s = '$where: $e';
    errors.add(s.length > 300 ? s.substring(0, 300) : s);
    if (e is SocketException ||
        e is TimeoutException ||
        RegExp('SocketException|Failed host lookup|ClientException|'
                'Connection (closed|refused|reset)|AuthRetryableFetch')
            .hasMatch('$e')) {
      offline = true;
    }
  }
}

class BackupEngine {
  final BackupReader reader;
  final BackupRemote remote;
  final BackupProgressStore store;

  /// The user's switch. Read before every upload, so Off stops a run that is
  /// already under way.
  final bool Function() enabled;
  final Future<bool> Function() online;

  /// The sleep score the Sleep tab shows, per day (it is worked out when a
  /// screen draws, not stored).
  final Future<Map<String, Map<String, Object?>>> Function()? sleepScores;

  /// App version, OS version and recent sync / engine error lines.
  final Future<Map<String, Object?>> Function()? appFacts;

  /// 0..1 through everything there is to send.
  final void Function(double fraction)? onProgress;

  BackupEngine({
    required this.reader,
    required this.remote,
    required this.store,
    required this.enabled,
    required this.online,
    this.sleepScores,
    this.appFacts,
    this.onProgress,
  });

  Future<BackupRunReport> run({
    String trigger = 'manual',
    Duration? budget,
    bool force = false,
  }) async {
    final report = BackupRunReport(trigger);
    final started = clock.now();
    final deadline = budget == null ? null : started.add(budget);
    String? stop() => !enabled()
        ? 'switched off'
        : deadline != null && clock.now().isAfter(deadline)
            ? 'out of time'
            : null;
    try {
      if (!enabled()) return report..skipped = 'off';
      if (!await online()) {
        return report
          ..skipped = 'offline'
          ..offline = true;
      }
      var p = await store.load();
      final String uid;
      try {
        uid = await remote.ensureSignedIn();
      } catch (e) {
        report.fail('sign-in', e);
        return report;
      }
      // A different account has none of this history yet.
      if (p.userId != uid) p = BackupProgress(userId: uid);

      try {
        report.remoteEnabled = await remote.fetchEnabled();
      } catch (e) {
        report.fail('app_config', e); // cannot tell → upload nothing
      }

      if (report.remoteEnabled == true) {
        final run = _Run(this, p, uid, report, stop, force);
        await run.all();
        if (report.errors.isEmpty && report.stopped == null) {
          p.lastSuccessMs = clock.now().millisecondsSinceEpoch;
          if (report.pendingLeft == 0) p.backfillDone = true;
        }
      }

      report.durationMs = clock.now().difference(started).inMilliseconds;
      if (enabled()) {
        try {
          await remote.insertSyncLog(uid, await _logRow(report, p));
          report.logged = true;
        } catch (e) {
          report.fail('sync_log', e);
        }
      }
      try {
        await store.save(p);
      } catch (e) {
        report.fail('progress', e);
      }
    } catch (e) {
      report.fail('run', e);
    }
    report.durationMs = clock.now().difference(started).inMilliseconds;
    return report;
  }

  Future<Map<String, Object?>> _logRow(
      BackupRunReport r, BackupProgress p) async {
    Map<String, Object?> app = const {}, device = const {};
    try {
      app = await appFacts?.call() ?? const {};
    } catch (e) {
      app = {'app_facts_error': '$e'};
    }
    try {
      device = await reader.deviceFacts();
    } catch (e) {
      device = {'device_facts_error': '$e'};
    }
    return sanitizeForBackup({
      'trigger': r.trigger,
      ...app,
      'algo_version': reader.algoVersion,
      ...device,
      'remote_enabled': r.remoteEnabled,
      'rows_sent': r.sent,
      'bytes_sent': r.bytes,
      'day_payload_bytes': {
        'total': r.dayPayloadBytes,
        'largest': r.dayPayloadMax,
      },
      'private_workouts_left_out': r.privateWorkouts,
      'fields_dropped_by_guard': r.droppedFields,
      'still_to_send': r.pendingLeft,
      'history_done': p.backfillDone,
      'stopped': r.stopped,
      'duration_ms': r.durationMs,
      'errors': r.errors,
    }).value as Map<String, Object?>;
  }
}

/// The uploading part of one run.
class _Run {
  final BackupEngine e;
  final BackupProgress p;
  final String uid;
  final BackupRunReport report;
  final String? Function() stop;
  final bool force;
  _Run(this.e, this.p, this.uid, this.report, this.stop, this.force);

  int _total = 0, _done = 0;

  void _tick([int n = 1]) {
    _done += n;
    if (_total > 0) e.onProgress?.call((_done / _total).clamp(0.0, 1.0));
  }

  /// True when the run has to end here.
  bool _halt() {
    final why = stop();
    if (why != null) report.stopped ??= why;
    return why != null;
  }

  Future<void> all() async {
    // Read everything that might be pending first, so progress is a share of
    // the whole job and not of one table.
    Map<int, int> buckets = const {};
    ({Map<String, Map<String, Object?>> rows, int private}) workouts =
        (rows: const {}, private: 0);
    List<DayHead> heads = const [];
    DayExtras extras = DayExtras();
    Map<String, Map<String, Object?>> scores = const {};
    Future<void> read(String what, Future<void> Function() f) async {
      try {
        await f();
      } catch (err) {
        report.fail('read $what', err);
      }
    }

    await read('hr', () async => buckets = await e.reader.hrBuckets());
    await read('workouts', () async => workouts = await e.reader.workouts());
    await read('days', () async {
      heads = await e.reader.dayHeads();
      extras = await e.reader.dayExtras();
    });
    // The score is an extra: without it the day still goes.
    try {
      scores = await e.sleepScores?.call() ?? const {};
    } catch (err) {
      report.fail('sleep score', err);
    }

    final hrPending = [
      for (final b in buckets.entries)
        if (p.hr[b.key] != b.value) b,
    ];
    final clean = {
      for (final w in workouts.rows.entries) w.key: _clean(w.value),
    };
    final workoutPending = <String, Object?>{
      for (final w in clean.entries)
        if (p.workouts[w.key] != shortHash(w.value)) w.key: w.value,
      // Gone from the phone (deleted, or made private): say so, since the
      // far end cannot delete.
      for (final id in p.workouts.keys)
        if (!clean.containsKey(id) && p.workouts[id] != 'deleted')
          id: {'deleted': true},
    };
    report.privateWorkouts = workouts.private;
    final now = clock.now().millisecondsSinceEpoch;
    final sigs = <String, String>{};
    final dayPending = <DayHead>[];
    for (final h in heads) {
      final sig = '${h.sig}|${shortHash([
            extras.series[h.day],
            extras.methods[h.day],
            extras.overrides[h.day],
            extras.naps[h.day],
          ])}';
      // The sleep score is NOT part of the signature: it is worked out from
      // a recent window, so an old night's would "change" as it aged out and
      // re-send the whole day. It rides along whenever the day goes.
      final prev = p.days[h.day];
      if (prev?.sig == sig) continue;
      if (prev != null &&
          !h.finalized &&
          !force &&
          now - prev.sentAtMs < kBackupOpenDayGap.inMilliseconds) {
        continue; // still being recalculated; goes on a later run
      }
      sigs[h.day] = sig;
      dayPending.add(h);
    }
    final already = buckets.length - hrPending.length + heads.length -
        dayPending.length + clean.length -
        workoutPending.keys.where(clean.containsKey).length;
    _total = buckets.length + heads.length + clean.length;
    _done = already;
    report.pendingLeft =
        hrPending.length + workoutPending.length + dayPending.length;
    _tick(0);

    Future<void> step(String what, Future<void> Function() f) async {
      if (_halt()) return;
      try {
        await f();
      } catch (err) {
        report.fail(what, err); // this table waits for the next run
      }
    }

    // Heart rate that has left the phone needs no bookkeeping any more.
    if (buckets.isNotEmpty) p.hr.removeWhere((b, _) => !buckets.containsKey(b));
    await step('hr_minute', () => _hr(hrPending));
    await step('workout', () => _workouts(workoutPending));
    await step('day', () => _days(dayPending, sigs, extras, scores));
  }

  Map<String, Object?> _clean(Object? data) {
    final s = sanitizeForBackup(data);
    report.droppedFields += s.dropped;
    return s.value as Map<String, Object?>;
  }

  Future<void> _save() async {
    try {
      await e.store.save(p);
    } catch (err) {
      report.fail('progress', err);
    }
  }

  Future<void> _hr(List<MapEntry<int, int>> pending) async {
    var rows = <Map<String, Object?>>[];
    var marks = <int, int>{};
    Future<void> flush() async {
      if (marks.isEmpty) return;
      if (rows.isNotEmpty) {
        await e.remote.upsertHr(uid, rows);
        report.sent['hr_minute'] = report.sent['hr_minute']! + rows.length;
        report.bytes['hr_minute'] =
            report.bytes['hr_minute']! + utf8.encode(jsonEncode(rows)).length;
      }
      p.hr.addAll(marks);
      report.pendingLeft -= marks.length;
      _tick(marks.length);
      await _save();
      rows = [];
      marks = {};
    }

    for (final b in pending) {
      if (_halt()) break;
      final minutes = await e.reader.hrMinutes(b.key);
      if (rows.length + minutes.length > kBackupBatchRows) await flush();
      rows.addAll(minutes);
      marks[b.key] = b.value;
    }
    if (stop() != 'switched off') await flush();
  }

  Future<void> _workouts(Map<String, Object?> pending) async {
    final ids = pending.keys.toList();
    for (var i = 0; i < ids.length; i += kBackupBatchRows) {
      if (_halt()) return;
      final part = ids.skip(i).take(kBackupBatchRows).toList();
      final at = clock.now().toUtc().toIso8601String();
      final rows = [
        for (final id in part)
          {
            'kind': 'workout',
            'key': id,
            'day': _dayOf((pending[id] as Map)['start']),
            'data': pending[id],
            'algo_version': '${e.reader.algoVersion}',
            'updated_at': at,
          },
      ];
      await e.remote.upsertRecords(uid, rows);
      report.bytes['records'] =
          report.bytes['records']! + utf8.encode(jsonEncode(rows)).length;
      for (final id in part) {
        final gone = (pending[id] as Map)['deleted'] == true;
        p.workouts[id] = gone ? 'deleted' : shortHash(pending[id]);
        if (!gone) {
          report.sent['workout'] = report.sent['workout']! + 1;
          _tick();
        }
      }
      report.pendingLeft -= part.length;
      await _save();
    }
  }

  /// The local calendar day a workout started on.
  String? _dayOf(Object? startIso) {
    final t = startIso is String ? DateTime.tryParse(startIso) : null;
    return t == null ? null : dayLabelOf(t.toLocal());
  }

  Future<void> _days(
    List<DayHead> pending,
    Map<String, String> sigs,
    DayExtras extras,
    Map<String, Map<String, Object?>> scores,
  ) async {
    var rows = <Map<String, Object?>>[];
    var size = 0;
    var marks = <String, DayProgress>{};
    Future<void> flush() async {
      if (marks.isEmpty) return;
      if (rows.isNotEmpty) {
        await e.remote.upsertRecords(uid, rows);
        for (final r in rows) {
          if ((r['data'] as Map)['deleted'] == true) continue;
          final k = r['kind'] as String;
          report.sent[k] = report.sent[k]! + 1;
        }
        report.bytes['records'] = report.bytes['records']! + size;
      }
      p.days.addAll(marks);
      report.pendingLeft -= marks.length;
      _tick(marks.length);
      await _save();
      rows = [];
      size = 0;
      marks = {};
    }

    for (final h in pending) {
      if (_halt()) break;
      final at = clock.now();
      final recs = [
        for (final r in await e.reader.dayRecords(
          h,
          extras,
          sleepScore: scores[h.day],
          updatedAt: at.toUtc().toIso8601String(),
        ))
          {...r, 'data': _clean(r['data'])},
      ];
      final sleepKeys = [
        for (final r in recs)
          if (r['kind'] == 'sleep') r['key'] as String,
      ];
      // A sleep sent earlier that no longer exists (a nap she removed).
      for (final k in p.days[h.day]?.sleepKeys ?? const <String>[]) {
        if (sleepKeys.contains(k)) continue;
        recs.add({
          'kind': 'sleep',
          'key': k,
          'day': h.day,
          'data': {'deleted': true},
          'algo_version': '${h.algoVersion}',
          'updated_at': at.toUtc().toIso8601String(),
        });
      }
      final bytes = utf8.encode(jsonEncode(recs)).length;
      if (rows.isNotEmpty &&
          (rows.length + recs.length > kBackupBatchRows ||
              size + bytes > kBackupBatchBytes)) {
        await flush();
      }
      rows.addAll(recs);
      size += bytes;
      final dayBytes = recs.isEmpty
          ? 0
          : utf8.encode(jsonEncode(recs.first['data'])).length;
      report.dayPayloadBytes += dayBytes;
      if (dayBytes > report.dayPayloadMax) report.dayPayloadMax = dayBytes;
      marks[h.day] =
          DayProgress(sigs[h.day]!, at.millisecondsSinceEpoch, sleepKeys);
    }
    if (stop() != 'switched off') await flush();
  }
}
