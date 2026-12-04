// Snag S10: Me said "Resting heart rate: Not yet" while Today's Health monitor
// showed 45 bpm from the same night. Not a stale read (S6 already re-reads Me):
// the row read `getZones()`'s 28-day median, which that call withholds unless
// both zone anchors were measured — and on an unstamped strap the ceiling never
// is. Me now reads last night's resting rate exactly as Today does.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/data/local_repository.dart';
import 'package:openstrap_edge/l10n/app_localizations.dart';
import 'package:openstrap_edge/state/app_state.dart';
import 'package:openstrap_edge/state/clock_format.dart';
import 'package:openstrap_edge/state/locale_controller.dart';
import 'package:openstrap_edge/state/units_controller.dart';
import 'package:openstrap_edge/theme/theme_controller.dart';
import 'package:openstrap_edge/ui2/profile/profile.dart';
import 'package:openstrap_edge/ui2/ui2.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Repo extends LocalRepository {
  _Repo(this.today);
  Map<String, dynamic> today;

  @override
  Future<Map<String, dynamic>> getToday() async => today;
  @override
  Future<Map<String, dynamic>> getInsights() async => const {};
  @override
  Future<Map<String, dynamic>> getProfile() async => const {};
  // Zones as on an unstamped strap: an age-estimate ceiling, no resting median.
  @override
  Future<Map<String, dynamic>> getZones() async =>
      {'source': 'tanaka', 'max_hr': 190, 'resting_hr': null, 'zones': []};
}

Map<String, dynamic> _today(num? rhr, {bool heldOver = false}) => {
      'daily': {
        if (rhr != null)
          'resting_hr': {'value': rhr, 'unit': 'bpm', 'tier': 'ESTIMATE'},
      },
      'status': {
        'today_day': '2026-12-04',
        if (heldOver) ...{
          'showing_prior_overnight': true,
          'overnight_day': '2026-12-02',
        },
      },
    };

Future<AppState> _pump(WidgetTester t, _Repo repo) async {
  t.view.physicalSize = const Size(390, 4000);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final app = AppState.forTesting();
  addTearDown(app.dispose);
  app.user = {'name': 'Emma'};
  app.repo = repo;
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
  return app;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('Me shows the resting rate Today shows, not a withheld median',
      (t) async {
    await _pump(t, _Repo(_today(44.57)));
    expect(find.text('45 bpm'), findsOneWidget);
  });

  testWidgets('A night that is not today\'s is not shown as last night',
      (t) async {
    await _pump(t, _Repo(_today(44.57, heldOver: true)));
    expect(find.text('45 bpm'), findsNothing);
  });

  testWidgets('The resting rate follows the data revision', (t) async {
    final repo = _Repo(_today(null));
    final app = await _pump(t, repo);
    expect(find.text('45 bpm'), findsNothing);
    repo.today = _today(44.57);
    app.insightsRevision.value++;
    await t.pumpAndSettle();
    expect(find.text('45 bpm'), findsOneWidget);
  });

  testWidgets('About-you values follow AppState without a revision',
      (t) async {
    final app = await _pump(t, _Repo(_today(null)));
    app.user = {'name': 'Emma', 'height_cm': 172};
    app.notifyListeners();
    await t.pumpAndSettle();
    expect(find.textContaining('172'), findsOneWidget);
  });
}
