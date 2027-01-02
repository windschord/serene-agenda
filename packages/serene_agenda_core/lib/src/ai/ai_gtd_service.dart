import 'dart:convert';

import '../db/serene_agenda_repository.dart';
import '../models/ai_models.dart';
import '../models/local_date.dart';
import '../models/task.dart';
import '../nlp/natural_date_parser.dart';
import 'llm_provider.dart';
import 'offline_heuristic_provider.dart';

// REQ-0018: アプリ内蔵AI-Native GTDワークフロー
/// AI-Native GTD engine supporting Inbox Auto-Triage, Brain-Dump Clarify,
/// Project Breakdown, Daily Planner, and Weekly Review.
///
/// Works with Claude / OpenAI / Gemini / Ollama, and falls back smoothly to
/// deterministic Japanese/English local heuristics when offline.
class AiGtdService {
  final SereneAgendaRepository repo;
  final LlmProvider provider;

  const AiGtdService({
    required this.repo,
    this.provider = const OfflineHeuristicProvider(),
  });

  bool get _isOffline => provider.type == AiProviderType.offlineHeuristic;

  // ---------------------------------------------------------------------------
  // 1. Inbox Auto-Triage
  // ---------------------------------------------------------------------------

  Future<List<AiProposal>> triageInbox({LocalDate? today}) async {
    final currentDay = today ?? LocalDate.today();
    final inbox = repo.getInbox();
    if (inbox.isEmpty) return const [];

    if (!_isOffline) {
      try {
        final projects = repo.listProjects().map((p) => {'id': p.id, 'title': p.title}).toList();
        final areas = repo.listAreas().map((a) => {'id': a.id, 'title': a.title}).toList();
        final tags = repo.listTags().map((t) => {'id': t.id, 'name': t.name}).toList();
        final items = inbox
            .map((t) => {'id': t.id, 'title': t.title, 'notes': t.notes})
            .toList();

        final raw = await provider.completeJson(
          systemPrompt:
              'あなたはGTDアシスタントです。Inbox項目を解析し、具体的なNext Actionへの改善・プロジェクト/エリア割り当て・開始日(YYYY-MM-DD)・締切・チェックリストを提案してください。必ず {"proposals":[...]} のJSONのみ返してください。各proposalは {targetTaskId,title,rationale,projectId,areaId,bucket(today|thisEvening|scheduled|anytime|someday),startDate,deadline,estimatedMinutes,checklist:[],tags:[]} を持ちます。',
          userPrompt: jsonEncode({
            'today': currentDay.toIsoString(),
            'areas': areas,
            'projects': projects,
            'tags': tags,
            'inbox': items,
          }),
        );
        final parsed = jsonDecode(extractJsonPayload(raw)) as Map<String, dynamic>;
        final list = (parsed['proposals'] as List<dynamic>? ?? const []).cast<Map<String, dynamic>>();
        return list.map((m) {
          return AiProposal(
            id: repo.newId(),
            kind: AiProposalKind.updateTask,
            title: m['title'] as String? ?? 'タスクを整理',
            rationale: m['rationale'] as String? ?? 'AIによるInbox分類提案',
            targetTaskId: m['targetTaskId'] as String?,
            targetProjectId: m['projectId'] as String?,
            payload: m,
          );
        }).toList();
      } catch (_) {
        // Gracefully fall back to local heuristics on LLM failure.
      }
    }

    return _offlineTriageInbox(inbox, currentDay);
  }

  List<AiProposal> _offlineTriageInbox(List<Task> inbox, LocalDate today) {
    final projects = repo.listProjects();
    final areas = repo.listAreas();
    final proposals = <AiProposal>[];

    for (final task in inbox) {
      final parsed = NaturalDateParser.parse('${task.title} ${task.notes}', referenceDate: today);
      String? matchedProjectId;
      String? matchedAreaId;
      for (final p in projects) {
        if (task.title.contains(p.title) || task.notes.contains(p.title)) {
          matchedProjectId = p.id;
          break;
        }
      }
      if (matchedProjectId == null) {
        for (final a in areas) {
          if (task.title.contains(a.title) || task.notes.contains(a.title)) {
            matchedAreaId = a.id;
            break;
          }
        }
      }

      var bucket = 'anytime';
      String? startDate;
      String? reminderAtIso;
      if (parsed != null) {
        bucket = (parsed.bucket ?? ScheduleBucket.scheduled).name;
        startDate = parsed.date?.toIsoString();
        reminderAtIso = parsed.toReminderDateTime(today)?.toUtc().toIso8601String();
      } else if (task.title.contains('いつか') || task.title.contains('アイデア')) {
        bucket = 'someday';
      }

      final checklist = <String>[];
      if (task.title.contains('整理') && task.title.contains('作成')) {
        checklist.addAll(['構成・目的を書き出す', '必要な素材・数値を集める', '初稿を作成する']);
      } else if (task.title.contains('予約') || task.title.contains('電話')) {
        checklist.addAll(['希望日時を2〜3候補メモする', '連絡して確定日時をカレンダーに記録']);
      }

      final cleanTitle = parsed != null && parsed.remainingText.isNotEmpty
          ? parsed.remainingText
          : task.title;

      final reasons = <String>[];
      if (parsed != null) reasons.add('日時を検出: ${parsed.describeJa()}');
      if (matchedProjectId != null) reasons.add('関連プロジェクトに紐付け');
      if (matchedAreaId != null) reasons.add('関連エリアに紐付け');
      if (checklist.isNotEmpty) reasons.add('次の一歩としてチェックリストを提案');
      if (reasons.isEmpty) reasons.add('Anytimeへ整理してInboxをすっきり保ちます');

      proposals.add(
        AiProposal(
          id: repo.newId(),
          kind: AiProposalKind.updateTask,
          title: cleanTitle,
          rationale: reasons.join(' / '),
          targetTaskId: task.id,
          targetProjectId: matchedProjectId,
          payload: {
            'targetTaskId': task.id,
            'title': cleanTitle,
            if (matchedProjectId != null) 'projectId': matchedProjectId,
            if (matchedAreaId != null) 'areaId': matchedAreaId,
            'bucket': bucket,
            if (startDate != null) 'startDate': startDate,
            if (reminderAtIso != null) 'reminderAt': reminderAtIso,
            'estimatedMinutes': checklist.isNotEmpty ? 30 : 15,
            if (checklist.isNotEmpty) 'checklist': checklist,
          },
        ),
      );
    }

    return proposals;
  }

  // ---------------------------------------------------------------------------
  // 2. Brain-Dump Clarify (raw multiline memo -> structured Next Actions)
  // ---------------------------------------------------------------------------

  // REQ-0033: 未入力・短文の事前判定とローカル解析セルフチェック
  static List<String> extractBrainDumpSegments(String rawText) {
    final trimmed = rawText.trim();
    if (trimmed.isEmpty) return const [];
    return trimmed
        .split(RegExp(r'[\n。]+'))
        .map((l) => l.replaceFirst(RegExp(r'^[-*・•\d.)\s]+'), '').trim())
        .where((l) => l.length >= 2)
        .toList();
  }

  Future<List<AiProposal>> clarifyBrainDump(String rawText, {LocalDate? today}) async {
    final currentDay = today ?? LocalDate.today();
    final trimmed = rawText.trim();
    final segments = extractBrainDumpSegments(trimmed);
    if (trimmed.isEmpty || (_isOffline && segments.isEmpty) || trimmed.length < 2) {
      return const [];
    }

    if (!_isOffline) {
      try {
        final raw = await provider.completeJson(
          systemPrompt:
              'あなたはGTDのブレインダンプ整理アシスタントです。雑多なメモを実行可能なNext Actionに分解し、{"tasks":[{"title":"","notes":"","bucket":"inbox|today|thisEvening|scheduled|anytime|someday","startDate":"YYYY-MM-DD|null","estimatedMinutes":15,"checklist":[],"rationale":""}]} 形式のJSONのみ返してください。',
          userPrompt: jsonEncode({'today': currentDay.toIsoString(), 'text': trimmed}),
        );
        final parsed = jsonDecode(extractJsonPayload(raw)) as Map<String, dynamic>;
        final items = (parsed['tasks'] as List<dynamic>? ?? const []).cast<Map<String, dynamic>>();
        return items.map((m) {
          return AiProposal(
            id: repo.newId(),
            kind: AiProposalKind.createTask,
            title: m['title'] as String? ?? '新規タスク',
            rationale: m['rationale'] as String? ?? 'ブレインダンプから抽出',
            payload: m,
          );
        }).toList();
      } catch (_) {
        // Fallback offline
      }
    }

    return segments.map((line) {
      final parsed = NaturalDateParser.parse(line, referenceDate: currentDay);
      final title = (parsed != null && parsed.remainingText.length >= 2)
          ? parsed.remainingText
          : line;
      return AiProposal(
        id: repo.newId(),
        kind: AiProposalKind.createTask,
        title: title,
        rationale: parsed != null ? '日時検出: ${parsed.describeJa()}' : 'Inboxからすぐ実行できるタスクとして追加',
        payload: {
          'title': title,
          'bucket': (parsed?.bucket ?? ScheduleBucket.inbox).name,
          if (parsed?.date != null) 'startDate': parsed!.date!.toIsoString(),
          if (parsed?.toReminderDateTime(currentDay) != null)
            'reminderAt': parsed!.toReminderDateTime(currentDay)!.toUtc().toIso8601String(),
          'estimatedMinutes': 15,
        },
      );
    }).toList();
  }

  // REQ-0033: DB を変更せずにローカル解析エンジンの疎通を確認する
  Future<int> runLocalSelfCheck({LocalDate? today}) async {
    final currentDay = today ?? LocalDate.today();
    final localService = AiGtdService(
      repo: repo,
      provider: const OfflineHeuristicProvider(),
    );
    final proposals = await localService.clarifyBrainDump(
      '明日 9時 見積書を送る\n週次レビュー資料を整理する',
      today: currentDay,
    );
    if (proposals.length < 2) {
      throw StateError('Local heuristic self-check failed to extract sample actions.');
    }
    return proposals.length;
  }

  // ---------------------------------------------------------------------------
  // 3. AI Project Breakdown (Goal -> Headings + Tasks + Checklists)
  // ---------------------------------------------------------------------------

  Future<List<AiProposal>> breakdownProject({
    required String goalTitle,
    String goalNotes = '',
    String? existingProjectId,
    LocalDate? today,
  }) async {
    final cleanGoal = goalTitle.trim();
    if (cleanGoal.isEmpty) return const [];
    final currentDay = today ?? LocalDate.today();
    if (!_isOffline) {
      try {
        final raw = await provider.completeJson(
          systemPrompt:
              'あなたはGTDプロジェクト設計の専門家です。ゴールを達成可能な見出し(headings)とタスク(tasks)、チェックリストに分解し、{"projectTitle":"","notes":"","headings":[{"title":"","tasks":[{"title":"","estimatedMinutes":30,"checklist":[]}]}]} のJSONのみ返してください。',
          userPrompt: jsonEncode({
            'today': currentDay.toIsoString(),
            'goalTitle': cleanGoal,
            'goalNotes': goalNotes,
          }),
        );
        final parsed = jsonDecode(extractJsonPayload(raw)) as Map<String, dynamic>;
        return [
          AiProposal(
            id: repo.newId(),
            kind: AiProposalKind.createProjectPlan,
            title: parsed['projectTitle'] as String? ?? cleanGoal,
            rationale: 'AIがゴールを見出し・タスク・チェックリストへ自動分解しました',
            targetProjectId: existingProjectId,
            payload: {
              ...parsed,
              if (existingProjectId != null) 'existingProjectId': existingProjectId,
            },
          ),
        ];
      } catch (_) {
        // Fallback offline
      }
    }

    final plan = {
      'projectTitle': cleanGoal,
      if (existingProjectId != null) 'existingProjectId': existingProjectId,
      'notes': goalNotes.isNotEmpty ? goalNotes : '$cleanGoal を達成するための実行計画。',
      'headings': [
        {
          'title': '1. ゴール定義・リサーチ',
          'tasks': [
            {
              'title': '完了条件（成功基準）を1〜3行で書き出す',
              'estimatedMinutes': 15,
              'checklist': ['目的と制約を明記', '期限を設定'],
            },
            {
              'title': '必要な情報・参考資料を収集する',
              'estimatedMinutes': 30,
              'checklist': ['既存メモ確認', '不明点リストアップ'],
            },
          ],
        },
        {
          'title': '2. 実行・作成',
          'tasks': [
            {
              'title': '最初のプロトタイプ・下書きを作成する',
              'estimatedMinutes': 45,
              'checklist': ['最小構成から着手', '途中経過をメモ'],
            },
            {
              'title': '中間レビューで方向性を修正する',
              'estimatedMinutes': 20,
              'checklist': [],
            },
          ],
        },
        {
          'title': '3. 仕上げ・振り返り',
          'tasks': [
            {
              'title': '最終チェックと完了処理を行う',
              'estimatedMinutes': 25,
              'checklist': ['抜け漏れ確認', 'ログブックへ記録'],
            },
          ],
        },
      ],
    };

    return [
      AiProposal(
        id: repo.newId(),
        kind: AiProposalKind.createProjectPlan,
        title: goalTitle,
        rationale: 'ローカルテンプレートで3フェーズ（調査・実行・仕上げ）に分解しました',
        targetProjectId: existingProjectId,
        payload: plan,
      ),
    ];
  }

  // ---------------------------------------------------------------------------
  // 4. AI Daily Planner (Calendar Free-Time vs Today Workload)
  // ---------------------------------------------------------------------------

  Future<TodayPlanSummary> planToday(
    LocalDate today, {
    int workdayStartHour = 9,
    int workdayEndHour = 19,
  }) async {
    final buckets = repo.getToday(today);
    final totalWorkMinutes = (workdayEndHour - workdayStartHour).clamp(1, 24) * 60;

    final dayStart = today.toDateTime(workdayStartHour, 0);
    final dayEnd = today.toDateTime(workdayEndHour, 0);
    var busyMinutes = 0;
    for (final ev in buckets.events) {
      if (ev.allDay) continue;
      final s = ev.startAt.toLocal().isBefore(dayStart) ? dayStart : ev.startAt.toLocal();
      final e = ev.endAt.toLocal().isAfter(dayEnd) ? dayEnd : ev.endAt.toLocal();
      if (e.isAfter(s)) {
        busyMinutes += e.difference(s).inMinutes;
      }
    }
    final availableMinutes = (totalWorkMinutes - busyMinutes).clamp(0, totalWorkMinutes);

    final allOpen = [...buckets.daytime, ...buckets.evening].where((t) => t.isOpen).toList();
    var plannedMinutes = 0;
    for (final t in allOpen) {
      plannedMinutes += t.estimatedMinutes ?? 25;
    }

    final isOverloaded = plannedMinutes > availableMinutes;
    final proposals = <AiProposal>[];

    if (isOverloaded) {
      var remaining = availableMinutes;
      for (final t in buckets.daytime.where((t) => t.isOpen)) {
        final est = t.estimatedMinutes ?? 25;
        final isUrgent = t.deadline != null && t.deadline!.isOnOrBefore(today);
        if (isUrgent || remaining >= est) {
          remaining = (remaining - est).clamp(0, totalWorkMinutes);
        } else {
          proposals.add(
            AiProposal(
              id: repo.newId(),
              kind: AiProposalKind.deferToTomorrow,
              title: '明日へ延期: ${t.title}',
              rationale: '今日の空き時間（$availableMinutes分）に対して見積合計（$plannedMinutes分）が超過しているため',
              targetTaskId: t.id,
              payload: {
                'targetTaskId': t.id,
                'startDate': today.addDays(1).toIsoString(),
              },
            ),
          );
        }
      }
    }

    final narrative = isOverloaded
        ? '本日の予定は$busyMinutes分、空き時間は約$availableMinutes分です。タスク見積合計は$plannedMinutes分で${plannedMinutes - availableMinutes}分超過しています。締切のないタスクを明日へ繰り越すことをおすすめします。'
        : '本日の予定は$busyMinutes分、空き時間は約$availableMinutes分です。タスク見積合計は$plannedMinutes分で余裕があります（残り約${availableMinutes - plannedMinutes}分）。';

    return TodayPlanSummary(
      date: today,
      busyMinutes: busyMinutes,
      availableMinutes: availableMinutes,
      plannedTaskMinutes: plannedMinutes,
      isOverloaded: isOverloaded,
      narrativeSummary: narrative,
      proposals: proposals,
    );
  }

  // ---------------------------------------------------------------------------
  // 5. AI Weekly Review
  // ---------------------------------------------------------------------------

  Future<WeeklyReviewSummary> runWeeklyReview(LocalDate today) async {
    final inbox = repo.getInbox();
    final allTasks = repo.listAllTasks().where((t) => t.isOpen && !t.isTrashed && !t.isRepeatingTemplate).toList();
    final overdue = allTasks.where((t) => t.isDeadlineOverdue(today) || (t.startDate != null && t.startDate!.isBefore(today) && t.scheduleBucket != ScheduleBucket.someday)).toList();
    final agingThreshold = DateTime.now().toUtc().subtract(const Duration(days: 14));
    final agingAnytime = repo.getAnytime(today).where((t) => t.updatedAt.isBefore(agingThreshold)).toList();

    final projects = repo.listProjects(includeHibernating: false);
    final staleProjects = projects.where((p) {
      final detail = repo.getProjectDetail(p.id, today: today);
      final openCount = detail == null
          ? 0
          : detail.unheadedTasks.length +
              detail.headingGroups.fold<int>(0, (sum, g) => sum + g.tasks.length);
      return openCount == 0 || p.updatedAt.isBefore(agingThreshold);
    }).toList();

    final proposals = <AiProposal>[];
    for (final t in overdue.take(8)) {
      proposals.add(
        AiProposal(
          id: repo.newId(),
          kind: AiProposalKind.deferToTomorrow,
          title: '期限見直し: ${t.title}',
          rationale: '開始日・締切が過ぎています。今日に再配置するか見直しましょう。',
          targetTaskId: t.id,
          payload: {
            'targetTaskId': t.id,
            'startDate': today.toIsoString(),
          },
        ),
      );
    }
    for (final p in staleProjects.take(5)) {
      proposals.add(
        AiProposal(
          id: repo.newId(),
          kind: AiProposalKind.flagStaleProject,
          title: '停滞プロジェクト: ${p.title}',
          rationale: p.progress.total == 0
              ? 'Next Action が0件です。次の一歩を追加しましょう。'
              : '14日以上更新されていません。継続か「いつか」への退避を検討しましょう。',
          targetProjectId: p.id,
          payload: {'projectId': p.id},
        ),
      );
    }
    for (final t in agingAnytime.take(5)) {
      proposals.add(
        AiProposal(
          id: repo.newId(),
          kind: AiProposalKind.moveToSomeday,
          title: 'いつかへ移動候補: ${t.title}',
          rationale: '14日以上 Anytime に滞留しています。',
          targetTaskId: t.id,
          payload: {'targetTaskId': t.id},
        ),
      );
    }

    final narrative =
        'Inbox ${inbox.length}件 / 期限切れ ${overdue.length}件 / 停滞プロジェクト ${staleProjects.length}件 / 滞留Anytime ${agingAnytime.length}件。';

    return WeeklyReviewSummary(
      date: today,
      inboxCount: inbox.length,
      overdueCount: overdue.length,
      staleProjectCount: staleProjects.length,
      agingAnytimeCount: agingAnytime.length,
      narrativeSummary: narrative,
      proposals: proposals,
    );
  }

  // ---------------------------------------------------------------------------
  // Apply selected proposals
  // ---------------------------------------------------------------------------

  int applyProposals(List<AiProposal> proposals) {
    var applied = 0;
    for (final proposal in proposals) {
      if (!proposal.selected) continue;
      final payload = proposal.payload;
      switch (proposal.kind) {
        case AiProposalKind.updateTask:
        case AiProposalKind.moveTask:
          final id = proposal.targetTaskId ?? payload['targetTaskId'] as String?;
          if (id == null || repo.getTask(id) == null) break;
          final bucketStr = payload['bucket'] as String?;
          final startDate = LocalDate.tryParse(payload['startDate'] as String?);
          final deadline = LocalDate.tryParse(payload['deadline'] as String?);
          final reminderRaw = payload['reminderAt'] as String?;
          repo.updateTask(
            id,
            title: payload['title'] as String?,
            notes: payload['notes'] as String?,
            projectId: payload['projectId'] as String?,
            areaId: payload['areaId'] as String?,
            scheduleBucket: bucketStr != null ? ScheduleBucket.fromString(bucketStr) : null,
            startDate: startDate,
            deadline: deadline,
            reminderAt: reminderRaw != null ? DateTime.tryParse(reminderRaw) : null,
            estimatedMinutes: (payload['estimatedMinutes'] as num?)?.toInt(),
          );
          final checklist = (payload['checklist'] as List<dynamic>? ?? const []).cast<String>();
          for (final item in checklist) {
            repo.addChecklistItem(id, item);
          }
          final tagNames = (payload['tags'] as List<dynamic>? ?? const []).cast<String>();
          if (tagNames.isNotEmpty) {
            final tagIds = tagNames.map((n) => repo.getOrCreateTag(n).id).toList();
            repo.setTaskTags(id, tagIds);
          }
          applied++;
          break;

        case AiProposalKind.createTask:
          final title = (payload['title'] as String?) ?? proposal.title;
          final bucketStr = payload['bucket'] as String?;
          final startDate = LocalDate.tryParse(payload['startDate'] as String?);
          final reminderRaw = payload['reminderAt'] as String?;
          final checklist = (payload['checklist'] as List<dynamic>? ?? const []).cast<String>();
          repo.createTask(
            title: title,
            notes: payload['notes'] as String? ?? '',
            scheduleBucket: bucketStr != null ? ScheduleBucket.fromString(bucketStr) : null,
            startDate: startDate,
            reminderAt: reminderRaw != null ? DateTime.tryParse(reminderRaw) : null,
            estimatedMinutes: (payload['estimatedMinutes'] as num?)?.toInt(),
            checklistTitles: checklist,
          );
          applied++;
          break;

        case AiProposalKind.createProjectPlan:
          final existingId = payload['existingProjectId'] as String? ?? proposal.targetProjectId;
          final project = (existingId != null && repo.getProject(existingId) != null)
              ? repo.getProject(existingId)!
              : repo.createProject(
                  title: payload['projectTitle'] as String? ?? proposal.title,
                  notes: payload['notes'] as String? ?? '',
                );
          final headings = (payload['headings'] as List<dynamic>? ?? const []).cast<Map<String, dynamic>>();
          for (final h in headings) {
            final createdHeading = repo.createHeading(
              projectId: project.id,
              title: h['title'] as String? ?? 'セクション',
            );
            final tasks = (h['tasks'] as List<dynamic>? ?? const []).cast<Map<String, dynamic>>();
            for (final t in tasks) {
              repo.createTask(
                title: t['title'] as String? ?? 'タスク',
                projectId: project.id,
                headingId: createdHeading.id,
                scheduleBucket: ScheduleBucket.anytime,
                estimatedMinutes: (t['estimatedMinutes'] as num?)?.toInt(),
                checklistTitles: (t['checklist'] as List<dynamic>? ?? const []).cast<String>(),
              );
            }
          }
          applied++;
          break;

        case AiProposalKind.deferToTomorrow:
          final id = proposal.targetTaskId ?? payload['targetTaskId'] as String?;
          final date = LocalDate.tryParse(payload['startDate'] as String?);
          if (id != null && date != null && repo.getTask(id) != null) {
            final bucket = date.isOnOrBefore(LocalDate.today())
                ? ScheduleBucket.today
                : ScheduleBucket.scheduled;
            repo.updateTask(id, startDate: date, scheduleBucket: bucket);
            applied++;
          }
          break;

        case AiProposalKind.moveToEvening:
          final id = proposal.targetTaskId ?? payload['targetTaskId'] as String?;
          if (id != null && repo.getTask(id) != null) {
            repo.updateTask(
              id,
              scheduleBucket: ScheduleBucket.thisEvening,
              startDate: LocalDate.today(),
            );
            applied++;
          }
          break;

        case AiProposalKind.moveToSomeday:
          final id = proposal.targetTaskId ?? payload['targetTaskId'] as String?;
          if (id != null && repo.getTask(id) != null) {
            repo.updateTask(id, scheduleBucket: ScheduleBucket.someday, clearStartDate: true);
            applied++;
          }
          break;

        case AiProposalKind.flagStaleProject:
          final projectId = proposal.targetProjectId ?? payload['projectId'] as String?;
          if (projectId != null && repo.getProject(projectId) != null) {
            repo.createTask(
              title: '次のアクションを1つ決める',
              projectId: projectId,
              scheduleBucket: ScheduleBucket.today,
              startDate: LocalDate.today(),
            );
            applied++;
          }
          break;
      }
    }
    return applied;
  }
}
