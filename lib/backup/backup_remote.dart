// backup_remote.dart — the far end of the backup: the real Harry's Supabase
// project.
//
// [BackupRemote] is the whole surface the engine needs, so the tests run
// against a fake and never touch a network. [SupabaseBackupRemote] is the
// real one. It is created lazily, on the first run AFTER she has said yes.
// The client itself lives in supabase_gateway.dart, shared with Harry, the
// AI coach, who may have made the sign-in already if she used him first.
//
// The account is anonymous: the app signs in once and the session is kept on
// the phone and refreshed by the client. Only if Supabase says the session
// is gone for good is a new anonymous account made; the backup then carries
// on under it.

import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import 'supabase_gateway.dart';

abstract class BackupRemote {
  /// Returns the signed-in account id, signing in anonymously if needed.
  Future<String> ensureSignedIn();

  /// The real Harry's remote off-switch (`app_config.backup_enabled`).
  Future<bool> fetchEnabled();

  Future<void> upsertHr(String userId, List<Map<String, Object?>> rows);
  Future<void> upsertRecords(String userId, List<Map<String, Object?>> rows);
  Future<void> insertSyncLog(String userId, Map<String, Object?> data);
}

class SupabaseBackupRemote implements BackupRemote {
  final SupabaseGateway gateway;
  Duration get timeout => gateway.timeout;
  SupabaseBackupRemote({SupabaseGateway? gateway})
      : gateway = gateway ?? SupabaseGateway.instance;

  // The client and the sign-in are shared with Harry (the AI coach), so the
  // two can never make two accounts. See supabase_gateway.dart.
  Future<SupabaseClient> _client() => gateway.client();

  @override
  Future<String> ensureSignedIn() => gateway.ensureSignedIn();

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
