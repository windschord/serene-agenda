import 'local_date.dart';

enum AiProviderType {
  offlineHeuristic,
  claude,
  openai,
  gemini,
  ollama;

  static AiProviderType fromString(String value) {
    return AiProviderType.values.firstWhere(
      (p) => p.name == value,
      orElse: () => AiProviderType.offlineHeuristic,
    );
  }

  String get labelJa => switch (this) {
        AiProviderType.offlineHeuristic => 'オフライン・ローカル解析（APIキー不要）',
        AiProviderType.claude => 'Anthropic Claude (BYOK)',
        AiProviderType.openai => 'OpenAI / 互換API (BYOK)',
        AiProviderType.gemini => 'Google Gemini (BYOK)',
        AiProviderType.ollama => 'Ollama（ローカルLLM）',
      };
}

enum AiProposalKind {
  createTask,
  updateTask,
  moveTask,
  createProjectPlan,
  deferToTomorrow,
  moveToEvening,
  moveToSomeday,
  flagStaleProject,
}

/// Previewable, user-approvable action produced by the AI-Native GTD engine.
class AiProposal {
  final String id;
  final AiProposalKind kind;
  final String title;
  final String rationale;
  final String? targetTaskId;
  final String? targetProjectId;
  final Map<String, dynamic> payload;
  final bool selected;

  const AiProposal({
    required this.id,
    required this.kind,
    required this.title,
    required this.rationale,
    this.targetTaskId,
    this.targetProjectId,
    this.payload = const {},
    this.selected = true,
  });

  AiProposal copyWith({bool? selected}) => AiProposal(
        id: id,
        kind: kind,
        title: title,
        rationale: rationale,
        targetTaskId: targetTaskId,
        targetProjectId: targetProjectId,
        payload: payload,
        selected: selected ?? this.selected,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'kind': kind.name,
        'title': title,
        'rationale': rationale,
        if (targetTaskId != null) 'targetTaskId': targetTaskId,
        if (targetProjectId != null) 'targetProjectId': targetProjectId,
        'payload': payload,
      };
}

class TodayPlanSummary {
  final LocalDate date;
  final int busyMinutes;
  final int availableMinutes;
  final int plannedTaskMinutes;
  final bool isOverloaded;
  final String narrativeSummary;
  final List<AiProposal> proposals;

  const TodayPlanSummary({
    required this.date,
    required this.busyMinutes,
    required this.availableMinutes,
    required this.plannedTaskMinutes,
    required this.isOverloaded,
    required this.narrativeSummary,
    required this.proposals,
  });
}

class WeeklyReviewSummary {
  final LocalDate date;
  final int inboxCount;
  final int overdueCount;
  final int staleProjectCount;
  final int agingAnytimeCount;
  final String narrativeSummary;
  final List<AiProposal> proposals;

  const WeeklyReviewSummary({
    required this.date,
    required this.inboxCount,
    required this.overdueCount,
    required this.staleProjectCount,
    required this.agingAnytimeCount,
    required this.narrativeSummary,
    required this.proposals,
  });
}
