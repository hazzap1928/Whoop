// Never lose Emma's sign-in by accident.
//
// A new anonymous account cuts her off from her backup and from Harry, so it
// is made only when Supabase clearly says the old one is gone. These run the
// REAL sign-in client (gotrue) against a scripted server, because the client
// itself forgets the session and deletes the saved copy after any refused
// refresh; the test wires the saved copy up exactly as supabase_flutter does.
import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:openstrap_edge/backup/backup_remote.dart';
import 'package:openstrap_edge/backup/supabase_gateway.dart';
import 'package:openstrap_edge/harry/harry_client.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _Memory extends LocalStorage {
  String? saved;
  @override
  Future<void> initialize() async {}
  @override
  Future<bool> hasAccessToken() async => saved != null;
  @override
  Future<String?> accessToken() async => saved;
  @override
  Future<void> removePersistedSession() async => saved = null;
  @override
  Future<void> persistSession(String s) async => saved = s;
}

String _jwt(String user, {required bool expired}) {
  String part(Map<String, Object?> m) =>
      base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');
  final exp = DateTime.now().millisecondsSinceEpoch ~/ 1000 +
      (expired ? -3600 : 3600);
  return '${part({'alg': 'HS256', 'typ': 'JWT'})}.'
      '${part({'sub': user, 'exp': exp})}.sig';
}

http.Response _json(int status, Object body) =>
    http.Response(jsonEncode(body), status, headers: {
      'content-type': 'application/json',
      'x-supabase-api-version': '2024-01-01',
    });

http.Response _refused(int status, String code) =>
    _json(status, {'code': code, 'message': code});

const _wifiPage = '<html><body>Welcome to Hotel Wi-Fi. Sign in.</body></html>';

/// The project's sign-in service. Every anonymous sign-in makes a new user;
/// a refresh answers with [refreshReply] (or a new token when that is null).
class _Server {
  final List<String> usersMade = [];
  int refreshes = 0;
  bool issueExpired = false;
  FutureOr<http.Response> Function()? refreshReply;

  Map<String, Object?> _session(String user) => {
        'access_token': _jwt(user, expired: issueExpired),
        'refresh_token': 'refresh-$user-$refreshes',
        'token_type': 'bearer',
        'expires_in': 3600,
        'user': {'id': user, 'aud': 'authenticated', 'is_anonymous': true},
      };

  late final http.Client client = MockClient((req) async {
    if (req.url.path.endsWith('/signup')) {
      usersMade.add('user-${usersMade.length + 1}');
      return _json(200, _session(usersMade.last));
    }
    if (req.url.path.endsWith('/token')) {
      refreshes++;
      final scripted = refreshReply;
      if (scripted != null) return scripted();
      return _json(200, _session(usersMade.last));
    }
    return _json(200, {}); // sign-out and anything else
  });
}

void main() {
  late _Server server;
  late _Memory disk;
  late GoTrueClient auth;
  late SupabaseGateway gateway;
  late StreamSubscription<AuthState> sub;

  setUp(() {
    server = _Server();
    disk = _Memory();
    final kept = KeptSession(disk);
    // The client's refresh timer is off so each test decides when a refresh
    // happens; one test below plays the timer's part by hand.
    auth = GoTrueClient(
        url: 'https://example.test/auth/v1',
        httpClient: server.client,
        autoRefreshToken: false);
    // supabase_flutter's own rule, word for word: save every session, and
    // delete the saved one on "signed out".
    sub = auth.onAuthStateChange.listen((s) {
      if (s.session != null) {
        kept.persistSession(jsonEncode(s.session!.toJson()));
      } else if (s.event == AuthChangeEvent.signedOut) {
        kept.removePersistedSession();
      }
    }, onError: (_) {});
    final ga = GoTrueGatewayAuth(auth, kept, const Duration(milliseconds: 400));
    gateway = SupabaseGateway(auth: () async => ga);
  });

  tearDown(() async {
    await sub.cancel();
    auth.dispose();
  });

  /// Signs in, then makes the session one that needs refreshing.
  Future<void> signedInAndExpired() async {
    server.issueExpired = true;
    expect(await gateway.ensureSignedIn(), 'user-1');
    server.issueExpired = false;
    await pumpEventQueue();
    expect(disk.saved, contains('user-1'));
  }

  /// The next attempts, once the trouble has passed. The client may still be
  /// part-way through its own retries of the failed refresh, so "next time"
  /// is allowed a few goes; what matters is who is signed in at the end.
  Future<String> nextTime() async {
    for (var i = 0;; i++) {
      try {
        return await gateway.ensureSignedIn();
      } catch (_) {
        if (i == 20) rethrow;
      }
    }
  }

  group('a phone already signed in for the backup, then Harry is used', () {
    /// Whose token this is, read from the token itself.
    String userOf(String jwt) {
      final body = jwt.split('.')[1];
      final map = jsonDecode(utf8.decode(
          base64Url.decode(body.padRight((body.length + 3) ~/ 4 * 4, '='))));
      return (map as Map)['sub'] as String;
    }

    /// A new launch of the app: a new client that knows only what the last
    /// one saved on the phone.
    SupabaseGateway relaunched() {
      final again = GoTrueClient(
          url: 'https://example.test/auth/v1',
          httpClient: server.client,
          autoRefreshToken: false);
      addTearDown(again.dispose);
      final ga = GoTrueGatewayAuth(
          again, KeptSession(disk), const Duration(milliseconds: 400));
      return SupabaseGateway(auth: () async => ga);
    }

    for (final expired in [false, true]) {
      test(
          'Harry asks first after a restart and gets the backup\'s account'
          '${expired ? ', renewing a sign-in that had run out' : ''}',
          () async {
        // Before Harry existed: the backup signed this phone in and the
        // sign-in was saved.
        server.issueExpired = expired;
        expect(await SupabaseBackupRemote(gateway: gateway).ensureSignedIn(),
            'user-1');
        server.issueExpired = false;
        await pumpEventQueue();
        expect(disk.saved, contains('user-1'));

        // The app is updated and opened again. Harry is the first to ask.
        final next = relaunched();
        final token = await GatewayHarryLink(next).accessToken();
        expect(userOf(token), 'user-1', reason: "Harry's token is hers");
        expect(server.usersMade, ['user-1'], reason: 'no second account');
        expect(server.refreshes, expired ? 1 : 0);

        // The backup still finds the same account afterwards, and so does
        // Harry when the server asks him to renew.
        expect(await SupabaseBackupRemote(gateway: next).ensureSignedIn(),
            'user-1');
        expect(
            userOf(await GatewayHarryLink(next).accessToken(refresh: true)),
            'user-1');
        expect(server.usersMade, ['user-1']);
        await pumpEventQueue();
        expect(disk.saved, contains('user-1'));
      });
    }
  });

  group('kept: a refresh that fails for any other reason', () {
    final cases = <String, FutureOr<http.Response> Function()>{
      'rate limit (429)': () => _refused(429, 'over_request_rate_limit'),
      '429 with no code at all': () => _json(429, {'message': 'slow down'}),
      'a refusal with a code we do not list (403 user_banned)': () =>
          _refused(403, 'user_banned'),
      '400 validation_failed': () => _refused(400, 'validation_failed'),
      '401 bad_jwt': () => _refused(401, 'bad_jwt'),
      'server error (500)': () => http.Response('oops', 500),
      'bad gateway (502) with a web page': () => http.Response(_wifiPage, 502),
      'a Wi-Fi login page with 200': () => http.Response(_wifiPage, 200),
      'a Wi-Fi login page with 403': () => http.Response(_wifiPage, 403),
      'a redirect to a login page (302)': () => http.Response(_wifiPage, 302),
      'an empty refusal (403, no body)': () => http.Response('', 403),
      'JSON that is not a session (200 {})': () => _json(200, {}),
      'a lost-looking code in a page that is not JSON': () =>
          http.Response('refresh_token_not_found', 400),
      'no network': () => throw http.ClientException('no route to host'),
      // Slower than the gateway waits (400 ms here), and refused when it does
      // come: the client then forgets the session with nobody waiting.
      'no answer in time, then a late refusal': () => Future.delayed(
          const Duration(milliseconds: 600),
          () => _refused(429, 'over_request_rate_limit')),
    };
    for (final c in cases.entries) {
      test(c.key, () async {
        await signedInAndExpired();
        server.refreshReply = c.value;
        await expectLater(gateway.ensureSignedIn(), throwsA(anything),
            reason: 'this once it fails');
        await expectLater(gateway.accessToken(), throwsA(anything));
        await pumpEventQueue();
        expect(server.usersMade, ['user-1'], reason: 'no new account');
        expect(disk.saved, contains('user-1'), reason: 'saved copy kept');

        // The trouble passes: the same account carries on.
        server.refreshReply = null;
        expect(await nextTime(), 'user-1');
        expect(await gateway.accessToken(), isNotEmpty);
        expect(server.usersMade, ['user-1']);
      });
    }

    test('the same when Harry asks for a refresh after signed_out', () async {
      expect(await gateway.ensureSignedIn(), 'user-1');
      server.refreshReply = () => _refused(429, 'over_request_rate_limit');
      await expectLater(gateway.accessToken(refresh: true), throwsA(anything));
      server.refreshReply = null;
      expect(await gateway.ensureSignedIn(), 'user-1');
      expect(server.usersMade, ['user-1']);
    });

    test("the client's own background refresh hits a rate limit: the session "
        'it forgot is put back', () async {
      await signedInAndExpired();
      server.refreshReply = () => _refused(429, 'over_request_rate_limit');
      // What the client's refresh timer does, with nobody asking.
      await auth.refreshSession().then((_) {}, onError: (_) {});
      await pumpEventQueue();
      expect(auth.currentSession, isNull, reason: 'the client gave it up');
      server.refreshReply = null;
      expect(await gateway.ensureSignedIn(), 'user-1');
      expect(server.usersMade, ['user-1']);
    });

    test('a restart in the middle of the trouble finds the saved session',
        () async {
      await signedInAndExpired();
      server.refreshReply = () => http.Response(_wifiPage, 403);
      await expectLater(gateway.ensureSignedIn(), throwsA(anything));
      await pumpEventQueue();
      // A new launch: a new client, with only what is on disk.
      final again = GoTrueClient(
          url: 'https://example.test/auth/v1',
          httpClient: server.client,
          autoRefreshToken: false);
      addTearDown(again.dispose);
      final ga = GoTrueGatewayAuth(
          again, KeptSession(disk), const Duration(milliseconds: 400));
      server.refreshReply = null;
      expect(await SupabaseGateway(auth: () async => ga).ensureSignedIn(),
          'user-1');
      expect(server.usersMade, ['user-1']);
    });
  });

  group('gone for good: Supabase says so clearly', () {
    for (final code in const [
      'refresh_token_not_found',
      'refresh_token_already_used',
      'session_not_found',
      'session_expired',
      'user_not_found',
    ]) {
      test(code, () async {
        await signedInAndExpired();
        server.refreshReply = () => _refused(400, code);
        final got = await Future.wait(
            [gateway.ensureSignedIn(), gateway.ensureSignedIn()]);
        expect(got, ['user-2', 'user-2']);
        expect(server.usersMade, ['user-1', 'user-2'],
            reason: 'one new account, not two');
        await pumpEventQueue();
        expect(disk.saved, contains('user-2'));
        expect(disk.saved, isNot(contains('user-1')));
      });
    }

    test('a saved session that is not a session at all is dropped', () async {
      disk.saved = '{"nonsense":true}';
      expect(await gateway.ensureSignedIn(), 'user-1');
      await pumpEventQueue();
      expect(disk.saved, contains('user-1'));
    });
  });

  test('the rule itself: only those five codes, only from Supabase', () {
    bool gone(String? code, {String status = '400'}) => signInGoneForGood(
        AuthApiException('x', statusCode: status, code: code));
    expect(gone('refresh_token_not_found'), isTrue);
    expect(gone('refresh_token_already_used'), isTrue);
    expect(gone('session_not_found'), isTrue);
    expect(gone('session_expired'), isTrue);
    expect(gone('user_not_found'), isTrue);

    expect(gone('over_request_rate_limit', status: '429'), isFalse);
    expect(gone(null, status: '429'), isFalse);
    expect(gone(null), isFalse);
    expect(gone('unexpected_failure', status: '500'), isFalse);
    expect(gone('user_banned', status: '403'), isFalse);
    expect(gone('bad_jwt', status: '401'), isFalse);
    // The same words from anything that is not Supabase's reply.
    expect(
        signInGoneForGood(
            const AuthException('x', code: 'refresh_token_not_found')),
        isFalse);
    expect(signInGoneForGood(AuthSessionMissingException()), isFalse);
    expect(signInGoneForGood(AuthRetryableFetchException()), isFalse);
    expect(
        signInGoneForGood(
            AuthUnknownException(message: 'x', originalError: 'html')),
        isFalse);
    expect(signInGoneForGood(TimeoutException('x')), isFalse);
    expect(signInGoneForGood(const FormatException('x')), isFalse);
  });
}
