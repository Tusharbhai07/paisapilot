import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models.dart';

class ClaudeException implements Exception {
  final String message;
  final int? status; // HTTP status, e.g. 429 when a rate limit is hit
  ClaudeException(this.message, {this.status});
  @override
  String toString() => message;
}

/// Minimal client for the Anthropic Messages API.
class ClaudeService {
  static const defaultModel = 'claude-sonnet-5-5';

  static Future<String> chat({
    required String apiKey,
    required String model,
    required String system,
    required List<ChatMsg> history,
  }) =>
      send(
        apiKey: apiKey,
        model: model,
        system: system,
        messages: history
            .map((m) => <String, dynamic>{'role': m.role, 'content': m.forModel})
            .toList(),
      );

  /// Sends [messages] as given, so a message's content can be a list of
  /// blocks (text, image, document) as well as plain text.
  static Future<String> send({
    required String apiKey,
    required String model,
    required String system,
    required List<Map<String, dynamic>> messages,
    int maxTokens = 1500,
  }) async {
    if (apiKey.trim().isEmpty) {
      throw ClaudeException(
          'Add your Anthropic API key in Settings to use the advisor.');
    }
    final body = {
      'model': model.trim().isEmpty ? defaultModel : model.trim(),
      'max_tokens': maxTokens,
      'system': system,
      'messages': messages,
    };
    http.Response r;
    try {
      r = await http
          .post(
            Uri.parse('https://api.anthropic.com/v1/messages'),
            headers: {
              'content-type': 'application/json',
              'x-api-key': apiKey.trim(),
              'anthropic-version': '2023-06-01',
            },
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 90));
    } catch (e) {
      throw ClaudeException('Network error: $e');
    }
    final decoded = jsonDecode(utf8.decode(r.bodyBytes));
    if (r.statusCode != 200) {
      final msg = decoded is Map && decoded['error'] is Map
          ? decoded['error']['message']
          : r.body;
      throw ClaudeException('API error ${r.statusCode}: $msg',
          status: r.statusCode);
    }
    final content = (decoded as Map)['content'] as List? ?? const [];
    final text = content
        .whereType<Map>()
        .where((b) => b['type'] == 'text')
        .map((b) => '${b['text']}')
        .join('\n')
        .trim();
    return text.isEmpty ? '(no answer returned)' : text;
  }
}
