// harry_store.dart — Harry's chats and today's greeting, on this phone only.
//
// Files in `Application Support/harry/`, never preferences or database rows:
//
//   chat_<id>.json   one chat: the history sent to the server, and what the
//                    screen shows
//   greeting.json    today's greeting, with the snapshot it was written from
//
// Nothing here is uploaded. The private backup does not read this folder, an
// export does not carry it, and the folder is marked "do not back up" so it
// stays out of iPhone and iCloud backups too (Android backups are off for
// the whole app). If the folder cannot be marked, nothing is written to it:
// the chat lives in memory for that session instead. Chats therefore do not
// move to a new phone.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart'
    show ValueListenable, ValueNotifier, visibleForTesting;
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../coach/coach_engine.dart' show ChartSpec;
import '../sync/reset_gate.dart';

enum HarryItemKind { user, harry, chart, note, greeting }

/// One thing on the chat screen. `note` is a small grey line (cut off,
/// can't help with that one). `greeting` is the day's greeting a chat began
/// with, as the server wrote it: the screen puts "Hey Emma, " in front.
class HarryItem {
  HarryItem.user(String this.text) : kind = HarryItemKind.user, chart = null;
  HarryItem.harry(String this.text) : kind = HarryItemKind.harry, chart = null;
  HarryItem.note(String this.text) : kind = HarryItemKind.note, chart = null;
  HarryItem.greeting(String this.text)
      : kind = HarryItemKind.greeting,
        chart = null;
  HarryItem.chart(ChartSpec this.chart)
      : kind = HarryItemKind.chart,
        text = null;

  final HarryItemKind kind;
  final String? text;
  final ChartSpec? chart;

  Map<String, dynamic> toJson() =>
      {'kind': kind.name, 'text': text, 'chart': chart?.toJson()};

  static HarryItem? fromJson(Object? j) {
    if (j is! Map) return null;
    final t = j['text'];
    switch (j['kind']) {
      case 'user':
        return t is String ? HarryItem.user(t) : null;
      case 'harry':
        return t is String ? HarryItem.harry(t) : null;
      case 'note':
        return t is String ? HarryItem.note(t) : null;
      case 'greeting':
        return t is String ? HarryItem.greeting(t) : null;
      case 'chart':
        final c = j['chart'] is Map
            ? ChartSpec.tryParse((j['chart'] as Map).cast<String, dynamic>())
            : null;
        return c == null ? null : HarryItem.chart(c);
    }
    return null;
  }
}

class HarryChat {
  HarryChat({
    required this.id,
    required this.createdAt,
    required this.epoch,
    this.title = '',
    this.updatedAt = 0,
    List<Map<String, dynamic>>? history,
    List<HarryItem>? transcript,
  })  : history = history ?? [],
        transcript = transcript ?? [];

  factory HarryChat.fresh() {
    final now = DateTime.now().millisecondsSinceEpoch;
    return HarryChat(
      id: '$now-${_rand.nextInt(1 << 32).toRadixString(16).padLeft(8, '0')}',
      createdAt: now,
      epoch: HarryStore.epoch,
    );
  }
  static final _rand = Random();

  final String id;
  final int createdAt;

  /// [HarryStore.epoch] when this chat was made or opened. "Delete chats"
  /// moves it on, and a chat from before is never written back.
  final int epoch;
  String title;
  int updatedAt;

  /// Anthropic-format messages, exactly as sent and received.
  List<Map<String, dynamic>> history;
  final List<HarryItem> transcript;

  Map<String, dynamic> toJson() => {
        'id': id, 'title': title, 'createdAt': createdAt,
        'updatedAt': updatedAt, 'history': history,
        'transcript': [for (final i in transcript) i.toJson()],
      };
}

class HarryChatMeta {
  HarryChatMeta(this.id, this.title, this.updatedAt);
  final String id;
  final String title;
  final int updatedAt; // ms since epoch
}

class HarryGreeting {
  HarryGreeting({required this.day, required this.text, required this.snapshot});

  /// The local day ('YYYY-MM-DD') this greeting is for.
  final String day;
  final String text;

  /// The user message it was written from, so a chat can start with it.
  final String snapshot;
}

class HarryStore {
  HarryStore._();

  static const _channel = MethodChannel('openstrap/storage');

  /// Test seam: answers instead of the platform.
  @visibleForTesting
  static Future<bool> Function(String path)? debugExcludeFromBackup;

  /// Moved on by every delete. See [HarryChat.epoch] and [saveGreeting].
  static int get epoch => _epoch;
  static int _epoch = 0;

  /// Ticks the moment a delete begins, so an open chat screen can clear
  /// itself at once instead of showing text that is being deleted.
  static ValueListenable<int> get deletes => _deletes;
  static final ValueNotifier<int> _deletes = ValueNotifier(0);

  static String? _excludedPath;

  /// Marks [path] "do not back up". True when that is known to hold.
  static Future<bool> _exclude(String path) async {
    final override = debugExcludeFromBackup;
    if (override != null) return override(path);
    // Android: `allowBackup="false"` already covers the whole app.
    if (!Platform.isIOS) return true;
    try {
      return await _channel.invokeMethod<bool>(
              'excludeFromBackup', {'path': path}) ==
          true;
    } catch (_) {
      return false;
    }
  }

  /// Harry's folder, created and marked. Null when it could not be marked:
  /// nothing may then be written.
  static Future<Directory?> _dir({bool create = true}) async {
    final dir = Directory(
        '${(await getApplicationSupportDirectory()).path}/harry');
    if (!await dir.exists()) {
      if (!create) return null;
      await dir.create(recursive: true);
      _excludedPath = null;
    }
    if (_excludedPath != dir.path) {
      if (!await _exclude(dir.path)) return null;
      _excludedPath = dir.path;
    }
    return dir;
  }

  // One queue for every write and every delete, so a save that has passed
  // its checks cannot land after a delete that started later.
  static Future<void> _tail = Future<void>.value();
  static Future<T> _serial<T>(Future<T> Function() body) {
    final run = _tail.then((_) => body());
    _tail = run.then((_) {}, onError: (_) {});
    return run;
  }

  /// Test seam: starts the queue afresh. A widget test's fake clock dies with
  /// the test, and a queue still tied to it would never move again.
  @visibleForTesting
  static void debugNewQueue() => _tail = Future<void>.value();

  static Future<void> _writeAtomic(File f, String body) async {
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(body, flush: true);
    await tmp.rename(f.path);
  }

  static Future<Map<String, dynamic>?> _read(String name) async {
    try {
      final dir = await _dir(create: false);
      if (dir == null) return null;
      final f = File('${dir.path}/$name');
      if (!await f.exists()) return null;
      final j = jsonDecode(await f.readAsString());
      return j is Map ? j.cast<String, dynamic>() : null;
    } catch (_) {
      return null; // unreadable: as if it were not there
    }
  }

  /// Saves [chat]. [resetGen] is `ResetGate.generation` when the turn began:
  /// a reply that lands after "Reset all data" must not write the deleted
  /// chat back. Returns whether it was written.
  static Future<bool> saveChat(HarryChat chat, int resetGen) =>
      _serial(() async {
        if (ResetGate.changedSince(resetGen) || chat.epoch != _epoch) {
          return false;
        }
        final dir = await _dir();
        if (dir == null) return false;
        await _writeAtomic(
            File('${dir.path}/chat_${chat.id}.json'), jsonEncode(chat));
        return true;
      });

  static Future<HarryChat?> loadChat(String id) async {
    if (!RegExp(r'^[0-9a-f-]+$').hasMatch(id)) return null;
    final j = await _read('chat_$id.json');
    final history = j?['history'];
    if (j == null || history is! List) return null;
    return HarryChat(
      id: id,
      createdAt: (j['createdAt'] as num?)?.toInt() ?? 0,
      updatedAt: (j['updatedAt'] as num?)?.toInt() ?? 0,
      title: '${j['title'] ?? ''}',
      epoch: _epoch,
      history: [
        for (final m in history)
          if (m is Map) m.cast<String, dynamic>(),
      ],
      transcript: [
        for (final i in (j['transcript'] as List? ?? const []))
          ?HarryItem.fromJson(i),
      ],
    );
  }

  /// Saved chats, newest first.
  // ponytail: reads every chat file to list them. Fine for the handful of
  // chats one person keeps; add a small index file if the list gets slow.
  static Future<List<HarryChatMeta>> listChats() async {
    final out = <HarryChatMeta>[];
    try {
      final dir = await _dir(create: false);
      if (dir == null) return out;
      await for (final e in dir.list(followLinks: false)) {
        final name = e.uri.pathSegments.last;
        if (e is! File || !name.startsWith('chat_') || !name.endsWith('.json')) {
          continue;
        }
        final j = await _read(name);
        if (j == null) continue;
        out.add(HarryChatMeta('${j['id']}', '${j['title'] ?? ''}',
            (j['updatedAt'] as num?)?.toInt() ?? 0));
      }
    } catch (_) {}
    out.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return out;
  }

  /// Saves today's greeting. [epoch] is [HarryStore.epoch] when the request
  /// began: a greeting that arrives after "Delete chats" is not written back.
  static Future<bool> saveGreeting(HarryGreeting g, int resetGen, int epoch) =>
      _serial(() async {
        if (ResetGate.changedSince(resetGen) || epoch != _epoch) return false;
        final dir = await _dir();
        if (dir == null) return false;
        await _writeAtomic(File('${dir.path}/greeting.json'),
            jsonEncode({'day': g.day, 'text': g.text, 'snapshot': g.snapshot}));
        return true;
      });

  static Future<HarryGreeting?> loadGreeting() async {
    final j = await _read('greeting.json');
    final day = j?['day'], text = j?['text'], snap = j?['snapshot'];
    if (day is! String || text is! String || snap is! String) return null;
    return HarryGreeting(day: day, text: text, snapshot: snap);
  }

  /// "Delete chats" and "Reset all data": every saved chat AND today's
  /// greeting, which is written from her health data and holds the snapshot
  /// it was written from. Returns how many files could not be deleted.
  static Future<int> deleteEverything() => _serial(() async {
        _epoch++;
        _deletes.value = _epoch;
        final dir = Directory(
            '${(await getApplicationSupportDirectory()).path}/harry');
        if (!await dir.exists()) return 0;
        var failed = 0;
        await for (final e in dir.list(followLinks: false)) {
          try {
            await e.delete(recursive: true);
          } catch (_) {
            failed++;
          }
        }
        return failed;
      });
}
