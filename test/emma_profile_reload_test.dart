// Snag S6: Me is kept alive by the shell, so it must re-read when durable data
// changes (a derive, an import). It used to keep what it read at launch, which
// left "Sleep need: Not yet" beside a Sleep tab showing the learned need.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/l10n/app_localizations.dart';
import 'package:openstrap_edge/state/app_state.dart';
import 'package:openstrap_edge/state/clock_format.dart';
import 'package:openstrap_edge/state/locale_controller.dart';
import 'package:openstrap_edge/theme/theme_controller.dart';
import 'package:openstrap_edge/state/units_controller.dart';
import 'package:openstrap_edge/ui2/profile/profile.dart';
import 'package:openstrap_edge/ui2/ui2.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('Me re-reads its stats when the data revision moves', (t) async {
    t.view.physicalSize = const Size(390, 4000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final app = AppState.forTesting();
    addTearDown(app.dispose);
    app.user = {'name': 'Emma', 'height_cm': 160};
    await t.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<LocaleController>.value(
            value: LocaleController.seed(null)),
        ChangeNotifierProvider<AppState>.value(value: app),
        ChangeNotifierProvider(
            create: (_) => UnitsController.seed(UnitSystem.metric)),
        ChangeNotifierProvider(
            create: (_) =>
                ThemeController.seed(AppThemeChoice.dark, Brightness.dark)),
        ChangeNotifierProvider(
            create: (_) => ClockFormatController.seed(ClockFormat.h24)),
      ],
      child: MaterialApp(
        theme: buildTheme(Brightness.dark),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const ProfileHome(asTab: true),
      ),
    ));
    await t.pumpAndSettle();
    expect(find.textContaining('160'), findsOneWidget);

    // Something durable changed underneath; nothing was pushed or popped.
    app.user = {'name': 'Emma', 'height_cm': 172};
    app.insightsRevision.value++;
    await t.pumpAndSettle();
    expect(find.textContaining('172'), findsOneWidget);
    expect(find.textContaining('160'), findsNothing);
  });
}
