// harry_tools.dart — the three things Harry can do, all on the phone, all
// read-only: `run_sql`, `get_today`, `plot_chart`.
//
// The names and inputs match the definitions the server gives the AI
// (server/functions/harry/prompt.ts). Each input is checked before anything
// runs; a bad one comes back as an error result with a short reason, so the
// AI can correct itself. Nothing here writes, logs, or reaches the network.
//
// Also here: the daily snapshot the greeting is written from, and the date
// line that starts every typed message.

import 'dart:convert';

import 'package:clock/clock.dart';

import '../coach/coach_engine.dart' show ChartSpec;
import '../data/day_label.dart';
import '../models/payloads.dart' show todayHeadlineOf;
import 'harry_db.dart';

class HarryToolResult {
  const HarryToolResult(this.content, {this.isError = false, this.chart});
  final String content;
  final bool isError;

  /// Set by `plot_chart`: the figure to draw in the chat.
  final ChartSpec? chart;
}

const _weekdays = [
  'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday',
];

/// The phone's local date, time and time zone, e.g.
/// `Tuesday 2026-12-22 08:15 GMT (UTC+00:00)`.
String harryNowLine([DateTime? at]) {
  final n = at ?? clock.now();
  String two(int v) => v.toString().padLeft(2, '0');
  final off = n.timeZoneOffset;
  final sign = off.isNegative ? '-' : '+';
  final m = off.inMinutes.abs();
  return '${_weekdays[n.weekday - 1]} ${n.year}-${two(n.month)}-${two(n.day)} '
      '${two(n.hour)}:${two(n.minute)} ${n.timeZoneName} '
      '(UTC$sign${two(m ~/ 60)}:${two(m % 60)})';
}

class HarryTools {
  HarryTools({required this.getToday});

  /// `LocalRepository.getToday`, the same read the Today screen makes.
  final Future<Map<String, dynamic>> Function() getToday;

  /// Recovery, strain and sleep exactly as the Today screen shows them. The
  /// headline is built field by field, so nothing else in the app's "today"
  /// (her profile, her name) can ride along.
  Future<Map<String, dynamic>> today() async =>
      todayHeadlineOf(await getToday());

  /// Today's recovery under the headline rule, for the views: the final
  /// number or nothing. If today cannot be read, it is masked.
  Future<({String day, num? readiness})> todayReadiness() async {
    try {
      final h = await today();
      return (
        day: '${h['day'] ?? todayLabel()}',
        readiness:
            h['recovery_state'] == 'final' ? h['recovery'] as num? : null,
      );
    } catch (_) {
      return (day: todayLabel(), readiness: null);
    }
  }

  /// The greeting's one user message: today, and the seven days before it.
  /// Band data only. No name, no workout list.
  Future<String> snapshot() async {
    final head = await today();
    final t = await todayReadiness();
    return jsonEncode({
      'local_time': harryNowLine(),
      'today': head,
      'last_7_days': await HarryDb.lastDays(7, today: t),
    });
  }

  /// Runs one tool call. Never throws.
  Future<HarryToolResult> run(String name, Object? input) async {
    try {
      switch (name) {
        case 'run_sql':
          final sql = input is Map ? input['sql'] : null;
          if (sql is! String || sql.trim().isEmpty) {
            return const HarryToolResult(
                'sql must be one SELECT statement, as text.',
                isError: true);
          }
          final r = await HarryDb.runSql(sql, today: await todayReadiness());
          return HarryToolResult(r.text, isError: r.isError);
        case 'get_today':
          return HarryToolResult(jsonEncode(await today()));
        case 'plot_chart':
          return _plot(input);
        default:
          return const HarryToolResult('There is no such tool.', isError: true);
      }
    } catch (_) {
      // The reason is not passed on: an exception's text can quote data.
      return const HarryToolResult('That could not be read just now.',
          isError: true);
    }
  }

  static const _chartTypes = {'bar', 'line', 'area'};

  static HarryToolResult _plot(Object? input) {
    HarryToolResult bad(String why) => HarryToolResult(why, isError: true);
    if (input is! Map) return bad('plot_chart needs an object.');
    final type = input['type'], title = input['title'];
    final labels = input['x_labels'], series = input['series'];
    final unit = input['unit'];
    if (type is! String || !_chartTypes.contains(type)) {
      return bad('type must be bar, line or area.');
    }
    if (title is! String) return bad('title must be text.');
    if (labels is! List || labels.isEmpty || labels.any((l) => l is! String)) {
      return bad('x_labels must be a list of text labels.');
    }
    if (labels.length > 400) return bad('At most 400 points.');
    if (unit != null && unit is! String) return bad('unit must be text.');
    if (series is! List || series.isEmpty || series.length > 6) {
      return bad('series must hold one to six lines.');
    }
    for (final s in series) {
      if (s is! Map || s['name'] is! String || s['values'] is! List) {
        return bad('Each series needs a name and a list of values.');
      }
      final values = s['values'] as List;
      if (values.length != labels.length) {
        return bad('Each series needs one value per x label; use null for '
            'a gap.');
      }
      if (values.any((v) => v != null && (v is! num || !v.isFinite))) {
        return bad('values must be numbers or null.');
      }
      if (values.every((v) => v == null)) {
        return bad('A series cannot be all gaps.');
      }
    }
    final spec = ChartSpec.tryParse({
      'type': type, 'title': title, 'x_labels': labels, 'series': series,
      'unit': unit ?? '',
    });
    if (spec == null) return bad('That chart could not be drawn.');
    return HarryToolResult('Chart drawn for her.', chart: spec);
  }
}
