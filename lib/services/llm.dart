import 'dart:convert';

import 'package:http/http.dart' as http;

import 'claude_service.dart' show ClaudeException, ClaudeService;

/// One tool the model may call: a name, what it does, and a JSON schema for
/// its arguments.
class ToolSpec {
  final String name;
  final String description;
  final Map<String, dynamic> schema;
  const ToolSpec(this.name, this.description, this.schema);
}

/// A tool call the model asked for.
class ToolCall {
  final String id;
  final String name;
  final Map<String, dynamic> args;
  const ToolCall(this.id, this.name, this.args);
}

/// One message in a tool-using conversation, independent of the provider.
/// role: 'user', 'assistant' (text and/or [calls]) or 'tool' (a result for
/// [callId]).
class LlmMsg {
  final String role;
  final String text;
  final List<ToolCall> calls;
  final String? callId;
  const LlmMsg(this.role, this.text, {this.calls = const [], this.callId});
}

/// What the model said in one step: text, tool calls, or both.
class LlmReply {
  final String text;
  final List<ToolCall> calls;
  const LlmReply(this.text, this.calls);
}

/// Where the model runs.
class LlmConfig {
  final bool claude; // Anthropic API; otherwise OpenAI-compatible (Groq, Ollama…)
  final String baseUrl;
  final String model;
  final String apiKey;
  const LlmConfig(
      {required this.claude,
      required this.baseUrl,
      required this.model,
      required this.apiKey});
}

Map<String, dynamic> _args(dynamic raw) {
  if (raw is Map) return Map<String, dynamic>.from(raw);
  if (raw is String && raw.trim().isNotEmpty) {
    try {
      final j = jsonDecode(raw);
      if (j is Map) return Map<String, dynamic>.from(j);
    } catch (_) {}
  }
  return {};
}

/// Anthropic Messages API body for [msgs]. Tool results go in a user turn;
/// consecutive results are merged into one turn, as the API requires.
Map<String, dynamic> claudeBody(LlmConfig c, String system, List<LlmMsg> msgs,
    List<ToolSpec> tools, int maxTokens) {
  final out = <Map<String, dynamic>>[];
  for (final m in msgs) {
    if (m.role == 'tool') {
      final block = {
        'type': 'tool_result',
        'tool_use_id': m.callId,
        'content': m.text,
      };
      if (out.isNotEmpty &&
          out.last['role'] == 'user' &&
          out.last['content'] is List &&
          (out.last['content'] as List).every((b) => b['type'] == 'tool_result')) {
        (out.last['content'] as List).add(block);
      } else {
        out.add({
          'role': 'user',
          'content': [block]
        });
      }
    } else if (m.role == 'assistant' && m.calls.isNotEmpty) {
      out.add({
        'role': 'assistant',
        'content': [
          if (m.text.trim().isNotEmpty) {'type': 'text', 'text': m.text},
          for (final t in m.calls)
            {'type': 'tool_use', 'id': t.id, 'name': t.name, 'input': t.args},
        ],
      });
    } else {
      out.add({'role': m.role, 'content': m.text});
    }
  }
  return {
    'model': c.model.trim().isEmpty ? ClaudeService.defaultModel : c.model.trim(),
    'max_tokens': maxTokens,
    'system': system,
    'messages': out,
    if (tools.isNotEmpty)
      'tools': [
        for (final t in tools)
          {'name': t.name, 'description': t.description, 'input_schema': t.schema}
      ],
  };
}

/// OpenAI-compatible chat/completions body (Groq, Ollama, vLLM, LM Studio).
Map<String, dynamic> openAiBody(LlmConfig c, String system, List<LlmMsg> msgs,
    List<ToolSpec> tools, int maxTokens) {
  final body = <String, dynamic>{
    'model': c.model.trim(),
    'max_tokens': maxTokens,
    'stream': false,
    'messages': [
      {'role': 'system', 'content': system},
      for (final m in msgs)
        if (m.role == 'tool')
          {'role': 'tool', 'tool_call_id': m.callId, 'content': m.text}
        else if (m.role == 'assistant' && m.calls.isNotEmpty)
          {
            'role': 'assistant',
            'content': m.text,
            'tool_calls': [
              for (final t in m.calls)
                {
                  'id': t.id,
                  'type': 'function',
                  'function': {'name': t.name, 'arguments': jsonEncode(t.args)},
                }
            ],
          }
        else
          {'role': m.role, 'content': m.text},
    ],
    if (tools.isNotEmpty)
      'tools': [
        for (final t in tools)
          {
            'type': 'function',
            'function': {
              'name': t.name,
              'description': t.description,
              'parameters': t.schema,
            },
          }
      ],
  };
  // GPT-OSS models "think" before answering; keep that short so the answer
  // fits and the free daily allowance lasts longer.
  if (c.model.contains('gpt-oss')) body['reasoning_effort'] = 'low';
  return body;
}

LlmReply parseClaude(Map<String, dynamic> j) {
  final content = j['content'] as List? ?? const [];
  final text = content
      .whereType<Map>()
      .where((b) => b['type'] == 'text')
      .map((b) => '${b['text']}')
      .join('\n')
      .trim();
  final calls = [
    for (final b in content.whereType<Map>())
      if (b['type'] == 'tool_use')
        ToolCall('${b['id']}', '${b['name']}', _args(b['input'])),
  ];
  return LlmReply(text, calls);
}

LlmReply parseOpenAi(Map<String, dynamic> j) {
  final choices = j['choices'] as List? ?? const [];
  if (choices.isEmpty) return const LlmReply('', []);
  final msg = (choices.first as Map)['message'] as Map? ?? const {};
  var text = '${msg['content'] ?? ''}';
  // Reasoning models (Qwen3, DeepSeek-R1…) may include their thinking.
  text = text.replaceAll(RegExp(r'<think>[\s\S]*?</think>'), '').trim();
  final raw = msg['tool_calls'] as List? ?? const [];
  var n = 0;
  final calls = [
    for (final t in raw.whereType<Map>())
      ToolCall(
        '${t['id'] ?? 'call_${n++}'}',
        '${(t['function'] as Map?)?['name'] ?? ''}',
        _args((t['function'] as Map?)?['arguments']),
      ),
  ];
  return LlmReply(text, calls);
}

/// HTTPS, or plain HTTP only to a server on this same device.
bool isSecureEndpoint(Uri u) =>
    u.scheme == 'https' ||
    (u.scheme == 'http' &&
        (u.host == 'localhost' || u.host == '127.0.0.1' || u.host == '::1'));

Uri _openAiEndpoint(String baseUrl) {
  var b = baseUrl.trim();
  while (b.endsWith('/')) {
    b = b.substring(0, b.length - 1);
  }
  if (!b.endsWith('/v1')) b = '$b/v1';
  return Uri.parse('$b/chat/completions');
}

/// Sends one step of a conversation to the configured model.
class Llm {
  /// Servers whose model refused tools: retried without them.
  static final Set<String> _noTools = {};

  static Future<LlmReply> step(LlmConfig c, String system, List<LlmMsg> msgs,
      {List<ToolSpec> tools = const [], int maxTokens = 2000}) async {
    if (c.claude) {
      if (c.apiKey.trim().isEmpty) {
        throw ClaudeException(
            'Add your Anthropic API key in Settings → AI advisor, or switch to Groq (free).');
      }
      final r = await _post(
          Uri.parse('https://api.anthropic.com/v1/messages'),
          {
            'content-type': 'application/json',
            'x-api-key': c.apiKey.trim(),
            'anthropic-version': '2023-06-01',
          },
          claudeBody(c, system, msgs, tools, maxTokens),
          const Duration(seconds: 120));
      return parseClaude(_decode(r, claude: true));
    }
    if (c.baseUrl.trim().isEmpty || c.model.trim().isEmpty) {
      throw ClaudeException(
          'Add your server address and model name in Settings → AI advisor.');
    }
    final url = _openAiEndpoint(c.baseUrl);
    if (!isSecureEndpoint(url)) {
      throw ClaudeException(
          'For your security the AI server must use https:// (plain http:// is only allowed for a server on this device).');
    }
    final key = '$url ${c.model}';
    final useTools = tools.isNotEmpty && !_noTools.contains(key);
    final headers = {
      'content-type': 'application/json',
      if (c.apiKey.trim().isNotEmpty) 'authorization': 'Bearer ${c.apiKey.trim()}',
      // OpenRouter shows the app's name on the user's activity page.
      if (url.host == 'openrouter.ai') ...{
        'x-title': 'PaisaPilot',
        'http-referer': 'https://github.com/Tusharbhai07/paisapilot',
      },
    };
    var r = await _post(url, headers,
        openAiBody(c, system, msgs, useTools ? tools : const [], maxTokens),
        const Duration(seconds: 240));
    if (useTools &&
        r.statusCode == 400 &&
        utf8.decode(r.bodyBytes).toLowerCase().contains('tool')) {
      // This model can't call tools: answer from the snapshot alone.
      _noTools.add(key);
      final plain = [
        for (final m in msgs)
          if (m.role != 'tool' && m.calls.isEmpty) m
      ];
      r = await _post(url, headers, openAiBody(c, system, plain, const [], maxTokens),
          const Duration(seconds: 240));
    }
    return parseOpenAi(_decode(r, claude: false));
  }

  static Future<http.Response> _post(Uri url, Map<String, String> headers,
      Map<String, dynamic> body, Duration timeout) async {
    try {
      return await http
          .post(url, headers: headers, body: jsonEncode(body))
          .timeout(timeout);
    } catch (e) {
      final s = '$e';
      if (s.contains('Cleartext')) {
        throw ClaudeException(
            'Android blocks plain http://. Use the https:// address from "tailscale serve" (see README).');
      }
      throw ClaudeException(
          'Could not reach the AI service. Check your internet connection. ($s)');
    }
  }

  static Map<String, dynamic> _decode(http.Response r, {required bool claude}) {
    final raw = utf8.decode(r.bodyBytes);
    if (r.statusCode == 200) {
      return Map<String, dynamic>.from(jsonDecode(raw) as Map);
    }
    if (r.statusCode == 429) {
      throw ClaudeException(
          'Free limit reached for now. Wait a minute and ask again (daily limits reset every 24 hours).',
          status: 429);
    }
    if (r.statusCode == 413) {
      throw ClaudeException(
          'That conversation is too long for the free plan. Start a new chat and ask again.',
          status: 413);
    }
    if (r.statusCode == 401 || r.statusCode == 403) {
      throw ClaudeException(
          claude
              ? 'The Anthropic API key was rejected. Check it in Settings → AI advisor.'
              : 'The AI service did not accept your sign-in or key. Sign in again in Settings → AI advisor.',
          status: r.statusCode);
    }
    if (r.statusCode == 402) {
      throw ClaudeException(
          'Your OpenRouter account has no credit for this model. Pick a free model in Settings → AI advisor, or add credit at openrouter.ai.',
          status: 402);
    }
    var msg = raw;
    try {
      final j = jsonDecode(raw);
      if (j is Map && j['error'] is Map) msg = '${j['error']['message']}';
    } catch (_) {}
    throw ClaudeException('AI service error ${r.statusCode}: $msg',
        status: r.statusCode);
  }
}
