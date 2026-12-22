// supabase_gateway.dart — the one door to the real Harry's Supabase project.
//
// The private backup and Harry (the AI coach) both need the same anonymous
// account. This is the ONLY place that calls `Supabase.initialize`, and the
// only place that signs in, so there is one client and one account however
// many callers ask at once. Nothing here runs until a caller asks: creating
// the gateway contacts nothing.
//
// The account is anonymous: the app signs in once and the session is kept on
// the phone and refreshed by the client. If the session is ever gone for
// good, a new anonymous account is made and both callers carry on under it.
//
// KEEPING THE ACCOUNT. A new anonymous account cuts her off from her backup
// and from Harry until the real Harry lets the new one in, so it is made only
// when Supabase says clearly that the old one cannot be used again
// ([signInGoneForGood]). The Supabase client is less careful: after ANY
// refused refresh (a rate limit, a hotel Wi-Fi login page) it forgets the
// session and deletes the saved copy, including from its own background
// refresh. So the saved copy is behind [KeptSession], which only this file
// can delete, and a session the client forgot is put back from it.

import 'dart:async';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../sync/reset_gate.dart';
import 'backup_config.dart';

/// The session is gone for good (not merely offline).
class SignInLost implements Exception {
  const SignInLost();
}

/// What the gateway needs from the sign-in client. The tests run against a
/// fake; [_SupabaseAuth] is the real one.
abstract class GatewayAuth {
  String? get userId;
  String? get accessToken;
  bool get hasSession;
  bool get expired;

  /// Puts back a saved session the client has forgotten. Contacts nothing.
  Future<void> restore();

  /// Throws [SignInLost] when the session cannot be refreshed ever again.
  /// Any other error (offline, timeout, rate limit, server fault, a reply
  /// that is not Supabase's) keeps the account for next time.
  Future<void> refresh();
  Future<void> signInAnonymously();
  Future<void> dropLocalSession();
}

class SupabaseGateway {
  SupabaseGateway({
    this.config = BackupConfig.fromBuild,
    this.timeout = const Duration(seconds: 20),
    Future<GatewayAuth> Function()? auth,
  }) : _authOverride = auth;

  static final SupabaseGateway instance = SupabaseGateway();

  final BackupConfig config;
  final Duration timeout;
  final Future<GatewayAuth> Function()? _authOverride;

  Future<SupabaseClient>? _init;
  KeptSession? _kept;

  /// The shared client. Initialised on first use, never twice.
  ///
  /// Refused while "Reset all data" runs: the reset drops this sign-in
  /// ([forget]) and then deletes the saved copy, and a caller in between
  /// must not bring the old account back.
  Future<SupabaseClient> client() {
    if (ResetGate.active) {
      return Future.error(StateError('data reset in progress'));
    }
    return _init ??= _initialise();
  }

  Future<SupabaseClient> _initialise() async {
    try {
      // The same preference the client would pick by itself, so a session
      // saved by an earlier version is still found.
      final kept = _kept = KeptSession(SharedPreferencesLocalStorage(
          persistSessionKey:
              'sb-${Uri.parse(config.url).host.split('.').first}-auth-token'));
      final s = await Supabase.initialize(
        url: config.url,
        publishableKey: config.key,
        // Anonymous sign-in only: no sign-in links to listen for.
        authOptions: FlutterAuthClientOptions(
            detectSessionInUri: false, localStorage: kept),
        debug: false,
      ).timeout(timeout);
      return s.client;
    } catch (_) {
      _init = null; // try again next time
      rethrow;
    }
  }

  Future<GatewayAuth> _auth() async =>
      _authOverride != null
          ? _authOverride()
          : GoTrueGatewayAuth((await client()).auth, _kept!, timeout);

  // One sign-in step at a time. A second caller waits for the first and then
  // finds the session already there, so two callers asking at the same moment
  // still make one account.
  Future<void> _tail = Future<void>.value();
  Future<T> _serial<T>(Future<T> Function() body) {
    final run = _tail.then((_) => body());
    _tail = run.then((_) {}, onError: (_) {});
    return run;
  }

  /// Returns the signed-in account id, signing in anonymously if needed.
  Future<String> ensureSignedIn() =>
      _serial(() async => (await _signedIn(refresh: false)).userId!);

  /// The session's access token, for a request to the project's functions.
  /// [refresh] renews it first (after the server said `signed_out`); a
  /// session that is gone for good is replaced by a new anonymous account,
  /// exactly as [ensureSignedIn] would.
  Future<String> accessToken({bool refresh = false}) => _serial(() async {
        final token = (await _signedIn(refresh: refresh)).accessToken;
        if (token == null) throw StateError('sign-in returned no session');
        return token;
      });

  Future<GatewayAuth> _signedIn({required bool refresh}) async {
    if (ResetGate.active) throw StateError('data reset in progress');
    final a = await _auth();
    if (!a.hasSession) await a.restore();
    if (a.hasSession && (a.expired || refresh)) {
      try {
        await a.refresh();
      } on SignInLost {
        // The session is gone for good. Start a new anonymous account.
        await a.dropLocalSession();
      }
    }
    if (!a.hasSession) await a.signInAnonymously();
    if (a.userId == null) {
      throw StateError('anonymous sign-in returned no account');
    }
    return a;
  }

  /// "Reset all data": drop the sign-in held in memory, so nothing carries on
  /// under the old account. Contacts nothing. The saved session is a
  /// preference and goes with the rest of them; call this first, or the
  /// client could write it back.
  Future<void> forget() => _serial(() async {
        final init = _init;
        _init = null;
        if (init == null) return;
        try {
          await init;
          await Supabase.instance.dispose();
        } catch (_) {/* never initialised, or already gone */}
      });
}

/// The codes with which Supabase's sign-in service says a session cannot be
/// refreshed again: the refresh token is unknown (also what a revoked one
/// reads as) or already used, the session is gone or past its time limit, or
/// the user was deleted. (`internal/api/apierrors/errorcode.go` in
/// supabase/auth; gotrue passes them through as [AuthApiException.code].)
const _goneCodes = {
  'refresh_token_not_found',
  'refresh_token_already_used',
  'session_not_found',
  'session_expired',
  'user_not_found',
};

/// Whether a failed refresh means the account is gone for good. Only a reply
/// that really is Supabase's own, carrying one of [_goneCodes]. A rate limit
/// (429), a server fault, a timeout, no network and a reply that cannot be
/// read (a Wi-Fi login page) are all "not now": the account is kept.
@visibleForTesting
bool signInGoneForGood(Object error) =>
    error is AuthApiException && _goneCodes.contains(error.code);

/// The saved session. The client may write it but never delete it: only
/// [drop] does, once the session is known to be gone for good.
class KeptSession extends LocalStorage {
  KeptSession(this._inner);
  final LocalStorage _inner;

  @override
  Future<void> initialize() => _inner.initialize();
  @override
  Future<bool> hasAccessToken() => _inner.hasAccessToken();
  @override
  Future<String?> accessToken() => _inner.accessToken();
  @override
  Future<void> persistSession(String persistSessionString) =>
      _inner.persistSession(persistSessionString);

  /// What the client calls whenever it gives a session up. Deliberately
  /// nothing: it gives up on errors that are not final.
  @override
  Future<void> removePersistedSession() async {}

  Future<void> drop() => _inner.removePersistedSession();
}

/// [GatewayAuth] over the real sign-in client.
class GoTrueGatewayAuth implements GatewayAuth {
  GoTrueGatewayAuth(this._auth, this._kept, this._timeout);
  final GoTrueClient _auth;
  final KeptSession _kept;
  final Duration _timeout;

  @override
  String? get userId => _auth.currentSession?.user.id ?? _auth.currentUser?.id;
  @override
  String? get accessToken => _auth.currentSession?.accessToken;
  @override
  bool get hasSession => _auth.currentSession != null;
  @override
  bool get expired => _auth.currentSession?.isExpired ?? false;

  @override
  Future<void> restore() async {
    if (hasSession || !await _kept.hasAccessToken()) return;
    final saved = await _kept.accessToken();
    if (saved == null) return;
    try {
      await _auth.setInitialSession(saved);
    } catch (_) {
      // Not a session at all: nothing could ever sign in with it.
      await _kept.drop();
    }
  }

  @override
  Future<void> refresh() async {
    // A session with no refresh token can never be renewed.
    if (_auth.currentSession?.refreshToken == null) throw const SignInLost();
    try {
      await _auth.refreshSession().timeout(_timeout);
    } on AuthException catch (e) {
      if (signInGoneForGood(e)) throw const SignInLost();
      // Anything else fails this once and keeps the account. The client has
      // forgotten the session by now; [restore] puts it back next time.
      rethrow;
    }
  }

  @override
  Future<void> signInAnonymously() =>
      _auth.signInAnonymously().timeout(_timeout);

  @override
  Future<void> dropLocalSession() async {
    await _auth.signOut(scope: SignOutScope.local);
    await _kept.drop();
  }
}
