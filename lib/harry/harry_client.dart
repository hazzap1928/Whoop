// harry_client.dart — the only code that talks to Harry's server.
//
//   phone -> POST {SUPABASE_URL}/functions/v1/harry -> Anthropic
//
// The server holds the AI key and the instructions; the phone holds neither.
// This file speaks the server's contract (greeting, chat, thumb) and turns
// every failure into one of the fixed lines in harry_copy.dart.
//
// THE SWITCH LIVES HERE. Every request passes [_refuseIfOff] immediately
// before it is sent, so no screen, engine or future caller can send anything
// while Harry is off. Nothing in this file runs by itself: creating a client
// contacts nothing, and there is no timer, listener or retry.
//
// Nothing about a request is ever logged: not the question, the answer or a
// health value. The one log line is the failure's name and status code.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart'
    show AuthRetryableFetchException;

import '../backup/supabase_gateway.dart';
import '../sync/reset_gate.dart';
import 'harry_copy.dart';
import 'harry_prefs.dart';

/// The server's limits (server/functions/harry/core.ts).
const int kHarryMaxMessages = 120;
const int kHarryMaxBodyBytes = 400 * 1024;

/// One wait, inside the server's own 150 s limit. Never retried: a retry can
/// be charged twice.
const Duration kHarryTimeout = Duration(seconds: 145);

class HarryException implements Exception {
  const HarryException(this.failure);
  final HarryFailure failure;
  String get text => harryFailureText(failure);
  @override
  String toString() => 'HarryException(${failure.name})';
}

/// What the server sent back for a greeting or a chat round. [content] is
/// Anthropic's block list exactly as received.
class HarryReply {
  HarryReply(this.content, this.stopReason, this.questionsLeft);
  final List<dynamic> content;
  final String stopReason;
  final int? questionsLeft;
}

/// Where Harry's server is and who is asking. [GatewayHarryLink] is the real
/// one; the tests use a fake so no network is touched.
abstract class HarryLink {
  /// False in a build made without `supabase.local.json`.
  bool get configured;
  Uri get endpoint;
  String get apiKey;

  /// The shared anonymous session's token. [refresh] renews it first.
  /// Throws [SocketException] when the phone is offline.
  Future<String> accessToken({bool refresh = false});
}

/// The shared Supabase sign-in. Harry never signs in by himself: this is the
/// same client and the same anonymous account the private backup uses, and
/// whichever of the two asks first makes it.
class GatewayHarryLink implements HarryLink {
  GatewayHarryLink([SupabaseGateway? gateway])
      : gateway = gateway ?? SupabaseGateway.instance;
  final SupabaseGateway gateway;

  @override
  bool get configured => gateway.config.isSet;
  @override
  Uri get endpoint => Uri.parse(
      '${gateway.config.url.trim().replaceFirst(RegExp(r'/+$'), '')}'
      '/functions/v1/harry');
  @override
  String get apiKey => gateway.config.key.trim();

  @override
  Future<String> accessToken({bool refresh = false}) async {
    try {
      return await gateway.accessToken(refresh: refresh);
    } on AuthRetryableFetchException {
      throw const SocketException('offline');
    }
  }
}

class HarryClient {
  HarryClient({
    HarryLink? link,
    http.Client? httpClient,
    this.timeout = kHarryTimeout,
    void Function(String line)? log,
  })  : link = link ?? GatewayHarryLink(),
        _http = httpClient ?? http.Client(),
        _log = log ?? debugPrint;

  final HarryLink link;
  final http.Client _http;
  final Duration timeout;
  final void Function(String line) _log;

  /// Today's greeting. [snapshot] is the small JSON summary of today and the
  /// last week (harry_snapshot.dart), sent as the one user message.
  Future<HarryReply> greeting(String snapshot) => _ask({
        'kind': 'greeting',
        'messages': [
          {
            'role': 'user',
            'content': [
              {'type': 'text', 'text': snapshot},
            ],
          },
        ],
      });

  /// One chat round. [messages] is the Anthropic-format history, sent as is.
  Future<HarryReply> chat(List<Map<String, dynamic>> messages) =>
      _ask({'kind': 'chat', 'messages': messages});

  /// Thumbs up or down on the greeting. The server keeps the count only.
  Future<void> thumb(bool up) async {
    final res = await _post({'kind': 'thumb', 'up': up});
    if (res['ok'] != true) throw _fail(HarryFailure.noAnswer, 'thumb', 200);
  }

  void close() => _http.close();

  Future<HarryReply> _ask(Map<String, dynamic> body) async {
    final res = await _post(body);
    final content = res['content'];
    final stop = res['stop_reason'];
    if (content is! List || stop is! String) {
      throw _fail(HarryFailure.noAnswer, 'bad_reply', 200);
    }
    final left = res['questions_left'];
    return HarryReply(content, stop, left is num ? left.toInt() : null);
  }

  /// The switch. Checked before the sign-in and again right before each
  /// request leaves, since she can turn Harry off while one is being built.
  /// A running "Reset all data" refuses too.
  void _refuseIfOff() {
    if (!HarryPrefs.enabled || ResetGate.active) {
      throw const HarryException(HarryFailure.switchedOff);
    }
  }

  Future<Map<String, dynamic>> _post(Map<String, dynamic> body) async {
    _refuseIfOff();
    if (!link.configured) throw _fail(HarryFailure.resting, 'no_build', 0);
    final bytes = utf8.encode(jsonEncode(body));
    if (bytes.length > kHarryMaxBodyBytes) {
      throw _fail(HarryFailure.tooLong, 'too_long', 0);
    }
    var token = await _token(refresh: false);
    var res = await _send(bytes, token);
    if (res.reason == 'signed_out') {
      // The one retry the contract asks for: renew the session and try again.
      token = await _token(refresh: true);
      res = await _send(bytes, token);
    }
    final ok = res.json;
    if (res.status == 200 && ok != null && res.reason == null) return ok;
    throw _fail(harryFailureOf(res.reason), res.reason ?? 'server', res.status);
  }

  Future<String> _token({required bool refresh}) async {
    try {
      return await link.accessToken(refresh: refresh);
    } on SocketException {
      throw _fail(HarryFailure.noInternet, 'offline', 0);
    } on http.ClientException {
      throw _fail(HarryFailure.noInternet, 'offline', 0);
    } catch (_) {
      throw _fail(HarryFailure.signedOut, 'sign_in', 0);
    }
  }

  Future<({int status, Map<String, dynamic>? json, String? reason})> _send(
      List<int> bytes, String token) async {
    _refuseIfOff();
    final http.Response r;
    try {
      r = await _http
          .post(link.endpoint,
              headers: {
                'Authorization': 'Bearer $token',
                'apikey': link.apiKey,
                'Content-Type': 'application/json',
              },
              body: bytes)
          .timeout(timeout);
    } on TimeoutException {
      throw _fail(HarryFailure.noAnswer, 'timeout', 0);
    } on SocketException {
      throw _fail(HarryFailure.noInternet, 'offline', 0);
    } on HandshakeException {
      throw _fail(HarryFailure.noInternet, 'offline', 0);
    } on http.ClientException {
      throw _fail(HarryFailure.noInternet, 'offline', 0);
    }
    Map<String, dynamic>? json;
    try {
      final j = jsonDecode(utf8.decode(r.bodyBytes));
      if (j is Map) json = j.cast<String, dynamic>();
    } catch (_) {/* not JSON: read the status alone */}
    final said = json?['error'];
    // A reply with no reason of ours (the platform's own 401, a proxy's 502)
    // is read off its status.
    final reason = said is String
        ? said
        : r.statusCode == 200
            ? null
            : switch (r.statusCode) {
                401 => 'signed_out',
                413 => 'too_long',
                _ => 'server',
              };
    return (status: r.statusCode, json: json, reason: reason);
  }

  /// Builds the failure and writes the one log line: a name and a status,
  /// never anything from the request or the reply.
  HarryException _fail(HarryFailure f, String reason, int status) {
    final name = reason.replaceAll(RegExp('[^a-z_]'), '');
    _log('[coach] harry: ${name.length > 24 ? name.substring(0, 24) : name} '
        '$status');
    return HarryException(f);
  }
}
