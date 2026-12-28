import 'package:serene_agenda_core/serene_agenda_core.dart';
import 'package:material_ui/material_ui.dart';

import '../state/serene_agenda_controller.dart';
import '../theme/serene_agenda_theme.dart';
import '../widgets/markdown_note_editor.dart';
import '../widgets/progress_pie.dart';
import '../widgets/repeat_rule_dialog.dart';
import '../widgets/task_card.dart';

/// Things 3-style Project view with ProgressPie, editable Markdown notes,
/// Headings, drag-and-drop task ordering, Later items, and AI Breakdown.
class ProjectDetailView extends StatefulWidget {
  final SereneAgendaController controller;
  final String projectId;

  const ProjectDetailView({
    super.key,
    required this.controller,
    required this.projectId,
  });

  @override
  State<ProjectDetailView> createState() => _ProjectDetailViewState();
}

class _ProjectDetailViewState extends State<ProjectDetailView> {
  final _quickTaskCtrl = TextEditingController();
  bool _showLater = false;
  bool _showCompleted = false;

  @override
  void dispose() {
    _quickTaskCtrl.dispose();
    super.dispose();
  }

  Future<void> _promptAddHeading() async {
    final ctrl = TextEditingController();
    final title = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('新しい見出しを追加'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(hintText: '例: 準備フェーズ'),
          onSubmitted: (v) => Navigator.of(ctx).pop(v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('キャンセル')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(ctrl.text), child: const Text('追加')),
        ],
      ),
    );
    ctrl.dispose();
    if (title != null && title.trim().isNotEmpty) {
      widget.controller.createHeading(widget.projectId, title.trim());
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final detail = c.getProjectDetail(widget.projectId);
    if (detail == null) {
      return const Center(child: Text('プロジェクトが見つかりません'));
    }
    final p = detail.project;
    final subtle = Theme.of(context).textTheme.bodySmall?.color;

    return Padding(
      padding: const EdgeInsets.fromLTRB(36, 28, 36, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ProgressPie(progress: detail.progress.ratio, size: 22),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  p.title,
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
              ),
              IconButton(
                tooltip: '見出しを追加',
                icon: const Icon(Icons.playlist_add, size: 20),
                onPressed: _promptAddHeading,
              ),
              IconButton(
                tooltip: '定期プロジェクト設定',
                icon: Icon(
                  Icons.repeat,
                  size: 19,
                  color: p.isRepeatingTemplate ? SereneAgendaColors.inboxBlue : null,
                ),
                onPressed: () async {
                  final res = await RepeatRuleDialog.show(
                    context,
                    initialRule: p.recurrenceRule,
                    defaultFirstDate: p.nextOccurrenceDate ?? c.today,
                  );
                  if (res != null && mounted) {
                    c.setProjectRecurrence(p.id, res.rule, res.firstOccurrenceDate);
                  }
                },
              ),
              FilledButton.tonalIcon(
                onPressed: () {
                  c.openAiDrawer(tabIndex: 1);
                  c.runAiProjectBreakdown(
                    goalTitle: p.title,
                    goalNotes: p.notes,
                    existingProjectId: p.id,
                  );
                },
                icon: const Icon(Icons.auto_awesome, size: 15),
                label: const Text('AI分解'),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Text(
                '${detail.progress.completed} / ${detail.progress.total} 完了',
                style: TextStyle(fontSize: 12, color: subtle),
              ),
              if (p.deadline != null) ...[
                const SizedBox(width: 12),
                Icon(Icons.flag, size: 13, color: p.deadline!.isBefore(c.today) ? SereneAgendaColors.deadlineRed : subtle),
                const SizedBox(width: 4),
                Text(
                  '締切: ${p.deadline!.toJapaneseLabel()}',
                  style: TextStyle(
                    fontSize: 12,
                    color: p.deadline!.isBefore(c.today) ? SereneAgendaColors.deadlineRed : subtle,
                  ),
                ),
              ],
              if (p.isRepeatingTemplate && p.recurrenceRule != null) ...[
                const SizedBox(width: 12),
                const Icon(Icons.repeat, size: 13, color: SereneAgendaColors.repeatingIndigo),
                const SizedBox(width: 4),
                Text(
                  p.recurrenceRule!.describeJa(),
                  style: const TextStyle(fontSize: 12, color: SereneAgendaColors.repeatingIndigo),
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),
          MarkdownNoteEditor(
            initialText: p.notes,
            minLines: 1,
            onChanged: (v) => c.updateProject(p.id, notes: v),
          ),
          const SizedBox(height: 10),
          Expanded(
            child: ListView(
              children: [
                if (detail.unheadedTasks.isNotEmpty)
                  ReorderableListView.builder(
                    shrinkWrap: true,
                    buildDefaultDragHandles: false,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: detail.unheadedTasks.length,
                    onReorderItem: (oldIdx, newIdx) {
                      final list = detail.unheadedTasks.map((t) => t.id).toList();
                      final moved = list.removeAt(oldIdx);
                      list.insert(newIdx, moved);
                      c.reorderTasks(list);
                    },
                    itemBuilder: (_, idx) {
                      final t = detail.unheadedTasks[idx];
                      return ReorderableDragStartListener(
                        key: ValueKey('proj_u_${t.id}'),
                        index: idx,
                        child: TaskCard(task: t, controller: c, showProjectLabel: false),
                      );
                    },
                  ),
                for (final group in detail.headingGroups) ...[
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      InkWell(
                        onTap: () => c.toggleHeadingCollapsed(group.heading.id, !group.heading.collapsed),
                        child: Row(
                          children: [
                            Icon(
                              group.heading.collapsed ? Icons.chevron_right : Icons.expand_more,
                              size: 18,
                              color: SereneAgendaColors.inboxBlue,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              group.heading.title,
                              style: const TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w700,
                                color: SereneAgendaColors.inboxBlue,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        icon: const Icon(Icons.delete_outline, size: 15),
                        tooltip: '見出しを削除',
                        visualDensity: VisualDensity.compact,
                        onPressed: () => c.deleteHeading(group.heading.id),
                      ),
                    ],
                  ),
                  const Divider(height: 8),
                  if (!group.heading.collapsed)
                    for (final t in group.tasks)
                      TaskCard(key: ValueKey(t.id), task: t, controller: c, showProjectLabel: false),
                ],
                if (detail.laterTasks.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  TextButton.icon(
                    onPressed: () => setState(() => _showLater = !_showLater),
                    icon: Icon(_showLater ? Icons.expand_less : Icons.expand_more, size: 16),
                    label: Text('後日の項目 (${detail.laterTasks.length}件)'),
                  ),
                  if (_showLater)
                    for (final t in detail.laterTasks)
                      TaskCard(key: ValueKey('lat_${t.id}'), task: t, controller: c, showProjectLabel: false),
                ],
                if (detail.completedTasks.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  TextButton.icon(
                    onPressed: () => setState(() => _showCompleted = !_showCompleted),
                    icon: Icon(_showCompleted ? Icons.expand_less : Icons.expand_more, size: 16),
                    label: Text('完了・キャンセル済み (${detail.completedTasks.length}件)'),
                  ),
                  if (_showCompleted)
                    for (final t in detail.completedTasks)
                      TaskCard(key: ValueKey('cmp_${t.id}'), task: t, controller: c, showProjectLabel: false),
                ],
              ],
            ),
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Theme.of(context).dividerColor),
            ),
            child: Row(
              children: [
                const Icon(Icons.add, size: 18, color: SereneAgendaColors.inboxBlue),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _quickTaskCtrl,
                    decoration: const InputDecoration(
                      hintText: 'このプロジェクトにタスクを追加...',
                      border: InputBorder.none,
                      isDense: true,
                    ),
                    onSubmitted: (v) {
                      if (v.trim().isEmpty) return;
                      c.createTask(
                        title: v.trim(),
                        projectId: p.id,
                        bucket: ScheduleBucket.anytime,
                      );
                      _quickTaskCtrl.clear();
                    },
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
