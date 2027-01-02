import 'package:serene_agenda_core/serene_agenda_core.dart';
import 'package:material_ui/material_ui.dart';

import '../state/serene_agenda_controller.dart';
import '../theme/serene_agenda_theme.dart';

// REQ-0018, REQ-0033: アプリ内蔵AI-Native GTDワークフローと視覚的フィードバック
/// Slide-over AI-Native GTD Assistant panel covering all 4 workflows:
/// 1. Inbox Auto-Triage & Brain-Dump Clarify
/// 2. Project Breakdown (Goal -> Headings + Tasks + Checklists)
/// 3. Daily Planner (Calendar free time vs Today workload)
/// 4. Weekly Review (Stale projects / overdue / backlog)
class AiAssistantDrawer extends StatefulWidget {
  final SereneAgendaController controller;

  const AiAssistantDrawer({super.key, required this.controller});

  @override
  State<AiAssistantDrawer> createState() => _AiAssistantDrawerState();
}

class _AiAssistantDrawerState extends State<AiAssistantDrawer> {
  final _dumpCtrl = TextEditingController();
  final _goalCtrl = TextEditingController();
  final _goalNotesCtrl = TextEditingController();
  String? _prefilledProjectId;
  String? _lastPrefilledTitle;
  String? _lastPrefilledNotes;

  @override
  void initState() {
    super.initState();
    _syncActiveProjectPrefill(widget.controller);
  }

  @override
  void didUpdateWidget(covariant AiAssistantDrawer oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncActiveProjectPrefill(widget.controller);
  }

  // REQ-0033: 閲覧中プロジェクト名を分解タブの入力欄へ初期補完する（手動編集・消去は尊重）
  void _syncActiveProjectPrefill(SereneAgendaController c) {
    final active = c.activeProject;
    if (active == null) {
      _prefilledProjectId = null;
      return;
    }
    if (_prefilledProjectId == active.id) return;
    final goalCanPrefill = _goalCtrl.text.trim().isEmpty || _goalCtrl.text == _lastPrefilledTitle;
    final notesCanPrefill =
        _goalNotesCtrl.text.trim().isEmpty || _goalNotesCtrl.text == _lastPrefilledNotes;
    if (goalCanPrefill) {
      _goalCtrl.text = active.title;
      _lastPrefilledTitle = active.title;
    }
    if (notesCanPrefill) {
      _goalNotesCtrl.text = active.notes;
      _lastPrefilledNotes = active.notes;
    }
    _prefilledProjectId = active.id;
  }

  @override
  void dispose() {
    _dumpCtrl.dispose();
    _goalCtrl.dispose();
    _goalNotesCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    _syncActiveProjectPrefill(c);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? SereneAgendaColors.darkSidebar : const Color(0xFFFAFBFD);
    final border = isDark ? SereneAgendaColors.darkBorder : SereneAgendaColors.lightBorder;

    return Container(
      width: 360,
      decoration: BoxDecoration(
        color: bg,
        border: Border(left: BorderSide(color: border)),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
            child: Row(
              children: [
                const Icon(Icons.auto_awesome, color: SereneAgendaColors.aiAccent, size: 19),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'AI GTD アシスタント',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close, size: 18),
                  onPressed: c.closeAiDrawer,
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'エンジン: ${c.aiProviderType.labelJa}',
                style: TextStyle(
                  fontSize: 11,
                  color: Theme.of(context).textTheme.bodySmall?.color,
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Wrap(
              spacing: 4,
              runSpacing: 4,
              children: [
                for (final pair in [
                  (0, 'Inbox整理'),
                  (1, 'PJ分解'),
                  (2, '今日の計画'),
                  (3, '週次レビュー'),
                ])
                  ChoiceChip(
                    label: Text(pair.$2, style: const TextStyle(fontSize: 12)),
                    selected: c.aiDrawerTabIndex == pair.$1,
                    onSelected: (_) => c.setAiDrawerTab(pair.$1),
                    visualDensity: VisualDensity.compact,
                  ),
              ],
            ),
          ),
          const Divider(height: 16),
          if (c.aiLoading) const LinearProgressIndicator(minHeight: 2),
          if (c.aiError != null)
            Container(
              margin: const EdgeInsets.all(12),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: SereneAgendaColors.deadlineRed.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                c.aiError!,
                style: const TextStyle(fontSize: 12, color: SereneAgendaColors.deadlineRed),
              ),
            ),
          if (c.aiFeedback != null && c.aiFeedback!.tabIndex == c.aiDrawerTabIndex)
            _buildFeedbackBanner(c.aiFeedback!),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
              children: [
                if (c.aiDrawerTabIndex == 0) _buildInboxTab(c),
                if (c.aiDrawerTabIndex == 1) _buildBreakdownTab(c),
                if (c.aiDrawerTabIndex == 2) _buildTodayPlanTab(c),
                if (c.aiDrawerTabIndex == 3) _buildWeeklyReviewTab(c),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFeedbackBanner(AiRunFeedback fb) {
    final (Color color, IconData icon) = switch (fb.severity) {
      AiFeedbackSeverity.success => (SereneAgendaColors.logbookGreen, Icons.check_circle_outline),
      AiFeedbackSeverity.warning => (SereneAgendaColors.upcomingRed, Icons.info_outline),
      AiFeedbackSeverity.error => (SereneAgendaColors.deadlineRed, Icons.error_outline),
      AiFeedbackSeverity.info => (SereneAgendaColors.inboxBlue, Icons.info_outline),
    };
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(fb.message, style: TextStyle(fontSize: 12, color: color, fontWeight: FontWeight.w600)),
                const SizedBox(height: 2),
                Text(
                  '実行 #${fb.runSequence} • ${fb.formattedTime}',
                  style: TextStyle(fontSize: 10.5, color: Theme.of(context).textTheme.bodySmall?.color),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInboxTab(SereneAgendaController c) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FilledButton.icon(
          onPressed: c.aiLoading ? null : c.runAiInboxTriage,
          icon: const Icon(Icons.inbox_outlined, size: 16),
          label: Text('Inbox を自動トリアージ (${c.inboxCount}件)'),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _dumpCtrl,
          minLines: 3,
          maxLines: 5,
          style: const TextStyle(fontSize: 13),
          decoration: const InputDecoration(
            labelText: 'ブレインダンプ（雑メモを分解）',
            hintText: '思いついたことを複数行で入力...',
            border: OutlineInputBorder(),
            isDense: true,
          ),
        ),
        const SizedBox(height: 8),
        OutlinedButton(
          onPressed: c.aiLoading
              ? null
              : () => c.runAiBrainDump(_dumpCtrl.text),
          child: const Text('メモを Next Action 化'),
        ),
        const SizedBox(height: 14),
        if (c.aiTriageProposals.isNotEmpty) ...[
          const Text('提案内容（チェックを外して除外可能）', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          for (final p in c.aiTriageProposals)
            Card(
              elevation: 0,
              margin: const EdgeInsets.only(bottom: 8),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
                side: BorderSide(color: Theme.of(context).dividerColor),
              ),
              child: CheckboxListTile(
                dense: true,
                value: p.selected,
                onChanged: (_) => c.toggleTriageProposal(p.id),
                title: Text(p.title, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                subtitle: Text(p.rationale, style: const TextStyle(fontSize: 11.5)),
              ),
            ),
          FilledButton(
            onPressed: c.applyTriageProposals,
            child: const Text('選択した提案を一括適用'),
          ),
        ],
      ],
    );
  }

  Widget _buildBreakdownTab(SereneAgendaController c) {
    final activeProjectId = c.nav.kind == SereneAgendaNavKind.project ? c.nav.entityId : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _goalCtrl,
          style: const TextStyle(fontSize: 13),
          decoration: const InputDecoration(
            labelText: '達成したいゴール・プロジェクト名',
            hintText: '例: 四半期レビュー資料を完成させる',
            border: OutlineInputBorder(),
            isDense: true,
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _goalNotesCtrl,
          minLines: 2,
          maxLines: 4,
          style: const TextStyle(fontSize: 13),
          decoration: const InputDecoration(
            labelText: '背景・制約（任意）',
            border: OutlineInputBorder(),
            isDense: true,
          ),
        ),
        const SizedBox(height: 10),
        FilledButton.icon(
          onPressed: c.aiLoading
              ? null
              : () => c.runAiProjectBreakdown(
                    goalTitle: _goalCtrl.text,
                    goalNotes: _goalNotesCtrl.text,
                    existingProjectId: activeProjectId,
                  ),
          icon: const Icon(Icons.account_tree_outlined, size: 16),
          label: Text(activeProjectId != null ? '開いているPJへ分解追加' : '新規プロジェクト計画を生成'),
        ),
        const SizedBox(height: 14),
        for (final p in c.aiBreakdownProposals) ...[
          Card(
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
              side: BorderSide(color: Theme.of(context).dividerColor),
            ),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(p.title, style: const TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 4),
                  Text(p.rationale, style: TextStyle(fontSize: 11.5, color: Theme.of(context).textTheme.bodySmall?.color)),
                  const Divider(height: 16),
                  for (final h in ((p.payload['headings'] as List<dynamic>?) ?? const []).cast<Map<String, dynamic>>()) ...[
                    Text(
                      h['title'] as String? ?? '',
                      style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: SereneAgendaColors.inboxBlue),
                    ),
                    const SizedBox(height: 2),
                    for (final t in ((h['tasks'] as List<dynamic>?) ?? const []).cast<Map<String, dynamic>>())
                      Padding(
                        padding: const EdgeInsets.only(left: 10, bottom: 2),
                        child: Text('• ${t['title']}', style: const TextStyle(fontSize: 12)),
                      ),
                    const SizedBox(height: 6),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          FilledButton(
            onPressed: c.applyBreakdownProposals,
            child: const Text('この計画を適用'),
          ),
        ],
      ],
    );
  }

  Widget _buildTodayPlanTab(SereneAgendaController c) {
    final plan = c.aiTodayPlan;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FilledButton.icon(
          onPressed: c.aiLoading ? null : c.runAiTodayPlan,
          icon: const Icon(Icons.today, size: 16),
          label: const Text('カレンダー空き時間と負荷を分析'),
        ),
        const SizedBox(height: 14),
        if (plan != null) ...[
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: (plan.isOverloaded ? SereneAgendaColors.deadlineRed : SereneAgendaColors.logbookGreen)
                  .withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  plan.isOverloaded ? '負荷オーバー警告' : '計画バランス良好',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: plan.isOverloaded ? SereneAgendaColors.deadlineRed : SereneAgendaColors.logbookGreen,
                  ),
                ),
                const SizedBox(height: 6),
                Text(plan.narrativeSummary, style: const TextStyle(fontSize: 12.5)),
              ],
            ),
          ),
          const SizedBox(height: 10),
          for (final p in plan.proposals)
            Card(
              elevation: 0,
              margin: const EdgeInsets.only(bottom: 6),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
                side: BorderSide(color: Theme.of(context).dividerColor),
              ),
              child: ListTile(
                dense: true,
                leading: const Icon(Icons.event_repeat, size: 18, color: SereneAgendaColors.upcomingRed),
                title: Text(p.title, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                subtitle: Text(p.rationale, style: const TextStyle(fontSize: 11)),
              ),
            ),
          if (plan.proposals.isNotEmpty) ...[
            const SizedBox(height: 8),
            FilledButton(
              onPressed: c.applyTodayPlanProposals,
              child: const Text('延期提案を一括適用'),
            ),
          ],
        ],
      ],
    );
  }

  Widget _buildWeeklyReviewTab(SereneAgendaController c) {
    final review = c.aiWeeklyReview;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FilledButton.icon(
          onPressed: c.aiLoading ? null : c.runAiWeeklyReview,
          icon: const Icon(Icons.fact_check_outlined, size: 16),
          label: const Text('週次レビューを診断'),
        ),
        const SizedBox(height: 14),
        if (review != null) ...[
          Card(
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
              side: BorderSide(color: Theme.of(context).dividerColor),
            ),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text(review.narrativeSummary, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            ),
          ),
          const SizedBox(height: 8),
          for (final p in review.proposals)
            Card(
              elevation: 0,
              margin: const EdgeInsets.only(bottom: 6),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
                side: BorderSide(color: Theme.of(context).dividerColor),
              ),
              child: ListTile(
                dense: true,
                leading: Icon(
                  p.kind == AiProposalKind.flagStaleProject ? Icons.warning_amber : Icons.move_to_inbox,
                  size: 18,
                ),
                title: Text(p.title, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                subtitle: Text(p.rationale, style: const TextStyle(fontSize: 11)),
              ),
            ),
          if (review.proposals.isNotEmpty) ...[
            const SizedBox(height: 8),
            FilledButton(
              onPressed: c.applyWeeklyReviewProposals,
              child: const Text('レビュー提案を適用'),
            ),
          ],
        ],
      ],
    );
  }
}
