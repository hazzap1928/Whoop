// EmmaFit Stress: the Today tile shows last night's score with the pipeline's
// own level, and the Stress screen never shows a number it was not given.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/models/metric.dart';
import 'package:openstrap_edge/ui2/screens/screens.dart';
import 'package:openstrap_edge/ui2/screens/stress_screen.dart';
import 'package:openstrap_edge/ui2/ui2.dart';
import 'support/emma_fonts.dart';

Widget _frame(Widget child) => MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.dark),
      home: Builder(
        builder: (c) => child is Scaffold
            ? child
            : Scaffold(
                backgroundColor: P.of(c).bg,
                body: SafeArea(child: Center(child: child)),
              ),
      ),
    );

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await loadEmmaFonts();
  });

  test('level colours follow the brief', () {
    expect(stressLevelColor('low'), C.stressLow);
    expect(stressLevelColor('normal'), C.stressMedium);
    expect(stressLevelColor('elevated'), C.stressHigh);
    expect(stressLevelColor('high'), C.stressHigh);
    expect(stressLevelColor(null), isNull);
  });

  testWidgets('tile: score and level word, last night', (tester) async {
    await tester.pumpWidget(_frame(SizedBox(
      width: 180,
      child: StressMonitorTile(
          stress: const Metric(value: 41, confidence: .8),
          level: 'normal',
          onTap: () {}),
    )));
    expect(find.text('41'), findsOneWidget);
    expect(find.text('Normal'), findsOneWidget);
    expect(find.text('Last night'), findsOneWidget);
  });

  testWidgets('tile: no score is not a number', (tester) async {
    await tester.pumpWidget(_frame(SizedBox(
      width: 180,
      child: StressMonitorTile(stress: Metric.empty, onTap: () {}),
    )));
    expect(find.text('No reading last night'), findsOneWidget);
    expect(find.textContaining(RegExp(r'\d')), findsNothing);
  });

  testWidgets('screen: own night with a score shows it, no repo hides Today',
      (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 1400 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_frame(const StressScreen(
      vitals: TodayVitals(
        ownNight: true,
        stress: Metric(value: 62, confidence: .8),
        stressLevel: 'elevated',
      ),
    )));
    await tester.pumpAndSettle();
    expect(find.text('62'), findsOneWidget);
    expect(find.text('Elevated'), findsOneWidget);
    expect(find.textContaining('Not a medical measure'), findsOneWidget);
    // No repository → no daytime data → the Today section is not drawn.
    expect(find.text(StressCopy.heartRate), findsNothing);
    expect(find.text(StressCopy.hrvStill), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('screen: a held-over night shows no score', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 1400 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_frame(const StressScreen(
      vitals: TodayVitals(stress: Metric(value: 62, confidence: .8)),
    )));
    await tester.pumpAndSettle();
    expect(find.text(StressCopy.waiting), findsOneWidget);
    expect(find.text('62'), findsNothing);
  });
}
