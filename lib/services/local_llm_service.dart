import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models.dart';
import 'claude_service.dart' show ClaudeException;

/// Client for a self-hosted model behind an OpenAI-compatible API
/// (Ollama, vLLM, LM Studio, llama.cpp server). Free per question:
/// it runs on your own GPU server.
class LocalLlmService {
  static Uri _endpoint(String baseUrl) {
    var b = baseUrl.trim();
    while (b.endsWith('/')) {
      b = b.substring(0, b.length - 1);
    }
    if (!b.endsWith('/v1')) b = '$b/v1';
    return Uri.parse('$b/chat/completions');
  }

  static Future<String> chat({
    required String baseUrl,
    required String model,
    required String apiKey,
    required String system,
    required List<ChatMsg> history,
    int maxTokens = 3000,
  }) async {
    if (baseUrl.trim().isEmpty || model.trim().isEmpty) {
      throw ClaudeException(
          'Add your server address and model name in Settings → AI advisor.');
    }
    final body = <String, dynamic>{
      'model': model.trim(),
      'max_tokens': maxTokens,
      'stream': false,
      'messages': [
        {'role': 'system', 'content': system},
        ...history.map((m) => {'role': m.role, 'content': m.forModel}),
      ],
    };
    // GPT-OSS models "think" before answering; keep that short so the answer
    // fits and the free daily allowance lasts longer.
    if (model.contains('gpt-oss')) body['reasoning_effort'] = 'low';
    http.Response r;
    try {
      r = await http
          .post(
            _endpoint(baseUrl),
            headers: {
              'content-type': 'application/json',
              if (apiKey.trim().isNotEmpty)
                'authorization': 'Bearer ${apiKey.trim()}',
            },
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 240));
    } catch (e) {
      final s = '$e';
      if (s.contains('Cleartext')) {
        throw ClaudeException(
            'Android blocks plain http://. Use the https:// address from "tailscale serve" (see README).');
      }
      throw ClaudeException(
          'Could not reach the AI service. Check your internet connection (and Tailscale, if you use your own server). ($s)');
    }
    if (r.statusCode == 429) {
      throw ClaudeException(
          'Free limit reached for now. Wait a minute and ask again (daily limits reset every 24 hours).',
          status: 429);
    }
    if (r.statusCode == 413) {
      throw ClaudeException(
          'That message was too long for the free plan. Clear the chat (bin icon) and ask again.');
    }
    if (r.statusCode == 401) {
      throw ClaudeException('The API key was rejected. Check it in Settings → AI advisor.');
    }
    if (r.statusCode != 200) {
      throw ClaudeException(
          'Server error ${r.statusCode}: ${utf8.decode(r.bodyBytes)}');
    }
    final j = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
    final choices = j['choices'] as List? ?? const [];
    if (choices.isEmpty) return '(no answer returned)';
    var text = '${(choices.first as Map)['message']?['content'] ?? ''}';
    // Reasoning models (Qwen3, DeepSeek-R1...) may include their thinking.
    text = text.replaceAll(RegExp(r'<think>[\s\S]*?</think>'), '').trim();
    return text.isEmpty ? '(no answer returned)' : text;
  }
}
