// The private backup (lib/backup/). No network: the far end is a fake, the
// database is in memory.

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/backup/backup_config.dart';
import 'package:openstrap_edge/backup/backup_engine.dart';
import 'package:openstrap_edge/backup/backup_guard.dart';
import 'package:openstrap_edge/backup/backup_progress.dart';
import 'package:openstrap_edge/backup/backup_reader.dart';
import 'package:openstrap_edge/backup/backup_remote.dart';
import 'package:openstrap_edge/backup/backup_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class FakeRemote implements BackupRemote {
  String user = 'user-1';
  bool remoteEnabled = true;

  /// Throw on the Nth upsert call (1-based), once.
  int? failOnUpsert;
  bool failSignIn = false;
  int upserts = 0;
  final hr = <String, Map<String, Object?>>{};
  final records = <String, Map<String, Object?>>{};
  final batches = <int>[];
  final log = <Map<String, Object?>>[];

  void _maybeFail() {
    upserts++;
    if (failOnUpsert == upserts) throw Exception('boom');
  }

  @override
  Future<String> ensureSignedIn() async {
    if (failSignIn) throw Exception('no sign-in');
    return user;
  }

  @override
  Future<bool> fetchEnabled() async => remoteEnabled;

  @override
  Future<void> upsertHr(String userId, List<Map<String, Object?>> rows) async {
    _maybeFail();
    batches.add(rows.length);
    for (final r in rows) {
      hr['$userId|${r['ts']}'] = r;
    }
  }

  @override
  Future<void> upsertRecords(
      String userId, List<Map<String, Object?>> rows) async {
    _maybeFail();
    batches.add(rows.length);
    for (final r in rows) {
      records['$userId|${r['kind']}|${r['key']}'] = r;
    }
  }

  @override
  Future<void> insertSyncLog(String userId, Map<String, Object?> data) async {
    log.add(data);
  }
}

const _t0 = 1796256000; // a multiple of 900

Future<Database> _db() async {
  sqfliteFfiInit();
  final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
  for (final sql in [
    "CREATE TABLE decoded_onehz (device_id TEXT NOT NULL DEFAULT '', "
        'ts_ms INTEGER, rec_ts INTEGER, hr INTEGER)',
    'CREATE TABLE input_rev (bucket INTEGER PRIMARY KEY, rev INTEGER NOT NULL)',
    'CREATE TABLE day_result (day_id TEXT, algo_version INTEGER, '
        "payload_json TEXT, window_json TEXT DEFAULT '{}', computed_at INTEGER, "
        'finalized INTEGER DEFAULT 0, skipped INTEGER DEFAULT 0, '
        'partial INTEGER DEFAULT 0, imported INTEGER DEFAULT 0)',
    'CREATE TABLE metric_series (date TEXT, key TEXT, value REAL)',
    'CREATE TABLE metric_method (date TEXT, key TEXT, method TEXT, '
        'family TEXT, class TEXT)',
    'CREATE TABLE sleep_override (day_id TEXT, onset_ts INTEGER, '
        'offset_ts INTEGER, source TEXT, created_at INTEGER)',
    'CREATE TABLE sleep_nap (day_id TEXT, start_ts INTEGER, end_ts INTEGER, '
        'source TEXT, created_at INTEGER)',
    'CREATE TABLE sessions (id TEXT, type TEXT, status TEXT, start_ts INTEGER, '
        'end_ts INTEGER, duration_min INTEGER, strain REAL, avg_hr INTEGER, '
        'max_hr INTEGER, zone_min_json TEXT, calories REAL, steps INTEGER, '
        'cadence_spm INTEGER, hrr_bpm REAL, rpe REAL, vo2max_estimate REAL, '
        'source TEXT, device_family TEXT, private INTEGER DEFAULT 0, '
        'trace_json TEXT)',
    'CREATE TABLE band_battery (ts INTEGER, battery_pct REAL)',
    'CREATE TABLE sync_cursor (name TEXT, value TEXT, updated_at INTEGER)',
    // On the never-send list: present so a test can prove they are not read.
    'CREATE TABLE workout_route (id TEXT, lat REAL, lon REAL)',
    'CREATE TABLE journal (date TEXT, note TEXT)',
  ]) {
    await db.execute(sql);
  }
  return db;
}

/// [minutes] minutes of 1 Hz-ish heart rate (2 samples a minute) from [_t0].
Future<void> _addHr(Database db, int minutes, {int from = 0}) async {
  final b = db.batch();
  for (var m = from; m < from + minutes; m++) {
    for (final s in [0, 30]) {
      final ts = _t0 + m * 60 + s;
      b.insert('decoded_onehz', {'rec_ts': ts, 'ts_ms': ts * 1000, 'hr': 60 + s});
    }
    b.rawInsert(
        'INSERT INTO input_rev(bucket, rev) VALUES(?, 1) '
        'ON CONFLICT(bucket) DO UPDATE SET rev = rev + 1',
        [(_t0 + m * 60) ~/ 900]);
  }
  await b.commit(noResult: true);
}

Future<void> _addDay(Database db, String day,
    {Map<String, Object?> extra = const {}, bool finalized = true}) async {
  await db.insert('day_result', {
    'day_id': day,
    'algo_version': 143,
    'computed_at': 1796300000000,
    'finalized': finalized ? 1 : 0,
    'payload_json': jsonEncode({
      'date': day,
      'scalars': {'readiness': 71, 'strain': 9.5},
      'sleep': {
        'accounting': {
          'value': {
            'tst_sec': 25200,
            'in_bed_sec': 28800,
            'efficiency_pct': 87.5,
            'light_sec': 14400,
            'deep_sec': 5400,
            'rem_sec': 5400,
          },
          'confidence': .6,
        },
        'window': {
          'value': {'onset_ms': 1796250000000.0, 'offset_ms': 1796278800000.0},
        },
      },
      'series': {
        'hypnogram': [
          {'start': 1796250000, 'end': 1796251000, 'stage': 'light'},
        ],
      },
      'absent_notes': {'spo2': 'Not measured: sensor off'},
      ...extra,
    }),
  });
  await db.insert('metric_series', {'date': day, 'key': 'rhr', 'value': 52.0});
}

void main() {
  late Database db;
  late FakeRemote remote;
  late MemoryBackupProgressStore store;
  var on = true;

  BackupEngine engine() => BackupEngine(
        reader: BackupReader(db: () async => db, algoVersion: 143),
        remote: remote,
        store: store,
        enabled: () => on,
        online: () async => true,
      );

  setUp(() async {
    db = await _db();
    remote = FakeRemote();
    store = MemoryBackupProgressStore();
    on = true;
  });
  tearDown(() => db.close());

  test('heart rate goes as one row a minute, in batches of at most 500',
      () async {
    await _addHr(db, 1200);
    final r = await engine().run();
    expect(r.errors, isEmpty);
    expect(remote.hr.length, 1200);
    expect(r.sent['hr_minute'], 1200);
    expect(remote.batches.every((n) => n <= kBackupBatchRows), isTrue);
    expect(remote.batches.length, greaterThan(2));
    final first = remote.hr.values.first;
    expect(first['bpm_avg'], 75.0);
    expect(first['bpm_min'], 60);
    expect(first['bpm_max'], 90);
    expect(first['samples'], 2);
    // Oldest first.
    final sent = remote.hr.values.map((e) => e['ts'] as String).toList();
    expect(sent, [...sent]..sort());
  });

  test('a run that fails part-way resumes where it stopped; nothing twice',
      () async {
    await _addHr(db, 1200);
    remote.failOnUpsert = 2;
    final r1 = await engine().run();
    expect(r1.errors.single, contains('boom'));
    final afterFirst = remote.hr.length;
    expect(afterFirst, inInclusiveRange(1, 1199));
    expect((await store.load()).backfillDone, isFalse);

    remote.batches.clear();
    final r2 = await engine().run();
    expect(r2.errors, isEmpty);
    expect(remote.hr.length, 1200);
    // Only the rest was sent the second time.
    expect(remote.batches.fold<int>(0, (a, b) => a + b), 1200 - afterFirst);
    expect((await store.load()).backfillDone, isTrue);

    remote.batches.clear();
    final r3 = await engine().run();
    expect(remote.batches, isEmpty, reason: 'nothing changed, nothing sent');
    expect(r3.sent['hr_minute'], 0);
    expect(remote.log.length, 3, reason: 'one log row per run');
  });

  test('heart rate that arrives later for an old stretch is sent', () async {
    await _addHr(db, 30);
    await engine().run();
    remote.batches.clear();
    await _addHr(db, 5, from: 10); // band hands over more of bucket 0
    await engine().run();
    expect(remote.batches, [15], reason: 'only the changed 15-minute stretch');
    expect(remote.hr.values.first['samples'], 2);
    expect(remote.hr.values.elementAt(10)['samples'], 4);
  });

  test('a day is re-sent when it changes, and only then', () async {
    await _addDay(db, '2026-12-01');
    await _addDay(db, '2026-12-02');
    final r1 = await engine().run();
    expect(r1.sent['day'], 2);
    expect(r1.sent['sleep'], 2);
    expect(r1.dayPayloadBytes, greaterThan(0));
    final day = remote.records['user-1|day|2026-12-01']!;
    expect(day['day'], '2026-12-01');
    expect(day['algo_version'], '143');
    final data = day['data'] as Map;
    expect((data['payload'] as Map)['absent_notes'], isNotEmpty);
    expect((data['series'] as Map)['rhr'], 52.0);
    final sleep = remote.records['user-1|sleep|main:2026-12-01']!['data'] as Map;
    expect(sleep['asleep_min'], 420);
    expect(sleep['not_sleep'], isFalse);

    final r2 = await engine().run();
    expect(r2.sent['day'], 0);

    // She marks the night "Not sleep": the day and its sleep go again.
    await db.insert('sleep_override', {
      'day_id': '2026-12-02',
      'onset_ts': 1796250000,
      'offset_ts': 1796278800,
      'source': 'rejected',
      'created_at': 1,
    });
    final r3 = await engine().run();
    expect(r3.sent['day'], 1);
    final s2 = remote.records['user-1|sleep|main:2026-12-02']!['data'] as Map;
    expect(s2['not_sleep'], isTrue);
  });

  test('a day still being recalculated is not re-sent on every run', () async {
    await _addDay(db, '2026-12-03', finalized: false);
    await engine().run();
    await db.update('day_result', {'computed_at': 1796300001000});
    expect((await engine().run()).sent['day'], 0);
    expect((await engine().run(force: true)).sent['day'], 1);
    // Once it is final it goes straight away.
    await db.update('day_result', {'computed_at': 1796300002000});
    await db.update('day_result', {'finalized': 1});
    expect((await engine().run()).sent['day'], 1);
  });

  test('never-send list: forbidden tables are unreadable', () async {
    expect(kBackupReadableTables.intersection(kBackupForbiddenTables), isEmpty);
    final reader = BackupReader(db: () async => db, algoVersion: 143);
    // Everything the reader does stays inside the allowed tables: add data
    // to the forbidden ones and prove none of it can reach the far end.
    await db.insert('workout_route', {'id': 'w1', 'lat': 51.5, 'lon': -0.1});
    await db.insert('journal', {'date': '2026-12-01', 'note': 'SECRET-NOTE'});
    await db.insert('sessions', {
      'id': 'w1',
      'type': 'run',
      'status': 'done',
      'start_ts': _t0,
      'end_ts': _t0 + 1800,
      'duration_min': 30,
      'strain': 8.2,
      'trace_json': '{"lat":51.5}',
    });
    await db.insert('sessions', {
      'id': 'w2',
      'type': 'run',
      'status': 'done',
      'start_ts': _t0,
      'private': 1,
    });
    await _addDay(db, '2026-12-01', extra: {
      'name': 'Emma',
      'gps_track': [1, 2],
      'profile': {'age': 30},
      'nested': {'latitude': 51.5, 'weight_kg': 60, 'ok': 1},
      // Sleep cycles are not cycle tracking.
      'cycle_count': 5,
    });
    final r = await engine().run();
    expect(r.errors, isEmpty);
    expect(r.privateWorkouts, 1);
    expect(r.droppedFields, 5);
    final all = jsonEncode([remote.records, remote.hr, remote.log]);
    for (final banned in [
      'Emma', 'SECRET-NOTE', '51.5', 'gps_track', 'latitude', 'weight_kg',
      'trace_json', '"w2"',
    ]) {
      expect(all.contains(banned), isFalse, reason: banned);
    }
    expect(all, contains('cycle_count'));
    expect(remote.records.containsKey('user-1|workout|w1'), isTrue);
    expect(remote.records.containsKey('user-1|workout|w2'), isFalse);
    expect(remote.log.single['private_workouts_left_out'], 1);
    // The reader's own gate.
    expect(isForbiddenBackupKey('Longitude'), isTrue);
    expect(isForbiddenBackupKey('journal_note'), isTrue);
    expect(isForbiddenBackupKey('cycles'), isFalse);
    expect(reader.algoVersion, 143);
  });

  test('her switch: off sends nothing at all, not even the log', () async {
    await _addHr(db, 30);
    on = false;
    final r = await engine().run();
    expect(r.skipped, 'off');
    expect(remote.hr, isEmpty);
    expect(remote.log, isEmpty);
    expect(remote.upserts, 0);
  });

  test('her switch stops a run that is already under way', () async {
    await _addHr(db, 1200);
    final e = BackupEngine(
      reader: BackupReader(db: () async => db, algoVersion: 143),
      remote: remote,
      store: store,
      enabled: () => remote.upserts < 1, // off after the first batch lands
      online: () async => true,
    );
    final r = await e.run();
    expect(r.stopped, 'switched off');
    expect(remote.upserts, 1);
    expect(remote.log, isEmpty);
  });

  test("Harry's remote switch: nothing uploaded, but the run is logged",
      () async {
    await _addHr(db, 30);
    await _addDay(db, '2026-12-01');
    remote.remoteEnabled = false;
    final r = await engine().run();
    expect(remote.hr, isEmpty);
    expect(remote.records, isEmpty);
    expect(remote.log.single['remote_enabled'], isFalse);
    expect(r.logged, isTrue);
    // Turned back on: everything goes.
    remote.remoteEnabled = true;
    await engine().run();
    expect(remote.hr.length, 30);
  });

  test('offline: skipped without contacting anything', () async {
    await _addHr(db, 30);
    final e = BackupEngine(
      reader: BackupReader(db: () async => db, algoVersion: 143),
      remote: remote,
      store: store,
      enabled: () => true,
      online: () async => false,
    );
    final r = await e.run();
    expect(r.offline, isTrue);
    expect(remote.log, isEmpty);
  });

  test('errors never throw out of a run', () async {
    remote.failSignIn = true;
    final r1 = await engine().run();
    expect(r1.errors.single, contains('sign-in'));
    remote.failSignIn = false;

    // A broken database: every read fails, the run still ends and logs.
    await db.execute('DROP TABLE decoded_onehz');
    await db.execute('DROP TABLE day_result');
    await db.execute('DROP TABLE sessions');
    final r2 = await engine().run();
    expect(r2.errors.length, greaterThanOrEqualTo(3));
    expect(r2.logged, isTrue);
    expect((remote.log.single['errors'] as List), isNotEmpty);
  });

  test('a new anonymous account gets the whole history again', () async {
    await _addHr(db, 30);
    await engine().run();
    remote.user = 'user-2';
    await engine().run();
    expect(remote.hr.keys.where((k) => k.startsWith('user-2|')).length, 30);
  });

  test('the log row carries the sizes and counts', () async {
    await _addHr(db, 30);
    await _addDay(db, '2026-12-01');
    await db.insert('band_battery', {'ts': 1, 'battery_pct': 64.0});
    await engine().run(trigger: 'results');
    final row = remote.log.single;
    expect(row['trigger'], 'results');
    expect(row['algo_version'], 143);
    expect(row['band_battery_pct'], 64.0);
    expect(row['rows_sent'], {'hr_minute': 30, 'day': 1, 'sleep': 1, 'workout': 0});
    expect((row['day_payload_bytes'] as Map)['total'], greaterThan(100));
    expect((row['bytes_sent'] as Map)['records'], greaterThan(100));
    expect(row['history_done'], isTrue);
  });

  group('consent', () {
    final t = DateTime(2026, 12, 5, 12);
    bool ask({
      bool configured = true,
      bool paired = true,
      bool answered = false,
      int count = 0,
      DateTime? askedAt,
      DateTime? now,
    }) =>
        shouldAskBackupConsent(
          configured: configured,
          paired: paired,
          answered: answered,
          askCount: count,
          askedAtMs: (askedAt ?? t).millisecondsSinceEpoch,
          now: now ?? t,
        );

    test('asked once a band is paired, never before', () {
      expect(ask(), isTrue);
      expect(ask(paired: false), isFalse);
    });
    test('never in a build with no backup set up', () {
      expect(ask(configured: false), isFalse);
      expect(const BackupConfig(url: '', key: '').isSet, isFalse);
      expect(const BackupConfig(url: 'u', key: '').isSet, isFalse);
      expect(BackupConfig.fromBuild.isSet, isFalse,
          reason: 'tests are built without supabase.local.json');
    });
    test('"Not now" asks again once after 3 days, then never', () {
      expect(ask(count: 1, now: t.add(const Duration(days: 2))), isFalse);
      expect(ask(count: 1, now: t.add(const Duration(days: 3))), isTrue);
      expect(ask(count: 2, now: t.add(const Duration(days: 30))), isFalse);
    });
    test('an answer (Yes, or the Settings switch) ends the asking', () {
      expect(ask(answered: true), isFalse);
      expect(ask(answered: true, count: 1, now: t.add(const Duration(days: 9))),
          isFalse);
    });
    test('a build with no backup says so, and the service stays off', () {
      final s = BackupService.instance;
      expect(s.configured, isFalse);
      expect(s.enabled, isFalse);
      expect(s.status.value.label(), "Backup isn't set up in this build");
      s.setEnabled(true); // ignored
      expect(s.enabled, isFalse);
    });
  });

  test('status lines', () {
    final now = DateTime(2026, 12, 5, 12);
    expect(const BackupStatus(BackupPhase.off).label(), 'Off');
    expect(const BackupStatus(BackupPhase.waiting).label(),
        'Waiting for internet');
    expect(const BackupStatus(BackupPhase.history, percent: 40).label(),
        'Backing up history: 40%');
    String at(Duration d) =>
        BackupStatus(BackupPhase.backedUp, at: now.subtract(d)).label(now);
    expect(at(const Duration(minutes: 2)), 'Backed up 2 minutes ago');
    expect(at(const Duration(minutes: 1)), 'Backed up 1 minute ago');
    expect(at(const Duration(hours: 3)), 'Backed up 3 hours ago');
    expect(at(const Duration(seconds: 5)), 'Backed up just now');
  });
}
