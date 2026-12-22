// The shared Supabase sign-in: one client, one anonymous account, whoever
// asks. The sign-in service is a fake; nothing is contacted.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/backup/backup_remote.dart';
import 'package:openstrap_edge/backup/supabase_gateway.dart';
import 'package:openstrap_edge/harry/harry_client.dart';
import 'package:openstrap_edge/harry/harry_prefs.dart';
import 'package:openstrap_edge/sync/reset_gate.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'harry_support.dart';

/// The project's sign-in service: every anonymous sign-in makes a new user.
class FakeAuth implements GatewayAuth {
  final List<String> usersMade = [];
  String? _user;
  int _token = 0;
  bool isExpired = false;
  bool lost = false;
  bool offline = false;
  int refreshes = 0;

  @override
  String? get userId => _user;
  @override
  String? get accessToken => _user == null ? null : 'jwt-$_user-$_token';
  @override
  bool get hasSession => _user != null;
  @override
  bool get expired => isExpired;

  @override
  Future<void> restore() async {}

  @override
  Future<void> refresh() async {
    await Future<void>.delayed(const Duration(milliseconds: 5));
    if (offline) throw const SocketException('offline');
    if (lost) throw const SignInLost();
    refreshes++;
    _token++;
    isExpired = false;
  }

  @override
  Future<void> signInAnonymously() async {
    // Slow enough that a second caller arrives while this one is under way.
    await Future<void>.delayed(const Duration(milliseconds: 20));
    _user = 'user-${usersMade.length + 1}';
    usersMade.add(_user!);
    lost = false;
    isExpired = false;
  }

  @override
  Future<void> dropLocalSession() async => _user = null;
}

void main() {
  late FakeAuth auth;
  late SupabaseGateway gateway;
  late SupabaseBackupRemote backup;
  late GatewayHarryLink harry;

  setUp(() async {
    await harryPrefs();
    auth = FakeAuth();
    gateway = SupabaseGateway(auth: () async => auth);
    backup = SupabaseBackupRemote(gateway: gateway);
    harry = GatewayHarryLink(gateway);
  });

  test('making the gateway signs nobody in', () async {
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(auth.usersMade, isEmpty);
  });

  test('backup and Harry signing in at the same moment makes one user',
      () async {
    final got = await Future.wait([
      backup.ensureSignedIn(),
      harry.accessToken(),
      backup.ensureSignedIn(),
      harry.accessToken(),
      gateway.ensureSignedIn(),
    ]);
    expect(auth.usersMade, ['user-1']);
    expect(got[0], 'user-1');
    expect(got[1], 'jwt-user-1-0');
    expect(got.toSet(), {'user-1', 'jwt-user-1-0'});
  });

  test('with backup off, Harry makes the sign-in and backup later reuses it',
      () async {
    expect(await harry.accessToken(), 'jwt-user-1-0');
    expect(await backup.ensureSignedIn(), 'user-1');
    expect(await harry.accessToken(), 'jwt-user-1-0');
    expect(auth.usersMade, ['user-1'], reason: 'only ever one user');
  });

  test('with backup on first, Harry uses its account', () async {
    expect(await backup.ensureSignedIn(), 'user-1');
    expect(await harry.accessToken(), 'jwt-user-1-0');
    expect(auth.usersMade, ['user-1']);
  });

  test('there is only ever one user across many requests, either order',
      () async {
    for (var i = 0; i < 5; i++) {
      await harry.accessToken();
      await backup.ensureSignedIn();
      await harry.accessToken(refresh: true);
    }
    expect(auth.usersMade, ['user-1']);
    expect(auth.refreshes, 5);
  });

  test("signed_out: the refresh goes through the gateway, same account",
      () async {
    await backup.ensureSignedIn();
    expect(await harry.accessToken(refresh: true), 'jwt-user-1-1');
    expect(auth.usersMade, ['user-1']);
    // An expired session is refreshed, not replaced.
    auth.isExpired = true;
    expect(await backup.ensureSignedIn(), 'user-1');
    expect(auth.usersMade, ['user-1']);
  });

  test('a sign-in lost for good: one new account, and both follow it',
      () async {
    await backup.ensureSignedIn();
    auth.isExpired = true;
    auth.lost = true;
    final got = await Future.wait([
      harry.accessToken(refresh: true),
      backup.ensureSignedIn(),
      harry.accessToken(),
    ]);
    expect(auth.usersMade, ['user-1', 'user-2'], reason: 'one new one, not three');
    expect(got, ['jwt-user-2-0', 'user-2', 'jwt-user-2-0']);
  });

  test('offline keeps the account for next time', () async {
    await backup.ensureSignedIn();
    auth.isExpired = true;
    auth.offline = true;
    await expectLater(backup.ensureSignedIn(), throwsA(isA<SocketException>()));
    await expectLater(harry.accessToken(), throwsA(isA<SocketException>()));
    auth.offline = false;
    expect(await backup.ensureSignedIn(), 'user-1');
    expect(auth.usersMade, ['user-1']);
  });

  test('a failed sign-in does not jam the next one', () async {
    auth.offline = true;
    auth.isExpired = true;
    await harry.accessToken().then((_) {}, onError: (_) {});
    auth.offline = false;
    expect(await harry.accessToken(), isNotNull);
  });

  test('Harry switched off: the client never reaches the sign-in', () async {
    await HarryPrefs.setEnabled(false);
    var sent = 0;
    final client = HarryClient(
        link: harry,
        log: (_) {},
        httpClient: MockClient((_) async {
          sent++;
          return http.Response('{}', 200);
        }));
    await expectLater(client.thumb(true), throwsA(isA<HarryException>()));
    expect(sent, 0);
    expect(auth.usersMade, isEmpty, reason: 'no user made for a switched-off Harry');
    // The backup's own sign-in is unaffected by Harry's switch.
    expect(await backup.ensureSignedIn(), 'user-1');
  });

  test('nothing signs in while "Reset all data" runs', () async {
    ResetGate.enter();
    addTearDown(ResetGate.leave);
    await expectLater(backup.ensureSignedIn(), throwsStateError);
    await expectLater(harry.accessToken(), throwsStateError);
    await expectLater(SupabaseGateway().client(), throwsStateError);
    expect(auth.usersMade, isEmpty);
  });

  test('Supabase is initialised in exactly one place', () {
    final callers = [
      for (final f in Directory('lib').listSync(recursive: true).whereType<File>())
        if (f.path.endsWith('.dart') &&
            f.readAsStringSync().contains('Supabase.initialize'))
          f.path,
    ];
    expect(callers, ['lib/backup/supabase_gateway.dart']);
    final signIns = [
      for (final f in Directory('lib').listSync(recursive: true).whereType<File>())
        if (f.path.endsWith('.dart') &&
            f.readAsStringSync().contains('signInAnonymously()'))
          f.path,
    ];
    expect(signIns, ['lib/backup/supabase_gateway.dart']);
    // forget() with nothing initialised contacts nothing and does not throw.
    expect(SupabaseGateway().forget(), completes);
  });
}
