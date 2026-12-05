// backup_reader.dart — the ONLY place the backup touches the local database,
// and it only ever reads.
//
// Every query names the tables it reads and is checked against
// [kBackupReadableTables] first, so nothing on the never-send list can be
// reached from here. What each record holds:
//
//   hr_minute   one row per minute, averaged from the band's 1 Hz heart rate.
//               The 1 Hz rows themselves are never sent.
//   day         the stored result for the day exactly as the app holds it
//               (every score, curve and "not measured" reason), the per-day
//               trend figures, where each came from, and the sleep score.
//   sleep       the night's sleep and each nap: start, end, stages,
//               efficiency, hypnogram, and any correction ("Not sleep").
//   workout     type, start, end, duration, strain, heart rate, zones,
//               calories. No route, no location, no title.

import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:sqflite/sqflite.dart';

import 'backup_guard.dart';

/// One served day, without its (large) payload.
class DayHead {
  final String day;
  final int algoVersion, computedAt, payloadBytes;
  final bool finalized, partial, skipped;
  const DayHead({
    required this.day,
    required this.algoVersion,
    required this.computedAt,
    required this.payloadBytes,
    required this.finalized,
    required this.partial,
    required this.skipped,
  });

  String get sig => '$algoVersion:$computedAt:${finalized ? 1 : 0}'
      '${partial ? 1 : 0}${skipped ? 1 : 0}:$payloadBytes';
}

/// Small per-day facts read once per run for every day.
class DayExtras {
  final Map<String, Map<String, Object?>> series = {};
  final Map<String, Map<String, Object?>> methods = {};
  final Map<String, Map<String, Object?>> overrides = {};
  final Map<String, List<Map<String, Object?>>> naps = {};
}

String shortHash(Object? json) =>
    sha256.convert(utf8.encode(jsonEncode(json))).toString().substring(0, 16);

String _iso(num epochSec) => DateTime.fromMillisecondsSinceEpoch(
      (epochSec * 1000).round(),
      isUtc: true,
    ).toIso8601String();

class BackupReader {
  final Future<DatabaseExecutor> Function() db;

  /// The newest algorithm version this build serves (`kAlgoVersion`).
  final int algoVersion;

  BackupReader({required this.db, required this.algoVersion});

  Future<List<Map<String, Object?>>> _q(
    Set<String> tables,
    String sql, [
    List<Object?> args = const [],
  ]) async {
    final bad = tables.difference(kBackupReadableTables);
    if (bad.isNotEmpty) {
      throw StateError('backup may not read $bad');
    }
    return (await db()).rawQuery(sql, args);
  }

  // ── heart rate ───────────────────────────────────────────────────────────

  /// Every 15-minute stretch that still has 1 Hz rows on the phone, with its
  /// revision. Oldest first.
  Future<Map<int, int>> hrBuckets() async {
    final lo = (await _q(
      {'decoded_onehz'},
      'SELECT MIN(rec_ts) AS lo FROM decoded_onehz WHERE rec_ts > 0',
    ))
        .first['lo'];
    if (lo is! num) return const {};
    final rows = await _q(
      {'input_rev'},
      'SELECT bucket, rev FROM input_rev WHERE bucket >= ? ORDER BY bucket',
      [lo.toInt() ~/ 900],
    );
    return {
      for (final r in rows)
        (r['bucket'] as num).toInt(): (r['rev'] as num).toInt(),
    };
  }

  /// The per-minute rows of one 15-minute stretch (at most 15).
  Future<List<Map<String, Object?>>> hrMinutes(int bucket) async {
    final rows = await _q(
      {'decoded_onehz'},
      'SELECT rec_ts / 60 AS m, AVG(hr) AS a, MIN(hr) AS lo, MAX(hr) AS hi, '
      'COUNT(*) AS n FROM decoded_onehz '
      "WHERE device_id = '' AND rec_ts >= ? AND rec_ts < ? "
      'AND hr > 0 AND hr <= 255 GROUP BY m ORDER BY m',
      [bucket * 900, (bucket + 1) * 900],
    );
    return [
      for (final r in rows)
        {
          'ts': _iso((r['m'] as num) * 60),
          'bpm_avg': ((r['a'] as num) * 10).round() / 10,
          'bpm_min': (r['lo'] as num).toInt(),
          'bpm_max': (r['hi'] as num).toInt(),
          'samples': (r['n'] as num).toInt(),
        },
    ];
  }

  // ── days ─────────────────────────────────────────────────────────────────

  /// The served result of every day the band measured, oldest first. Days
  /// brought in from another service (Apple Health, a vendor export) are
  /// flagged `imported` by the app and are left out.
  Future<List<DayHead>> dayHeads() async {
    final rows = await _q(
      {'day_result'},
      'SELECT d.day_id, d.algo_version, d.computed_at, d.finalized, '
      'd.partial, d.skipped, length(d.payload_json) AS len '
      'FROM day_result d JOIN (SELECT day_id, MAX(algo_version) AS v '
      'FROM day_result WHERE algo_version <= ? GROUP BY day_id) s '
      'ON s.day_id = d.day_id AND s.v = d.algo_version '
      'WHERE d.imported = 0 ORDER BY d.day_id',
      [algoVersion],
    );
    return [
      for (final r in rows)
        DayHead(
          day: r['day_id'] as String,
          algoVersion: (r['algo_version'] as num).toInt(),
          computedAt: (r['computed_at'] as num).toInt(),
          payloadBytes: (r['len'] as num?)?.toInt() ?? 0,
          finalized: r['finalized'] == 1,
          partial: r['partial'] == 1,
          skipped: r['skipped'] == 1,
        ),
    ];
  }

  Future<DayExtras> dayExtras() async {
    final x = DayExtras();
    for (final r in await _q(
      {'metric_series'},
      'SELECT date, key, value FROM metric_series ORDER BY date, key',
    )) {
      (x.series[r['date'] as String] ??= {})[r['key'] as String] = r['value'];
    }
    for (final r in await _q(
      {'metric_method'},
      'SELECT date, key, method, family, class FROM metric_method '
      'ORDER BY date, key',
    )) {
      (x.methods[r['date'] as String] ??= {})[r['key'] as String] = {
        'method': r['method'],
        'family': r['family'],
        'class': r['class'],
      };
    }
    for (final r in await _q(
      {'sleep_override'},
      'SELECT day_id, onset_ts, offset_ts, source, created_at '
      'FROM sleep_override',
    )) {
      x.overrides[r['day_id'] as String] = {
        'source': r['source'],
        'start': _iso(r['onset_ts'] as num),
        'end': _iso(r['offset_ts'] as num),
        'created_at': r['created_at'],
      };
    }
    for (final r in await _q(
      {'sleep_nap'},
      'SELECT day_id, start_ts, end_ts, source, created_at FROM sleep_nap '
      'ORDER BY day_id, start_ts',
    )) {
      (x.naps[r['day_id'] as String] ??= []).add({
        'start_ts': r['start_ts'],
        'end_ts': r['end_ts'],
        'source': r['source'],
        'created_at': r['created_at'],
      });
    }
    return x;
  }

  /// The `records` rows for one day: the day itself, then its sleeps.
  /// [sleepScore] is the figure the Sleep tab shows, when one exists.
  Future<List<Map<String, Object?>>> dayRecords(
    DayHead h,
    DayExtras x, {
    Map<String, Object?>? sleepScore,
    required String updatedAt,
  }) async {
    final row = (await _q(
      {'day_result'},
      'SELECT payload_json, window_json FROM day_result '
      'WHERE day_id = ? AND algo_version = ?',
      [h.day, h.algoVersion],
    ))
        .firstOrNull;
    if (row == null) return const [];
    Object? decode(Object? s) {
      try {
        return s is String ? jsonDecode(s) : null;
      } catch (_) {
        return null;
      }
    }

    final payload = decode(row['payload_json']);
    Map<String, Object?> record(String kind, String key, Object? data) => {
          'kind': kind,
          'key': key,
          'day': h.day,
          'data': data,
          'algo_version': '${h.algoVersion}',
          'updated_at': updatedAt,
        };

    return [
      record('day', h.day, {
        'day': h.day,
        'algo_version': h.algoVersion,
        'computed_at': _iso(h.computedAt / 1000),
        'finalized': h.finalized,
        'partial': h.partial,
        'skipped': h.skipped,
        'payload': payload,
        'window': decode(row['window_json']),
        'series': x.series[h.day] ?? const {},
        'methods': x.methods[h.day] ?? const {},
        'sleep_score': sleepScore,
      }),
      for (final s in sleepRecordsOf(h.day, payload, x))
        record('sleep', s.key, s.value),
    ];
  }

  /// A day's sleeps out of its stored payload and the correction tables.
  static List<MapEntry<String, Map<String, Object?>>> sleepRecordsOf(
    String day,
    Object? payload,
    DayExtras x,
  ) {
    Map? at(Object? m, String k) => m is Map && m[k] is Map ? m[k] as Map : null;
    // Each block is an envelope: the figures sit under `value`.
    Map? env(Map? m, String k) => at(at(m, k), 'value') ?? at(m, k);
    int? minutes(Object? sec) => sec is num ? (sec / 60).round() : null;

    final out = <MapEntry<String, Map<String, Object?>>>[];
    final p = payload is Map ? payload : const {};
    final sleep = at(p, 'sleep');
    final acct = env(sleep, 'accounting');
    final win = env(sleep, 'window');
    final override = x.overrides[day];
    if (acct?['tst_sec'] is num || override != null) {
      final on = win?['onset_ms'], off = win?['offset_ms'];
      out.add(MapEntry('main:$day', {
        'type': 'main',
        'day': day,
        'start': on is num ? _iso(on / 1000) : null,
        'end': off is num ? _iso(off / 1000) : null,
        'asleep_min': minutes(acct?['tst_sec']),
        'in_bed_min': minutes(acct?['in_bed_sec']),
        'awake_min': minutes(acct?['waso_sec']),
        'efficiency_pct': acct?['efficiency_pct'],
        'stages': {
          'light_min': minutes(acct?['light_sec']),
          'deep_min': minutes(acct?['deep_sec']),
          'rem_min': minutes(acct?['rem_sec']),
          'wake_min': minutes(acct?['wake_sec']),
          'deep_low_confidence': acct?['deep_low_confidence'],
        },
        'awakenings': acct?['awakenings'],
        'confidence': at(sleep, 'accounting')?['confidence'],
        'source': p['sleep_source'],
        'absence_reason': sleep?['absence_reason'],
        'hypnogram': at(p, 'series')?['hypnogram'],
        // A correction she made: 'rejected' is "Not sleep".
        'override': override,
        'not_sleep': override?['source'] == 'rejected',
      }));
    }

    final naps = <int, Map<String, Object?>>{};
    final detected = at(p, 'naps')?['value'];
    if (detected is List) {
      for (final n in detected) {
        if (n is! Map || n['start'] is! num || n['end'] is! num) continue;
        naps[(n['start'] as num).toInt()] = {
          'type': 'nap',
          'day': day,
          'start': _iso(n['start'] as num),
          'end': _iso(n['end'] as num),
          'duration_min': n['duration_min'],
          'source': n['source'] ?? 'detected',
        };
      }
    }
    for (final n in x.naps[day] ?? const <Map<String, Object?>>[]) {
      final start = (n['start_ts'] as num).toInt();
      final rec = naps[start] ??= {
        'type': 'nap',
        'day': day,
        'start': _iso(start),
        'end': _iso(n['end_ts'] as num),
      };
      // Her own entry or decision: 'rejected' is "not a nap".
      rec['edit'] = {'source': n['source'], 'created_at': n['created_at']};
      rec['not_sleep'] = n['source'] == 'rejected';
    }
    for (final e in naps.entries) {
      out.add(MapEntry('nap:$day:${e.key}', e.value));
    }
    return out;
  }

  // ── workouts ─────────────────────────────────────────────────────────────

  /// Finished workouts keyed by id, and how many were left out because she
  /// marked them private. Neither the route nor the title is read.
  Future<({Map<String, Map<String, Object?>> rows, int private})>
      workouts() async {
    final rows = await _q(
      {'sessions'},
      'SELECT id, type, status, start_ts, end_ts, duration_min, strain, '
      'avg_hr, max_hr, zone_min_json, calories, steps, cadence_spm, hrr_bpm, '
      'rpe, vo2max_estimate, source, device_family, private '
      "FROM sessions WHERE status != 'live' ORDER BY start_ts",
    );
    final out = <String, Map<String, Object?>>{};
    var private = 0;
    for (final r in rows) {
      if (r['private'] == 1) {
        private++;
        continue;
      }
      Object? zones;
      try {
        final z = r['zone_min_json'];
        zones = z is String ? jsonDecode(z) : null;
      } catch (_) {}
      final start = r['start_ts'] as num, end = r['end_ts'] as num?;
      out[r['id'] as String] = {
        'type': r['type'],
        'status': r['status'],
        'start': _iso(start),
        'end': end == null ? null : _iso(end),
        'duration_min': r['duration_min'],
        'strain': r['strain'],
        'avg_hr': r['avg_hr'],
        'max_hr': r['max_hr'],
        'zones_min': zones,
        'calories': r['calories'],
        'steps': r['steps'],
        'cadence_spm': r['cadence_spm'],
        'hr_recovery_bpm': r['hrr_bpm'],
        'rpe': r['rpe'],
        'vo2max_estimate': r['vo2max_estimate'],
        'source': r['source'],
        'device_family': r['device_family'],
      };
    }
    return (rows: out, private: private);
  }

  // ── run log ──────────────────────────────────────────────────────────────

  /// Band battery, last band sync and the newest data on the phone.
  Future<Map<String, Object?>> deviceFacts() async {
    final out = <String, Object?>{};
    Future<void> one(String key, Future<Object?> Function() read) async {
      try {
        out[key] = await read();
      } catch (e) {
        out['${key}_error'] = '$e';
      }
    }

    await one('band_battery_pct', () async => (await _q(
          {'band_battery'},
          'SELECT battery_pct FROM band_battery ORDER BY ts DESC LIMIT 1',
        ))
            .firstOrNull?['battery_pct']);
    await one('last_band_sync', () async {
      final ms = (await _q(
        {'sync_cursor'},
        "SELECT updated_at FROM sync_cursor WHERE name = 'rec_ts_hw'",
      ))
          .firstOrNull?['updated_at'];
      return ms is num ? _iso(ms / 1000) : null;
    });
    await one('last_data', () async {
      final s = (await _q(
        {'decoded_onehz'},
        'SELECT MAX(rec_ts) AS hi FROM decoded_onehz',
      ))
          .first['hi'];
      return s is num && s > 0 ? _iso(s) : null;
    });
    return out;
  }
}
