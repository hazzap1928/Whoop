// harry_engine.dart — one conversation with Harry.
//
// Owns the message history in Anthropic's format and the loop that lets the
// AI look things up: the server answers, and when it asks for a tool the
// phone runs it (read-only, harry_tools.dart) and sends the results back, up
// to [kHarryMaxRounds] times per question.
//
// RULES THIS FILE KEEPS
//   * What the server returns is stored exactly and sent back unchanged and
//     in order, including block types this app does not know. Blocks inside a
//     turn are never edited or dropped.
//   * Tools run only when the server stopped FOR tools (`tool_use`). Never
//     from an answer that was cut off (`max_tokens`) or declined (`refusal`).
//   * Every tool call of one reply is answered in ONE user message.
//   * A failed request undoes the whole exchange and hands her question back.
//   * A history that is too long loses whole oldest exchanges, never half a
//     tool call.
//   * Nothing is sent unless a screen calls [greeting], [send] or [thumb].
//     Creating an engine contacts nothing. The switch itself is enforced in
//     the client, so it holds even if this file is wrong.
//   * An engine outlives the screen that asked. A turn writes to the chat it
//     began in, whatever is open when the answer lands, and a chat deleted
//     while its answer is on the way gets nothing more sent for it.
//
// Nothing is logged here. Chats are saved on the phone only (harry_store).

import 'dart:convert';

import '../data/day_label.dart';
import '../sync/reset_gate.dart';
import 'harry_client.dart';
import 'harry_copy.dart';
import 'harry_prefs.dart';
import 'harry_store.dart';
import 'harry_tools.dart';

/// Requests to the server per question, at most.
const int kHarryMaxRounds = 10;

/// What [HarryEngine.send] and [HarryEngine.greeting] report back.
class HarryResult {
  const HarryResult.ok({this.text, this.local = false})
      : failure = null,
        restoreText = null;
  const HarryResult.failed(HarryFailure this.failure, {this.restoreText})
      : text = null,
        local = false;

  /// The greeting's text. For a chat turn the answer is in the transcript.
  final String? text;

  /// True for a greeting written by the app itself, with nothing sent: the
  /// line shown when the band has given it no data yet.
  final bool local;
  final HarryFailure? failure;

  /// Her question, to put back in the box after a failure.
  final String? restoreText;

  bool get ok => failure == null;

  /// The line to show for a failure.
  String? get message => failure == null ? null : harryFailureText(failure!);
}

/// The chat was deleted while its answer was on the way.
class _Deleted implements Exception {
  const _Deleted();
}

/// Whether the greeting's [snapshot] holds no band data at all: nothing for
/// today, and nothing in the week before it but (at most) the phone's own
/// step count.
bool harrySnapshotIsEmpty(String snapshot) {
  try {
    final j = jsonDecode(snapshot);
    if (j is! Map) return false;
    final today = j['today'];
    if (today is Map &&
        ['recovery', 'strain', 'sleep_min'].any((k) => today[k] != null)) {
      return false;
    }
    final days = j['last_7_days'];
    if (days is! List) return today is Map;
    return !days.any((d) =>
        d is Map &&
        d.entries.any((e) =>
            e.value != null && e.key != 'date' && e.key != 'steps'));
  } catch (_) {
    return false;
  }
}

class HarryEngine {
  HarryEngine({
    required this.client,
    required this.tools,
    this.maxRounds = kHarryMaxRounds,
  });

  final HarryClient client;
  final HarryTools tools;
  final int maxRounds;

  // The open chat. Read it through [_open]: chats can be deleted from
  // Settings, without this engine being told, and a deleted chat must not
  // stay on screen or be sent again.
  HarryChat _chat = HarryChat.fresh();
  HarryChat get _open =>
      _chat.epoch == HarryStore.epoch ? _chat : _chat = HarryChat.fresh();
  int _resetGen = ResetGate.generation;
  bool _busy = false;

  // The chat whose answer is on its way, and the question asked in it.
  HarryChat? _running;
  String _runningQuestion = '';

  /// True while a question is being answered. One at a time.
  bool get busy => _busy;

  /// The chat being answered right now, if any. Its title is the question
  /// when the chat has none yet, so a list can show it before it is saved.
  ({String id, String title})? get running {
    final r = _running;
    if (r == null || r.epoch != HarryStore.epoch) return null;
    return (id: r.id, title: r.title.isEmpty ? _runningQuestion : r.title);
  }

  /// Called whenever what a screen shows may have changed: her question
  /// appearing, an answer landing, a turn ending.
  void Function()? onChange;

  /// What the chat screen shows, oldest first.
  List<HarryItem> get transcript => _open.transcript;

  /// The messages that would be sent next, for tests.
  List<Map<String, dynamic>> get history => _open.history;

  String get chatId => _open.id;

  /// Questions left today, as the server last reported it, and the local
  /// day it said so: yesterday's count says nothing about today.
  int? get questionsLeft =>
      _leftDay == todayLabel() ? _questionsLeft : null;
  int? _questionsLeft;
  String? _leftDay;
  void _heard(HarryReply reply) {
    if (reply.questionsLeft == null) return;
    _questionsLeft = reply.questionsLeft;
    _leftDay = todayLabel();
  }

  /// A chat from before "Reset all data" must not carry on after it.
  void _afterReset() {
    if (ResetGate.active || ResetGate.generation == _resetGen) return;
    _resetGen = ResetGate.generation;
    _chat = HarryChat.fresh();
    _questionsLeft = null;
  }

  // ── greeting ───────────────────────────────────────────────────────────────

  Future<HarryResult>? _greeting;

  /// Today's greeting: the saved one if today already has it, otherwise one
  /// request. One per local day. The server's text has no name in it; the
  /// screen puts "Hey Emma, " in front.
  Future<HarryResult> greeting() =>
      _greeting ??= _loadGreeting().whenComplete(() => _greeting = null);

  Future<HarryResult> _loadGreeting() async {
    if (!HarryPrefs.enabled) {
      return const HarryResult.failed(HarryFailure.switchedOff);
    }
    _afterReset();
    final gen = _resetGen;
    final epoch = HarryStore.epoch;
    final day = todayLabel();
    final saved = await HarryStore.loadGreeting();
    if (saved != null && saved.day == day) return HarryResult.ok(text: saved.text);
    try {
      final String snapshot;
      try {
        snapshot = await tools.snapshot();
      } catch (_) {
        return const HarryResult.failed(HarryFailure.noAnswer);
      }
      // No band data yet: say so, kindly, without asking the AI to write
      // about a day it has nothing for. Nothing is sent and nothing is saved,
      // so the real greeting is fetched once there is something to read.
      if (harrySnapshotIsEmpty(snapshot)) {
        return const HarryResult.ok(text: kHarryNoData, local: true);
      }
      final reply = await client.greeting(snapshot);
      _heard(reply);
      if (reply.stopReason == 'refusal') {
        return const HarryResult.failed(HarryFailure.noAnswer);
      }
      final text = _textOf(reply.content);
      if (text.isEmpty) return const HarryResult.failed(HarryFailure.noAnswer);
      try {
        await HarryStore.saveGreeting(
            HarryGreeting(day: day, text: text, snapshot: snapshot), gen, epoch);
      } catch (_) {
        // A greeting that cannot be saved is still shown: the server has
        // already written it and counted it against today's allowance.
      }
      return HarryResult.ok(text: text);
    } on HarryException catch (e) {
      // Out of greetings for today is not out of questions: the app greets
      // her itself. Nothing is saved, so tomorrow's is asked for as usual.
      if (e.failure == HarryFailure.dayLimit) {
        return const HarryResult.ok(text: kHarryPlainGreeting, local: true);
      }
      return HarryResult.failed(e.failure);
    }
  }

  /// Thumbs up or down on the greeting.
  Future<HarryResult> thumb(bool up) async {
    try {
      await client.thumb(up);
      return const HarryResult.ok();
    } on HarryException catch (e) {
      return HarryResult.failed(e.failure);
    }
  }

  // ── chats ──────────────────────────────────────────────────────────────────

  void newChat() => _chat = HarryChat.fresh();

  Future<List<HarryChatMeta>> pastChats() => HarryStore.listChats();

  /// Opens a saved chat. False if it is gone or unreadable.
  ///
  /// A chat whose answer is still on its way is the SAME chat, not a second
  /// copy read off the disk: a copy would miss the answer when it lands and
  /// then overwrite it with the next question.
  Future<bool> openChat(String id) async {
    final live = _running;
    if (live != null && live.id == id && live.epoch == HarryStore.epoch) {
      _chat = live;
      return true;
    }
    final chat = await HarryStore.loadChat(id);
    if (chat == null) return false;
    _chat = chat;
    return true;
  }

  /// "Delete chats": every saved chat on this phone, the open one, and
  /// today's greeting. An answer or greeting still on its way is not saved.
  /// Returns how many files could not be deleted.
  Future<int> deleteAllChats() => HarryStore.deleteEverything();

  // ── a question ─────────────────────────────────────────────────────────────

  /// Sends [typed] and works through the answer. The result of a turn is in
  /// [transcript]; a failure leaves the chat as it was and returns her text.
  Future<HarryResult> send(String typed) async {
    final text = typed.trim();
    if (text.isEmpty) return const HarryResult.ok();
    if (!HarryPrefs.enabled) {
      return HarryResult.failed(HarryFailure.switchedOff, restoreText: text);
    }
    if (_busy) {
      return HarryResult.failed(HarryFailure.noAnswer, restoreText: text);
    }
    _afterReset();
    _busy = true;
    // The chat this turn began in. "New chat" while it runs starts another;
    // this answer still lands, and is saved, in its own.
    final chat = _open;
    _running = chat;
    _runningQuestion = text.length > 60 ? '${text.substring(0, 60)}…' : text;
    final gen = _resetGen;
    final before = List<Map<String, dynamic>>.of(chat.history);
    final shown = chat.transcript.length;
    try {
      if (chat.history.isEmpty) await _startWithGreeting(chat);
      chat.history.add({
        'role': 'user',
        'content': [
          ..._closeUnfinished(chat.history),
          {'type': 'text', 'text': '${harryNowLine()}\n$text'},
        ],
      });
      chat.transcript.add(HarryItem.user(text));
      onChange?.call();

      final said = <String>[];
      final drawn = <HarryItem>[];
      var cutOff = false;
      for (var round = 1;; round++) {
        _fit(chat.history);
        // Deleted while this was running: nothing more is sent for it.
        if (chat.epoch != HarryStore.epoch) throw const _Deleted();
        final reply = await client.chat(chat.history);
        _heard(reply);
        if (chat.epoch != HarryStore.epoch) throw const _Deleted();
        if (reply.stopReason == 'refusal') {
          // That exchange is not sent again. She still sees what she asked.
          chat.history = before;
          chat.transcript.add(HarryItem.note(kHarryRefused));
          await _save(chat, text, gen);
          return const HarryResult.ok();
        }
        if (reply.content.isEmpty) {
          throw const HarryException(HarryFailure.noAnswer);
        }
        // Exactly as returned: the same list, unknown blocks and all.
        chat.history.add({'role': 'assistant', 'content': reply.content});
        final t = _textOf(reply.content);
        if (t.isNotEmpty) said.add(t);

        final calls = reply.stopReason == 'tool_use'
            ? _toolCalls(reply.content)
            : const <Map>[];
        if (calls.isEmpty) {
          cutOff = reply.stopReason == 'max_tokens';
          break;
        }
        if (round >= maxRounds) {
          // Still looking things up at the limit. The calls are left unrun
          // and closed off in her next message, like any cut-off answer.
          cutOff = true;
          break;
        }
        final results = <Map<String, dynamic>>[];
        for (final call in calls) {
          final r = await tools.run('${call['name']}', call['input']);
          if (r.chart != null) drawn.add(HarryItem.chart(r.chart!));
          results.add({
            'type': 'tool_result',
            'tool_use_id': call['id'],
            'content': r.content,
            'is_error': r.isError,
          });
        }
        chat.history.add({'role': 'user', 'content': results});
      }

      if (said.isNotEmpty) chat.transcript.add(HarryItem.harry(said.join('\n\n')));
      chat.transcript.addAll(drawn);
      if (cutOff) chat.transcript.add(HarryItem.note(kHarryCutOff));
      await _save(chat, text, gen);
      return const HarryResult.ok();
    } on _Deleted {
      // The chat is gone, and her question with it: nothing is handed back.
      return const HarryResult.ok();
    } on HarryException catch (e) {
      chat.history = before;
      chat.transcript.removeRange(shown, chat.transcript.length);
      return HarryResult.failed(e.failure, restoreText: text);
    } catch (_) {
      // A reply shaped in a way nothing above expected. Same as no answer.
      chat.history = before;
      chat.transcript.removeRange(shown, chat.transcript.length);
      return HarryResult.failed(HarryFailure.noAnswer, restoreText: text);
    } finally {
      _busy = false;
      _running = null;
      onChange?.call();
    }
  }

  /// A chat may open with today's greeting, so "badly" makes sense as a reply
  /// to "how did you sleep?": the snapshot as the user message, then the
  /// greeting as an assistant message holding only its text.
  Future<void> _startWithGreeting(HarryChat chat) async {
    final g = await HarryStore.loadGreeting();
    if (g == null || g.day != todayLabel()) return;
    chat.history
      ..add({
        'role': 'user',
        'content': [
          {'type': 'text', 'text': g.snapshot},
        ],
      })
      ..add({
        'role': 'assistant',
        'content': [
          {'type': 'text', 'text': g.text},
        ],
      });
    chat.transcript.add(HarryItem.greeting(g.text));
  }

  Future<void> _save(HarryChat chat, String question, int gen) async {
    if (chat.title.isEmpty) {
      chat.title = question.length > 60 ? '${question.substring(0, 60)}…' : question;
    }
    chat.updatedAt = DateTime.now().millisecondsSinceEpoch;
    try {
      await HarryStore.saveChat(chat, gen);
    } catch (_) {/* a full disk must not lose the answer on screen */}
  }

  // ── history rules ──────────────────────────────────────────────────────────

  static String _textOf(List<dynamic> content) => [
        for (final b in content)
          if (b is Map && b['type'] == 'text' && b['text'] is String)
            (b['text'] as String).trim(),
      ].where((t) => t.isNotEmpty).join('\n\n');

  /// The tool calls in one reply. A call with no usable id cannot be
  /// answered, and the server would reject the next request, so the whole
  /// reply is treated as a failure.
  static List<Map> _toolCalls(List<dynamic> content) {
    final calls = <Map>[];
    for (final b in content) {
      if (b is! Map || b['type'] != 'tool_use') continue;
      if (b['id'] is! String || b['name'] is! String) {
        throw const HarryException(HarryFailure.noAnswer);
      }
      calls.add(b);
    }
    return calls;
  }

  /// If the last answer ended with tool calls that were never run (it was cut
  /// off), each one gets an error result here, ahead of her next message.
  /// Without them the server would reject the history.
  static List<Map<String, dynamic>> _closeUnfinished(
      List<Map<String, dynamic>> history) {
    if (history.isEmpty || history.last['role'] != 'assistant') return const [];
    final content = history.last['content'];
    return [
      if (content is List)
        for (final b in content)
          if (b is Map && b['type'] == 'tool_use' && b['id'] is String)
            {
              'type': 'tool_result',
              'tool_use_id': b['id'],
              'content': 'Not run: the answer was cut off.',
              'is_error': true,
            },
    ];
  }

  /// A user message that begins an exchange: one with no tool results in it.
  /// (Tool results belong to the answer before them, so a message that
  /// carries any can never be the first one kept.)
  static bool _startsExchange(Map<String, dynamic> m) {
    final c = m['content'];
    return m['role'] == 'user' &&
        c is List &&
        !c.any((b) => b is Map && b['type'] == 'tool_result');
  }

  static int _bytes(List<Map<String, dynamic>> history) =>
      utf8.encode(jsonEncode({'kind': 'chat', 'messages': history})).length;

  /// Keeps [history] inside the server's limits by dropping whole oldest
  /// exchanges. If the newest exchange alone is too big, that is `too_long`.
  static void _fit(List<Map<String, dynamic>> history) {
    while (history.length > kHarryMaxMessages ||
        _bytes(history) > kHarryMaxBodyBytes) {
      final next = history.indexWhere(_startsExchange, 1);
      if (next < 0) throw const HarryException(HarryFailure.tooLong);
      history.removeRange(0, next);
    }
  }
}
