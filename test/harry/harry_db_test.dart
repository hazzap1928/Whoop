// What Harry's run_sql can and cannot reach, against the app's real schema.
// The database is a throwaway file; nothing here touches a network.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/coach/coach_db.dart';
import 'package:openstrap_edge/data/db.dart';
import 'package:openstrap_edge/harry/harry_db.dart';
import 'package:openstrap_edge/harry/harry_tools.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _day = '2026-12-21';
const _today = (day: '2026-12-22', readiness: 64);

// 2026-12-21 10:00:00 UTC. Epoch seconds, a multiple of 300.
const _t0 = 1797847200;

// One private workout 10:20-10:40, one still in progress from 11:30.
const _privStart = _t0 + 1200, _privEnd = _t0 + 2400;
const _liveStart = _t0 + 5400;

bool _hidden(int t) =>
    (t > _privStart - HarryDb.kMaskPadSec && t < _privEnd + HarryDb.kMaskPadSec) ||
    t > _liveStart - HarryDb.kMaskPadSec;

Future<Map<String, dynamic>> _run(String sql) async {
  final r = await HarryDb.runSql(sql, today: _today);
  final j = jsonDecode(r.text) as Map<String, dynamic>;
  expect(r.isError, j.containsKey('error'));
  return j;
}

Future<List<Map>> _rows(String sql) async {
  final j = await _run(sql);
  expect(j['error'], isNull, reason: '$sql -> ${j['error']}');
  return (j['rows'] as List).cast<Map>();
}

Future<String> _refused(String sql) async {
  final j = await _run(sql);
  expect(j['error'], isNotNull, reason: 'should be refused: $sql');
  expect(j['rows'], isNull);
  return '${j['error']}';
}

void main() {
  late Database db;

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    LocalDb.dbName = 'openstrap_harry_db_test.db';
    final dir = await databaseFactory.getDatabasesPath();
    await databaseFactory.deleteDatabase(p.join(dir, LocalDb.dbName));
    db = await LocalDb.instance;

    // Every key Harry may read, plus ones he may not.
    var n = 1.0;
    for (final key in [
      ...HarryDb.metricKeys,
      'irregular_rhythm_flag', 'spo2', 'odi_per_hour', 'strain_effort',
      'prsa_dc', 'cycle_day', 'weight_kg', 'a_key_added_next_year',
    ]) {
      await db.insert('metric_series', {'date': _day, 'key': key, 'value': n});
      n += 1;
    }
    await db.insert('metric_series',
        {'date': _today.day, 'key': 'readiness', 'value': 2.0});

    // Curves: one point every 5 minutes for two hours, every series, in the
    // legacy {t,v} shape; plus a hypnogram.
    List<Map<String, Object>> curve(String vk) => [
          for (var i = 0; i < 24; i++) {'t': _t0 + i * 300, vk: i + 1},
        ];
    await db.insert('day_result', {
      'day_id': _day,
      'algo_version': 145,
      'computed_at': 1,
      'finalized': 1,
      'payload_json': jsonEncode({
        'series': {
          for (final s in HarryDb.seriesNames)
            if (s != 'activity_curve')
              s: curve(s == 'zone_timeline' ? 'z' : 'v'),
          'hypnogram': [
            {'start': _t0 - 30000, 'end': _t0 - 20000, 'stage': 'deep'},
          ],
        },
        'activity_curve': curve('v'),
        'journal': 'SECRET-JOURNAL',
        'name': 'SECRET-NAME',
      }),
    });

    Future<void> session(String id, int start, int? end, String status,
            {int private = 0}) =>
        db.insert('sessions', {
          'id': id, 'start_ts': start, 'end_ts': end, 'type': 'run',
          'status': status, 'source': 'manual', 'private': private,
          'strain': 9.9, 'calories': 321.0, 'created_at': 0,
        });
    await session('open-run', _t0 - 7200, _t0 - 3600, 'done');
    await session('SECRET-PRIVATE', _privStart, _privEnd, 'done', private: 1);
    await session('SECRET-LIVE', _liveStart, null, 'live');

    // Things on the never-sent list, each with a marker to look for.
    await db.insert('notifications', {
      'id': 'n1', 'kind': 'health', 'title': 'SECRET-INSIGHT', 'body': 'x',
      'date': _day, 'created_at': 0, 'read': 0,
    });
  });

  tearDownAll(() async {
    await HarryDb.close();
    await CoachDb.close();
    await LocalDb.close();
  });

  test('the five views answer', () async {
    expect((await _rows("SELECT hrv FROM v_daily WHERE date = '$_day'")).single['hrv'],
        isNotNull);
    expect(await _rows("SELECT value FROM v_metric WHERE key = 'rhr'"), hasLength(1));
    expect(await _rows('SELECT stage FROM v_hypnogram'), hasLength(1));
    expect((await _rows('SELECT id FROM v_sessions')).single['id'], 'open-run');
    expect(
        await _rows("SELECT t, v FROM v_series WHERE date = '$_day' "
            "AND series = 'hr_curve'"),
        isNotEmpty);
  });

  test('no other view, table or schema can be named', () async {
    for (final sql in [
      'SELECT * FROM v_baselines',
      'SELECT * FROM v_insights',
      'SELECT * FROM v_ecg_readings',
      'SELECT * FROM metric_series',
      'SELECT * FROM sessions',
      'SELECT * FROM day_result',
      'SELECT * FROM journal',
      'SELECT * FROM cycle_log',
      'SELECT * FROM workout_route',
      'SELECT * FROM sqlite_master',
      'SELECT * FROM sqlite_temp_master',
      // The originals behind Harry's views.
      'SELECT * FROM main.v_daily',
      'SELECT * FROM main.v_metric',
      'SELECT * FROM main.v_series',
      'SELECT * FROM main.v_sessions',
      'SELECT * FROM temp.v_daily',
      'SELECT main.v_daily.irregular_flag FROM v_daily',
      // Through a join, a subquery, an alias and a CTE.
      'SELECT * FROM v_daily d JOIN v_insights i ON 1',
      'SELECT * FROM v_daily, v_baselines',
      'SELECT (SELECT title FROM v_insights LIMIT 1) FROM v_daily',
      'SELECT date FROM v_daily WHERE date IN (SELECT date FROM v_ecg_readings)',
      'WITH x AS (SELECT * FROM main.v_metric) SELECT * FROM x',
      'WITH v_daily AS (SELECT * FROM v_insights) SELECT * FROM v_daily',
      'SELECT * FROM (SELECT * FROM v_insights) q',
      'SELECT * FROM v_daily AS v_insights JOIN v_insights ON 1',
      'SELECT * FROM pragma_table_info(0)',
    ]) {
      await _refused(sql);
    }
  });

  test('v_daily shows only the listed columns, SELECT * included', () async {
    final star = await _run("SELECT * FROM v_daily WHERE date = '$_day'");
    expect(star['columns'], HarryDb.dailyColumns);
    for (final col in ['irregular_flag', 'odi_per_hour', 'spo2']) {
      for (final sql in [
        'SELECT $col FROM v_daily',
        'SELECT d.$col FROM v_daily d',
        'SELECT x.$col FROM v_daily x JOIN v_daily y ON x.date = y.date',
        'SELECT (SELECT $col FROM v_daily LIMIT 1) AS hrv FROM v_daily',
        'WITH c AS (SELECT * FROM v_daily) SELECT $col FROM c',
        'SELECT date FROM v_daily WHERE $col IS NOT NULL',
        'SELECT date FROM v_daily ORDER BY $col',
      ]) {
        expect(await _refused(sql), contains('no such column'));
      }
    }
    // The stored view still has them: it is Harry's view that does not.
    final stored = await db.rawQuery("SELECT irregular_flag, odi_per_hour "
        "FROM v_daily WHERE date = '$_day'");
    expect(stored.single['irregular_flag'], isNotNull);
    expect(stored.single['odi_per_hour'], isNotNull);
  });

  test('v_metric shows only the listed keys, however it is asked', () async {
    final stored = await db.rawQuery('SELECT DISTINCT key FROM v_metric');
    expect(stored.map((r) => r['key']), contains('irregular_rhythm_flag'));

    for (final sql in [
      'SELECT DISTINCT key FROM v_metric',
      'SELECT DISTINCT m.key FROM v_metric m',
      'SELECT DISTINCT a.key FROM v_metric a JOIN v_metric b ON a.date = b.date',
      'SELECT DISTINCT key FROM v_metric WHERE key IN (SELECT key FROM v_metric)',
      'WITH c AS (SELECT * FROM v_metric) SELECT DISTINCT key FROM c',
      "SELECT DISTINCT key FROM v_metric WHERE key LIKE '%'",
      'SELECT key FROM v_metric UNION SELECT key FROM v_metric',
    ]) {
      final keys = {for (final r in await _rows(sql)) '${r['key']}'};
      expect(keys, HarryDb.metricKeys, reason: sql);
    }
    for (final key in [
      'irregular_rhythm_flag', 'spo2', 'odi_per_hour', 'strain_effort',
      'prsa_dc', 'cycle_day', 'weight_kg', 'a_key_added_next_year',
    ]) {
      expect(await _rows("SELECT value FROM v_metric WHERE key = '$key'"), isEmpty,
          reason: key);
    }
  });

  test('anything that writes is refused, and nothing changes', () async {
    Future<int> count(String t) async =>
        ((await db.rawQuery('SELECT COUNT(*) c FROM $t')).first['c'] as num).toInt();
    final before = [await count('metric_series'), await count('sessions')];
    for (final sql in [
      "INSERT INTO v_daily (date) VALUES ('x')",
      "UPDATE v_daily SET hrv = 1",
      'DELETE FROM v_metric',
      'DROP VIEW v_daily',
      'DROP TABLE metric_series',
      'CREATE TEMP VIEW v_daily AS SELECT * FROM main.v_daily',
      'CREATE TABLE t (a)',
      "REPLACE INTO v_metric VALUES ('a', 'b', 1)",
      'ALTER TABLE sessions ADD COLUMN x',
      "ATTACH DATABASE 'x.db' AS x",
      'PRAGMA writable_schema = 1',
      'VACUUM',
      'SELECT 1; DELETE FROM v_metric',
      'SELECT * FROM v_daily; DROP VIEW v_daily',
      // Dressed up as a read: CTE, subquery, alias, join.
      'WITH d AS (SELECT * FROM v_daily) DELETE FROM v_metric',
      "WITH d AS (SELECT * FROM v_daily) UPDATE v_metric SET value = 0",
      "WITH d AS (SELECT * FROM v_daily) INSERT INTO v_metric SELECT * FROM d",
      'SELECT * FROM v_daily d JOIN v_metric m ON 1 RETURNING (DELETE FROM v_metric)',
      "SELECT (UPDATE v_metric SET value = 0) FROM v_daily",
      'SELECT * FROM v_daily AS delete_me WHERE EXISTS (DELETE FROM v_metric)',
      "SELECT load_extension('x') FROM v_daily",
      'EXPLAIN SELECT * FROM v_daily',
      "SELECT * INTO t FROM v_daily",
    ]) {
      await _refused(sql);
    }
    expect([await count('metric_series'), await count('sessions')], before);
    // And the handle itself cannot write, whatever the guard thinks.
    expect((await _rows('SELECT COUNT(*) c FROM v_daily')).single['c'], 2);
  });

  test('private and in-progress workouts are not in v_sessions', () async {
    final ids = {
      for (final r in await _rows('SELECT * FROM v_sessions')) '${r['id']}',
    };
    expect(ids, {'open-run'});
    expect((await _run('SELECT * FROM v_sessions'))['columns'],
        HarryDb.sessionColumns);
    final joined = await _rows('SELECT s.id FROM v_sessions s JOIN v_daily d '
        'ON d.date = s.date');
    expect(joined.map((r) => r['id']), isNot(contains(startsWith('SECRET'))));
  });

  test('every curve has a gap where a private or in-progress workout was',
      () async {
    for (final s in HarryDb.seriesNames) {
      final rows = await _rows("SELECT t, v FROM v_series WHERE date = '$_day' "
          "AND series = '$s'");
      final ts = [for (final r in rows) (r['t'] as num).toInt()];
      final want = [
        for (var i = 0; i < 24; i++)
          if (!_hidden(_t0 + i * 300)) _t0 + i * 300,
      ];
      expect(ts..sort(), want, reason: s);
      expect(want.length, inInclusiveRange(1, 23), reason: 'mask sanity');
    }
    // Not by another route either: aggregates, joins and a CTE see the gap.
    final n = await _rows("SELECT COUNT(*) c, MAX(t) mx FROM v_series "
        "WHERE series = 'hr_curve'");
    expect((n.single['mx'] as num).toInt(), lessThanOrEqualTo(_liveStart - 300));
    final viaCte = await _rows('WITH c AS (SELECT * FROM v_series) '
        "SELECT COUNT(*) c FROM c WHERE t >= $_privStart AND t <= $_privEnd");
    expect(viaCte.single['c'], 0);
    // Only the listed curves exist.
    final names = {
      for (final r in await _rows('SELECT DISTINCT series FROM v_series'))
        '${r['series']}',
    };
    expect(names, HarryDb.seriesNames);
    // The stored view is untouched: the old coach still sees the whole curve.
    final stored = await db.rawQuery(
        "SELECT COUNT(*) c FROM v_series WHERE series = 'hr_curve'");
    expect(stored.single['c'], 24);
  });

  test("today's recovery is the Today screen's, not a half-synced row",
      () async {
    final row = await _rows(
        "SELECT readiness FROM v_daily WHERE date = '${_today.day}'");
    expect(row.single['readiness'], 64);
    final none = await HarryDb.runSql(
        "SELECT readiness FROM v_daily WHERE date = '${_today.day}'",
        today: (day: _today.day, readiness: null));
    expect((jsonDecode(none.text)['rows'] as List).single['readiness'], isNull);
  });

  test('nothing private or never-sent is in any result or in the snapshot',
      () async {
    final tools = HarryTools(getToday: () async => {
          'status': {'today_day': _today.day, 'overnight_state': 'ready'},
          'daily': {
            'readiness': {'value': 64, 'confidence': 1},
            'strain': {'value': 8.1, 'confidence': 1},
          },
          'sleep': {'duration_min': {'value': 431, 'confidence': 1}},
          // The app's "today" carries more than the headline. None of it goes.
          'user': {'name': 'SECRET-NAME'},
          'name': 'SECRET-NAME',
          'journal': 'SECRET-JOURNAL',
          'location': {'lat': 51.5, 'lon': -0.12},
          'cycle': {'day': 14},
        });
    final everything = StringBuffer(await tools.snapshot());
    for (final call in [
      ('get_today', <String, dynamic>{}),
      for (final v in HarryDb.views) ('run_sql', {'sql': 'SELECT * FROM $v'}),
      ('run_sql', {'sql': 'SELECT * FROM v_daily d JOIN v_sessions s ON 1'}),
      ('run_sql', {'sql': 'SELECT * FROM v_insights'}),
    ]) {
      everything.write((await tools.run(call.$1, call.$2)).content);
    }
    final sent = everything.toString();
    for (final banned in [
      'SECRET', 'irregular', 'spo2', 'odi_per_hour', 'cycle', 'weight',
      'journal', 'location', '51.5', 'next_year', 'name',
    ]) {
      expect(sent.toLowerCase().contains(banned.toLowerCase()), isFalse,
          reason: banned);
    }
    final snap = jsonDecode(await tools.snapshot()) as Map;
    expect(snap.keys, {'local_time', 'today', 'last_7_days'});
    expect((snap['today'] as Map).keys,
        {'day', 'recovery_state', 'recovery', 'strain', 'sleep_min'});
    final week = (snap['last_7_days'] as List).cast<Map>();
    expect(week.single.keys, HarryDb.dailyColumns);
    expect(week.single['date'], _day, reason: 'today is not in the week');
  });

  test('tool inputs are checked before anything runs', () async {
    final tools = HarryTools(getToday: () async => const {});
    for (final bad in <(String, Object?)>[
      ('run_sql', null),
      ('run_sql', {'sql': 7}),
      ('run_sql', {'sql': '  '}),
      ('run_sql', {'query': 'SELECT 1'}),
      ('run_sql', {'sql': 'DELETE FROM v_daily'}),
      ('plot_chart', {'type': 'pie', 'title': 't', 'x_labels': ['a'], 'series': []}),
      ('plot_chart', {'type': 'bar', 'title': 't', 'x_labels': ['a'], 'series': []}),
      ('plot_chart', {
        'type': 'bar', 'title': 't', 'x_labels': ['a', 'b'],
        'series': [{'name': 's', 'values': [1]}],
      }),
      ('plot_chart', {
        'type': 'bar', 'title': 't', 'x_labels': ['a'],
        'series': [{'name': 's', 'values': ['1']}],
      }),
      ('plot_chart', {
        'type': 'line', 'title': 't', 'x_labels': ['a'],
        'series': [{'name': 's', 'values': [null]}],
      }),
      ('log_workout', {'type': 'run'}),
    ]) {
      final r = await tools.run(bad.$1, bad.$2);
      expect(r.isError, isTrue, reason: '$bad');
      expect(r.chart, isNull);
      expect(r.content.length, lessThan(400));
    }
    final ok = await tools.run('plot_chart', {
      'type': 'line', 'title': 'HRV', 'x_labels': ['Mon', 'Tue'], 'unit': 'ms',
      'series': [{'name': 'HRV', 'values': [41, null]}],
    });
    expect(ok.isError, isFalse);
    expect(ok.chart!.series.single.values, [41.0, null]);
  });

  test("the old coach's surface is unchanged by Harry's", () async {
    // Its own handle has no TEMP views of Harry's: it still reads everything
    // it could before, and Harry's narrower list is not its list.
    final j = jsonDecode(await CoachDb.runCoachSql(
        "SELECT irregular_flag FROM v_daily WHERE date = '$_day'")) as Map;
    expect((j['rows'] as List).single['irregular_flag'], isNotNull);
    final all = jsonDecode(await CoachDb.runCoachSql(
        "SELECT COUNT(*) c FROM v_series WHERE series = 'hr_curve'")) as Map;
    expect((all['rows'] as List).single['c'], 24);
    expect(jsonDecode(await CoachDb.runCoachSql('SELECT * FROM v_insights'))['error'],
        isNull);
    expect(CoachDb.allowedViews, hasLength(8));
    // ... and Harry, straight after, is still narrow.
    await _refused('SELECT irregular_flag FROM v_daily');
  });
}
