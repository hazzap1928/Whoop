// Harry's client: the switch, the server contract and the wording of every
// failure. The server is a fake; no request leaves the test.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:openstrap_edge/backup/backup_service.dart';
import 'package:openstrap_edge/harry/harry_client.dart';
import 'package:openstrap_edge/harry/harry_copy.dart';
import 'package:openstrap_edge/harry/harry_engine.dart';
import 'package:openstrap_edge/harry/harry_prefs.dart';
import 'package:openstrap_edge/state/prefs.dart';
import 'package:openstrap_edge/sync/reset_gate.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'harry_support.dart';

const _question = 'why was my SECRET-QUESTION sleep so bad';
List<Map<String, dynamic>> get _messages => [
      {
        'role': 'user',
        'content': [text(_question)],
      },
    ];

Future<HarryFailure> _failure(Future<void> Function() call) async {
  try {
    await call();
  } on HarryException catch (e) {
    return e.failure;
  }
  throw StateError('expected a HarryException');
}

void main() {
  setUp(() => harryPrefs());

  group('nothing is sent', () {
    test('at launch: making the client, the engine and the tools is silent',
        () async {
      final server = FakeServer();
      final engine = HarryEngine(client: server.client, tools: FakeTools());
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(engine.transcript, isEmpty);
      expect(server.requests, isEmpty);
      expect(server.link.tokens, 0, reason: 'not even a sign-in');
    });

    test('at launch: only the Today screen makes Harry, and it sends nothing',
        () {
      // Today is the one screen that builds a client and an engine, for the
      // round Harry button. Building them contacts nothing (the test above);
      // harry_sheet_test.dart shows Today itself stays silent until her tap.
      final starts = RegExp(r'\bHarry(Client|Engine)\(');
      final callers = [
        for (final f in Directory('lib').listSync(recursive: true).whereType<File>())
          if (f.path.endsWith('.dart') &&
              !f.path.startsWith('lib/harry/') &&
              starts.hasMatch(f.readAsStringSync()))
            f.path,
      ];
      expect(callers, ['lib/ui2/screens/home_screen.dart']);
      // And inside lib/harry nothing runs by itself: no timers, no listeners.
      for (final f in Directory('lib/harry').listSync().whereType<File>()) {
        final src = f.readAsStringSync();
        expect(src.contains('Timer') || src.contains('addListener') ||
            src.contains('addObserver'), isFalse, reason: f.path);
      }
    });

    test('while the switch is off: no request and no sign-in', () async {
      await harryPrefs({HarryPrefs.kEnabled: false});
      final server = FakeServer();
      final c = server.client;
      expect(await _failure(() => c.greeting('{}')), HarryFailure.switchedOff);
      expect(await _failure(() => c.chat(_messages)), HarryFailure.switchedOff);
      expect(await _failure(() => c.thumb(true)), HarryFailure.switchedOff);
      final engine = HarryEngine(client: c, tools: FakeTools());
      expect((await engine.greeting()).failure, HarryFailure.switchedOff);
      final turn = await engine.send(_question);
      expect(turn.failure, HarryFailure.switchedOff);
      expect(turn.restoreText, _question);
      expect((await engine.thumb(false)).failure, HarryFailure.switchedOff);
      expect(server.requests, isEmpty);
      expect(server.link.tokens, 0);
    });

    test('on by default, and back on means it sends again', () async {
      expect(HarryPrefs.enabled, isTrue);
      expect(await HarryPrefs.setEnabled(false), isTrue);
      final server = FakeServer();
      expect(await _failure(() => server.client.chat(_messages)),
          HarryFailure.switchedOff);
      expect(await HarryPrefs.setEnabled(true), isTrue);
      await server.client.chat(_messages);
      expect(server.requests, hasLength(1));
    });

    test('if she turns Harry off while he is signing in', () async {
      final server = FakeServer();
      server.link.during = () => HarryPrefs.setEnabled(false);
      expect(await _failure(() => server.client.chat(_messages)),
          HarryFailure.switchedOff);
      expect(server.requests, isEmpty);
    });

    test('while "Reset all data" is running', () async {
      final server = FakeServer();
      ResetGate.enter();
      addTearDown(ResetGate.leave);
      expect(await _failure(() => server.client.chat(_messages)),
          HarryFailure.switchedOff);
      expect(server.requests, isEmpty);
      expect(server.link.tokens, 0);
    });

    test('in a build with no server set up', () async {
      final server = FakeServer()..link.configured = false;
      expect(await _failure(() => server.client.chat(_messages)),
          HarryFailure.resting);
      expect(server.requests, isEmpty);
      expect(server.link.tokens, 0);
    });
  });

  group('the server contract', () {
    test('greeting, chat and thumb are sent as the server expects', () async {
      final server = FakeServer([
        reply([text('you slept well')], 'end_turn', left: 30),
        reply([text('hello')], 'end_turn', left: 12),
        http.Response('{"ok":true}', 200),
      ]);
      final g = await server.client.greeting('{"today":1}');
      final c = await server.client.chat(_messages);
      await server.client.thumb(false);

      expect(server.requests, hasLength(3));
      for (final r in server.requests) {
        expect(r.method, 'POST');
        expect('${r.url}', 'https://example.test/functions/v1/harry');
        expect(r.headers['Authorization'], 'Bearer token-1');
        expect(r.headers['apikey'], 'publishable-key');
        expect(r.headers['Content-Type'], startsWith('application/json'));
      }
      expect(server.bodies[0], {
        'kind': 'greeting',
        'messages': [
          {
            'role': 'user',
            'content': [
              {'type': 'text', 'text': '{"today":1}'},
            ],
          },
        ],
      });
      expect(server.bodies[1], {'kind': 'chat', 'messages': _messages});
      expect(server.bodies[2], {'kind': 'thumb', 'up': false});
      expect(g.questionsLeft, 30);
      expect(c.stopReason, 'end_turn');
      expect(c.content, [text('hello')]);
      expect(kHarryTimeout, const Duration(seconds: 145));
    });

    test('signed_out: refresh the session once, try once more', () async {
      final server = FakeServer([refuse(401, 'signed_out')]);
      await server.client.chat(_messages);
      expect(server.requests, hasLength(2));
      expect(server.link.refreshes, 1);
      expect(server.requests[1].headers['Authorization'], 'Bearer token-2');

      final again = FakeServer([refuse(401, 'signed_out'), refuse(401, 'signed_out')]);
      expect(await _failure(() => again.client.chat(_messages)),
          HarryFailure.signedOut);
      expect(again.requests, hasLength(2), reason: 'once, not a loop');
      expect(again.link.refreshes, 1);
    });

    test('nothing else is ever retried', () async {
      for (final r in [
        refuse(503, 'busy'), refuse(504, 'slow'), refuse(502, 'claude'),
        refuse(500, 'server'), refuse(429, 'day_limit'),
      ]) {
        final server = FakeServer([r]);
        await _failure(() => server.client.chat(_messages));
        expect(server.requests, hasLength(1));
      }
      for (final thrown in <Object>[
        const SocketException('down'), TimeoutException('slow'),
      ]) {
        final server = FakeServer([thrown]);
        await _failure(() => server.client.chat(_messages));
        expect(server.requests, hasLength(1));
      }
    });

    test('a request over the size limit is not sent', () async {
      final server = FakeServer();
      final big = [
        {
          'role': 'user',
          'content': [text('x' * (kHarryMaxBodyBytes + 1))],
        },
      ];
      expect(await _failure(() => server.client.chat(big)), HarryFailure.tooLong);
      expect(server.requests, isEmpty);
    });
  });

  group('every failure has its wording', () {
    const wording = <(int, String, String)>[
      (401, 'signed_out', "Harry couldn't sign in. Try again in a bit."),
      (403, 'not_allowed',
          "Harry isn't switched on for this phone yet. Ask the real Harry."),
      (403, 'off', "Harry's having a rest right now."),
      (503, 'not_set_up', "Harry's having a rest right now."),
      (429, 'day_limit', "That's all of today's questions. Harry's back tomorrow."),
      (429, 'month_limit',
          "Harry's used up this month's allowance. He'll be back next month."),
      (503, 'busy', "Harry didn't answer. Try again in a minute."),
      (504, 'slow', "Harry didn't answer. Try again in a minute."),
      (502, 'claude', "Harry didn't answer. Try again in a minute."),
      (500, 'server', "Harry didn't answer. Try again in a minute."),
      (400, 'bad_request', "Harry didn't answer. Try again in a minute."),
      (405, 'bad_request', "Harry didn't answer. Try again in a minute."),
      (413, 'too_long', "This chat's got long. Start a new one."),
      (500, 'something_new', "Harry didn't answer. Try again in a minute."),
    ];
    for (final (status, reason, line) in wording) {
      test('$reason ($status)', () async {
        // signed_out is tried twice, so it needs two replies.
        final server = FakeServer([refuse(status, reason), refuse(status, reason)]);
        final engine = HarryEngine(client: server.client, tools: FakeTools());
        final turn = await engine.send(_question);
        expect(turn.message, line);
        expect(turn.restoreText, _question);
        final greeting = await HarryEngine(
                client: FakeServer([refuse(status, reason), refuse(status, reason)]).client,
                tools: FakeTools())
            .greeting();
        if (reason == 'day_limit') {
          // Out of greetings is not out of questions: no error line.
          expect(greeting.ok, isTrue);
          expect(greeting.text, kHarryPlainGreeting);
          expect(greeting.message, isNull);
        } else {
          expect(greeting.message, line);
        }
      });
    }

    test('no internet', () async {
      for (final thrown in <Object>[
        const SocketException('no route'),
        http.ClientException('connection closed'),
      ]) {
        final server = FakeServer([thrown]);
        final turn = await HarryEngine(client: server.client, tools: FakeTools())
            .send(_question);
        expect(turn.message,
            'Harry needs the internet. Your stats still work without it.');
      }
      // Offline before the sign-in even finishes.
      final server = FakeServer()..link.failWith = const SocketException('x');
      expect(await _failure(() => server.client.chat(_messages)),
          HarryFailure.noInternet);
      expect(server.requests, isEmpty);
    });

    test('a sign-in that fails, and a wait that runs out', () async {
      final a = FakeServer()..link.failWith = StateError('no account');
      expect(harryFailureText(await _failure(() => a.client.chat(_messages))),
          "Harry couldn't sign in. Try again in a bit.");
      final b = FakeServer([TimeoutException('145 s')]);
      expect(harryFailureText(await _failure(() => b.client.chat(_messages))),
          "Harry didn't answer. Try again in a minute.");
    });

    test('replies that are not ours are read off their status', () async {
      final gateway401 = FakeServer([
        http.Response('{"code":401,"message":"Invalid JWT"}', 401),
        http.Response('<html>bad gateway</html>', 502),
      ]);
      expect(await _failure(() => gateway401.client.chat(_messages)),
          HarryFailure.noAnswer);
      expect(gateway401.link.refreshes, 1);
      final junk = FakeServer([http.Response('{"content":"nope"}', 200)]);
      expect(await _failure(() => junk.client.chat(_messages)),
          HarryFailure.noAnswer);
    });

    test('the other fixed lines', () {
      expect(kHarryCutOff, 'Harry got cut off. Ask him to carry on.');
      expect(kHarryRefused, "Harry can't help with that one.");
      for (final f in HarryFailure.values) {
        expect(harryFailureText(f), isNotEmpty);
        expect(harryFailureText(f), isNot(contains('Claude')));
        expect(harryFailureText(f), isNot(contains('Coach')));
      }
    });
  });

  test('the debug log never holds a question, an answer or a value', () async {
    final server = FakeServer([
      http.Response('{"error":"bad_request","echo":"$_question"}', 400),
      refuse(500, 'SECRET-QUESTION 61 bpm'),
      const SocketException('SECRET-QUESTION'),
    ]);
    for (var i = 0; i < 3; i++) {
      await _failure(() => server.client.chat(_messages));
    }
    expect(server.log, hasLength(3));
    expect(server.log.first, '[coach] harry: bad_request 400');
    for (final line in server.log) {
      expect(line, matches(RegExp(r'^\[coach\] harry: [a-z_]{0,24} \d+$')));
      expect(line.contains('SECRET'), isFalse);
      // The private backup's diagnostics leave out every `[coach` line.
      expect(RegExp(r'^\[(ai|coach|journal|health|gps|cycle)').hasMatch(line),
          isTrue);
    }
  });

  group('the private backup and Harry are separate switches', () {
    test('backup on or off makes no difference to what Harry sends', () async {
      final sent = <String>[];
      for (final backup in [true, false]) {
        await harryPrefs({'backup.enabled': backup, 'backup.answered': true});
        final server = FakeServer();
        await server.client.chat(_messages);
        await server.client.greeting('{}');
        expect(server.requests, hasLength(2), reason: 'backup $backup');
        sent.add(jsonEncode([
          for (final r in server.requests) [r.headers, r.body],
        ]));
      }
      expect(sent[0], sent[1]);
    });

    test("neither switch moves the other", () async {
      await harryPrefs({'backup.enabled': true, 'backup.answered': true});
      await HarryPrefs.setEnabled(false);
      HarryPrefs.markNoteSeen();
      final sp = await SharedPreferences.getInstance();
      expect(sp.getBool('backup.enabled'), isTrue);
      expect(sp.getKeys(),
          {'backup.enabled', 'backup.answered', 'harry.enabled', 'harry.note_seen'});

      // Turning the backup's switch leaves Harry's alone. (A test build has
      // no backup configured, so write its preference directly.)
      Prefs.setBool('backup.enabled', false);
      expect(HarryPrefs.enabled, isFalse);
      await HarryPrefs.setEnabled(true);
      expect(sp.getBool('backup.enabled'), isFalse);
      expect(BackupService.instance.enabled, isFalse);
      expect(HarryPrefs.enabled, isTrue);
    });

    test('Harry never reads the backup switch', () {
      for (final f in Directory('lib/harry').listSync().whereType<File>()) {
        final src = f.readAsStringSync();
        expect(src.contains("'backup."), isFalse, reason: f.path);
        expect(src.contains('BackupService'), isFalse, reason: f.path);
      }
    });
  });

  test('defaults: on, and the first-open note not yet seen', () async {
    expect(HarryPrefs.enabled, isTrue);
    expect(HarryPrefs.noteSeen, isFalse);
    HarryPrefs.markNoteSeen();
    expect(HarryPrefs.noteSeen, isTrue);
  });
}
