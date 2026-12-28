import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../models/ai_models.dart';
import 'llm_provider.dart';

/// OpenAI / OpenAI-compatible Chat Completions API provider (BYOK).
class OpenAiProvider implements LlmProvider {
  final String apiKey;
  final String model;
  final String baseUrl;
  final http.Client _client;

  OpenAiProvider({
    required this.apiKey,
    this.model = 'gpt-4o-mini',
    this.baseUrl = 'https://api.openai.com/v1',
    http.Client? client,
  }) : _client = client ?? http.Client();

  @override
  AiProviderType get type => AiProviderType.openai;

  @override
  Future<String> completeJson({
    required String systemPrompt,
    required String userPrompt,
  }) async {
    final normalizedBase = baseUrl.replaceAll(RegExp(r'/+$'), '');
    final uri = Uri.parse('$normalizedBase/chat/completions');
    final resp = await _client.post(
      uri,
      headers: {
        'Authorization': 'Bearer $apiKey',
        'Content-Type': 'application/json',
      },
      body: jsonEncode({
        'model': model,
        'response_format': {'type': 'json_object'},
        'messages': [
          {'role': 'system', 'content': systemPrompt},
          {'role': 'user', 'content': userPrompt},
        ],
      }),
    );
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw HttpException('OpenAI API request failed (${resp.statusCode})', uri: uri);
    }
    final json = jsonDecode(resp.body) as Map<String, dynamic>;
    final choices = (json['choices'] as List<dynamic>? ?? const []);
    if (choices.isEmpty) return '{}';
    final msg = (choices.first as Map<String, dynamic>)['message'] as Map<String, dynamic>;
    return extractJsonPayload(msg['content'] as String? ?? '{}');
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
