// The app used to say nothing ever leaves the phone. With the private backup
// on that is not true, so the two screens that make the promise show the
// backup's own wording instead, and no English string claims "no cloud".

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/backup/privacy_copy.dart';
import 'package:openstrap_edge/l10n/app_localizations.dart';
import 'package:openstrap_edge/ui2/onboarding/welcome.dart';
import 'package:openstrap_edge/ui2/pairing/device_picker.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

Future<void> _pump(WidgetTester t, Widget home) async {
  t.view.physicalSize = const Size(390 * 3, 2400 * 3);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(
    theme: buildTheme(Brightness.dark),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: home,
  ));
  await t.pumpAndSettle();
}

Widget _welcome({bool? backup}) =>
    WelcomeView(onNew: () {}, onImport: () {}, privateBackup: backup);

Widget _picker({bool? backup}) => DevicePickerView(
      query: TextEditingController(),
      title: 'Connect your devices',
      subtitle: 'Bring whatever you use.',
      privateBackup: backup,
    );

const _oldNote = 'Everything stays on this phone. Nothing is sent anywhere '
    'unless you choose to export it.';

void main() {
  testWidgets('welcome pill names the private backup when it is on', (t) async {
    await _pump(t, _welcome(backup: true));
    expect(find.text('On your phone · private backup'), findsOneWidget);
    expect(find.text('On your phone'), findsNothing);
  });

  testWidgets('welcome pill makes no backup claim when it is off', (t) async {
    await _pump(t, _welcome(backup: false));
    expect(find.text('On your phone'), findsOneWidget);
    expect(find.textContaining('private backup'), findsNothing);
    expect(find.textContaining('no cloud'), findsNothing);
  });

  testWidgets('pairing footer says where the copy goes when it is on',
      (t) async {
    await _pump(t, _picker(backup: true));
    expect(find.text(PrivacyCopy.noteBackupOn), findsOneWidget);
    expect(find.text(_oldNote), findsNothing);
    expect(PrivacyCopy.noteBackupOn, contains("Harry's private backup"));
    expect(PrivacyCopy.noteBackupOn,
        contains('Nothing goes to OpenStrap, WHOOP or anyone else'));
  });

  testWidgets('pairing footer keeps the stays-here line when it is off',
      (t) async {
    await _pump(t, _picker(backup: false));
    expect(find.text(_oldNote), findsOneWidget);
  });

  testWidgets('with nothing pinned, both read the real setting (off in a test)',
      (t) async {
    await _pump(t, _welcome());
    expect(find.text('On your phone'), findsOneWidget);
    await _pump(t, _picker());
    expect(find.text(_oldNote), findsOneWidget);
  });

  test('no English string promises no cloud or that nothing leaves', () {
    final en = jsonDecode(File('lib/l10n/app_en.arb').readAsStringSync())
        as Map<String, dynamic>;
    final banned = RegExp(
        r'no cloud|nothing leaves (it|the device|(this|your) phone)|'
        r'leaves this phone|no account or server',
        caseSensitive: false);
    final bad = [
      for (final e in en.entries)
        if (!e.key.startsWith('@') &&
            e.value is String &&
            banned.hasMatch(e.value as String))
          e.key,
    ];
    expect(bad, isEmpty);
  });
}
