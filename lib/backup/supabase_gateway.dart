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

import 'dart:async';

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

  /// Throws [SignInLost] when the session cannot be refreshed ever again.
  /// Any other error (offline, timeout) keeps the account for next time.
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
          _init = null; // try again next time
          rethrow;
        }
      }

  Future<GatewayAuth> _auth() async =>
      _authOverride != null
          ? _authOverride()
          : _SupabaseAuth((await client()).auth, timeout);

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

class _SupabaseAuth implements GatewayAuth {
  _SupabaseAuth(this._auth, this._timeout);
  final GoTrueClient _auth;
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
  Future<void> refresh() async {
    try {
      await _auth.refreshSession().timeout(_timeout);
    } on AuthRetryableFetchException {
      rethrow; // offline: keep the account, try again next time
    } on TimeoutException {
      rethrow;
    } on AuthException {
      throw const SignInLost();
    }
  }

  @override
  Future<void> signInAnonymously() =>
      _auth.signInAnonymously().timeout(_timeout);

  @override
  Future<void> dropLocalSession() => _auth.signOut(scope: SignOutScope.local);
}
