import '../models/ai_models.dart';
import 'llm_provider.dart';

// REQ-0019: オフライン既定と選択可能なLLMプロバイダー
/// Deterministic offline placeholder provider used when no external LLM is configured.
///
/// The actual rich offline Japanese/English heuristics execute inside [AiGtdService]
/// so users get useful Inbox triage, Project breakdown, Daily planning, and Weekly
/// review completely offline with zero network calls.
class OfflineHeuristicProvider implements LlmProvider {
  const OfflineHeuristicProvider();

  @override
  AiProviderType get type => AiProviderType.offlineHeuristic;

  @override
  Future<String> completeJson({
    required String systemPrompt,
    required String userPrompt,
  }) async =>
      '{"offline":true}';

  @override
  Future<bool> testConnection() async => true;
}
