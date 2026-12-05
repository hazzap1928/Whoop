// backup_progress.dart — what has already been sent, so nothing is sent twice
// and nothing is lost.
//
// This is the backup's own bookkeeping and lives in its own small file. The
// app's database is never written to.
//
//   hr         15-minute stretch → the revision of that stretch last sent.
//              The app already bumps a revision whenever 1 Hz rows land in a
//              stretch, so history the band hands over late is picked up.
//   days       day → a signature of everything sent for that day (its stored
//              result, its figures, its sleep corrections) and the sleep
//              records that went with it.
//   workouts   workout id → a hash of what was sent.
//
// All of it belongs to ONE anonymous account ([userId]). If that account is
// ever lost and a new one made, the bookkeeping starts again from nothing so
// the new account receives the whole history.

import 'dart:convert';
import 'dart:io';

class DayProgress {
  String sig;
  int sentAtMs;
  List<String> sleepKeys;
  DayProgress(this.sig, this.sentAtMs, this.sleepKeys);

  Map<String, Object?> toJson() => {'s': sig, 't': sentAtMs, 'k': sleepKeys};

  static DayProgress? fromJson(Object? j) {
    if (j is! Map || j['s'] is! String) return null;
    return DayProgress(
      j['s'] as String,
      (j['t'] as num?)?.toInt() ?? 0,
      [for (final k in (j['k'] as List? ?? const [])) k.toString()],
    );
  }
}

class BackupProgress {
  String? userId;
  final Map<int, int> hr;
  final Map<String, DayProgress> days;
  final Map<String, String> workouts;

  /// The first full pass over the history has finished.
  bool backfillDone;
  int? lastSuccessMs;

  BackupProgress({
    this.userId,
    Map<int, int>? hr,
    Map<String, DayProgress>? days,
    Map<String, String>? workouts,
    this.backfillDone = false,
    this.lastSuccessMs,
  })  : hr = hr ?? {},
        days = days ?? {},
        workouts = workouts ?? {};

  Map<String, Object?> toJson() => {
        'v': 1,
        'user': userId,
        'hr': {for (final e in hr.entries) '${e.key}': e.value},
        'days': {for (final e in days.entries) e.key: e.value.toJson()},
        'workouts': workouts,
        'backfill_done': backfillDone,
        'last_success_ms': lastSuccessMs,
      };

  static BackupProgress fromJson(Object? j) {
    if (j is! Map) return BackupProgress();
    final p = BackupProgress(
      userId: j['user'] as String?,
      backfillDone: j['backfill_done'] == true,
      lastSuccessMs: (j['last_success_ms'] as num?)?.toInt(),
    );
    final hr = j['hr'];
    if (hr is Map) {
      for (final e in hr.entries) {
        final b = int.tryParse(e.key.toString());
        if (b != null && e.value is num) p.hr[b] = (e.value as num).toInt();
      }
    }
    final days = j['days'];
    if (days is Map) {
      for (final e in days.entries) {
        final d = DayProgress.fromJson(e.value);
        if (d != null) p.days[e.key.toString()] = d;
      }
    }
    final w = j['workouts'];
    if (w is Map) {
      for (final e in w.entries) {
        p.workouts[e.key.toString()] = e.value.toString();
      }
    }
    return p;
  }
}

/// Where [BackupProgress] is kept between runs.
abstract class BackupProgressStore {
  Future<BackupProgress> load();
  Future<void> save(BackupProgress progress);
}

/// In memory only (tests).
class MemoryBackupProgressStore implements BackupProgressStore {
  String? _json;
  int saves = 0;

  @override
  Future<BackupProgress> load() async => _json == null
      ? BackupProgress()
      : BackupProgress.fromJson(jsonDecode(_json!));

  @override
  Future<void> save(BackupProgress progress) async {
    saves++;
    _json = jsonEncode(progress.toJson());
  }
}

/// One JSON file. Written to a sibling and renamed, so a kill mid-write
/// leaves the previous copy. An unreadable file is treated as empty: the
/// worst case is that rows are sent again, and every send is an upsert.
class FileBackupProgressStore implements BackupProgressStore {
  final Future<File> Function() file;
  FileBackupProgressStore(this.file);

  @override
  Future<BackupProgress> load() async {
    try {
      final f = await file();
      if (!await f.exists()) return BackupProgress();
      return BackupProgress.fromJson(jsonDecode(await f.readAsString()));
    } catch (_) {
      return BackupProgress();
    }
  }

  @override
  Future<void> save(BackupProgress progress) async {
    final f = await file();
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(jsonEncode(progress.toJson()), flush: true);
    await tmp.rename(f.path);
  }
}
