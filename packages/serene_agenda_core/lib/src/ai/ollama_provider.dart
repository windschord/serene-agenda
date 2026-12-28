import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../models/ai_models.dart';
import 'llm_provider.dart';

/// Local Ollama LLM provider (default `http://127.0.0.1:11434`).
class OllamaProvider implements LlmProvider {
  final String baseUrl;
  final String model;
  final http.Client _client;

  OllamaProvider({
    this.baseUrl = 'http://127.0.0.1:11434',
    this.model = 'llama3.2',
    http.Client? client,
  }) : _client = client ?? http.Client();

  @override
  AiProviderType get type => AiProviderType.ollama;

  Future<List<String>> listModels() async {
    final normalized = baseUrl.replaceAll(RegExp(r'/+$'), '');
    final uri = Uri.parse('$normalized/api/tags');
    final resp = await _client.get(uri);
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      return const [];
    }
    final json = jsonDecode(resp.body) as Map<String, dynamic>;
    final models = json['models'] as List<dynamic>? ?? const [];
    return models
        .whereType<Map<String, dynamic>>()
        .map((m) => m['name'] as String? ?? '')
        .where((n) => n.isNotEmpty)
        .toList();
  }

  @override
  Future<String> completeJson({
    required String systemPrompt,
    required String userPrompt,
  }) async {
    final normalized = baseUrl.replaceAll(RegExp(r'/+$'), '');
    final uri = Uri.parse('$normalized/api/chat');
    final resp = await _client.post(
      uri,
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'model': model,
        'stream': false,
        'format': 'json',
        'messages': [
          {'role': 'system', 'content': systemPrompt},
          {'role': 'user', 'content': userPrompt},
        ],
      }),
    );
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw HttpException('Ollama request failed (${resp.statusCode})', uri: uri);
    }
    final json = jsonDecode(resp.body) as Map<String, dynamic>;
    final msg = json['message'] as Map<String, dynamic>?;
    return extractJsonPayload(msg?['content'] as String? ?? '{}');
  }

  @override
  Future<bool> testConnection() async {
    try {
      final models = await listModels();
      return models.isNotEmpty;
    } catch (_) {
      return false;
    }
  }
}
