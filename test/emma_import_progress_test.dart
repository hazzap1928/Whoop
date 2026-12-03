// Snag S9: a file import reports how many days it has read, so the Your data
// screen can show it is alive. `runImport` only passes on the importers' own
// progress callback; nothing here runs a real import.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/state/app_state.dart';
import 'package:openstrap_edge/ui2/onboarding/welcome.dart';

/// Stands in for the raw-sensor importer: reports three days, lands three.
class _ProgressSpy extends AppState {
  _ProgressSpy() : super.forTesting();

  @override
  Future<int> importNoopCsv(String path,
      {void Function(int days)? onProgress}) async {
    for (var d = 1; d <= 3; d++) {
      onProgress?.call(d);
    }
    return 3;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('days read so far reach the caller, cumulative across files', () async {
    final tmp = await Directory.systemTemp.createTemp('emma_import_progress_');
    addTearDown(() => tmp.delete(recursive: true));
    // The header a raw-sensor export starts with, so it routes to that
    // importer (see import_routing_test).
    const csv = 'unix_s,iso_utc,stream,hr_bpm,rr_ms,grav_x,grav_y,grav_z\n'
        '1754000000,2026-08-01T00:00:00Z,hr,61,,,,\n';
    final a = File('${tmp.path}/a-raw-sensor.csv')..writeAsStringSync(csv);
    final b = File('${tmp.path}/b-raw-sensor.csv')..writeAsStringSync(csv);
    final app = _ProgressSpy();
    addTearDown(app.dispose);

    final seen = <int>[];
    final outcome =
        await runImport(app, [a.path, b.path], onProgress: seen.add);
    expect(seen, [1, 2, 3, 4, 5, 6]);
    expect(outcome.days, 6);
  });

  test('no listener is fine', () async {
    final tmp = await Directory.systemTemp.createTemp('emma_import_progress_');
    addTearDown(() => tmp.delete(recursive: true));
    final a = File('${tmp.path}/a-raw-sensor.csv')
      ..writeAsStringSync(
          'unix_s,iso_utc,stream,hr_bpm,rr_ms,grav_x,grav_y,grav_z\n'
          '1754000000,2026-08-01T00:00:00Z,hr,61,,,,\n');
    final app = _ProgressSpy();
    addTearDown(app.dispose);
    expect((await runImport(app, [a.path])).days, 3);
  });
}
