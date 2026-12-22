// Shared fakes for Harry's tests. No real network: the "server" is a list of
// scripted replies behind package:http's MockClient.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:openstrap_edge/harry/harry_client.dart';
import 'package:openstrap_edge/harry/harry_tools.dart';
import 'package:openstrap_edge/state/prefs.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// This install's preferences, as the app would read them after launch.
Future<void> harryPrefs([Map<String, Object> values = const {}]) async {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues(values);
  await Prefs.reload();
}

class FakeLink implements HarryLink {
  int tokens = 0;
  int refreshes = 0;
  Object? failWith;

  /// Runs inside the sign-in, e.g. to flip the switch mid-way.
  Future<void> Function()? during;

  @override
  bool configured = true;
  @override
  Uri get endpoint => Uri.parse('https://example.test/functions/v1/harry');
  @override
  String get apiKey => 'publishable-key';
  @override
  Future<String> accessToken({bool refresh = false}) async {
    tokens++;
    if (refresh) refreshes++;
    await during?.call();
    if (failWith != null) throw failWith!;
    return refresh ? 'token-2' : 'token-1';
  }
}

http.Response reply(List<Map<String, dynamic>> content, String stop,
        {int left = 29}) =>
    http.Response(
        jsonEncode(
            {'content': content, 'stop_reason': stop, 'questions_left': left}),
        200,
        headers: {'content-type': 'application/json'});

http.Response refuse(int status, String reason) =>
    http.Response(jsonEncode({'error': reason}), status);

Map<String, dynamic> text(String t) => {'type': 'text', 'text': t};
Map<String, dynamic> toolUse(String id, String name,
        [Map<String, dynamic> input = const {}]) =>
    {'type': 'tool_use', 'id': id, 'name': name, 'input': input};

/// A scripted Harry server. Each request takes the next entry of [script]
/// (a response, or an exception to throw); when the script runs out it
/// answers "ok".
class FakeServer {
  FakeServer([List<Object>? script]) : script = [...?script];
  final List<Object> script;
  final List<http.Request> requests = [];
  final FakeLink link = FakeLink();
  final List<String> log = [];

  /// When set, every request waits here before it is answered: an answer
  /// that is still on its way. Complete it to let them through.
  Completer<void>? hold;

  List<Map<String, dynamic>> get bodies =>
      [for (final r in requests) jsonDecode(r.body) as Map<String, dynamic>];

  /// The `messages` of request [i].
  List<dynamic> messages(int i) => bodies[i]['messages'] as List;

  late final HarryClient client = HarryClient(
    link: link,
    log: log.add,
    httpClient: MockClient((req) async {
      requests.add(req);
      await hold?.future;
      final next = script.isEmpty ? reply([text('ok')], 'end_turn') : script.removeAt(0);
      if (next is http.Response) return next;
      throw next;
    }),
  );
}

/// Tools that never touch the database: every call is recorded and answered
/// with `result:<name>`.
class FakeTools extends HarryTools {
  FakeTools() : super(getToday: () async => const {});
  final List<String> ran = [];
  String snapshotText = '{"today":{"recovery":61}}';

  @override
  Future<String> snapshot() async => snapshotText;

  @override
  Future<HarryToolResult> run(String name, Object? input) async {
    ran.add(name);
    return HarryToolResult('result:$name');
  }
}

class _Paths extends PathProviderPlatform {
  _Paths(this.root);
  final String root;
  @override
  Future<String?> getApplicationSupportPath() async => root;
  @override
  Future<String?> getApplicationDocumentsPath() async => root;
  @override
  Future<String?> getTemporaryPath() async => root;
}

/// A throwaway Application Support folder for Harry's files.
Future<Directory> harryFolder() async {
  final dir = await Directory.systemTemp.createTemp('harry-test-');
  final original = PathProviderPlatform.instance;
  PathProviderPlatform.instance = _Paths(dir.path);
  addTearDown(() async {
    PathProviderPlatform.instance = original;
    if (await dir.exists()) await dir.delete(recursive: true);
  });
  return dir;
}

http.Response http200(String body) => http.Response(body, 200);
