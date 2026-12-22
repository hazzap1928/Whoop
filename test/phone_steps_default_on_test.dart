// Phone step counting is on unless someone switched it off. The band only
// counts steps inside a workout, so an install that never touched the switch
// showed a few hundred steps a day (Emma, 7 and 8 Dec).
//
// Also pinned here: the launch read never raises the iOS motion prompt, the
// first read after the update takes the full window once, and a refused
// permission is said on the Steps card with a way to the phone's Settings.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/health/phone_pedometer.dart';
import 'package:openstrap_edge/l10n/app_localizations.dart';
import 'package:openstrap_edge/models/metric.dart';
import 'package:openstrap_edge/state/app_state.dart';
import 'package:openstrap_edge/ui2/profile/settings.dart';
import 'package:openstrap_edge/ui2/screens/screens.dart';
import 'package:openstrap_edge/ui2/ui2.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/app_state_sync_harness.dart';
import 'support/emma_fonts.dart';

const _db = 'phone_steps_default_on.db';

/// A fake iPhone step sensor. [status] is what iOS reports for the motion
/// permission; allowing the prompt flips it to authorized.
class _Sensor {
  _Sensor(this.status, {this.allowOnAsk = true});
  String status;
  final bool allowOnAsk;
  int prompts = 0;
  final Set<int> daysRead = {};

  Future<Object?> call(MethodCall c) async {
    switch (c.method) {
      case 'status':
        return status;
      case 'requestPermission':
        prompts++;
        status = allowOnAsk ? 'authorized' : 'denied';
        return allowOnAsk;
      case 'stepsInInterval':
        if (status != 'authorized') return null;
        final from = DateTime.fromMillisecondsSinceEpoch(
            (c.arguments as Map)['fromMs'] as int);
        daysRead.add(DateTime(from.year, from.month, from.day)
            .millisecondsSinceEpoch);
        return 40;
    }
    return null;
  }
}

Widget _host(Widget child) => MaterialApp(
      theme: buildTheme(Brightness.dark),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: Center(child: SizedBox(width: 390, child: child))),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  _Sensor install(_Sensor s) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(phoneStepsChannel, s.call);
    return s;
  }

  void prefs([Map<String, Object> saved = const {}]) =>
      SharedPreferences.setMockInitialValues({
        'phone_steps_healthstore_purged': true,
        ...saved,
      });

  void stubDerive(SyncRig rig) => rig.app.debugDeriveRun =
      (profile, {bool heavy = false, onDayDone}) async => 0;

  setUp(() async {
    await deriveDbSetUp(_db);
    prefs();
  });
  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(phoneStepsChannel, null);
    await deriveDbTearDown(_db);
  });

  test('no saved choice means on; a saved choice is kept', () {
    expect(AppState.phoneStepsChoice(null), isTrue);
    expect(AppState.phoneStepsChoice(true), isTrue);
    expect(AppState.phoneStepsChoice(false), isFalse);
  });

  test('fresh install: on, and the first read fills the full window once',
      syncCase((rig, timers) async {
    stubDerive(rig);
    final s = install(_Sensor('authorized'));
    await rig.app.debugLoadPhoneSteps();
    expect(rig.app.phoneStepsEnabled, isTrue);
    expect(rig.app.phoneStepsDenied, isFalse);
    expect(s.prompts, 0);
    expect(s.daysRead.length, PhonePedometer.fullSyncDays);
    final p = await SharedPreferences.getInstance();
    expect(p.getBool('phone_steps_backfilled'), isTrue);
    expect(p.getBool('phone_steps'), isNull,
        reason: 'a default is not a saved choice');

    // The next launch is back to the cheap routine read.
    s.daysRead.clear();
    await rig.app.debugLoadPhoneSteps();
    expect(s.daysRead.length, PhonePedometer.routineSyncDays);
  }, paired: false));

  test('existing install that never touched the switch: on, and backfilled',
      syncCase((rig, timers) async {
    // Other settings saved by build 1.0.0 (1), but no phone_steps key.
    prefs({'onboarding_choice': 'new', 'health_sync': false});
    stubDerive(rig);
    final s = install(_Sensor('authorized'));
    await rig.app.debugLoadPhoneSteps();
    expect(rig.app.phoneStepsEnabled, isTrue);
    expect(s.daysRead.length, PhonePedometer.fullSyncDays);
  }, paired: false));

  test('switched off stays off, and the sensor is never touched',
      syncCase((rig, timers) async {
    prefs({'phone_steps': false});
    var calls = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(phoneStepsChannel, (c) async {
      calls++;
      return null;
    });
    await rig.app.debugLoadPhoneSteps();
    await rig.app.askPhoneStepsIfNeeded();
    expect(rig.app.phoneStepsEnabled, isFalse);
    expect(rig.app.phoneStepsDenied, isFalse);
    expect(calls, 0);
  }, paired: false));

  test('switching it off is saved as a choice', syncCase((rig, timers) async {
    stubDerive(rig);
    install(_Sensor('authorized'));
    await rig.app.debugLoadPhoneSteps();
    await rig.app.disablePhoneSteps();
    final p = await SharedPreferences.getInstance();
    expect(p.getBool('phone_steps'), isFalse);
    await rig.app.debugLoadPhoneSteps();
    expect(rig.app.phoneStepsEnabled, isFalse);
  }, paired: false));

  test('never-asked permission: launch reads nothing and raises no prompt; '
      'Today asks once, then fills the window', syncCase((rig, timers) async {
    stubDerive(rig);
    final s = install(_Sensor('notDetermined'));
    await rig.app.debugLoadPhoneSteps();
    expect(rig.app.phoneStepsEnabled, isTrue);
    expect(s.prompts, 0);
    expect(s.daysRead, isEmpty);
    // A background or resume sync must not raise it either.
    expect(await rig.app.syncPhoneSteps(), 0);
    expect(s.prompts, 0);
    expect(s.daysRead, isEmpty);

    await rig.app.askPhoneStepsIfNeeded();
    expect(s.prompts, 1);
    expect(rig.app.phoneStepsAccess, PhoneStepAccess.authorized);
    expect(s.daysRead.length, PhonePedometer.fullSyncDays);

    await rig.app.askPhoneStepsIfNeeded();
    expect(s.prompts, 1, reason: 'asked once');
  }, paired: false));

  test('permission refused: nothing read, the app knows, and allowing it in '
      'Settings later is picked up', syncCase((rig, timers) async {
    stubDerive(rig);
    final s = install(_Sensor('notDetermined', allowOnAsk: false));
    await rig.app.debugLoadPhoneSteps();
    await rig.app.askPhoneStepsIfNeeded();
    expect(s.prompts, 1);
    expect(rig.app.phoneStepsDenied, isTrue);
    expect(rig.app.phoneStepsEnabled, isTrue);
    expect(s.daysRead, isEmpty);
    final p = await SharedPreferences.getInstance();
    expect(p.getBool('phone_steps'), isNull,
        reason: 'a refusal is not the switch being turned off');

    s.status = 'authorized'; // allowed in the phone's Settings
    await rig.app.askPhoneStepsIfNeeded();
    expect(s.prompts, 1);
    expect(rig.app.phoneStepsDenied, isFalse);
    expect(s.daysRead.length, PhonePedometer.fullSyncDays);
  }, paired: false));

  group('Steps card', () {
    setUpAll(loadEmmaFonts);

    testWidgets('permission refused: one line and a button to Settings',
        (t) async {
      var opened = 0;
      await t.pumpWidget(_host(StepsCaloriesRow(
        steps: Metric.empty,
        calories: Metric.empty,
        caloriesTotal: Metric.empty,
        stepGoal: 10000,
        stepsDenied: true,
        onOpenSettings: () => opened++,
      )));
      await t.pumpAndSettle();
      expect(find.text('Motion access is off'), findsOneWidget);
      expect(find.text('Not recorded'), findsNothing);
      await t.tap(find.text('Open Settings'));
      expect(opened, 1);
      expect(t.takeException(), isNull);
    });

    testWidgets('refused with a few band steps: the count, and still the '
        'way to fix it', (t) async {
      await t.pumpWidget(_host(StepsCaloriesRow(
        steps: const Metric(value: 76, confidence: .9),
        calories: Metric.empty,
        caloriesTotal: Metric.empty,
        stepGoal: 10000,
        stepsDenied: true,
        onOpenSettings: () {},
      )));
      await t.pumpAndSettle();
      expect(find.text('76'), findsOneWidget);
      expect(find.text('Motion access is off'), findsOneWidget);
      expect(find.text('Open Settings'), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('not refused: the plain empty state, no Settings button',
        (t) async {
      await t.pumpWidget(_host(const StepsCaloriesRow(
        steps: Metric.empty,
        calories: Metric.empty,
        caloriesTotal: Metric.empty,
        stepGoal: 10000,
      )));
      await t.pumpAndSettle();
      expect(find.text('Not recorded'), findsOneWidget);
      expect(find.text('Open Settings'), findsNothing);
    });
  });

  testWidgets('the switch is on the main Settings screen, in plain words',
      (t) async {
    t.view.physicalSize = const Size(390 * 3, 3200 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(_host(const MoreSettingsView(phoneSteps: true)));
    expect(find.text('Count steps with my iPhone'), findsOneWidget);
    await t.pumpWidget(_host(const MoreSettingsView(advanced: true)));
    expect(find.text('Count steps with my iPhone'), findsNothing);
    await t.pumpWidget(_host(
        const MoreSettingsView(phoneSteps: true, phoneStepsDenied: true)));
    expect(find.textContaining('Motion & Fitness is off for EmmaFit'),
        findsOneWidget);
  });
}
