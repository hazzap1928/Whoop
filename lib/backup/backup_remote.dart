// backup_remote.dart — the far end of the backup: Harry's Supabase project.
//
// [BackupRemote] is the whole surface the engine needs, so the tests run
// against a fake and never touch a network. [SupabaseBackupRemote] is the
// real one. It is created lazily, on the first run AFTER she has said yes —
// until then the Supabase client is not even initialised.
//
// The account is anonymous: the app signs in once and the session is kept on
// the phone and refreshed by the client. If the session is ever gone for
// good, a new anonymous account is made and the backup carries on under it.

import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import 'backup_config.dart';

abstract class BackupRemote {
  /// Returns the signed-in account id, signing in anonymously if needed.
  Future<String> ensureSignedIn();

  /// Harry's remote off-switch (`app_config.backup_enabled`).
  Future<bool> fetchEnabled();

  Future<void> upsertHr(String userId, List<Map<String, Object?>> rows);
  Future<void> upsertRecords(String userId, List<Map<String, Object?>> rows);
  Future<void> insertSyncLog(String userId, Map<String, Object?> data);
}

class SupabaseBackupRemote implements BackupRemote {
  final BackupConfig config;
  final Duration timeout;
  SupabaseBackupRemote(this.config,
      {this.timeout = const Duration(seconds: 20)});

  Future<SupabaseClient>? _init;

  Future<SupabaseClient> _client() => _init ??= () async {
        try {
          final s = await Supabase.initialize(
            url: config.url,
            publishableKey: config.key,
            // Anonymous sign-in only: no sign-in links to listen for.
            authOptions:
                const FlutterAuthClientOptions(detectSessionInUri: false),
            debug: false,
          ).timeout(timeout);
          return s.client;
        } catch (_) {
          _init = null; // try again next run
          rethrow;
        }
      }();

  @override
  Future<String> ensureSignedIn() async {
    final c = await _client();
    var session = c.auth.currentSession;
    if (session != null && session.isExpired) {
      try {
        session = (await c.auth.refreshSession().timeout(timeout)).session;
      } on AuthRetryableFetchException {
        rethrow; // offline: keep the account, try again next time
      } on TimeoutException {
        rethrow;
      } on AuthException {
        // The session is gone for good. Start a new anonymous account.
        await c.auth.signOut(scope: SignOutScope.local);
        session = null;
      }
    }
    session ??= (await c.auth.signInAnonymously().timeout(timeout)).session;
    final id = session?.user.id ?? c.auth.currentUser?.id;
    if (id == null) throw StateError('anonymous sign-in returned no account');
    return id;
  }

  @override
  Future<bool> fetchEnabled() async {
    final row = await (await _client())
        .from('app_config')
        .select('value')
        .eq('key', 'backup_enabled')
        .maybeSingle()
        .timeout(timeout);
    return row?['value'] != false;
  }

  List<Map<String, Object?>> _own(String userId, List<Map<String, Object?>> r) =>
      [for (final x in r) {'user_id': userId, ...x}];

  @override
  Future<void> upsertHr(String userId, List<Map<String, Object?>> rows) async {
    await (await _client())
        .from('hr_minute')
        .upsert(_own(userId, rows), onConflict: 'user_id,ts')
        .timeout(timeout);
  }

  @override
  Future<void> upsertRecords(
      String userId, List<Map<String, Object?>> rows) async {
    await (await _client())
        .from('records')
        .upsert(_own(userId, rows), onConflict: 'user_id,kind,key')
        .timeout(timeout);
  }

  @override
  Future<void> insertSyncLog(String userId, Map<String, Object?> data) async {
    await (await _client())
        .from('sync_log')
        .insert({'user_id': userId, 'data': data}).timeout(timeout);
  }
}
