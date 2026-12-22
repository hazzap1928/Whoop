// Settings > Harry (AI coach): the switch, what he can see, and deleting his
// chats. The server is a fake; nothing is contacted.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/harry/harry_copy.dart';
import 'package:openstrap_edge/harry/harry_engine.dart';
import 'package:openstrap_edge/harry/harry_prefs.dart';
import 'package:openstrap_edge/harry/harry_store.dart';
import 'package:openstrap_edge/l10n/app_localizations.dart';
import 'package:openstrap_edge/ui2/profile/harry_settings.dart';
import 'package:openstrap_edge/ui2/ui2.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'harry_support.dart';

Future<void> _pump(WidgetTester t, Widget home, {double scale = 1}) async {
  t.view.physicalSize = const Size(390 * 3, 844 * 3);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(
    theme: buildTheme(Brightness.dark),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: MediaQuery.withClampedTextScaling(
        minScaleFactor: scale, maxScaleFactor: scale, child: home),
  ));
  await t.pumpAndSettle();
}

/// Lets real file work finish, then redraws. File work started from a tap
/// runs in the test's fake clock but waits on the real disk, so it needs
/// real time and a pump, several times over.
Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 15; i++) {
    await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)));
    await t.pump();
  }
  await t.pumpAndSettle();
}

List<String> _files(Directory root) {
  final dir = Directory('${root.path}/harry');
  return dir.existsSync()
      ? [for (final f in dir.listSync()) f.uri.pathSegments.last]
      : [];
}

void main() {
  setUp(() {
    HarryStore.debugExcludeFromBackup = (_) async => true;
    HarryStore.debugNewQueue();
  });
  tearDown(() => HarryStore.debugExcludeFromBackup = null);

  group('the page', () {
    for (final scale in [1.0, 1.5, 2.0, 3.1]) {
      testWidgets('shows the agreed wording and fits at text size $scale',
          (t) async {
        for (final enabled in [true, false]) {
          await t.pumpWidget(const SizedBox()); // back to the top of the page
          await _pump(
              t,
              HarrySettingsView(
                  enabled: enabled, onToggle: (_) {}, onDelete: () {}),
              scale: scale);
          expect(t.takeException(), isNull, reason: 'no overflow');
          expect(find.text('Harry (AI coach)'), findsOneWidget);
          expect(find.byType(HarryMark), findsOneWidget);
          expect(find.text('AI'), findsOneWidget);
          // The rest can be below the fold at the larger sizes.
          final list = find.byType(Scrollable).first;
          await t.scrollUntilVisible(find.byType(Switch), 200,
              scrollable: list);
          expect(t.widget<Switch>(find.byType(Switch)).value, enabled);
          expect(
              find.text(enabled
                  ? HarrySettingsCopy.switchOn
                  : HarrySettingsCopy.switchOff),
              findsOneWidget);
          expect(t.takeException(), isNull, reason: 'the switch row');
          for (final line in [
            HarrySettingsCopy.seeHead,
            HarrySettingsCopy.sentHead,
            HarrySettingsCopy.sent,
            HarrySettingsCopy.neverHead,
            HarrySettingsCopy.never,
            HarrySettingsCopy.whoHead,
            HarrySettingsCopy.who,
            HarrySettingsCopy.foot,
            HarrySettingsCopy.delete,
          ]) {
            await t.scrollUntilVisible(find.text(line), 200, scrollable: list);
            expect(find.text(line), findsOneWidget);
            expect(t.takeException(), isNull, reason: line);
          }
        }
      });
    }

    testWidgets('says Harry is an AI and not the real Harry', (t) async {
      await _pump(t,
          HarrySettingsView(enabled: true, onToggle: (_) {}, onDelete: () {}));
      expect(find.textContaining('He is not the real Harry'), findsOneWidget);
    });
  });

  group('the switch', () {
    testWidgets('off stops all sending at once and keeps her chats',
        (t) async {
      late Directory root;
      final server = FakeServer();
      late HarryEngine engine;
      await t.runAsync(() async {
        await harryPrefs({'backup.enabled': true});
        root = await harryFolder();
        engine = HarryEngine(client: server.client, tools: FakeTools());
        await engine.greeting();
        await engine.send('how did I sleep?');
      });
      expect(HarryPrefs.enabled, isTrue, reason: 'on by default');
      final sentBefore = server.requests.length;
      final kept = _files(root)..sort();
      expect(kept, hasLength(2), reason: 'a chat and the greeting');

      await _pump(t, const HarrySettingsScreen());
      expect(t.widget<Switch>(find.byType(Switch)).value, isTrue);
      await t.tap(find.byType(Switch));
      await t.pumpAndSettle();

      expect(HarryPrefs.enabled, isFalse);
      expect(t.widget<Switch>(find.byType(Switch)).value, isFalse);
      expect(find.text(HarrySettingsCopy.switchOff), findsOneWidget);

      // Every way of sending is refused, with nothing leaving the phone:
      // no request and no sign-in.
      await t.runAsync(() async {
        final asked = await engine.send('and last night?');
        expect(asked.failure, HarryFailure.switchedOff);
        expect(asked.restoreText, 'and last night?');
        expect((await engine.thumb(true)).failure, HarryFailure.switchedOff);
        await HarryStore.deleteEverything().then((_) {}); // new day, new greeting
      });
      // (the greeting was deleted just above so that asking for one would
      // need a request)
      await t.runAsync(() async {
        expect((await engine.greeting()).failure, HarryFailure.switchedOff);
      });
      expect(server.requests, hasLength(sentBefore));
      expect(server.link.tokens, sentBefore, reason: 'no sign-in either');

      // Her other settings are untouched, the backup's switch above all.
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('backup.enabled'), isTrue);
      expect(prefs.getKeys(),
          {'backup.enabled', HarryPrefs.kEnabled});
    });

    testWidgets('off keeps every chat and the greeting on the phone',
        (t) async {
      late Directory root;
      await t.runAsync(() async {
        await harryPrefs();
        root = await harryFolder();
        final engine =
            HarryEngine(client: FakeServer().client, tools: FakeTools());
        await engine.greeting();
        await engine.send('one');
      });
      final before = _files(root)..sort();
      await _pump(t, const HarrySettingsScreen());
      await t.tap(find.text(HarrySettingsCopy.switchTitle));
      await t.pumpAndSettle();
      await _settle(t);
      expect(HarryPrefs.enabled, isFalse);
      expect(_files(root)..sort(), before);
    });

    testWidgets('back on: he can be asked again', (t) async {
      final server = FakeServer();
      await t.runAsync(() async {
        await harryPrefs({HarryPrefs.kEnabled: false});
        await harryFolder();
      });
      await _pump(t, const HarrySettingsScreen());
      expect(t.widget<Switch>(find.byType(Switch)).value, isFalse);
      await t.tap(find.byType(Switch));
      await t.pumpAndSettle();
      expect(HarryPrefs.enabled, isTrue);
      expect(find.text(HarrySettingsCopy.switchOn), findsOneWidget);
      expect(server.requests, isEmpty,
          reason: 'switching on sends nothing by itself');
      await t.runAsync(() async {
        final engine = HarryEngine(client: server.client, tools: FakeTools());
        expect((await engine.send('hello')).ok, isTrue);
      });
      expect(server.requests, hasLength(1));
    });

    testWidgets('the Settings row shows On or Off and opens the page',
        (t) async {
      await t.runAsync(() => harryPrefs());
      await _pump(
          t, const Scaffold(body: HarrySettingsRow(configured: true)));
      expect(find.text('Harry (AI coach)'), findsOneWidget);
      expect(find.byType(HarryMark), findsOneWidget);
      expect(find.text('On'), findsOneWidget);

      await t.tap(find.text('Harry (AI coach)'));
      await t.pumpAndSettle();
      expect(find.byType(HarrySettingsView), findsOneWidget);
      await t.tap(find.byType(Switch));
      await t.pumpAndSettle();
      t.state<NavigatorState>(find.byType(Navigator)).pop();
      await t.pumpAndSettle();
      expect(find.text('Off'), findsOneWidget, reason: 'the row follows');
    });

    testWidgets('a build with no server for Harry has no row', (t) async {
      await t.runAsync(() => harryPrefs());
      await _pump(t, const Scaffold(body: HarrySettingsRow()));
      expect(find.text('Harry (AI coach)'), findsNothing);
      expect(HarrySettingsRow.shown, isFalse, reason: 'tests have no config');
    });
  });

  group("delete Harry's chats", () {
    Future<(Directory, HarryEngine, FakeServer)> withChats(
        WidgetTester t) async {
      late Directory root;
      late HarryEngine engine;
      final server = FakeServer();
      await t.runAsync(() async {
        await harryPrefs();
        root = await harryFolder();
        engine = HarryEngine(client: server.client, tools: FakeTools());
        await engine.greeting();
        await engine.send('first chat');
        engine.newChat();
        await engine.send('second chat');
      });
      expect(_files(root), hasLength(3), reason: 'two chats and the greeting');
      return (root, engine, server);
    }

    Future<void> tapDelete(WidgetTester t) async {
      final row = find.text(HarrySettingsCopy.delete);
      await t.scrollUntilVisible(row, 200,
          scrollable: find.byType(Scrollable).first);
      await t.tap(row);
      await t.pumpAndSettle();
    }

    testWidgets('asks first, and "Keep them" deletes nothing', (t) async {
      final (root, _, _) = await withChats(t);
      await _pump(t, const HarrySettingsScreen());
      await tapDelete(t);
      expect(find.text(HarrySettingsCopy.deleteTitle), findsOneWidget);
      expect(find.text(HarrySettingsCopy.deleteBody), findsOneWidget);
      // At large text the question is taller than the screen: it must scroll
      // rather than cut off the line about Anthropic.
      expect(
          find.ancestor(
              of: find.text(HarrySettingsCopy.deleteBody),
              matching: find.byType(SingleChildScrollView)),
          findsOneWidget);
      expect(_files(root), hasLength(3), reason: 'nothing until she confirms');

      await t.tap(find.text(HarrySettingsCopy.deleteKeep));
      await t.pumpAndSettle();
      await _settle(t);
      expect(_files(root), hasLength(3));
      expect(find.text(HarrySettingsCopy.deleted), findsNothing);
    });

    testWidgets('dismissing the question deletes nothing', (t) async {
      final (root, _, _) = await withChats(t);
      await _pump(t, const HarrySettingsScreen());
      await tapDelete(t);
      await t.tapAt(const Offset(5, 5)); // outside the dialog
      await t.pumpAndSettle();
      await _settle(t);
      expect(_files(root), hasLength(3));
    });

    testWidgets('"Delete" removes every chat and the greeting, and leaves '
        'the switch alone', (t) async {
      final (root, engine, server) = await withChats(t);
      await _pump(t, const HarrySettingsScreen());
      await tapDelete(t);
      await t.tap(find.text(HarrySettingsCopy.deleteConfirm));
      await t.pump();
      await _settle(t);

      expect(_files(root), isEmpty);
      expect(find.text(HarrySettingsCopy.deleted), findsOneWidget);
      expect(HarryPrefs.enabled, isTrue, reason: 'deleting is not switching off');

      // The engine that had a chat open has nothing of it left.
      expect(engine.transcript, isEmpty);
      await t.runAsync(() async {
        // The delete above ran on the test's fake clock; see debugNewQueue.
        HarryStore.debugNewQueue();
        expect(await engine.pastChats(), isEmpty);
        expect(await HarryStore.loadGreeting(), isNull);
        await engine.send('fresh start');
      });
      final sent = server.bodies.last.toString();
      expect(sent, isNot(contains('first chat')));
      expect(sent, isNot(contains('second chat')));
    });

    // An answer still on its way when she deletes here is covered without a
    // screen, in harry_engine_test.dart ("deleted from Settings while a chat
    // is open elsewhere"): this page deletes through the same store call.

    testWidgets('works while Harry is switched off', (t) async {
      final (root, _, _) = await withChats(t);
      await t.runAsync(() => HarryPrefs.setEnabled(false));
      await _pump(t, const HarrySettingsScreen());
      await tapDelete(t);
      await t.tap(find.text(HarrySettingsCopy.deleteConfirm));
      await t.pump();
      await _settle(t);
      expect(_files(root), isEmpty);
      expect(HarryPrefs.enabled, isFalse);
    });
  });

  test("the private backup never reads Harry's chats", () {
    // PRIVACY.md says the backup never includes anything from the AI coach.
    // His chats are files in Application Support/harry; nothing in the
    // backup may open that folder or use his store.
    for (final f in Directory('lib/backup').listSync().whereType<File>()) {
      final code = f
          .readAsLinesSync()
          .where((l) => !l.trimLeft().startsWith('//'))
          .join('\n');
      expect(code, isNot(contains('HarryStore')), reason: f.path);
      expect(code, isNot(contains('harry_store')), reason: f.path);
      expect(code, isNot(contains('harry_engine')), reason: f.path);
      // The folder and its files, by the names the store gives them.
      expect(code, isNot(contains(RegExp(r'\}/harry|chat_|greeting\.json'))),
          reason: f.path);
    }
    // And his log lines are in the family the backup's diagnostics skip.
    expect(File('lib/backup/backup_service.dart').readAsStringSync(),
        contains(r"^\[(ai|coach|journal|health|gps|cycle)"));
    expect(File('lib/harry/harry_client.dart').readAsStringSync(),
        contains('[coach] harry:'));
  });
}
