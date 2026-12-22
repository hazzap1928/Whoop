// harry_db.dart — what Harry may read, and nothing else.
//
// Harry's `run_sql` goes through the coach's SQL guard (coach_db.dart), but
// over his OWN narrower surface:
//
//   * his own read-only database handle, never the coach's;
//   * five view names only ([views]);
//   * every one of them shadowed, on that handle, by a TEMP view that lists
//     its columns, metric keys and curves by name ([dailyColumns],
//     [metricKeys], [seriesNames]). Unqualified names resolve to TEMP first,
//     and the guard refuses `main.` and `temp.`, so the originals cannot be
//     named. Anything not listed here is absent, including a column or key
//     added to the app later: `SELECT *` returns the listed columns only.
//
// Private workouts and any workout still in progress are left out of
// `v_sessions`, and every curve point that falls inside one is left out of
// `v_series`. Day totals still include them.
//
// The TEMP views are rebuilt before every query. If one cannot be built the
// query is refused; it never falls through to the original view.
//
// `db.dart` is untouched: nothing here changes the stored views or tables.

import 'dart:async';
import 'dart:convert';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../coach/coach_db.dart';
import '../data/db.dart';

class HarryDb {
  HarryDb._();

  /// The only relations Harry may name.
  static const Set<String> views = {
    'v_daily', 'v_metric', 'v_series', 'v_hypnogram', 'v_sessions',
  };

  /// `v_daily`, column by column. Not `irregular_flag` or `odi_per_hour`.
  static const List<String> dailyColumns = [
    'date', 'resting_hr', 'hrv', 'sdnn', 'readiness', 'strain', 'resp_rate',
    'stress', 'sleep_efficiency', 'sleep_min', 'deep_min', 'rem_min',
    'light_min', 'nap_min', 'steps', 'active_calories', 'total_calories',
    'skin_temp_z', 'skin_temp_c', 'skin_temp_dev_c', 'lf_hf', 'hrv_cv',
    'dip_pct', 'worn_min', 'hrr_bpm', 'brv_cv',
  ];

  /// `v_metric` keys. Not irregular_rhythm_flag, spo2, odi_per_hour,
  /// strain_effort, prsa_dc or the engine's internal working keys.
  static const Set<String> metricKeys = {
    'rhr', 'rmssd', 'sdnn', 'readiness', 'resp_rate', 'skin_temp_z',
    'skin_temp_night_c', 'skin_temp_dev_c', 'dip_pct', 'strain', 'trimp',
    'trimp_net', 'stress', 'calories', 'calories_total', 'steps',
    'active_min', 'nap_min', 'rem_min', 'deep_min', 'light_min', 'tst_min',
    'efficiency', 'lf_hf', 'hrv_cv', 'worn_min', 'brv_cv', 'hrr_bpm',
    'hrr_tau_s', 'awakenings', 'longest_sleep_min', 'sol_min',
    'unobserved_min', 'midsleep_sec', 'sleep_onset_sec', 'hr_ceiling_bpm',
    'sleep_need_min',
  };

  /// `v_series` curves. Every one is timed in epoch seconds (checked against
  /// the code that writes them), which is what the private mask relies on.
  static const Set<String> seriesNames = {
    'hr_curve', 'strain_curve', 'hrv_timeline', 'hrv_day', 'resp_day',
    'skin_temp_day', 'zone_timeline', 'activity_curve',
  };

  static const List<String> hypnogramColumns = [
    'date', 'start_ts', 'end_ts', 'stage',
  ];

  static const List<String> sessionColumns = [
    'id', 'start_ts', 'end_ts', 'date', 'type', 'status', 'calories',
    'strain', 'max_hr', 'duration_min', 'steps', 'hrr_bpm', 'source',
    'zone_min_json',
  ];

  /// Seconds hidden either side of a private or unfinished workout. Curves
  /// are stored in buckets of up to five minutes stamped with their START,
  /// so a bucket that begins just before the workout still holds part of it.
  static const int kMaskPadSec = 300;

  static Database? _ro;

  static Future<Database> _readonly() async {
    final cached = _ro;
    if (cached != null && cached.isOpen) return cached;
    await LocalDb.instance; // the stored views exist before we shadow them
    final dir = await getDatabasesPath();
    // singleInstance:false, as in CoachDb: otherwise sqflite hands back the
    // app's writer for the same path and readOnly is ignored.
    return _ro = await openDatabase(p.join(dir, LocalDb.dbName),
        readOnly: true, singleInstance: false);
  }

  static Future<void> close() async {
    final db = _ro;
    _ro = null;
    await db?.close();
  }

  static final SqlSurface surface = SqlSurface(
    views: views,
    alsoBanned: const {'main', 'temp'},
    open: _readonly,
    serve: _serve,
    abandon: (db) {
      if (identical(_ro, db)) _ro = null;
      unawaited(db.close().catchError((_) {}));
    },
  );

  static String _q(String s) => "'${s.replaceAll("'", "''")}'";

  /// Builds Harry's five TEMP views. [today] is today's recovery as the Today
  /// screen shows it: stored rows for today can hold a half-synced night, so
  /// today's `readiness` is replaced by the headline's (or by nothing).
  static Future<void> _serve(
      Database db, ({String day, num? readiness})? today) async {
    for (final v in views) {
      await db.execute('DROP VIEW IF EXISTS temp.$v');
    }
    if (today == null) throw SqlGuardError("Today's data is not ready.");
    final day = _q(today.day);
    final r = today.readiness;
    final v = r == null || !r.isFinite ? 'NULL' : '$r';

    final cols = [
      for (final c in dailyColumns)
        c == 'readiness'
            ? 'CASE WHEN date = $day THEN $v ELSE readiness END AS readiness'
            : c,
    ];
    final added = [
      for (final c in dailyColumns)
        c == 'date' ? day : (c == 'readiness' ? v : 'NULL'),
    ];
    await db.execute(
        'CREATE TEMP VIEW v_daily AS SELECT ${cols.join(', ')} FROM main.v_daily '
        'UNION ALL SELECT ${added.join(', ')} WHERE $v IS NOT NULL AND NOT '
        'EXISTS (SELECT 1 FROM main.v_daily WHERE date = $day)');

    final keys = metricKeys.map(_q).join(', ');
    await db.execute('CREATE TEMP VIEW v_metric AS SELECT date, key, '
        "CASE WHEN date = $day AND key = 'readiness' THEN $v ELSE value END "
        'AS value FROM main.v_metric WHERE key IN ($keys) '
        "UNION ALL SELECT $day, 'readiness', $v WHERE $v IS NOT NULL AND NOT "
        'EXISTS (SELECT 1 FROM main.v_metric WHERE date = $day '
        "AND key = 'readiness')");

    // A workout is hidden when it is private, or not finished: the private
    // flag is only written when a workout stops, so one still running could
    // yet be marked private. One with no known end hides everything after
    // its start.
    const end = 'COALESCE(x.end_ts, x.start_ts + x.duration_min * 60)';
    await db.execute('CREATE TEMP VIEW v_series AS '
        'SELECT s.date, s.series, s.t, s.v FROM main.v_series s '
        'WHERE s.series IN (${seriesNames.map(_q).join(', ')}) '
        'AND s.t IS NOT NULL AND NOT EXISTS ('
        'SELECT 1 FROM main.sessions x '
        "WHERE (x.private IS NOT 0 OR x.status IS NOT 'done') "
        'AND s.t > x.start_ts - $kMaskPadSec '
        "AND (x.status IS NOT 'done' OR $end IS NULL "
        'OR s.t < $end + $kMaskPadSec))');

    await db.execute('CREATE TEMP VIEW v_hypnogram AS '
        'SELECT ${hypnogramColumns.join(', ')} FROM main.v_hypnogram');

    // main.v_sessions already leaves private workouts out.
    await db.execute('CREATE TEMP VIEW v_sessions AS '
        'SELECT ${sessionColumns.join(', ')} FROM main.v_sessions '
        "WHERE status = 'done'");
  }

  /// Runs one of Harry's SELECTs. Never throws: a refusal comes back as the
  /// reason, marked as an error, so the AI can fix its query.
  static Future<({String text, bool isError})> runSql(String sql,
      {required ({String day, num? readiness}) today}) async {
    final out = await CoachDb.runCoachSql(sql, today: today, surface: surface);
    return (text: out, isError: out.startsWith('{"error":'));
  }

  /// The [n] days before [today], newest first, with Harry's `v_daily`
  /// columns only. For the greeting's snapshot. Empty if it cannot be read.
  static Future<List<Map<String, dynamic>>> lastDays(int n,
      {required ({String day, num? readiness}) today}) async {
    final r = await runSql(
        'SELECT * FROM v_daily WHERE date < ${_q(today.day)} '
        'ORDER BY date DESC LIMIT $n',
        today: today);
    if (r.isError) return const [];
    try {
      return [
        for (final row in (jsonDecode(r.text) as Map)['rows'] as List)
          (row as Map).cast<String, dynamic>(),
      ];
    } catch (_) {
      return const [];
    }
  }
}
