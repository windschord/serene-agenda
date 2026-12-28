import '../models/ai_models.dart';

/// Unified interface across Cloud BYOK (Claude/OpenAI/Gemini), local Ollama,
/// and deterministic offline heuristics.
abstract interface class LlmProvider {
  AiProviderType get type;

  /// Requests a strict JSON object string matching the prompt contract.
  Future<String> completeJson({
    required String systemPrompt,
    required String userPrompt,
  });

  /// Verifies connectivity / credentials without logging secrets.
  Future<bool> testConnection();
}

/// Extracts a JSON object or array substring from raw LLM output
/// (handling optional ```json fences).
String extractJsonPayload(String raw) {
  final trimmed = raw.trim();
  final fenceMatch = RegExp(r'```(?:json)?\s*([\s\S]*?)```', caseSensitive: false).firstMatch(trimmed);
  if (fenceMatch != null) {
    return fenceMatch.group(1)!.trim();
  }
  final firstBrace = trimmed.indexOf('{');
  final lastBrace = trimmed.lastIndexOf('}');
  if (firstBrace >= 0 && lastBrace > firstBrace) {
    return trimmed.substring(firstBrace, lastBrace + 1);
  }
  final firstBracket = trimmed.indexOf('[');
  final lastBracket = trimmed.lastIndexOf(']');
  if (firstBracket >= 0 && lastBracket > firstBracket) {
    return trimmed.substring(firstBracket, lastBracket + 1);
  }
  return trimmed;
}
