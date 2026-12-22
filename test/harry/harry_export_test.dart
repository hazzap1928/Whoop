// Exports and restores: the Supabase sign-in never travels, Harry's switch
// does, his first-open note does not, and his chats are not in the file.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/data/backup_extras.dart';
import 'package:openstrap_edge/data/db.dart';
import 'package:openstrap_edge/harry/harry_engine.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../backup/backup_support.dart';
import 'harry_support.dart';

// What supabase_flutter saves: `sb-<project>-auth-token`.
const _key = 'sb-abcdefghijklmnop-auth-token';
const _session = '{"access_token":"SECRET-JWT","refresh_token":"SECRET-REFRESH",'
    '"user":{"id":"SECRET-USER-ID"}}';

void main() {
  late BackupEnv env;
  setUpAll(() async => env = await BackupEnv.create('harry_export_test.db'));
  tearDownAll(() async => env.dispose());

  test('the key supabase_flutter uses is the one we leave out', () {
    // supabase_flutter builds it as "sb-${host.split('.').first}-auth-token".
    final host = Uri.parse('https://abcdefghijklmnop.supabase.co').host;
    expect('sb-${host.split('.').first}-auth-token', _key);
    expect(isSupabaseSessionPref(_key), isTrue);
    expect(isSupabaseSessionPref('$_key-code-verifier'), isTrue);
    for (final other in ['theme_choice', 'harry.enabled', 'sb-theme', 'auth-token']) {
      expect(isSupabaseSessionPref(other), isFalse, reason: other);
    }
  });

  test('the sign-in key is left out of exports', () async {
    await env.wipe();
    await setPrefs({
      _key: _session,
      'theme_choice': 'dark',
      'harry.enabled': false,
      'harry.note_seen': true,
    });
    await env.seedData();
    final path = await LocalDb.exportCopy();
    final prefs = (await exportedPrefs(path))!;
    expect(prefs.keys.where((k) => k.startsWith('sb-')), isEmpty);
    expect(prefs['theme_choice'], ('string', 'dark'));
    expect(prefs['harry.enabled'], ('bool', 'false'),
        reason: "Harry's switch travels");
    expect(prefs, isNot(contains('harry.note_seen')),
        reason: 'the note is shown again on a new phone');
    expectNoSecretIn(path, ['SECRET-JWT', 'SECRET-REFRESH', 'SECRET-USER-ID']);
  });

  test('an old export that contains it changes nothing on restore', () async {
    // An export made before the fix: put the sign-in in by hand.
    await env.wipe();
    await setPrefs({'theme_choice': 'dark', 'harry.enabled': false});
    await env.seedData();
    final path = await LocalDb.exportCopy();
    final copy = await databaseFactoryFfi.openDatabase(path,
        options: OpenDatabaseOptions(singleInstance: false));
    await copy.insert('backup_prefs',
        {'key': _key, 'type': 'string', 'value': _session});
    await copy.insert('backup_prefs',
        {'key': 'harry.note_seen', 'type': 'bool', 'value': 'true'});
    await copy.close();

    // Onto a phone with its own sign-in: it is left exactly as it was.
    await env.wipe();
    const mine = '{"access_token":"MINE","user":{"id":"this-phone"}}';
    await setPrefs({_key: mine});
    final restored = await LocalDb.importFromDbFile(path);
    expect(restored.keysWritten, {'theme_choice', 'harry.enabled'});
    var now = await allPrefs();
    expect(now[_key], mine);
    expect(now, isNot(contains('harry.note_seen')));
    expect(now['harry.enabled'], false);

    // Onto a brand-new phone: it does not appear.
    await env.wipe();
    await LocalDb.importFromDbFile(path);
    now = await allPrefs();
    expect(now.keys.where((k) => k.startsWith('sb-')), isEmpty);
    expect(jsonEncode(now).contains('SECRET'), isFalse);
  });

  test("Harry's chats and greeting are not in an export", () async {
    await env.wipe();
    await harryPrefs();
    await env.seedData();
    final server = FakeServer([
      reply([text('SECRET-GREETING')], 'end_turn'),
      reply([text('SECRET-ANSWER')], 'end_turn'),
    ]);
    final engine = HarryEngine(client: server.client, tools: FakeTools());
    await engine.greeting();
    await engine.send('SECRET-ASKED');
    expect(Directory('${env.docs.path}/harry').listSync(), hasLength(2));

    final path = await LocalDb.exportCopy();
    expectNoSecretIn(
        path, ['SECRET-GREETING', 'SECRET-ANSWER', 'SECRET-ASKED']);
    expect((await tablesOf(path)).where((t) => t.contains('harry')), isEmpty);
    // ...and are not database rows either.
    final db = await LocalDb.instance;
    final tables = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE name LIKE '%harry%'");
    expect(tables, isEmpty);
  });
}
