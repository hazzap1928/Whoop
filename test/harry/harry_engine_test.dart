// Harry's engine: the history it keeps, the tool loop, every stop_reason,
// the greeting, and the chats on the phone. Fake server, fake tools.
import 'dart:convert';
import 'dart:io';

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/coach/coach_config.dart';
import 'package:openstrap_edge/ai/reminder_plan.dart';
import 'package:openstrap_edge/data/day_label.dart';
import 'package:openstrap_edge/harry/harry_client.dart';
import 'package:openstrap_edge/harry/harry_copy.dart';
import 'package:openstrap_edge/harry/harry_engine.dart';
import 'package:openstrap_edge/harry/harry_prefs.dart';
import 'package:openstrap_edge/harry/harry_store.dart';
import 'package:openstrap_edge/harry/harry_tools.dart';
import 'package:openstrap_edge/sync/reset_gate.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'harry_support.dart';

/// The server's own check (server/functions/harry/core.ts parseRequest),
/// restated, so a history the real server would reject fails here.
String? serverKind(Map<String, dynamic> body) {
  const userBlocks = {'text', 'tool_result'};
  const assistantBlocks = {
    'text', 'tool_use', 'thinking', 'redacted_thinking', 'fallback',
  };
  final messages = body['messages'];
  if (body['kind'] != 'greeting' && body['kind'] != 'chat') return null;
  if (messages is! List || messages.isEmpty || messages.length > 120) return null;
  for (final m in messages) {
    if (m['role'] != 'user' && m['role'] != 'assistant') return null;
    final c = m['content'];
    if (c is! List || c.isEmpty) return null;
    for (final b in c) {
      if (!(m['role'] == 'user' ? userBlocks : assistantBlocks).contains(b['type'])) {
        return null;
      }
      if (b['type'] == 'tool_result' && b['content'] is! String) return null;
    }
  }
  if (messages.first['role'] != 'user' || messages.last['role'] != 'user') return null;
  final last = messages.last['content'] as List;
  if (body['kind'] == 'greeting') {
    return messages.length == 1 && last.every((b) => b['type'] == 'text')
        ? 'greeting'
        : null;
  }
  return last.any((b) => b['type'] == 'text') ? 'question' : 'continue';
}

/// Every tool call is answered, by the very next message, once each.
void expectPaired(List<dynamic> messages) {
  for (var i = 0; i < messages.length; i++) {
    final m = messages[i] as Map;
    final results = [
      for (final b in m['content'] as List)
        if (b['type'] == 'tool_result') b['tool_use_id'],
    ];
    final wanted = i == 0 || (messages[i - 1] as Map)['role'] != 'assistant'
        ? const []
        : [
            for (final b in (messages[i - 1] as Map)['content'] as List)
              if (b['type'] == 'tool_use') b['id'],
          ];
    if (m['role'] == 'user') expect(results, wanted, reason: 'message $i');
  }
}

void main() {
  setUp(() async {
    await harryPrefs();
    await harryFolder();
    HarryStore.debugExcludeFromBackup = null;
  });

  HarryEngine engineFor(FakeServer server, [FakeTools? tools]) =>
      HarryEngine(client: server.client, tools: tools ?? FakeTools());

  test('a plain answer, and the date line she never sees', () async {
    final server = FakeServer([reply([text('You slept 7h 10m.')], 'end_turn', left: 12)]);
    final engine = engineFor(server);
    final at = DateTime(2026, 12, 22, 8, 5);
    final turn = await withClock(Clock.fixed(at), () => engine.send('  how did I sleep? '));
    expect(turn.ok, isTrue);
    expect(engine.questionsLeft, 12);

    final sent = server.messages(0).single['content'] as List;
    final lines = (sent.single['text'] as String).split('\n');
    expect(lines, hasLength(2));
    expect(lines[0], harryNowLine(at));
    expect(lines[0], startsWith('Tuesday 2026-12-22 08:05 '));
    expect(lines[0], matches(RegExp(r'\(UTC[+-]\d\d:\d\d\)$')));
    expect(lines[1], 'how did I sleep?');
    // Stored that way too; shown without it.
    expect(engine.history.first['content'], sent);
    expect(engine.transcript.map((i) => (i.kind, i.text)), [
      (HarryItemKind.user, 'how did I sleep?'),
      (HarryItemKind.harry, 'You slept 7h 10m.'),
    ]);
    expect(serverKind(server.bodies[0]), 'question');
  });

  test('history goes back unchanged, unknown block types included', () async {
    final first = [
      {'type': 'thinking', 'thinking': 'hmm', 'signature': 'c2ln'},
      {'type': 'redacted_thinking', 'data': 'b3BhcXVl'},
      {'type': 'fallback', 'model': 'another', 'nested': {'a': [1, 2.5, null]}},
      {'type': 'a_block_from_next_year', 'payload': [true, {'x': 'y'}], 'n': 1.0},
      text('Let me look.'),
      toolUse('tu_1', 'get_today'),
    ];
    final second = [
      {'type': 'thinking', 'thinking': 'now I know', 'signature': 'eA=='},
      text('Recovery is 61.'),
      {'type': 'some_future_citation', 'refs': []},
    ];
    final server = FakeServer([
      reply(first, 'tool_use'),
      reply(second, 'end_turn'),
      reply([text('Sure.')], 'end_turn'),
    ]);
    final engine = engineFor(server);
    await engine.send('recovery?');
    await engine.send('thanks');

    // Byte for byte, in order, in the round right after and in the next turn.
    expect(jsonEncode(server.messages(1)[1]),
        jsonEncode({'role': 'assistant', 'content': first}));
    final later = server.messages(2);
    expect(jsonEncode(later[1]['content']), jsonEncode(first));
    expect(jsonEncode(later[3]['content']), jsonEncode(second));
    expect(later.map((m) => m['role']),
        ['user', 'assistant', 'user', 'assistant', 'user']);
    // What was sent the first time is sent again untouched.
    expect(jsonEncode(later.sublist(0, 3)), jsonEncode(server.messages(1)));
    for (final b in server.bodies) {
      expectPaired(b['messages'] as List);
    }
    // The server accepts the three it names. (A type it has never heard of
    // is still sent back untouched, as the contract says; today's server
    // would answer bad_request until its own list is widened.)
    expect(serverKind({
      'kind': 'chat',
      'messages': [
        for (final m in later)
          {
            'role': m['role'],
            'content': [
              for (final b in m['content'] as List)
                if (!'${b['type']}'.contains('_from_next_year') &&
                    !'${b['type']}'.contains('future'))
                  b,
            ],
          },
      ],
    }), 'question');
    // Thinking and unknown blocks are never shown.
    expect(engine.transcript.map((i) => i.text),
        ['recovery?', 'Let me look.\n\nRecovery is 61.', 'thanks', 'Sure.']);

    // And it survives being saved and reopened.
    final id = engine.chatId;
    final reopened = engineFor(FakeServer());
    expect(await reopened.openChat(id), isTrue);
    expect(jsonEncode(reopened.history), jsonEncode(engine.history));
    expect(reopened.transcript.map((i) => i.text),
        engine.transcript.map((i) => i.text));
  });

  test('several tool calls in one turn come back in one message', () async {
    final server = FakeServer([
      reply([
        text('Checking.'),
        toolUse('a', 'get_today'),
        toolUse('b', 'run_sql', {'sql': 'SELECT 1 FROM v_daily'}),
        toolUse('c', 'plot_chart'),
      ], 'tool_use'),
      reply([text('Done.')], 'end_turn'),
    ]);
    final tools = FakeTools();
    await engineFor(server, tools).send('week?');

    expect(server.requests, hasLength(2));
    final back = server.messages(1);
    expect(back, hasLength(3));
    expect(back.last, {
      'role': 'user',
      'content': [
        for (final (id, name) in [('a', 'get_today'), ('b', 'run_sql'), ('c', 'plot_chart')])
          {
            'type': 'tool_result', 'tool_use_id': id,
            'content': 'result:$name', 'is_error': false,
          },
      ],
    });
    expect(tools.ran, ['get_today', 'run_sql', 'plot_chart']);
    expect(serverKind(server.bodies[1]), 'continue');
  });

  test('a tool that fails or is misused answers with is_error', () async {
    final server = FakeServer([
      reply([
        toolUse('a', 'run_sql', {'sql': 7}),
        toolUse('b', 'delete_everything'),
      ], 'tool_use'),
      reply([text('Sorry.')], 'end_turn'),
    ]);
    await HarryEngine(
            client: server.client,
            tools: HarryTools(getToday: () async => const {}))
        .send('x');
    final results = server.messages(1).last['content'] as List;
    expect(results.map((r) => r['is_error']), [true, true]);
    expect(results.map((r) => r['tool_use_id']), ['a', 'b']);
  });

  test('tools do not run on max_tokens', () async {
    final server = FakeServer([
      reply([text('Your sleep was'), toolUse('cut', 'run_sql', {'sql': 'x'})],
          'max_tokens'),
    ]);
    final tools = FakeTools();
    final engine = engineFor(server, tools);
    final turn = await engine.send('sleep?');
    expect(turn.ok, isTrue);
    expect(tools.ran, isEmpty);
    expect(server.requests, hasLength(1));
    expect(engine.transcript.map((i) => (i.kind, i.text)), [
      (HarryItemKind.user, 'sleep?'),
      (HarryItemKind.harry, 'Your sleep was'),
      (HarryItemKind.note, 'Harry got cut off. Ask him to carry on.'),
    ]);
  });

  test('tools do not run on refusal, and that exchange is not sent again',
      () async {
    final server = FakeServer([
      reply([text('Fine.')], 'end_turn'),
      reply([text('partial'), toolUse('r', 'run_sql', {'sql': 'x'})], 'refusal'),
      reply([text('Hello again.')], 'end_turn'),
    ]);
    final tools = FakeTools();
    final engine = engineFor(server, tools);
    await engine.send('first');
    final refused = await engine.send('SECRET-REFUSED question');
    expect(refused.ok, isTrue);
    expect(tools.ran, isEmpty);
    expect(engine.transcript.last.text, "Harry can't help with that one.");
    expect(engine.transcript.last.kind, HarryItemKind.note);
    expect(engine.history, hasLength(2));

    await engine.send('third');
    final sent = jsonEncode(server.messages(2));
    expect(sent.contains('SECRET-REFUSED'), isFalse);
    expect(sent.contains('partial'), isFalse);
    expect(server.messages(2), hasLength(3));
    expect(serverKind(server.bodies[2]), 'question');
    // A refusal in the middle of a lookup drops the lookup too.
    final mid = FakeServer([
      reply([toolUse('a', 'get_today')], 'tool_use'),
      reply([], 'refusal'),
    ]);
    final e2 = engineFor(mid);
    await e2.send('q');
    expect(e2.history, isEmpty);
  });

  test('the loop stops at 10 rounds', () async {
    final server = FakeServer([
      for (var i = 0; i < 30; i++) reply([toolUse('t$i', 'get_today')], 'tool_use'),
    ]);
    final tools = FakeTools();
    final engine = engineFor(server, tools);
    final turn = await engine.send('loop');
    expect(turn.ok, isTrue);
    expect(server.requests, hasLength(10));
    expect(kHarryMaxRounds, 10);
    expect(tools.ran, hasLength(9), reason: 'the tenth reply is not run');
    expect(engine.transcript.last.text, kHarryCutOff);
    for (final b in server.bodies) {
      expectPaired(b['messages'] as List);
    }
    // The call left open is closed off in her next message.
    server.script
      ..clear()
      ..add(reply([text('ok')], 'end_turn'));
    await engine.send('carry on');
    expectPaired(server.messages(10));
    expect(serverKind(server.bodies[10]), 'question');
  });

  test('a cut-off answer with an unfinished tool call is closed off in her '
      'next message', () async {
    final cut = [
      {'type': 'thinking', 'thinking': '...', 'signature': 's'},
      text('Looking at'),
      toolUse('u1', 'run_sql', {'sql': 'SELECT'}),
      toolUse('u2', 'get_today'),
    ];
    final server = FakeServer([
      reply(cut, 'max_tokens'),
      reply([text('Here you go.')], 'end_turn'),
    ]);
    final tools = FakeTools();
    final engine = engineFor(server, tools);
    await engine.send('sleep?');
    await engine.send('carry on');

    final sent = server.messages(1);
    expect(sent, hasLength(3));
    expect(jsonEncode(sent[1]['content']), jsonEncode(cut),
        reason: 'the cut-off answer itself is untouched');
    final closing = sent[2]['content'] as List;
    expect(closing.map((b) => b['type']), ['tool_result', 'tool_result', 'text'],
        reason: 'the results first, then her text');
    expect(closing.take(2).map((b) => b['tool_use_id']), ['u1', 'u2']);
    expect(closing.take(2).every((b) => b['is_error'] == true), isTrue);
    expect(closing.take(2).every((b) => b['content'] is String), isTrue);
    expect((closing.last['text'] as String).split('\n').last, 'carry on');
    expect(tools.ran, isEmpty, reason: 'never run, even afterwards');
    expectPaired(sent);
    // The server counts it as a new question.
    expect(serverKind(server.bodies[1]), 'question');
    // It holds after a save and reopen, and after a failed attempt.
    final again = FakeServer([refuse(503, 'busy'), reply([text('ok')], 'end_turn')]);
    final reopened = engineFor(again);
    final first = engineFor(FakeServer([reply(cut, 'max_tokens')]));
    await first.send('sleep?');
    expect(await reopened.openChat(first.chatId), isTrue);
    expect((await reopened.send('go on')).ok, isFalse);
    expect((await reopened.send('go on')).ok, isTrue);
    expectPaired(again.messages(1));
    expect(again.messages(1), hasLength(3));
  });

  test('a failed request undoes the whole exchange and hands her text back',
      () async {
    final server = FakeServer([
      reply([text('Hi.')], 'end_turn'),
      reply([toolUse('a', 'get_today')], 'tool_use'),
      refuse(503, 'busy'),
      reply([text('Now it works.')], 'end_turn'),
    ]);
    final engine = engineFor(server);
    await engine.send('one');
    final history = jsonEncode(engine.history);
    final shown = engine.transcript.length;

    final failed = await engine.send('two');
    expect(failed.ok, isFalse);
    expect(failed.restoreText, 'two');
    expect(failed.message, "Harry didn't answer. Try again in a minute.");
    expect(jsonEncode(engine.history), history);
    expect(engine.transcript, hasLength(shown));
    expect(engine.busy, isFalse);

    expect((await engine.send('two')).ok, isTrue);
    expect(server.messages(3), hasLength(3));
    // An empty answer counts as a failure too: it could not be sent back.
    final empty = engineFor(FakeServer([reply([], 'end_turn')]));
    expect((await empty.send('x')).failure, HarryFailure.noAnswer);
    expect(empty.history, isEmpty);
  });

  test('a long history loses whole oldest exchanges, never half a tool call',
      () async {
    final server = FakeServer();
    final engine = engineFor(server);
    // 30 exchanges of four messages each.
    for (var i = 0; i < 30; i++) {
      server.script
        ..add(reply([toolUse('t$i', 'get_today')], 'tool_use'))
        ..add(reply([text('answer $i')], 'end_turn'));
      expect((await engine.send('question $i')).ok, isTrue);
    }
    for (final b in server.bodies) {
      final m = b['messages'] as List;
      expect(m.length, lessThanOrEqualTo(kHarryMaxMessages));
      expect(serverKind(b), isNotNull);
      expectPaired(m);
      expect((m.first['content'] as List).single['type'], 'text',
          reason: 'starts at the start of an exchange');
    }
    final last = server.messages(server.requests.length - 1);
    expect(jsonEncode(last).contains('question 0\\n'), isFalse);
    expect(jsonEncode(last), contains('question 29'));
    expect(last.length % 4, 3, reason: 'whole exchanges only');
  });

  test('too big even alone is "too long", and nothing is sent', () async {
    final server = FakeServer([
      reply([toolUse('big', 'run_sql', {'sql': 'x'})], 'tool_use'),
    ]);
    final tools = _BigTools();
    final engine = engineFor(server, tools);
    await engineFor(FakeServer()).send('warm');
    final turn = await engine.send('everything');
    expect(turn.failure, HarryFailure.tooLong);
    expect(turn.message, "This chat's got long. Start a new one.");
    expect(server.requests, hasLength(1));
    expect(engine.history, isEmpty);
    // By bytes as well as by count: older exchanges go to make room.
    final s2 = FakeServer();
    final e2 = engineFor(s2);
    for (var i = 0; i < 5; i++) {
      await e2.send('q$i ${'é' * 60000}');
    }
    for (final r in s2.requests) {
      expect(r.bodyBytes.length, lessThanOrEqualTo(kHarryMaxBodyBytes));
    }
    expect(s2.messages(4).length, lessThan(9));
  });

  group('greeting', () {
    test('one request a local day; reopening shows the saved one', () async {
      final server = FakeServer([
        reply([
          {'type': 'thinking', 'thinking': 'x', 'signature': 's'},
          text('your HRV is up on your usual. How did you sleep?'),
        ], 'end_turn', left: 30),
        reply([text('a new day.')], 'end_turn'),
      ]);
      final tools = FakeTools();
      final monday = Clock.fixed(DateTime(2026, 12, 21, 9));
      final g1 = await withClock(monday, () => engineFor(server, tools).greeting());
      expect(g1.text, 'your HRV is up on your usual. How did you sleep?');
      expect(serverKind(server.bodies[0]), 'greeting');
      expect(server.messages(0).single['content'].single['text'], tools.snapshotText);

      // Again, from a brand-new engine (the app was closed and reopened).
      final g2 = await engineFor(server, tools).greeting();
      expect(g2.text, g1.text);
      expect(server.requests, hasLength(1));

      // Two screens asking at once share one request.
      final fresh = FakeServer([reply([text('hello')], 'end_turn')]);
      await HarryStore.deleteEverything();
      final e = engineFor(fresh);
      await Future.wait([e.greeting(), e.greeting()]);
      expect(fresh.requests, hasLength(1));

      // A greeting saved for another day is not today's.
      await HarryStore.saveGreeting(
          HarryGreeting(day: '2020-01-01', text: 'old', snapshot: '{}'),
          ResetGate.generation, HarryStore.epoch);
      final g3 = await engineFor(server, tools).greeting();
      expect(g3.text, 'a new day.');
      expect(server.requests, hasLength(2));
      expect((await HarryStore.loadGreeting())!.day, todayLabel());
    });

    test('a failed greeting is not saved', () async {
      final server = FakeServer([refuse(429, 'month_limit')]);
      final g = await engineFor(server).greeting();
      expect(g.message,
          "Harry's used up this month's allowance. He'll be back next month.");
      expect(await HarryStore.loadGreeting(), isNull);
    });

    test('a chat opens with the greeting: snapshot, then its text only',
        () async {
      final server = FakeServer([
        reply([
          {'type': 'thinking', 'thinking': 'x', 'signature': 's'},
          text('you slept well. How do you feel?'),
        ], 'end_turn'),
        reply([text('Glad to hear it.')], 'end_turn'),
      ]);
      final tools = FakeTools();
      final engine = engineFor(server, tools);
      await engine.greeting();
      await engine.send('great');
      final sent = server.messages(1);
      expect(sent, hasLength(3));
      expect(sent[0], {
        'role': 'user',
        'content': [text(tools.snapshotText)],
      });
      expect(sent[1], {
        'role': 'assistant',
        'content': [text('you slept well. How do you feel?')],
      });
      expect(serverKind(server.bodies[1]), 'question');
      // The chat shows the greeting it began with, as its own kind of item:
      // the screen puts "Hey Emma, " in front of it.
      expect(engine.transcript.first.kind, HarryItemKind.greeting);
      expect(engine.transcript.first.text, 'you slept well. How do you feel?');
      expect(engine.transcript[1].text, 'great');
    });

    test('thumbs', () async {
      final server = FakeServer([
        http200('{"ok":true}'), refuse(500, 'server'),
      ]);
      final engine = engineFor(server);
      expect((await engine.thumb(true)).ok, isTrue);
      expect(server.bodies[0], {'kind': 'thumb', 'up': true});
      expect((await engine.thumb(false)).message,
          "Harry didn't answer. Try again in a minute.");
    });
  });

  test('out of greetings for today: the app greets her itself, and saves '
      'nothing', () async {
    final server = FakeServer([refuse(429, 'day_limit')]);
    final engine = engineFor(server);
    final g = await engine.greeting();
    expect(g.ok, isTrue);
    expect(g.local, isTrue);
    expect(g.text, kHarryPlainGreeting);
    expect(await HarryStore.loadGreeting(), isNull);
    // Questions still work.
    expect((await engine.send('hello')).ok, isTrue);
  });

  test('a question that hits the day limit still says so', () async {
    final engine = engineFor(FakeServer([refuse(429, 'day_limit')]));
    final turn = await engine.send('hello');
    expect(turn.ok, isFalse);
    expect(turn.failure, HarryFailure.dayLimit);
    expect(harryFailureText(turn.failure!),
        "That's all of today's questions. Harry's back tomorrow.");
  });

  test('a greeting that cannot be saved is still shown', () async {
    // Something else sits where Harry's folder should be, so saving throws.
    final root = await harryFolder();
    File('${root.path}/harry').writeAsStringSync('in the way');
    final server = FakeServer([reply([text('a good night behind you.')], 'end_turn')]);
    final g = await engineFor(server).greeting();
    expect(g.ok, isTrue);
    expect(g.text, 'a good night behind you.');
    expect(server.requests, hasLength(1));
  });

  group('chats on the phone', () {
    test('new chat, past chats, delete all', () async {
      final dir = Directory('${(await harryFolder()).path}/harry');
      final server = FakeServer();
      final engine = engineFor(server);
      await engine.send('first chat question');
      final firstId = engine.chatId;
      engine.newChat();
      expect(engine.transcript, isEmpty);
      expect(engine.history, isEmpty);
      await engine.send('second chat question');
      expect(server.messages(1), hasLength(1), reason: 'a new chat starts clean');

      final past = await engine.pastChats();
      expect(past.map((c) => c.title),
          ['second chat question', 'first chat question']);
      expect(past.map((c) => c.id), [engine.chatId, firstId]);
      expect(await engine.openChat(firstId), isTrue);
      expect(engine.transcript.first.text, 'first chat question');
      expect(await engine.openChat('../../etc/passwd'), isFalse);
      expect(await engine.openChat('123-nope'), isFalse);

      // Files in Application Support/harry, and nowhere else.
      final files = [for (final f in dir.listSync()) f.uri.pathSegments.last];
      expect(files.where((f) => f.startsWith('chat_')), hasLength(2));
      expect((await SharedPreferences.getInstance()).getKeys(), isEmpty,
          reason: 'chats are never preferences');

      await engine.deleteAllChats();
      expect(await engine.pastChats(), isEmpty);
      expect(engine.transcript, isEmpty);
      expect(dir.listSync().where((f) => f.path.contains('chat_')), isEmpty);
    });

    test('an answer still on its way when chats are deleted is not saved back',
        () async {
      final server = FakeServer();
      final engine = engineFor(server);
      await engine.send('one');
      final answering = engine.send('two');
      await engine.deleteAllChats();
      await answering;
      expect(await engine.pastChats(), isEmpty);
    });

    test('"Delete chats" also deletes today\'s greeting and its snapshot',
        () async {
      final dir = Directory('${(await harryFolder()).path}/harry');
      final server = FakeServer([
        reply([text('your HRV is up. How did you sleep?')], 'end_turn'),
      ]);
      final engine = engineFor(server);
      await engine.greeting();
      await engine.send('badly');
      expect(File('${dir.path}/greeting.json').readAsStringSync(),
          contains('recovery'), reason: 'the greeting file holds health data');
      expect(server.messages(1), hasLength(3),
          reason: 'the chat opened with the greeting');

      expect(await engine.deleteAllChats(), 0);
      expect(dir.listSync(), isEmpty, reason: 'chats and greeting both gone');
      expect(await HarryStore.loadGreeting(), isNull);
      expect(await engine.pastChats(), isEmpty);
      expect(engine.transcript, isEmpty);

      // Nothing deleted is sent again: the next chat does not open with the
      // old greeting, and asking for a greeting makes a new request.
      await engine.send('hello again');
      expect(server.messages(2), hasLength(1));
      expect(jsonEncode(server.bodies[2]), isNot(contains('How did you sleep')));
      final before = server.requests.length;
      await engine.greeting();
      expect(server.requests, hasLength(before + 1));
    });

    test('an answer and a greeting still on their way when she deletes bring '
        'nothing back', () async {
      final dir = Directory('${(await harryFolder()).path}/harry');
      final server = FakeServer();
      final engine = engineFor(server);
      await engine.send('one');
      final answering = engine.send('two');
      final greeting = engine.greeting();
      await engine.deleteAllChats();
      expect((await answering).ok, isTrue);
      expect((await greeting).ok, isTrue);

      expect(dir.listSync(), isEmpty, reason: 'neither was written back');
      expect(await engine.pastChats(), isEmpty);
      expect(await HarryStore.loadGreeting(), isNull);
      expect(engine.transcript, isEmpty,
          reason: 'the deleted chat is not on screen');
      // Nor is it sent again with her next question.
      await engine.send('three');
      final sent = jsonEncode(server.bodies.last);
      expect(sent, isNot(contains('one')));
      expect(sent, isNot(contains('two')));
      expect((await engine.pastChats()).single.title, 'three');
    });

    test('deleted from Settings while a chat is open elsewhere: that chat is '
        'gone too', () async {
      await harryFolder();
      final server = FakeServer();
      final engine = engineFor(server);
      await engine.send('before');
      final answering = engine.send('mid-flight');
      // Settings has no engine: it deletes through the store.
      await HarryStore.deleteEverything();
      await answering;
      expect(engine.transcript, isEmpty);
      expect(engine.history, isEmpty);
      expect(await engine.pastChats(), isEmpty);
      await engine.send('after');
      expect(jsonEncode(server.bodies.last), isNot(contains('before')));
      expect(engine.transcript.first.text, 'after');
    });

    test('"New chat" mid-answer: the answer lands in the chat it began in',
        () async {
      final engine = engineFor(FakeServer());
      final first = engine.chatId;
      final answering = engine.send('one');
      engine.newChat();
      await answering;
      expect(engine.transcript, isEmpty);
      final past = await engine.pastChats();
      expect(past.single.id, first);
    });

    test('the folder is marked "do not back up" before anything is written; '
        'if it cannot be, nothing is written', () async {
      final root = await harryFolder();
      final marked = <String>[];
      HarryStore.debugExcludeFromBackup = (path) async {
        expect(Directory(path).listSync(), isEmpty, reason: 'marked first');
        marked.add(path);
        return true;
      };
      final engine = engineFor(FakeServer());
      await engine.send('hello');
      await engine.greeting();
      expect(marked, ['${root.path}/harry']);
      expect(Directory('${root.path}/harry').listSync(), hasLength(2));

      // A phone where the mark does not hold.
      final other = await harryFolder();
      HarryStore.debugExcludeFromBackup = (_) async => false;
      final e2 = engineFor(FakeServer());
      expect((await e2.send('hello')).ok, isTrue, reason: 'the chat still works');
      await e2.greeting();
      expect(e2.transcript, hasLength(2));
      expect(await e2.pastChats(), isEmpty);
      expect(Directory('${other.path}/harry').listSync(), isEmpty);
    });
  });

  group('reset all data', () {
    test('clears the chats, the greeting, the switch and the note', () async {
      final root = await harryFolder();
      await harryPrefs({HarryPrefs.kEnabled: true});
      final engine = engineFor(FakeServer());
      await engine.greeting();
      await engine.send('hello');
      await HarryPrefs.setEnabled(false);
      HarryPrefs.markNoteSeen();
      expect(Directory('${root.path}/harry').listSync(), hasLength(2));

      // What AppState.resetAllData does for Harry (see the source check below).
      ResetGate.enter();
      expect(await HarryStore.deleteEverything(), 0);
      expect(await (await SharedPreferences.getInstance()).clear(), isTrue);
      ResetGate.leave();

      expect(Directory('${root.path}/harry').listSync(), isEmpty);
      expect(await HarryStore.loadGreeting(), isNull);
      expect(await engine.pastChats(), isEmpty);
      expect(HarryPrefs.enabled, isTrue, reason: 'back on, the default');
      expect(HarryPrefs.noteSeen, isFalse, reason: 'the note shows again');
      // The engine that was open does not carry the old chat on.
      await engine.send('after the reset');
      expect(engine.transcript.first.text, 'after the reset');
      expect(engine.history, hasLength(2));
    });

    test('an answer that lands after the reset is not written back', () async {
      final root = await harryFolder();
      final engine = engineFor(FakeServer());
      final answering = engine.send('hello');
      final greeting = engine.greeting();
      ResetGate.enter();
      await HarryStore.deleteEverything();
      ResetGate.leave();
      await answering;
      await greeting;
      final dir = Directory('${root.path}/harry');
      expect(!dir.existsSync() || dir.listSync().isEmpty, isTrue);
    });

    test('resetAllData deletes Harry and drops the sign-in before the '
        'preferences go', () {
      final src = File('lib/state/app_state.dart').readAsStringSync();
      final reset = src.substring(src.indexOf('Future<String?> resetAllData()'));
      final harry = reset.indexOf('HarryStore.deleteEverything()');
      final forget = reset.indexOf('SupabaseGateway.instance.forget()');
      final clear = reset.indexOf('prefs.clear()');
      final leave = reset.indexOf('ResetGate.leave()');
      expect(harry, greaterThan(0));
      expect(forget, greaterThan(harry));
      expect(clear, greaterThan(forget));
      expect(leave, greaterThan(clear));
    });
  });

  group('the old coach stays asleep', () {
    test('CoachConfig.configured stays false and no reminder can be armed',
        () async {
      final server = FakeServer([
        reply([toolUse('a', 'get_today')], 'tool_use'),
        reply([text('ok')], 'end_turn'),
      ]);
      final engine = engineFor(server);
      await engine.greeting();
      await engine.send('hello');
      await engine.thumb(true);

      final config = CoachConfig();
      addTearDown(config.dispose);
      await config.load();
      expect(config.configured, isFalse);
      expect(config.remindersConfigured, isFalse);
      expect(aiRemindersConfigured(config), isFalse);
      final keys = (await SharedPreferences.getInstance()).getKeys();
      expect(keys.where((k) => k.startsWith('coach') || k.startsWith('ai')),
          isEmpty);
    });

    test('Harry has no route to notifications or to the old coach settings',
        () {
      for (final f in Directory('lib/harry').listSync().whereType<File>()) {
        final src = f.readAsStringSync();
        for (final banned in [
          'coach_config.dart', 'notify/', 'NotificationCenter',
          'NotificationService', 'reminder', 'briefing', 'flutter_local_notifications',
          'CoachConfig',
        ]) {
          expect(src.contains(banned), isFalse, reason: '${f.path}: $banned');
        }
      }
    });
  });
}

class _BigTools extends FakeTools {
  @override
  Future<HarryToolResult> run(String name, Object? input) async =>
      HarryToolResult('x' * (kHarryMaxBodyBytes + 10));
}
