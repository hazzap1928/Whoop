// EmmaFit keeps Settings short: the rarely needed rows sit behind one
// "Advanced" row, and nothing is lost on the way.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:openstrap_edge/notify/notification_prefs.dart';
import 'package:openstrap_edge/ui2/profile/settings.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

Widget _wrap(Widget child) =>
    MaterialApp(theme: buildTheme(Brightness.light), home: child);

void _tallPhone(WidgetTester tester) {
  tester.view.physicalSize = const Size(390 * 3, 3200 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

const _moved = [
  'HR broadcast',
  'Experimental sleep staging (HMM)',
  'Crash reports',
  'Look barcodes up online',
  'Tasker and Shortcuts',
];

void main() {
  test('the simple layout is what ships', () {
    expect(kEmmaSimpleSettings, isTrue);
    expect(kShowCommunityLinks, isFalse);
  });

  testWidgets('Settings hides the moved rows behind one Advanced row',
      (tester) async {
    _tallPhone(tester);
    var opened = 0;
    await tester.pumpWidget(_wrap(MoreSettingsView(
        version: '1.0 (1)', onAdvanced: () => opened++)));
    for (final t in _moved) {
      expect(find.text(t), findsNothing, reason: t);
    }
    expect(find.text('Advanced'), findsOneWidget);
    expect(find.text('Report an issue'), findsOneWidget);
    expect(find.text('Makes a file you can share'), findsOneWidget);
    expect(find.text('Count steps with my iPhone'), findsOneWidget);
    expect(find.text('Step calibration'), findsOneWidget);
    expect(find.text('Notices and licences'), findsOneWidget);
    expect(find.text('Open source'), findsOneWidget);
    await tester.tap(find.text('Advanced'));
    expect(opened, 1);
  });

  testWidgets('Advanced holds every moved row', (tester) async {
    _tallPhone(tester);
    await tester.pumpWidget(_wrap(const MoreSettingsView(advanced: true)));
    for (final t in _moved) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
    for (final t in const [
      'Language',
      'Connected apps',
      'Logging reminders',
      'Storage and rebuild',
    ]) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
    expect(find.text('Reset all data'), findsNothing);
  });

  testWidgets('the logging reminders moved, the rest of Notifications stayed',
      (tester) async {
    _tallPhone(tester);
    const logging = ['Medication reminders', 'Daily check-in', 'Water reminder'];
    await tester.pumpWidget(_wrap(const NotificationSettingsView(
        prefs: NotificationPrefs())));
    for (final t in logging) {
      expect(find.text(t), findsNothing, reason: t);
    }
    expect(find.text('Health exceptions'), findsOneWidget);
    expect(find.text('Quiet hours'), findsWidgets);

    await tester.pumpWidget(_wrap(const NotificationSettingsView(
        prefs: NotificationPrefs(), loggingOnly: true)));
    for (final t in logging) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
    expect(find.text('Health exceptions'), findsNothing);
  });

  test('Open source points at the EmmaFit fork', () {
    expect(kEmmaSourceUrl, 'https://github.com/hazzap1928/Whoop');
  });
}
