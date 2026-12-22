// harry_session.dart — what the Harry sheet shows, kept while the sheet is
// closed.
//
// The sheet is thrown away every time it closes; this is not. It holds the
// engine, today's greeting, what she has typed and any failure, so that:
//
//   * closing the sheet mid-answer loses nothing: the answer lands in its own
//     chat, and a failed question is back in the box when she reopens it;
//   * a second tap on send does nothing while the first is being answered;
//   * "Delete Harry's chats" and his off switch, both on the Settings page,
//     are followed here at once: what was deleted is dropped from memory too,
//     and an answer or greeting that arrives afterwards is not shown.
//
// It lives beside the sheet, not in lib/harry: the engine's folder holds
// nothing that listens or runs by itself, and a test keeps it that way.
//
// Nothing here sends anything by itself. [opened] (she opened the sheet),
// [send] and [thumb] are the only ways out, and each is her tap.

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../data/day_label.dart';
import '../../harry/harry_copy.dart' show HarryFailure;
import '../../harry/harry_engine.dart';
import '../../harry/harry_prefs.dart';
import '../../harry/harry_store.dart';

class HarrySession extends ChangeNotifier {
  HarrySession(this.engine) {
    engine.onChange = _changed;
    HarryPrefs.changes.addListener(_changed);
    HarryStore.deletes.addListener(_deleted);
  }

  final HarryEngine engine;
  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    engine.onChange = null;
    HarryPrefs.changes.removeListener(_changed);
    HarryStore.deletes.removeListener(_deleted);
    super.dispose();
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  /// Her switch in Settings.
  bool get enabled => HarryPrefs.enabled;

  // ── today's greeting ───────────────────────────────────────────────────────

  String? _greeting;
  String? _greetingDay;
  bool _greetingLocal = false;
  HarryFailure? _greetingFailure;
  bool _greetingLoading = false;

  /// The greeting's text without the name, or null (not loaded, or it is
  /// yesterday's).
  String? get greeting => _greetingDay == todayLabel() ? _greeting : null;

  /// True for the app's own "no band data yet" line: nothing was sent, so
  /// there is nothing to give a thumb to.
  bool get greetingLocal => _greetingLocal;
  HarryFailure? get greetingFailure => _greetingFailure;
  bool get greetingLoading => _greetingLoading;

  /// She opened the sheet. Shows today's saved greeting, or asks for one.
  Future<void> opened() async {
    if (!enabled || _greetingLoading) return;
    if (greeting != null && !_greetingLocal) return;
    final epoch = HarryStore.epoch;
    _greetingLoading = true;
    _greetingFailure = null;
    _changed();
    HarryResult r;
    try {
      r = await engine.greeting();
    } catch (_) {
      r = const HarryResult.failed(HarryFailure.noAnswer);
    }
    _greetingLoading = false;
    // Deleted while it was on its way: it is not shown either.
    if (epoch == HarryStore.epoch) {
      if (r.ok) {
        _greeting = r.text;
        _greetingDay = todayLabel();
        _greetingLocal = r.local;
        _greetingThumb = null;
      } else {
        _greeting = null;
        _greetingFailure = r.failure;
      }
    }
    _changed();
  }

  // ── thumbs ─────────────────────────────────────────────────────────────────
  //
  // The server keeps a count and nothing else, so the vote is remembered here
  // only to show which thumb she tapped.

  bool? _greetingThumb;
  final Map<String, bool> _answerThumbs = {};
  bool _thumbBusy = false;

  bool? get greetingThumb => _greetingThumb;

  /// Her thumb on the latest answer of the open chat, if she gave one.
  bool? get answerThumb => _answerThumbs[_answerKey];
  String get _answerKey => '${engine.chatId}/${engine.transcript.length}';

  Future<void> thumbGreeting(bool up) async {
    if (_greetingThumb != null) return;
    final epoch = HarryStore.epoch;
    if (await _thumb(up, () => _greetingThumb = up)) return;
    if (epoch == HarryStore.epoch) _greetingThumb = null;
    _changed();
  }

  Future<void> thumbAnswer(bool up) async {
    final key = _answerKey;
    if (_answerThumbs.containsKey(key)) return;
    if (await _thumb(up, () => _answerThumbs[key] = up)) return;
    _answerThumbs.remove(key);
    _changed();
  }

  /// Sends one thumb. [mark] shows it straight away; false means it did not
  /// go and the caller takes the mark back.
  Future<bool> _thumb(bool up, void Function() mark) async {
    if (_thumbBusy || !enabled) return true;
    _thumbBusy = true;
    mark();
    _thumbFailure = null;
    _changed();
    final r = await engine.thumb(up);
    _thumbBusy = false;
    if (r.ok) return true;
    _thumbFailure = r.failure;
    return false;
  }

  HarryFailure? _thumbFailure;

  // ── the open chat ──────────────────────────────────────────────────────────

  List<HarryItem> get transcript => engine.transcript;
  String get chatId => engine.chatId;

  /// An answer is on its way in the chat on screen.
  bool get waiting => engine.busy && engine.running?.id == engine.chatId;

  /// An answer is on its way in another chat. One at a time, so the box
  /// waits.
  bool get busyElsewhere => engine.busy && !waiting;

  int? get questionsLeft => engine.questionsLeft;

  // What she has typed, and what went wrong, per chat: a failure belongs to
  // the chat it happened in, not to whichever one is open when it arrives.
  final Map<String, String> _drafts = {};
  final Map<String, HarryFailure> _failures = {};

  /// The box's text for the open chat.
  String get draft => _drafts[engine.chatId] ?? '';
  set draft(String text) {
    if (text.isEmpty) {
      _drafts.remove(engine.chatId);
    } else {
      _drafts[engine.chatId] = text;
    }
  }

  /// Moves on whenever [draft] was changed from here, not by her typing, so
  /// the sheet knows to put it in the box.
  int get draftRevision => _draftRevision;
  int _draftRevision = 0;

  /// The line to show under the open chat, or null.
  HarryFailure? get failure => _failures[engine.chatId] ?? _thumbFailure;

  /// Sends [typed] in the open chat. False when nothing was sent: empty,
  /// Harry is off, or an answer is already on its way (a second tap).
  bool send(String typed) {
    final text = typed.trim();
    if (text.isEmpty || !enabled || engine.busy) return false;
    final id = engine.chatId;
    final epoch = HarryStore.epoch;
    _drafts.remove(id);
    _failures.remove(id);
    _thumbFailure = null;
    _draftRevision++;
    unawaited(engine.send(text).then((r) {
      // Deleted meanwhile: her question went with the chat.
      if (r.ok || epoch != HarryStore.epoch) return;
      _failures[id] = r.failure!;
      final back = r.restoreText;
      if (back != null) {
        // She may have started typing the next one while waiting.
        final typedSince = _drafts[id] ?? '';
        _drafts[id] = typedSince.isEmpty ? back : '$back\n$typedSince';
        _draftRevision++;
      }
      _changed();
    }));
    _changed();
    return true;
  }

  void newChat() {
    engine.newChat();
    _thumbFailure = null;
    _draftRevision++;
    _changed();
  }

  /// Saved chats, newest first. A chat that is being answered and is not on
  /// disk yet, and one whose only question failed while she was elsewhere,
  /// are listed too: otherwise there would be no way back to them.
  Future<List<HarryChatMeta>> pastChats() async {
    final saved = await engine.pastChats();
    final known = {for (final c in saved) c.id};
    final now = DateTime.now().millisecondsSinceEpoch;
    final running = engine.running;
    return [
      if (running != null && !known.contains(running.id))
        HarryChatMeta(running.id, running.title, now),
      for (final e in _drafts.entries)
        if (!known.contains(e.key) &&
            e.key != running?.id &&
            e.key != engine.chatId &&
            _failures.containsKey(e.key))
          HarryChatMeta(e.key, e.value.split('\n').first, now),
      ...saved,
    ];
  }

  /// The id of the chat being answered, to mark it in the list.
  String? get runningId => engine.running?.id;

  /// Opens a chat from the list. False if it is gone.
  Future<bool> openChat(String id) async {
    if (id == engine.chatId) return true;
    var ok = await engine.openChat(id);
    if (!ok && _failures.containsKey(id) && _drafts.containsKey(id)) {
      // Never saved: its one question failed. A new chat with that question
      // waiting in the box is the same thing.
      engine.newChat();
      _drafts[engine.chatId] = _drafts.remove(id)!;
      _failures[engine.chatId] = _failures.remove(id)!;
      ok = true;
    }
    if (ok) {
      _thumbFailure = null;
      _draftRevision++;
    }
    _changed();
    return ok;
  }

  /// "Delete chats". Returns how many files could not be deleted.
  Future<int> deleteChats() => engine.deleteAllChats();

  // Chats were deleted, here or on the Settings page. The files are the
  // store's job; this drops everything of them still held in memory.
  void _deleted() {
    _greeting = null;
    _greetingDay = null;
    _greetingLocal = false;
    _greetingFailure = null;
    _greetingThumb = null;
    _answerThumbs.clear();
    _thumbFailure = null;
    _drafts.clear();
    _failures.clear();
    _draftRevision++;
    _changed();
  }
}
