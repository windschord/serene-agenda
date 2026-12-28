import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../models/ai_models.dart';
import 'llm_provider.dart';

/// Google Gemini `generateContent` REST provider (BYOK).
class GeminiProvider implements LlmProvider {
  final String apiKey;
  final String model;
  final String baseUrl;
  final http.Client _client;

  GeminiProvider({
    required this.apiKey,
    this.model = 'gemini-2.5-flash',
    this.baseUrl = 'https://generativelanguage.googleapis.com/v1beta',
    http.Client? client,
  }) : _client = client ?? http.Client();

  @override
  AiProviderType get type => AiProviderType.gemini;

  @override
  Future<String> completeJson({
    required String systemPrompt,
    required String userPrompt,
  }) async {
    final normalizedBase = baseUrl.replaceAll(RegExp(r'/+$'), '');
    final uri = Uri.parse('$normalizedBase/models/$model:generateContent');
    final resp = await _client.post(
      uri,
      headers: {
        'x-goog-api-key': apiKey,
        'Content-Type': 'application/json',
      },
      body: jsonEncode({
        'system_instruction': {
          'parts': [
            {'text': systemPrompt},
          ],
        },
        'contents': [
          {
            'role': 'user',
            'parts': [
              {'text': userPrompt},
            ],
          },
        ],
        'generationConfig': {
          'responseMimeType': 'application/json',
        },
      }),
    );
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw HttpException('Gemini API request failed (${resp.statusCode})', uri: uri);
    }
    final json = jsonDecode(resp.body) as Map<String, dynamic>;
    final candidates = json['candidates'] as List<dynamic>? ?? const [];
    if (candidates.isEmpty) return '{}';
    final content = (candidates.first as Map<String, dynamic>)['content'] as Map<String, dynamic>?;
    final parts = content?['parts'] as List<dynamic>? ?? const [];
    final text = parts
        .whereType<Map<String, dynamic>>()
        .map((p) => p['text'] as String? ?? '')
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
