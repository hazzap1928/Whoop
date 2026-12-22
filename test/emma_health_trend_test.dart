// EmmaFit health trend screen (snag H4): one screen per Health monitor
// metric. Missing nights stay gaps, the usual band waits for enough nights,
// six months of nights draw, and forward is off on the current period.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/screens/screens.dart';
import 'package:openstrap_edge/ui2/ui2.dart';
import 'support/emma_fonts.dart';

final _today = DateTime(2026, 12, 22);

/// Newest-last nightly points at local noon, ending on [_today].
List<ChartPoint> _nights(List<double?> v) => [
      for (var i = 0; i < v.length; i++)
        if (v[i] != null)
          (
            t: DateTime(_today.year, _today.month,
                        _today.day - (v.length - 1 - i), 12)
                    .millisecondsSinceEpoch ~/
                1000,
            v: v[i]!,
          ),
    ];

Map<String, dynamic> _hrvBaseline(int n) => {
      'hrv': {'baseline': 50.0, 'spread': 4.0, 'n_valid': n},
    };

Future<void> _pump(WidgetTester t, String key, HealthTrendData d) async {
  t.view.physicalSize = const Size(390 * 3, 844 * 3);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(
    theme: buildTheme(Brightness.dark),
    home: HealthTrendScreen(key, data: d),
  ));
  await t.pumpAndSettle();
}

SparklinePainter _chart(WidgetTester t) => t
    .widgetList<CustomPaint>(find.byType(CustomPaint))
    .map((w) => w.painter)
    .whereType<SparklinePainter>()
    .single;

Pressable _arrow(WidgetTester t, String label) => t.widget<Pressable>(
    find.byWidgetPredicate((w) => w is Pressable && w.semanticLabel == label));

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await loadEmmaFonts();
  });

  testWidgets('a week with missing nights keeps them as gaps', (t) async {
    final week = <double?>[52, null, 47, null, null, 55, 51];
    await _pump(
        t,
        'hrv',
        HealthTrendData(
          points: _nights([for (var i = 0; i < 20; i++) 50, ...week]),
          baselines: _hrvBaseline(20),
          anchor: _today,
        ));
    final c = _chart(t);
    expect(c.values, week);
    expect(c.values.contains(0), isFalse);
    // One label per measured night, none on a gap.
    expect(c.labels, ['52', null, '47', null, null, '55', '51']);
    expect(c.dots, isTrue);
    expect(c.band, isNotNull);
    // The average is of the four measured nights only.
    expect(find.textContaining('51', findRichText: true), findsWidgets);
    expect(find.text('Within your usual this week'), findsOneWidget);
    expect(find.text('Week'), findsOneWidget);
    expect(find.text('16 – 22 Dec'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('under 14 nights there is no band, and it says so', (t) async {
    await _pump(
        t,
        'hrv',
        HealthTrendData(
          points: _nights([48, 51, 47, 53, 50, 49, 52, 46, 50]),
          baselines: _hrvBaseline(9),
          anchor: _today,
        ));
    expect(_chart(t).band, isNull);
    expect(find.text('Your usual range appears after 14 nights (9 so far)'),
        findsOneWidget);
    expect(find.textContaining('your usual this week'), findsNothing);
    // Month shows the nine days there are and says how short that is.
    await t.tap(find.text('Month'));
    await t.pumpAndSettle();
    expect(_chart(t).values.length, 30);
    expect(_chart(t).values.whereType<double>().length, 9);
    expect(find.text('Only 9 days so far'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('skin temperature shows an early range before 14 nights',
      (t) async {
    await _pump(
        t,
        'skin_temp',
        HealthTrendData(
          points: _nights([33.4, 33.6, null, 33.5, 33.3, 33.7, 34.6]),
          anchor: _today,
        ));
    expect(_chart(t).band, isNotNull);
    expect(find.textContaining('Early estimate'), findsOneWidget);
    expect(find.textContaining('°C', findRichText: true), findsWidgets);
    expect(t.takeException(), isNull);
  });

  testWidgets('six months of nights draw on the 6 months period', (t) async {
    await _pump(
        t,
        'resting_hr',
        HealthTrendData(
          points: _nights([
            for (var i = 0; i < 200; i++) i % 11 == 3 ? null : 52.0 + i % 5,
          ]),
          baselines: const {
            'resting_hr': {'baseline': 54.0, 'spread': 2.0, 'n_valid': 28},
          },
          anchor: _today,
        ));
    await t.tap(find.text('6 months'));
    await t.pumpAndSettle();
    final c = _chart(t);
    expect(c.values.length, 182);
    expect(c.values.contains(null), isTrue);
    expect(c.band, isNotNull);
    expect(c.dots, isFalse);
    // Highest, lowest and newest only.
    expect(c.labels!.whereType<String>().length, inInclusiveRange(1, 3));
    expect(find.textContaining('so far'), findsNothing);
    expect(find.text('24 Jun – 22 Dec'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('forward is off on the current period', (t) async {
    await _pump(
        t,
        'hrv',
        HealthTrendData(
          points: _nights([for (var i = 0; i < 40; i++) 46.0 + i % 9]),
          baselines: _hrvBaseline(28),
          anchor: _today,
        ));
    expect(_arrow(t, 'Later').onTap, isNull);
    expect(_arrow(t, 'Earlier').onTap, isNotNull);
    await t.tap(find.byWidget(_arrow(t, 'Earlier')));
    await t.pumpAndSettle();
    expect(find.text('9 – 15 Dec'), findsOneWidget);
    expect(_arrow(t, 'Later').onTap, isNotNull);
    await t.tap(find.byWidget(_arrow(t, 'Later')));
    await t.pumpAndSettle();
    expect(find.text('16 – 22 Dec'), findsOneWidget);
    expect(_arrow(t, 'Later').onTap, isNull);
    expect(t.takeException(), isNull);
  });

  testWidgets('amber only in the worrying direction', (t) async {
    Color? sentenceColour(String text) =>
        t.widget<Text>(find.text(text)).style?.color;
    // HRV well below her usual: worth a look.
    await _pump(
        t,
        'hrv',
        HealthTrendData(
          points: _nights([for (var i = 0; i < 20; i++) 30]),
          baselines: _hrvBaseline(20),
          anchor: _today,
        ));
    expect(sentenceColour('Below your usual this week'), C.stressHigh);
    // A resting heart rate below her usual is not a concern.
    await t.pumpWidget(const SizedBox());
    await _pump(
        t,
        'resting_hr',
        HealthTrendData(
          points: _nights([for (var i = 0; i < 20; i++) 44]),
          baselines: const {
            'resting_hr': {'baseline': 54.0, 'spread': 2.0, 'n_valid': 20},
          },
          anchor: _today,
        ));
    expect(sentenceColour('Below your usual this week'), isNot(C.stressHigh));
  });
}
