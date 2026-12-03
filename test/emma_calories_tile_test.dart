// Snag S7: the Today Calories tile names both numbers. The big figure is
// active energy; the line under it is the total once resting burn is added.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/l10n/app_localizations.dart';
import 'package:openstrap_edge/models/metric.dart';
import 'package:openstrap_edge/ui2/screens/screens.dart';
import 'package:openstrap_edge/ui2/ui2.dart';
import 'support/emma_fonts.dart';

Widget _host(Widget child) => MaterialApp(
      theme: buildTheme(Brightness.dark),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: Center(child: SizedBox(width: 390, child: child))),
    );

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await loadEmmaFonts();
  });

  testWidgets('active and total are each labelled (3 Dec figures)', (t) async {
    await t.pumpWidget(_host(const StepsCaloriesRow(
      steps: Metric(value: 12460, confidence: .9),
      calories: Metric(value: 20, confidence: .5),
      caloriesTotal: Metric(value: 1166, confidence: .5),
      stepGoal: 10000,
    )));
    await t.pumpAndSettle();
    expect(find.text('Active calories'), findsOneWidget);
    expect(find.text('20'), findsOneWidget);
    expect(find.text('kcal from activity so far'), findsOneWidget);
    expect(find.text('1,166 kcal with resting burn'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('no total: no second line, and no number invented', (t) async {
    await t.pumpWidget(_host(const StepsCaloriesRow(
      steps: Metric.empty,
      calories: Metric.empty,
      caloriesTotal: Metric.empty,
      stepGoal: 10000,
    )));
    await t.pumpAndSettle();
    expect(find.textContaining('resting burn'), findsNothing);
    expect(find.textContaining(RegExp(r'\d')), findsNothing);
  });
}
