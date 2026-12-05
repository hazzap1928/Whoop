// EmmaFit Sleep: how the score is made sits behind an info tap on the
// "What made your score" card, not in the main flow.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/screens/sleep_detail.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

void main() {
  testWidgets('the score footnote appears only after the info tap', (t) async {
    final score = sleepScore(
      asleepMin: 440,
      needMin: 480,
      efficiencyPct: 90,
      consistency: 80,
      stressSi: 120,
      nightNumber: 30,
    )!;
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.dark),
      home: Scaffold(
          body: SingleChildScrollView(child: SleepScoreBreakdown(score))),
    ));
    expect(find.text('Efficiency score'), findsOneWidget);
    expect(find.textContaining('Our own 0–100 score'), findsNothing);

    await t.tap(find.text('How this score is made'));
    await t.pumpAndSettle();
    expect(find.textContaining('Our own 0–100 score'), findsOneWidget);

    await t.tap(find.text('How this score is made'));
    await t.pumpAndSettle();
    expect(find.textContaining('Our own 0–100 score'), findsNothing);
  });
}
