// EmmaFit Health monitor (snag S4): the tile counts only what last night
// produced, keeps amber for the direction worth watching, and the sheet leaves
// out a reading the band could not take.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:openstrap_edge/ui2/screens/screens.dart';
import 'package:openstrap_edge/ui2/ui2.dart';
import 'support/emma_fonts.dart';

String _whole(double x) => '${x.round()}';

VitalReading _rhr(double? v, {bool band = true}) => VitalReading(
    'resting_hr', 'Resting heart rate', LucideIcons.heart, v, 'bpm',
    band ? const UsualRange(48.5, 54) : null, _whole);
VitalReading _hrv(double? v) => VitalReading('hrv', 'HRV',
    LucideIcons.activity, v, 'ms', const UsualRange(41, 55), _whole);
VitalReading _resp(double? v) => VitalReading('resp_rate', 'Respiratory rate',
    LucideIcons.wind, v, 'br/min', const UsualRange(13.4, 14.7), _whole);
VitalReading _skin(double? v) => VitalReading('skin_temp', 'Skin temperature',
    LucideIcons.thermometer, v, 'SD', const UsualRange(-1, 1), _whole);

TodayVitals _v(List<VitalReading> rows) =>
    TodayVitals(ownNight: true, rows: rows);

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await loadEmmaFonts();
  });

  test('a low resting heart rate alone is not a warning (3 Dec night)', () {
    // The real night: only the resting rate was produced, 43 against 49–54.
    final s = _v([_rhr(43.1), _hrv(null), _resp(null), _skin(null)]).status();
    expect(s.warn, isFalse);
    expect(s.ok, isTrue);
    expect(s.title, 'All normal');
    expect(s.sub, 'Resting heart rate below usual');
  });

  test('only measured readings are counted', () {
    final s = _v([_rhr(51), _hrv(48), _resp(null), _skin(0.2)]).status();
    expect(s.title, 'All normal');
    expect(s.sub, '3 of 3 fine');
  });

  test('amber only in the worrying direction', () {
    expect(_v([_rhr(60)]).status().title, 'Elevated · Resting heart rate');
    expect(_v([_rhr(60)]).status().warn, isTrue);
    expect(_v([_hrv(30)]).status().title, 'Low · HRV');
    expect(_v([_resp(17)]).status().title, 'Elevated · Respiratory rate');
    expect(_v([_skin(2)]).status().title, 'Elevated · Skin temperature');
    // The other way round is neutral.
    expect(_v([_hrv(70)]).status().warn, isFalse);
    expect(_v([_hrv(70)]).status().sub, 'HRV above usual');
    expect(_v([_skin(-2)]).status().warn, isFalse);
    // A worrying reading wins over a neutral one, and the count is honest.
    final mixed = _v([_rhr(43), _hrv(30), _resp(14)]).status();
    expect(mixed.title, 'Low · HRV');
    expect(mixed.sub, '2 of 3 fine');
    // Good news on two readings and a worry on the third is not "0 of 3".
    final good = _v([_rhr(43), _hrv(70), _resp(17)]).status();
    expect(good.title, 'Elevated · Respiratory rate');
    expect(good.sub, '2 of 3 fine');
    // Good news alone is never amber.
    final allGood = _v([_rhr(43), _hrv(70), _resp(14)]).status();
    expect(allGood.warn, isFalse);
    expect(allGood.title, 'All normal');
  });

  test('no usual range yet says so instead of judging', () {
    final s = _v([_rhr(50, band: false)]).status();
    expect(s.title, 'Learning your usual ranges');
    expect(s.warn, isFalse);
    expect(s.ok, isFalse);
  });

  testWidgets('sheet leaves out what was not measured', (tester) async {
    final v = _v([_rhr(43.1), _hrv(null), _resp(null), _skin(null)]);
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.dark),
      home: Builder(
        builder: (c) => Scaffold(
          body: Center(
            child: TextButton(
                onPressed: () => showHealthMonitorSheet(c, v),
                child: const Text('open')),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Resting heart rate'), findsOneWidget);
    expect(find.text('Your usual: 49–54 bpm · Below usual'), findsOneWidget);
    expect(find.text('HRV'), findsNothing);
    expect(find.text('Respiratory rate'), findsNothing);
    expect(find.text('Skin temperature'), findsNothing);
    expect(find.text('—'), findsNothing);
  });
}
