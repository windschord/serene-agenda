import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../models/ai_models.dart';
import 'llm_provider.dart';

/// Anthropic Claude Messages API provider (BYOK).
class ClaudeProvider implements LlmProvider {
  final String apiKey;
  final String model;
  final String baseUrl;
  final http.Client _client;

  ClaudeProvider({
    required this.apiKey,
    this.model = 'claude-sonnet-4-20250514',
    this.baseUrl = 'https://api.anthropic.com',
    http.Client? client,
  }) : _client = client ?? http.Client();

  @override
  AiProviderType get type => AiProviderType.claude;

  @override
  Future<String> completeJson({
    required String systemPrompt,
    required String userPrompt,
  }) async {
    final uri = Uri.parse('$baseUrl/v1/messages');
    final resp = await _client.post(
      uri,
      headers: {
        'x-api-key': apiKey,
        'anthropic-version': '2023-06-01',
        'content-type': 'application/json',
      },
      body: jsonEncode({
        'model': model,
        'max_tokens': 2048,
        'system': systemPrompt,
        'messages': [
          {'role': 'user', 'content': userPrompt},
        ],
      }),
    );
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw HttpException('Claude API request failed (${resp.statusCode})', uri: uri);
    }
    final json = jsonDecode(resp.body) as Map<String, dynamic>;
    final content = json['content'] as List<dynamic>? ?? const [];
    final text = content
        .whereType<Map<String, dynamic>>()
        .where((b) => b['type'] == 'text')
        .map((b) => b['text'] as String? ?? '')
        .join('\n');
    return extractJsonPayload(text);
  }

  @override
  Future<bool> testConnection() async {
    if (apiKey.trim().isEmpty) return false;
    try {
      final out = await completeJson(
        systemPrompt: 'Respond strictly with JSON.',
        userPrompt: 'Return {"ok":true}',
      );
      return out.contains('ok');
    } catch (_) {
      return false;
    }
  }
}
