// The app used to say nothing ever leaves the phone. With the private backup
// on that is not true, so the two screens that make the promise show the
// backup's own wording instead, and no English string claims "no cloud".
//
// Harry, the AI coach, is a second thing that sends band data, with his own
// switch. So there are four cases (backup on or off, Harry on or off) and
// every promise is checked in each.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/backup/backup_consent_screen.dart';
import 'package:openstrap_edge/backup/privacy_copy.dart';
import 'package:openstrap_edge/harry/harry_copy.dart';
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

Widget _welcome({bool? backup, bool? harry}) => WelcomeView(
    onNew: () {}, onImport: () {}, privateBackup: backup, harry: harry);

Widget _picker({bool? backup, bool? harry}) => DevicePickerView(
      query: TextEditingController(),
      title: 'Connect your devices',
      subtitle: 'Bring whatever you use.',
      privateBackup: backup,
      harry: harry,
    );

/// Every sentence that is only true while nothing leaves the phone. None may
/// appear once the backup or Harry is on.
final _staysHere = RegExp(
    r'everything stays on this phone|nothing is sent anywhere|'
    r'no cloud|nothing leaves|never leaves',
    caseSensitive: false);

/// Only true while Harry is off: with him on, messages and band data reach
/// Anthropic, and his answers are not worked out on the phone.
final _nobodyElse = RegExp(
    r'anyone else|nobody else|no one else|everything is worked out on this '
    r'phone',
    caseSensitive: false);

/// All the text on screen, as one string.
String _shown(WidgetTester t) => t
    .widgetList<Text>(find.byType(Text))
    .map((w) => w.data ?? w.textSpan?.toPlainText() ?? '')
    .join('\n');

const _oldNote = 'Everything stays on this phone. Nothing is sent anywhere '
    'unless you choose to export it.';

void main() {
  testWidgets('welcome pill names the private backup when it is on', (t) async {
    await _pump(t, _welcome(backup: true, harry: false));
    expect(find.text('On your phone · private backup'), findsOneWidget);
    expect(find.text('On your phone'), findsNothing);
  });

  testWidgets('welcome pill makes no backup claim when it is off', (t) async {
    await _pump(t, _welcome(backup: false, harry: false));
    expect(find.text('On your phone'), findsOneWidget);
    expect(find.textContaining('private backup'), findsNothing);
    expect(find.textContaining('no cloud'), findsNothing);
  });

  testWidgets('pairing footer says where the copy goes when it is on',
      (t) async {
    await _pump(t, _picker(backup: true, harry: false));
    expect(find.text(PrivacyCopy.noteBackupOn), findsOneWidget);
    expect(find.text(_oldNote), findsNothing);
    expect(PrivacyCopy.noteBackupOn, contains("Harry's private backup"));
    expect(PrivacyCopy.noteBackupOn,
        contains('Nothing goes to OpenStrap, WHOOP or anyone else'));
  });

  testWidgets('pairing footer keeps the stays-here line when it is off',
      (t) async {
    await _pump(t, _picker(backup: false, harry: false));
    expect(find.text(_oldNote), findsOneWidget);
  });

  // ── the four cases ─────────────────────────────────────────────────────────

  for (final backup in [false, true]) {
    for (final harry in [false, true]) {
      final name = 'backup ${backup ? 'on' : 'off'}, Harry ${harry ? 'on' : 'off'}';

      testWidgets('$name: the welcome pill says only what is true', (t) async {
        await _pump(t, _welcome(backup: backup, harry: harry));
        final shown = _shown(t);
        expect(find.text('On your phone'),
            backup || harry ? findsNothing : findsOneWidget,
            reason: 'the bare pill is for nothing leaving the phone');
        expect(shown.contains('private backup'), backup);
        expect(shown.contains('AI coach'), harry);
        expect(_staysHere.hasMatch(shown), isFalse);
        expect(t.takeException(), isNull);
      });

      testWidgets('$name: the pairing footer says only what is true',
          (t) async {
        await _pump(t, _picker(backup: backup, harry: harry));
        final shown = _shown(t);
        expect(find.text(_oldNote), backup || harry ? findsNothing : findsOneWidget);
        if (backup || harry) {
          expect(_staysHere.hasMatch(shown), isFalse, reason: shown);
        }
        expect(shown.contains("the real Harry's private backup"), backup);
        expect(shown.contains('Anthropic'), harry);
        if (harry) {
          expect(_nobodyElse.hasMatch(shown), isFalse,
              reason: 'Anthropic is somebody else');
          expect(shown, contains('the band data needed to answer'));
        }
        expect(t.takeException(), isNull);
      });

      test('$name: the wording itself', () {
        final pill = PrivacyCopy.pill(backup: backup, harry: harry);
        final note = PrivacyCopy.note(backup: backup, harry: harry);
        expect(pill == null, !backup && !harry);
        expect(note == null, !backup && !harry);
        for (final line in [?pill, ?note]) {
          expect(_staysHere.hasMatch(line), isFalse, reason: line);
          expect(line.contains(RegExp('backup')), backup, reason: line);
          expect(line.contains(RegExp('AI coach')), harry, reason: line);
          if (harry) expect(_nobodyElse.hasMatch(line), isFalse, reason: line);
          // "Harry" alone is the AI. The person is always "the real Harry".
          expect(line, isNot(contains(RegExp(r"(?<!the real )Harry's"))));
        }
        if (backup && !harry) {
          expect(pill, PrivacyCopy.pillBackupOn);
          expect(note, PrivacyCopy.noteBackupOn);
        }

        // What "Reset all data" cannot reach.
        final reset = PrivacyCopy.resetNote(backup: backup, harry: harry);
        expect(reset.isEmpty, !backup && !harry);
        expect(reset.contains('private backup is not deleted'), backup);
        expect(reset.contains('Anthropic'), harry);
        expect(reset.contains("Harry's chats on this phone are deleted"), harry);
      });
    }
  }

  testWidgets('both lines fit at large text, in every case', (t) async {
    for (final backup in [false, true]) {
      for (final harry in [false, true]) {
        for (final home in [
          _welcome(backup: backup, harry: harry),
          _picker(backup: backup, harry: harry),
        ]) {
          await _pump(
              t,
              MediaQuery.withClampedTextScaling(
                  minScaleFactor: 2, maxScaleFactor: 2, child: home));
          expect(t.takeException(), isNull, reason: '$backup $harry');
        }
      }
    }
  });

  test("the backup's own wording says \"the real Harry\"", () {
    for (final line in [
      BackupConsentCopy.title,
      BackupConsentCopy.body,
      BackupConsentCopy.foot,
      PrivacyCopy.noteBackupOn,
    ]) {
      expect(line, contains('the real Harry'), reason: line);
      expect(line, isNot(contains(RegExp(r'(?<!the real )Harry'))),
          reason: line);
    }
    // Same choices as before: wording only.
    expect(BackupConsentCopy.yes, 'Yes, back up');
    expect(BackupConsentCopy.notNow, 'Not now');
    expect(BackupConsentCopy.never,
        'Your name, location, journal, food, medication or cycle tracking.');
  });

  test("Harry's Settings wording is the agreed wording", () {
    expect(HarrySettingsCopy.title, 'Harry (AI coach)');
    expect(
        HarrySettingsCopy.sent,
        'When you open Harry or send a message: your messages, and the band '
        'data needed to answer them, such as sleep, heart rate, recovery, '
        "steps and workouts. They go through the real Harry's private server "
        'to Anthropic, the company that makes the AI. Anthropic normally '
        "deletes them within 30 days, unless they're flagged for safety or "
        'the law requires keeping them.');
    expect(
        HarrySettingsCopy.never,
        'Your name, location, food, medication, journal, cycle tracking or '
        'the details of workouts you mark private, unless you type it '
        'yourself. Day totals, such as strain and calories, still include '
        'private workouts.');
    expect(
        HarrySettingsCopy.who,
        'Not the real Harry. He only sees how many questions you ask, what '
        'they cost, and your thumbs up or down.');
    expect(HarrySettingsCopy.foot,
        "Harry can be wrong and isn't a doctor. You can turn him off here any "
        'time.');
    // No claim about AI training anywhere: none has been confirmed.
    final all = File('lib/harry/harry_copy.dart').readAsStringSync() +
        File('lib/backup/privacy_copy.dart').readAsStringSync();
    expect(all.toLowerCase(), isNot(contains(RegExp(r'\btrain'))));
  });

  test('PRIVACY.md describes Harry as he is in this version', () {
    final md = File('PRIVACY.md').readAsStringSync();
    final flat = md.replaceAll(RegExp(r'\s+'), ' ');
    expect(flat, isNot(contains('no screen or button')),
        reason: 'stage 2 wording: Settings has his page now');
    expect(flat, contains('Harry (AI coach)'));
    expect(flat, contains('within 30 days'));
    expect(flat, contains('flagged for safety'));
    expect(flat, isNot(contains('Today button')),
        reason: 'the button on Today arrives in stage 4');
    expect(flat, isNot(contains('H on Today')));
    // Still true, and still said: the backup never includes Harry's chats.
    expect(flat, contains('anything from the AI coach'));
    expect(flat, contains('They are not in the private backup'));
    expect(flat, isNot(contains('GitHub Releases')));
    expect(md, isNot(contains('@gmail.com')));
    // The older OpenAI coach paragraph mentions ChatGPT's own
    // "model-training settings"; Harry's section must make no such claim.
    final harry = flat.substring(flat.indexOf('**Harry, the AI coach'),
        flat.indexOf('**Anonymous diagnostics**'));
    expect(harry.toLowerCase(), isNot(contains(RegExp(r'\btrain'))));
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
