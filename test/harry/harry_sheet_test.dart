// The round Harry button on Today and the chat sheet it opens.
//
// The server is the scripted fake from stage 2 (harry_support.dart): nothing
// here touches the network. Chat files are real files in a throwaway folder.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/harry/harry_copy.dart';
import 'package:openstrap_edge/harry/harry_engine.dart';
import 'package:openstrap_edge/harry/harry_markup.dart';
import 'package:openstrap_edge/harry/harry_prefs.dart';
import 'package:openstrap_edge/harry/harry_store.dart';
import 'package:openstrap_edge/harry/harry_tools.dart';
import 'package:openstrap_edge/l10n/app_localizations.dart';
import 'package:openstrap_edge/ui2/harry/harry_session.dart';
import 'package:openstrap_edge/ui2/harry/harry_sheet.dart';
import 'package:openstrap_edge/ui2/profile/harry_settings.dart';
import 'package:openstrap_edge/ui2/screens/coach_figures.dart';
import 'package:openstrap_edge/ui2/screens/home_screen.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

import '../support/guide_demo_data.dart';
import 'harry_support.dart';

const _greeting = 'you slept a little short. How are you feeling?';
const _question = 'How did I sleep?';

/// Tools whose `plot_chart` is the real one, so a chart really is drawn.
class _ChartTools extends FakeTools {
  final _real = HarryTools(getToday: () async => const {});
  @override
  Future<HarryToolResult> run(String name, Object? input) async {
    if (name != 'plot_chart') return super.run(name, input);
    ran.add(name);
    return _real.run(name, input);
  }
}

class _Rig {
  _Rig(this.root, this.server, this.tools)
      : session = HarrySession(
            HarryEngine(client: server.client, tools: tools));

  /// The throwaway Application Support folder.
  final Directory root;
  final FakeServer server;
  final FakeTools tools;
  final HarrySession session;

  int count(String kind) =>
      server.bodies.where((b) => b['kind'] == kind).length;
}

/// A fresh phone: settings as given, an empty chat folder, a scripted server.
/// The first scripted reply is the greeting unless [greet] is false.
Future<_Rig> _rig(WidgetTester t,
    {List<Object> script = const [],
    bool greet = true,
    FakeTools? tools,
    Map<String, Object> prefs = const {}}) async {
  await harryPrefs(prefs);
  final root = (await t.runAsync(harryFolder))!;
  HarryStore.debugExcludeFromBackup = (_) async => true;
  HarryStore.debugNewQueue();
  addTearDown(() => HarryStore.debugExcludeFromBackup = null);
  final rig = _Rig(
      root,
      FakeServer([
        if (greet) reply([text(_greeting)], 'end_turn'),
        ...script,
      ]),
      tools ?? FakeTools());
  addTearDown(rig.session.dispose);
  return rig;
}

Future<void> _pump(WidgetTester t, Widget home,
    {Size size = const Size(390, 844),
    double scale = 1,
    bool still = false,
    double keyboard = 0}) async {
  t.view.physicalSize = size * 3;
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(
    theme: buildTheme(Brightness.dark),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    builder: (c, child) => MediaQuery(
      data: MediaQuery.of(c).copyWith(
        textScaler: TextScaler.linear(scale),
        disableAnimations: still,
        viewInsets: EdgeInsets.only(bottom: keyboard),
      ),
      child: child!,
    ),
    home: home,
  ));
  await t.pump();
}

/// A bare page with only the button on it, where Today puts it.
Widget _page(_Rig rig, {String name = 'Emma'}) => Scaffold(
      body: Stack(children: [
        Positioned(
          right: kHarryButtonMargin,
          bottom: kHarryButtonMargin,
          child: HarryButton(session: rig.session, name: () => name),
        ),
      ]),
    );

/// Lets real file work and scripted replies finish, then redraws. Never
/// "settles": Harry's mark pulses for as long as an answer is on its way.
Future<void> _wait(WidgetTester t) async {
  // Saving a chat is a dozen small file steps, and each one needs a turn of
  // the real clock and then a turn of the test's.
  for (var i = 0; i < 40; i++) {
    await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 4)));
    await t.pump(const Duration(milliseconds: 25));
  }
}

final _button = find.bySemanticsLabel(HarrySheetCopy.buttonLabel);
final _sendButton = find.bySemanticsLabel(HarrySheetCopy.send);

Future<void> _open(WidgetTester t) async {
  await t.tap(_button);
  await _wait(t);
}

Future<void> _close(WidgetTester t) async {
  Navigator.of(t.element(find.byType(HarrySheet))).pop();
  await _wait(t);
}

Future<void> _ask(WidgetTester t, [String q = _question]) async {
  await t.enterText(find.byType(TextField), q);
  await t.tap(_sendButton);
  await _wait(t);
}

Future<void> _menu(WidgetTester t, String item) async {
  await t.tap(find.byTooltip(HarrySheetCopy.menuLabel));
  await _wait(t);
  await t.tap(find.text(item).last);
  await _wait(t);
}

String _box(WidgetTester t) =>
    t.widget<TextField>(find.byType(TextField)).controller!.text;

Finder _says(String words) => find.textContaining(words, findRichText: true);

List<String> _files(Directory root) {
  final dir = Directory('${root.path}/harry');
  return dir.existsSync()
      ? [for (final f in dir.listSync()) f.uri.pathSegments.last]
      : [];
}

void main() {
  group('answer formatting', () {
    test('bold, bullets and numbers; nothing else', () {
      final blocks = parseHarryAnswer('You averaged **7h 12m** this week.\n\n'
          '- Monday was short\n'
          '- *Friday* was long\n'
          '1. Go to bed earlier\n'
          '## A heading');
      expect([for (final b in blocks) b.kind], [
        HarryBlockKind.paragraph,
        HarryBlockKind.bullet,
        HarryBlockKind.bullet,
        HarryBlockKind.numbered,
        HarryBlockKind.paragraph,
      ]);
      expect(blocks[0].spans, [
        (text: 'You averaged ', bold: false),
        (text: '7h 12m', bold: true),
        (text: ' this week.', bold: false),
      ]);
      expect(blocks[2].text, 'Friday was long');
      expect(blocks[3].marker, '1.');
      expect(blocks[4].spans.single, (text: 'A heading', bold: true));
    });

    test('a link or an image is words only: the address is dropped', () {
      final blocks = parseHarryAnswer(
          'See [this page](https://example.test/?hr=52) and '
          '![a chart](https://example.test/x.png?v=1).');
      expect(blocks.single.text, 'See this page and a chart.');
    });
  });

  group('no band data', () {
    test('an empty snapshot is recognised; one with a reading is not', () {
      String snap(Map today, List days) =>
          jsonEncode({'today': today, 'last_7_days': days});
      expect(harrySnapshotIsEmpty(snap({'recovery': null}, [])), isTrue);
      // Steps come from the phone, not the band.
      expect(
          harrySnapshotIsEmpty(snap({}, [
            {'date': '2026-12-21', 'steps': 4000, 'hrv': null},
          ])),
          isTrue);
      expect(harrySnapshotIsEmpty(snap({'strain': 4.2}, [])), isFalse);
      expect(
          harrySnapshotIsEmpty(snap({}, [
            {'date': '2026-12-21', 'resting_hr': 52},
          ])),
          isFalse);
      expect(harrySnapshotIsEmpty('not json'), isFalse);
    });

    testWidgets('Harry says so kindly, sends nothing and shows no numbers',
        (t) async {
      final tools = FakeTools()
        ..snapshotText = jsonEncode({
          'today': {'recovery': null, 'strain': null, 'sleep_min': null},
          'last_7_days': [],
        });
      final rig = await _rig(t, tools: tools);
      await _pump(t, _page(rig));
      await _open(t);
      expect(find.text('Hey Emma, $kHarryNoData'), findsOneWidget);
      expect(kHarryNoData, isNot(matches(RegExp(r'\d'))));
      expect(rig.server.requests, isEmpty);
      expect(rig.server.link.tokens, 0, reason: 'not even a sign-in');
      // Nothing came from the AI, so there is nothing to rate.
      expect(find.bySemanticsLabel(HarrySheetCopy.thumbUp), findsNothing);
      // She can still ask.
      expect(find.text(HarrySheetCopy.suggestions.first), findsOneWidget);
    });
  });

  group('the button on Today', () {
    testWidgets('is there, labelled, and sends nothing until tapped',
        (t) async {
      final rig = await _rig(t);
      await _pump(
          t,
          Scaffold(
              body: HomeScreen(
                  data: GuideDemo.home, hour: 9, harry: rig.session)));
      await _wait(t);
      expect(_button, findsOneWidget);
      expect(t.getSize(find.byType(HarryMark)),
          const Size.square(kHarryButtonSize));
      expect(rig.server.requests, isEmpty);
      expect(rig.server.link.tokens, 0);

      await _open(t);
      expect(find.byType(HarrySheet), findsOneWidget);
      expect(rig.count('greeting'), 1);
      // No name on this fixture, so the greeting starts "Hey, ".
      expect(find.text('Hey, $_greeting'), findsOneWidget);
    });

    testWidgets('covers no card when Today is scrolled to the end',
        (t) async {
      final rig = await _rig(t);
      for (final size in const [Size(320, 568), Size(390, 844), Size(440, 956)]) {
        await t.pumpWidget(const SizedBox());
        await _pump(
            t,
            Scaffold(
                body: HomeScreen(
                    data: GuideDemo.home, hour: 9, harry: rig.session)),
            size: size);
        await _wait(t);
        final list = t.state<ScrollableState>(find
            .descendant(
                of: find.byType(HomeScreen), matching: find.byType(Scrollable))
            .first);
        // The list measures itself as it goes, so "the end" moves at first.
        for (var i = 0; i < 20; i++) {
          list.position.jumpTo(list.position.maxScrollExtent);
          await t.pump();
        }
        expect(list.position.pixels, list.position.maxScrollExtent);
        expect(list.position.axis, Axis.vertical);
        final button = t.getRect(find.byType(HarryMark));
        final view = t.getRect(find.byType(HomeScreen));
        expect(button.bottom, lessThanOrEqualTo(view.bottom));
        var seen = 0;
        for (final e in find
            .descendant(
                of: find.byType(HomeScreen), matching: find.byType(Surface))
            .evaluate()) {
          final card = t.getRect(find.byWidget(e.widget));
          if (!card.overlaps(view)) continue;
          seen++;
          expect(card.overlaps(button), isFalse,
              reason: 'a card ($card) is under the button ($button) at $size');
        }
        expect(seen, greaterThan(0), reason: 'cards are on screen at $size');
      }
    });

    testWidgets('is hidden while Harry is switched off, and comes back',
        (t) async {
      final rig = await _rig(t);
      await _pump(t, _page(rig));
      expect(_button, findsOneWidget);
      await t.runAsync(() => HarryPrefs.setEnabled(false));
      await t.pump();
      expect(_button, findsNothing);
      expect(find.byType(HarryMark), findsNothing);
      await t.runAsync(() => HarryPrefs.setEnabled(true));
      await t.pump();
      expect(_button, findsOneWidget);
    });

    testWidgets('meets the 44 pt tap floor', (t) async {
      final rig = await _rig(t);
      await _pump(t, _page(rig));
      final size = t.getSize(find.byType(Pressable));
      expect(size.width, greaterThanOrEqualTo(44));
      expect(size.height, greaterThanOrEqualTo(44));
    });
  });

  group('the sheet', () {
    testWidgets('opens straight away with the one-time note above the greeting',
        (t) async {
      final rig = await _rig(t);
      await _pump(t, _page(rig));
      await _open(t);

      expect(find.text(HarrySheetCopy.name), findsOneWidget);
      expect(find.text(HarrySheetCopy.aiPill), findsOneWidget);
      expect(find.text(HarrySheetCopy.note), findsOneWidget);
      final greeting = find.text('Hey Emma, $_greeting');
      expect(greeting, findsOneWidget);
      expect(t.getTopLeft(find.text(HarrySheetCopy.note)).dy,
          lessThan(t.getTopLeft(greeting).dy));
      for (final q in HarrySheetCopy.suggestions) {
        expect(find.text(q), findsOneWidget);
      }
      expect(find.text(HarrySheetCopy.boxHint), findsOneWidget);
      expect(find.bySemanticsLabel(HarrySheetCopy.thumbUp), findsOneWidget);
      expect(find.bySemanticsLabel(HarrySheetCopy.thumbDown), findsOneWidget);

      // The note blocks nothing, and goes for good on "Got it".
      await t.ensureVisible(find.text(HarrySheetCopy.noteGotIt));
      await t.pump();
      await t.tap(find.text(HarrySheetCopy.noteGotIt));
      await _wait(t);
      expect(find.text(HarrySheetCopy.note), findsNothing);
      await _close(t);
      await _open(t);
      expect(find.text(HarrySheetCopy.note), findsNothing);
      // One greeting a day: reopening shows the same one, with no request.
      expect(find.text('Hey Emma, $_greeting'), findsOneWidget);
      expect(rig.count('greeting'), 1);
    });

    testWidgets('with no name set the greeting starts "Hey, "', (t) async {
      final rig = await _rig(t);
      await _pump(t, _page(rig, name: ''));
      await _open(t);
      expect(find.text('Hey, $_greeting'), findsOneWidget);
    });

    testWidgets('a greeting that fails says why and still lets her ask',
        (t) async {
      final rig =
          await _rig(t, greet: false, script: [refuse(500, 'server')]);
      await _pump(t, _page(rig));
      await _open(t);
      expect(find.text(harryFailureText(HarryFailure.noAnswer)),
          findsOneWidget);
      expect(find.text(HarrySheetCopy.suggestions.first), findsOneWidget);
      expect(find.byType(TextField), findsOneWidget);
    });

    testWidgets('a thumb is sent once', (t) async {
      final rig = await _rig(t, script: [http200('{"ok":true}')]);
      await _pump(t, _page(rig));
      await _open(t);
      await t.tap(find.bySemanticsLabel(HarrySheetCopy.thumbUp));
      await _wait(t);
      await t.tap(find.bySemanticsLabel(HarrySheetCopy.thumbDown),
          warnIfMissed: false);
      await _wait(t);
      expect(rig.server.bodies.last, {'kind': 'thumb', 'up': true});
      expect(rig.count('thumb'), 1);
    });

    testWidgets('the menu: New chat, Past chats, Delete chats, About Harry',
        (t) async {
      final rig = await _rig(t);
      await _pump(t, _page(rig));
      await _open(t);
      // The menu sits at the sheet's right edge, as in the mock-up.
      final width = t.getSize(find.byType(HarrySheet)).width;
      expect(
          t.getTopRight(find.byTooltip(HarrySheetCopy.menuLabel)).dx,
          greaterThan(width - 24));
      await t.tap(find.byTooltip(HarrySheetCopy.menuLabel));
      await _wait(t);
      for (final item in const [
        HarrySheetCopy.menuNew,
        HarrySheetCopy.menuPast,
        HarrySheetCopy.menuDelete,
        HarrySheetCopy.menuAbout,
      ]) {
        expect(find.text(item), findsOneWidget);
      }
      // About Harry is the existing Settings page, not a second one.
      await t.tap(find.text(HarrySheetCopy.menuAbout));
      await _wait(t);
      expect(find.byType(HarrySettingsScreen), findsOneWidget);
      expect(find.text(HarrySettingsCopy.seeHead), findsOneWidget);
    });

    testWidgets('a tap on the handle closes the sheet', (t) async {
      final rig = await _rig(t);
      await _pump(t, _page(rig));
      await _open(t);
      expect(find.byType(HarrySheet), findsOneWidget);
      await t.tap(find.bySemanticsLabel(HarrySheetCopy.close));
      await _wait(t);
      expect(find.byType(HarrySheet), findsNothing);
    });
  });

  group('the chat', () {
    testWidgets('a suggested question is asked, answered and drawn',
        (t) async {
      final rig = await _rig(t, tools: _ChartTools(), script: [
        reply([
          toolUse('t1', 'plot_chart', {
            'type': 'bar',
            'title': 'Time asleep, last 7 nights',
            'x_labels': ['W', 'T', 'F', 'S', 'S', 'M', 'T'],
            'unit': 'h',
            'series': [
              {
                'name': 'Asleep',
                'values': [7.1, 7.6, 6.9, 8.2, 7.9, 6.1, 7.4],
              },
            ],
          }),
        ], 'tool_use'),
        reply([
          text('You averaged **7h 12m**, a little under your usual.\n\n'
              '- Monday was the short one\n'
              '- See [more](https://example.test/?hrv=61)'),
        ], 'end_turn'),
      ]);
      await _pump(t, _page(rig));
      await _open(t);
      await t.ensureVisible(find.text(HarrySheetCopy.suggestions.first));
      await t.pump();
      await t.tap(find.text(HarrySheetCopy.suggestions.first));
      await _wait(t);

      // Her bubble, the greeting the chat began with, and his answer.
      expect(find.text(HarrySheetCopy.suggestions.first), findsOneWidget);
      expect(_says('Hey Emma, $_greeting'), findsOneWidget);
      expect(_says('You averaged 7h 12m, a little under'), findsOneWidget);
      final answer = t.widget<RichText>(find.byWidgetPredicate((w) =>
          w is RichText && w.text.toPlainText().startsWith('You averaged')));
      final bold = <String>[];
      answer.text.visitChildren((s) {
        if (s is TextSpan && s.style?.fontWeight == FontWeight.w700) {
          bold.add(s.text ?? '');
        }
        return true;
      });
      expect(bold, ['7h 12m']);
      expect(_says('Monday was the short one'), findsOneWidget);
      // A link is its words; nothing on screen can open or load anything.
      expect(_says('See more'), findsOneWidget);
      expect(_says('example.test'), findsNothing);
      expect(find.byType(Image), findsNothing);

      expect(find.byType(CoachFigure), findsOneWidget);
      expect(find.text('Time asleep, last 7 nights'), findsOneWidget);
      expect(find.text(HarrySheetCopy.footer), findsOneWidget);
      expect(find.bySemanticsLabel(HarrySheetCopy.thumbUp), findsOneWidget);

      // The typed message carries the date line; the screen does not show it.
      final sent = rig.server.messages(1).last as Map;
      final typed = ((sent['content'] as List).last as Map)['text'] as String;
      expect(typed.split('\n').last, HarrySheetCopy.suggestions.first);
      expect(typed.split('\n'), hasLength(2));
      expect(_says(typed.split('\n').first), findsNothing);
    });

    testWidgets('shows the waiting state while the answer is on its way',
        (t) async {
      final rig = await _rig(t);
      await _pump(t, _page(rig));
      await _open(t);
      rig.server.hold = Completer<void>();
      await _ask(t);
      expect(find.text(_question), findsOneWidget, reason: 'her bubble');
      expect(find.text(HarrySheetCopy.waiting), findsOneWidget);
      expect(t.hasRunningAnimations, isTrue, reason: 'the mark pulses');
      expect(_box(t), isEmpty);

      rig.server.hold!.complete();
      await _wait(t);
      expect(find.text(HarrySheetCopy.waiting), findsNothing);
      expect(_says('ok'), findsOneWidget);
      expect(t.hasRunningAnimations, isFalse);
    });

    testWidgets('with Reduce Motion the mark does not pulse', (t) async {
      final rig = await _rig(t);
      await _pump(t, _page(rig), still: true);
      await _open(t);
      rig.server.hold = Completer<void>();
      await _ask(t);
      expect(find.text(HarrySheetCopy.waiting), findsOneWidget);
      expect(t.hasRunningAnimations, isFalse);
      rig.server.hold!.complete();
      await _wait(t);
      expect(_says('ok'), findsOneWidget);
    });

    testWidgets('a double tap on send sends once', (t) async {
      final rig = await _rig(t);
      await _pump(t, _page(rig));
      await _open(t);
      rig.server.hold = Completer<void>();
      await t.enterText(find.byType(TextField), _question);
      await t.tap(_sendButton);
      await t.tap(_sendButton, warnIfMissed: false);
      await t.pump();
      await t.tap(_sendButton, warnIfMissed: false);
      // And the keyboard's own send key, for good measure.
      await t.testTextInput.receiveAction(TextInputAction.send);
      await _wait(t);
      rig.server.hold!.complete();
      await _wait(t);
      expect(rig.count('chat'), 1);
      expect(find.text(_question), findsOneWidget);
      expect(rig.session.transcript.where((i) => i.kind == HarryItemKind.user),
          hasLength(1));
    });

    testWidgets('"5 questions left today" appears at five, quietly',
        (t) async {
      final rig = await _rig(t, script: [
        reply([text('first')], 'end_turn', left: 6),
        reply([text('second')], 'end_turn', left: 5),
        reply([text('third')], 'end_turn', left: 1),
      ]);
      await _pump(t, _page(rig));
      await _open(t);
      await _ask(t, 'one');
      expect(find.textContaining('left today'), findsNothing);
      await _ask(t, 'two');
      expect(find.text('5 questions left today'), findsOneWidget);
      await _ask(t, 'three');
      expect(find.text('1 question left today'), findsOneWidget);
    });

    testWidgets('a cut-off answer and a declined one say so', (t) async {
      final rig = await _rig(t, script: [
        reply([text('It started well')], 'max_tokens'),
        reply([], 'refusal'),
      ]);
      await _pump(t, _page(rig));
      await _open(t);
      await _ask(t, 'one');
      expect(find.text(kHarryCutOff), findsOneWidget);
      await _ask(t, 'two');
      expect(find.text(kHarryRefused), findsOneWidget);
    });
  });

  group('every error message', () {
    final cases = <String, (List<Object>, HarryFailure)>{
      'signed_out, after the one retry': (
        [refuse(401, 'signed_out'), refuse(401, 'signed_out')],
        HarryFailure.signedOut
      ),
      'not_allowed': ([refuse(403, 'not_allowed')], HarryFailure.notAllowed),
      'off': ([refuse(403, 'off')], HarryFailure.resting),
      'not_set_up': ([refuse(503, 'not_set_up')], HarryFailure.resting),
      'day_limit': ([refuse(429, 'day_limit')], HarryFailure.dayLimit),
      'month_limit': ([refuse(429, 'month_limit')], HarryFailure.monthLimit),
      'busy': ([refuse(503, 'busy')], HarryFailure.noAnswer),
      'slow': ([refuse(504, 'slow')], HarryFailure.noAnswer),
      'claude': ([refuse(502, 'claude')], HarryFailure.noAnswer),
      'server': ([refuse(500, 'server')], HarryFailure.noAnswer),
      'bad_request': ([refuse(400, 'bad_request')], HarryFailure.noAnswer),
      'too_long': ([refuse(413, 'too_long')], HarryFailure.tooLong),
      'no internet': (
        [const SocketException('offline')],
        HarryFailure.noInternet
      ),
    };
    for (final MapEntry(key: name, value: (script, failure)) in cases.entries) {
      testWidgets('$name: the line is shown and her question is kept',
          (t) async {
        final rig = await _rig(t, script: script);
        await _pump(t, _page(rig));
        await _open(t);
        await _ask(t);
        expect(find.text(harryFailureText(failure)), findsOneWidget);
        expect(_box(t), _question, reason: 'back in the box');
        expect(rig.session.transcript, isEmpty, reason: 'no half exchange');
        expect(find.text(HarrySheetCopy.waiting), findsNothing);
        // Asking again works, and the line goes.
        await t.tap(_sendButton);
        await _wait(t);
        expect(find.text(harryFailureText(failure)), findsNothing);
        expect(find.text(_question), findsOneWidget);
        expect(_says('ok'), findsOneWidget);
      });
    }

    testWidgets(
        'out of greetings for today: her own greeting and the suggestions, '
        'no error; a question at the limit keeps its line', (t) async {
      final limit = harryFailureText(HarryFailure.dayLimit);
      final rig = await _rig(t, greet: false, script: [
        refuse(429, 'day_limit'), // the greeting
        reply([text('fine')], 'end_turn'),
        refuse(429, 'day_limit'), // a question
      ]);
      await _pump(t, _page(rig));
      await _open(t);
      expect(find.text('Hey Emma, $kHarryPlainGreeting'), findsOneWidget);
      expect(find.text(limit), findsNothing);
      for (final s in HarrySheetCopy.suggestions) {
        expect(find.text(s), findsOneWidget);
      }
      // Written by the app, so there is nothing to give a thumb to.
      expect(find.bySemanticsLabel(HarrySheetCopy.thumbUp), findsNothing);
      // Questions still work.
      await _ask(t);
      expect(_says('fine'), findsOneWidget);
      expect(find.text(limit), findsNothing);
      // The question limit is still said in the same words.
      await _ask(t, 'one more');
      expect(find.text(limit), findsOneWidget);
      expect(_box(t), 'one more', reason: 'back in the box');
    });

    testWidgets(
        'a failed suggestion asked again from its chip leaves the box empty',
        (t) async {
      final q = HarrySheetCopy.suggestions.first;
      final rig = await _rig(t, script: [refuse(403, 'not_allowed')]);
      await _pump(t, _page(rig));
      await _open(t);
      await t.ensureVisible(find.text(q));
      await t.pump();
      await t.tap(find.text(q));
      await _wait(t);
      expect(_box(t), q, reason: 'handed back after the failure');
      // The same chip again: it is sent, not left behind as well. (The box
      // holds the same words, and comes after the chips.)
      await t.ensureVisible(find.text(q).first);
      await t.pump();
      await t.tap(find.text(q).first);
      await _wait(t);
      expect(_says('ok'), findsOneWidget);
      expect(_box(t), isEmpty);
      expect(rig.count('chat'), 2);
    });

    testWidgets('a suggestion leaves a different half-typed question alone',
        (t) async {
      final rig = await _rig(t);
      await _pump(t, _page(rig));
      await _open(t);
      await t.enterText(find.byType(TextField), 'half a thou');
      await t.ensureVisible(find.text(HarrySheetCopy.suggestions.first));
      await t.pump();
      await t.tap(find.text(HarrySheetCopy.suggestions.first));
      await _wait(t);
      expect(_box(t), 'half a thou');
    });

    test('each failure has its own plain line', () {
      for (final f in HarryFailure.values) {
        expect(harryFailureText(f), isNotEmpty);
      }
    });
  });

  group('closing the sheet mid-answer', () {
    testWidgets('the answer lands once, in its own chat', (t) async {
      final rig = await _rig(
          t, script: [reply([text('You slept 7h.')], 'end_turn')]);
      await _pump(t, _page(rig));
      await _open(t);
      rig.server.hold = Completer<void>();
      await _ask(t);
      await _close(t);
      expect(find.byType(HarrySheet), findsNothing);

      rig.server.hold!.complete();
      await _wait(t);
      await _open(t);
      expect(find.text(_question), findsOneWidget);
      expect(_says('You slept 7h.'), findsOneWidget);
      expect(_box(t), isEmpty);
      expect(rig.count('chat'), 1, reason: 'not sent twice');
      expect(rig.count('greeting'), 1);
    });

    testWidgets('a failure hands her question back when she reopens',
        (t) async {
      final rig = await _rig(t, script: [refuse(500, 'server')]);
      await _pump(t, _page(rig));
      await _open(t);
      rig.server.hold = Completer<void>();
      await _ask(t);
      await _close(t);
      rig.server.hold!.complete();
      await _wait(t);

      await _open(t);
      expect(_box(t), _question);
      expect(find.text(harryFailureText(HarryFailure.noAnswer)),
          findsOneWidget);
      expect(rig.count('chat'), 1);
    });

    testWidgets('what she had typed but not sent is still in the box',
        (t) async {
      final rig = await _rig(t);
      await _pump(t, _page(rig));
      await _open(t);
      await t.enterText(find.byType(TextField), 'half a thou');
      await _close(t);
      await _open(t);
      expect(_box(t), 'half a thou');
      expect(rig.count('chat'), 0);
    });
  });

  group('leaving a chat mid-answer', () {
    testWidgets('Past chats reopens the same chat, and nothing is overwritten',
        (t) async {
      final rig = await _rig(t, script: [
        reply([text('First answer.')], 'end_turn'),
        reply([text('Second answer.')], 'end_turn'),
        reply([text('Third answer.')], 'end_turn'),
      ]);
      await _pump(t, _page(rig));
      await _open(t);
      await _ask(t, 'first question');
      final chat = rig.session.chatId;

      // The second question is still being answered when she leaves.
      rig.server.hold = Completer<void>();
      await _ask(t, 'second question');
      await _menu(t, HarrySheetCopy.menuNew);
      expect(rig.session.chatId, isNot(chat));
      expect(find.text('second question'), findsNothing);
      expect(find.text(HarrySheetCopy.busyElsewhere), findsOneWidget);

      await _menu(t, HarrySheetCopy.menuPast);
      expect(find.text(HarrySheetCopy.pastAnswering), findsOneWidget);
      expect(find.text('first question'), findsOneWidget,
          reason: 'one row for that chat, not two');
      await t.tap(find.text('first question'));
      await _wait(t);
      expect(rig.session.chatId, chat);
      expect(find.text('second question'), findsOneWidget);
      expect(find.text(HarrySheetCopy.waiting), findsOneWidget);

      rig.server.hold!.complete();
      rig.server.hold = null;
      await _wait(t);
      expect(_says('Second answer.'), findsOneWidget,
          reason: 'the answer shows in the chat that was reopened');

      // The next question goes out with both earlier exchanges in it.
      await _ask(t, 'third question');
      final sent = jsonEncode(rig.server.messages(rig.server.requests.length - 1));
      for (final part in const [
        'first question', 'First answer.', 'second question',
        'Second answer.', 'third question',
      ]) {
        expect(sent, contains(part));
      }
      expect(rig.count('chat'), 3);
      // One file for the one chat.
      expect(_files(rig.root).where((f) => f.startsWith('chat_')),
          hasLength(1));
    });

    testWidgets('a brand-new chat being answered is in Past chats too',
        (t) async {
      final rig = await _rig(
          t, script: [reply([text('Here you go.')], 'end_turn')]);
      await _pump(t, _page(rig));
      await _open(t);
      rig.server.hold = Completer<void>();
      await _ask(t, 'only question');
      final chat = rig.session.chatId;
      await _menu(t, HarrySheetCopy.menuNew);
      await _menu(t, HarrySheetCopy.menuPast);
      expect(find.text('only question'), findsOneWidget);
      await t.tap(find.text('only question'));
      await _wait(t);
      expect(rig.session.chatId, chat);

      rig.server.hold!.complete();
      await _wait(t);
      expect(_says('Here you go.'), findsOneWidget);
      // Saved once, under its own id.
      final listed = await t.runAsync(rig.session.pastChats);
      expect([for (final c in listed!) c.id], [chat]);
    });

    testWidgets('an answer never shows in the chat she moved to', (t) async {
      final rig = await _rig(
          t, script: [reply([text('For the old chat.')], 'end_turn')]);
      await _pump(t, _page(rig));
      await _open(t);
      rig.server.hold = Completer<void>();
      await _ask(t);
      await _menu(t, HarrySheetCopy.menuNew);
      rig.server.hold!.complete();
      await _wait(t);
      expect(_says('For the old chat.'), findsNothing);
      expect(rig.session.transcript, isEmpty);
      expect(find.text('Hey Emma, $_greeting'), findsOneWidget);
    });
  });

  group('deleting chats', () {
    testWidgets('"Delete chats" asks the same question as the Settings page',
        (t) async {
      final rig = await _rig(t);
      final root = rig.root;
      await _pump(t, _page(rig));
      await _open(t);
      await _ask(t);
      expect(_files(root), containsAll(<String>['greeting.json']));
      expect(_files(root).where((f) => f.startsWith('chat_')), hasLength(1));

      await _menu(t, HarrySheetCopy.menuDelete);
      expect(find.text(HarrySettingsCopy.deleteTitle), findsOneWidget);
      expect(find.text(HarrySettingsCopy.deleteBody), findsOneWidget);
      // Keeping them changes nothing.
      await t.tap(find.text(HarrySettingsCopy.deleteKeep));
      await _wait(t);
      expect(find.text(_question), findsOneWidget);

      await _menu(t, HarrySheetCopy.menuDelete);
      await t.tap(find.text(HarrySettingsCopy.deleteConfirm));
      await _wait(t);
      expect(_files(root), isEmpty);
      expect(find.text(_question), findsNothing);
      expect(_says('ok'), findsNothing);
      expect(find.textContaining(_greeting), findsNothing);
      expect(find.text(HarrySettingsCopy.deleted), findsOneWidget);
    });

    testWidgets('deleting on the Settings page clears an open sheet at once',
        (t) async {
      final rig = await _rig(t, script: [
        reply([text('An earlier answer.')], 'end_turn'),
        // The next answer wants a second round, which must never be sent.
        reply([toolUse('t1', 'get_today')], 'tool_use'),
        reply([text('Too late.')], 'end_turn'),
      ]);
      await _pump(t, _page(rig));
      await _open(t);
      await _ask(t, 'earlier question');
      rig.server.hold = Completer<void>();
      await _ask(t, 'question in flight');
      await t.enterText(find.byType(TextField), 'typed but unsent');
      final before = rig.server.requests.length;

      // What the Settings page's "Delete Harry's chats" does.
      await t.runAsync(HarryStore.deleteEverything);
      await t.pump();
      for (final gone in const [
        'earlier question', 'An earlier answer.', 'question in flight',
      ]) {
        expect(_says(gone), findsNothing, reason: gone);
      }
      expect(find.textContaining(_greeting), findsNothing);
      expect(_box(t), isEmpty);
      expect(find.text(HarrySheetCopy.waiting), findsNothing);

      rig.server.hold!.complete();
      await _wait(t);
      expect(rig.server.requests.length, before, reason: 'nothing more sent');
      expect(_says('Too late.'), findsNothing);
      expect(_says('question in flight'), findsNothing);
      expect(_box(t), isEmpty, reason: 'a deleted question is not handed back');
      expect(rig.session.transcript, isEmpty);
      final listed = await t.runAsync(rig.session.pastChats);
      expect(listed, isEmpty);
    });

    testWidgets('a greeting that arrives after a delete is not shown',
        (t) async {
      final rig = await _rig(t);
      rig.server.hold = Completer<void>();
      await _pump(t, _page(rig));
      await _open(t);
      expect(find.text(HarrySheetCopy.waitingGreeting), findsOneWidget);
      await t.runAsync(HarryStore.deleteEverything);
      rig.server.hold!.complete();
      await _wait(t);
      expect(find.textContaining(_greeting), findsNothing);
      expect(await t.runAsync(HarryStore.loadGreeting), isNull);
    });
  });

  group('switching Harry off while the sheet is open', () {
    testWidgets('the sheet says so at once and nothing more is sent',
        (t) async {
      final rig = await _rig(t, script: [
        reply([toolUse('t1', 'get_today')], 'tool_use'),
        reply([text('Too late.')], 'end_turn'),
      ]);
      await _pump(t, _page(rig));
      await _open(t);
      rig.server.hold = Completer<void>();
      await _ask(t);
      final before = rig.server.requests.length;

      // What the Settings page's switch does.
      await t.runAsync(() => HarryPrefs.setEnabled(false));
      await t.pump();
      expect(find.text(harryFailureText(HarryFailure.switchedOff)),
          findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      expect(find.text(HarrySheetCopy.suggestions.first), findsNothing);
      expect(find.text(HarrySheetCopy.waiting), findsNothing);

      rig.server.hold!.complete();
      await _wait(t);
      expect(rig.server.requests.length, before, reason: 'no second round');
      expect(_says('Too late.'), findsNothing);

      // Back on: she can carry on, and her question is still there to send.
      await t.runAsync(() => HarryPrefs.setEnabled(true));
      await _wait(t);
      expect(find.byType(TextField), findsOneWidget);
      expect(_box(t), _question);
    });

    testWidgets('opening Harry while he is off sends nothing', (t) async {
      final rig = await _rig(t);
      await _pump(t, _page(rig));
      await t.runAsync(() => HarryPrefs.setEnabled(false));
      // The button is gone, so open the sheet the only other way there is.
      unawaited(showHarrySheet(t.element(find.byType(Scaffold)), rig.session,
          name: 'Emma'));
      await _wait(t);
      expect(find.text(harryFailureText(HarryFailure.switchedOff)),
          findsOneWidget);
      expect(rig.server.requests, isEmpty);
      expect(rig.server.link.tokens, 0);
    });
  });

  group('fits', () {
    final long = List.generate(
        40,
        (i) => 'Paragraph $i: your resting heart rate has been steady and '
            'your sleep has been a little shorter than your usual.').join('\n\n');
    for (final (label, size, scale, keyboard) in const [
      ('a small iPhone', Size(320, 568), 1.0, 0.0),
      ('a large iPhone', Size(440, 956), 1.0, 0.0),
      ('large text', Size(390, 844), 2.0, 0.0),
      ('the largest text', Size(390, 844), 3.1, 0.0),
      ('the keyboard open', Size(390, 844), 1.0, 336.0),
      ('a small iPhone, big text, keyboard open', Size(320, 568), 1.5, 260.0),
    ]) {
      testWidgets('on $label: greeting, a very long answer and an error',
          (t) async {
        final rig = await _rig(t, script: [
          reply([text(long)], 'end_turn', left: 3),
          refuse(500, 'server'),
        ]);
        await _pump(t, _page(rig),
            size: size, scale: scale, keyboard: keyboard);
        await _open(t);
        expect(t.takeException(), isNull, reason: 'the greeting fits');
        expect(find.textContaining(_greeting), findsOneWidget);
        // The sheet sits above the keyboard.
        expect(t.getRect(find.byType(TextField)).bottom,
            lessThanOrEqualTo(size.height - keyboard));

        await _ask(t);
        expect(t.takeException(), isNull, reason: 'the long answer fits');
        expect(_says('Paragraph 0:'), findsOneWidget,
            reason: 'the answer starts in view');
        await _ask(t, 'again');
        expect(t.takeException(), isNull, reason: 'the error fits');
        await t.scrollUntilVisible(
            find.text(harryFailureText(HarryFailure.noAnswer)), 300,
            scrollable: find
                .descendant(
                    of: find.byType(HarrySheet),
                    matching: find.byType(Scrollable))
                .first);
        expect(t.takeException(), isNull);
        expect(find.text('3 questions left today'), findsOneWidget);
      });
    }
  });
}
