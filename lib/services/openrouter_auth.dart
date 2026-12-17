// "Sign in with OpenRouter": the user logs in with their own OpenRouter
// account and approves PaisaPilot; OpenRouter returns a key that belongs to
// them (free open-source models, or paid ones on their own credit). No key
// is ever typed or shipped inside the app.
//
// OAuth PKCE (RFC 7636), with a one-time loopback callback on the Mac
// (RFC 8252) and a code the user pastes back on phones, where the app may be
// paused while the browser is open.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:http/http.dart' as http;

const kOpenRouterBase = 'https://openrouter.ai/api/v1';

/// Free models known to work, in order of preference. The list on
/// OpenRouter changes, so the app also asks OpenRouter which free models
/// can call tools ([pickFreeModel]).
const kOpenRouterFallbackModel = 'openrouter/free';
const _preferred = [
  'openai/gpt-oss-120b:free',
  'z-ai/glm-5.3:free',
  'nvidia/nemotron-3-ultra-550b-a55b:free',
  'google/gemma-4-31b-it:free',
];

String _b64url(List<int> b) => base64UrlEncode(b).replaceAll('=', '');

String _random(int bytes) {
  final r = Random.secure();
  return _b64url(List<int>.generate(bytes, (_) => r.nextInt(256)));
}

/// PKCE pair: a random verifier and its SHA-256 challenge.
Future<(String verifier, String challenge)> pkcePair() async {
  final verifier = _random(48); // 64 characters
  final hash = await Sha256().hash(ascii.encode(verifier));
  return (verifier, _b64url(hash.bytes));
}

class OpenRouterLogin {
  final String verifier;
  final String state;
  final Uri authUrl;
  final List<HttpServer> _servers;
  final Completer<String> _code = Completer();

  OpenRouterLogin._(this.verifier, this.state, this.authUrl, this._servers);

  /// Starts a login. [loopback]: listen on 127.0.0.1 for the redirect (Mac);
  /// otherwise OpenRouter shows a code to paste back (phones).
  static Future<OpenRouterLogin> start({required bool loopback}) async {
    final (verifier, challenge) = await pkcePair();
    final state = _random(16);
    final servers = <HttpServer>[];
    String? callback;
    if (loopback) {
      // Random free port on this computer only, never on the network.
      final v4 = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      servers.add(v4);
      // Browsers may try ::1 first for "localhost"; listen there too if we can.
      try {
        servers.add(await HttpServer.bind(InternetAddress.loopbackIPv6, v4.port,
            v6Only: true));
      } catch (_) {}
      callback = 'http://localhost:${v4.port}/callback';
    }
    final url = Uri.https('openrouter.ai', '/auth', {
      if (callback != null) 'callback_url': callback,
      'code_challenge': challenge,
      'code_challenge_method': 'S256',
      'state': state,
      'key_label': 'PaisaPilot',
    });
    final login = OpenRouterLogin._(verifier, state, url, servers);
    for (final sv in servers) {
      login._listen(sv);
    }
    return login;
  }

  void _listen(HttpServer server) {
    server.listen((req) async {
      final q = req.uri.queryParameters;
      final ok = req.uri.path == '/callback' &&
          q['code'] != null &&
          // Only accept the redirect for this login (CSRF protection).
          (q['state'] == null || q['state'] == state);
      req.response
        ..statusCode = ok ? 200 : 400
        ..headers.contentType = ContentType.html
        ..write(ok
            ? '<html><body style="font-family:sans-serif;text-align:center;padding-top:20vh"><h2>Signed in to PaisaPilot</h2><p>You can close this tab and go back to the app.</p></body></html>'
            : '<html><body style="font-family:sans-serif;text-align:center;padding-top:20vh"><h2>Sign-in failed</h2><p>Go back to PaisaPilot and try again.</p></body></html>');
      await req.response.close();
      if (ok && !_code.isCompleted) _code.complete(q['code']!);
    });
  }

  /// The code from the loopback redirect. Times out after 10 minutes (the
  /// code's own lifetime).
  Future<String> waitForCode() =>
      _code.future.timeout(const Duration(minutes: 10));

  Future<void> close() async {
    for (final sv in _servers) {
      await sv.close(force: true);
    }
  }

  /// Swaps the one-time [code] for the user's key.
  Future<String> exchange(String code, {http.Client? client}) async {
    final c = client ?? http.Client();
    try {
      final r = await c
          .post(Uri.parse('$kOpenRouterBase/auth/keys'),
              headers: {'content-type': 'application/json'},
              body: jsonEncode({
                'code': code.trim(),
                'code_verifier': verifier,
                'code_challenge_method': 'S256',
              }))
          .timeout(const Duration(seconds: 30));
      if (r.statusCode != 200) {
        throw Exception(
            'OpenRouter refused the sign-in (${r.statusCode}). Start again; codes last 10 minutes.');
      }
      final key = '${(jsonDecode(r.body) as Map)['key'] ?? ''}';
      if (key.isEmpty) throw Exception('OpenRouter did not return a key.');
      return key;
    } finally {
      if (client == null) c.close();
    }
  }
}

/// The best free model that can use the app's tools, per OpenRouter's own
/// list right now. Falls back to [kOpenRouterFallbackModel].
Future<String> pickFreeModel({http.Client? client}) async {
  final c = client ?? http.Client();
  try {
    final r = await c
        .get(Uri.parse('$kOpenRouterBase/models?supported_parameters=tools'))
        .timeout(const Duration(seconds: 20));
    if (r.statusCode != 200) return kOpenRouterFallbackModel;
    final data = (jsonDecode(r.body) as Map)['data'] as List? ?? const [];
    final free = <String>{
      for (final m in data.whereType<Map>())
        if ('${m['id']}'.endsWith(':free') &&
            ((m['supported_parameters'] as List?)?.contains('tools') ?? true))
          '${m['id']}'
    };
    for (final id in _preferred) {
      if (free.contains(id)) return id;
    }
    return free.isEmpty ? kOpenRouterFallbackModel : (free.toList()..sort()).first;
  } catch (_) {
    return kOpenRouterFallbackModel;
  } finally {
    if (client == null) c.close();
  }
}
