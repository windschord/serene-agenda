import 'package:serene_agenda_core/serene_agenda_core.dart';
import 'package:material_ui/material_ui.dart';

import '../state/serene_agenda_controller.dart';
import '../theme/serene_agenda_theme.dart';
import 'markdown_note_editor.dart';
import 'repeat_rule_dialog.dart';
import 'reschedule_repeating_dialog.dart';
import 'when_popover_dialog.dart';

/// Task row that smoothly expands into an elevated editable card.
class TaskCard extends StatefulWidget {
  final Task task;
  final SereneAgendaController controller;
  final bool showProjectLabel;

  const TaskCard({
    super.key,
    required this.task,
    required this.controller,
    this.showProjectLabel = true,
  });

  @override
  State<TaskCard> createState() => _TaskCardState();
}

class _TaskCardState extends State<TaskCard> {
  late TextEditingController _titleController;
  final TextEditingController _checklistController = TextEditingController();
  final TextEditingController _tagController = TextEditingController();
  bool _addingTag = false;

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(text: widget.task.title);
  }

  @override
  void didUpdateWidget(covariant TaskCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.task.id != widget.task.id || oldWidget.task.title != widget.task.title) {
      if (_titleController.text != widget.task.title) {
        _titleController.text = widget.task.title;
      }
    }
  }

  @override
  void dispose() {
    _titleController.dispose();
    _checklistController.dispose();
    _tagController.dispose();
    super.dispose();
  }

  Future<void> _openWhenPicker() async {
    final t = widget.task;
    final res = await WhenPopoverDialog.show(
      context,
      today: widget.controller.today,
      initialBucket: t.scheduleBucket,
      initialDate: t.startDate,
      initialReminderAt: t.reminderAt,
      initialAdditionalReminders: t.additionalReminders,
      initialSnoozeOptions: t.snoozeOptions,
    );
    if (res == null || !mounted) return;

    // Prompt Make Exception vs Update Rule when rescheduling a regular repeating copy.
    if (t.isRepeatingCopy && res.startDate != null && res.startDate != t.startDate) {
      final template = t.repeatingTemplateId != null
          ? widget.controller.repo.getTask(t.repeatingTemplateId!)
          : null;
      if (template?.recurrenceRule?.mode == RecurrenceMode.regular) {
        final choice = await RescheduleRepeatingDialog.show(context, res.startDate!);
        if (choice == null || !mounted) return;
        widget.controller.rescheduleRepeatingCopy(t.id, res.startDate!, choice);
        widget.controller.updateTaskReminderSettings(
          t.id,
          reminderAt: res.reminderAt,
          clearReminderAt: res.clearReminder || res.clearPrimaryReminder,
          additionalReminders: res.additionalReminders,
          clearAdditionalReminders: res.clearReminder,
          snoozeOptions: res.snoozeOptions,
        );
        return;
      }
    }

    widget.controller.scheduleTask(
      t.id,
      bucket: res.bucket,
      startDate: res.startDate,
      clearStartDate: res.clearDate,
      reminderAt: res.reminderAt,
      clearReminderAt: res.clearReminder || res.clearPrimaryReminder,
      additionalReminders: res.additionalReminders,
      clearAdditionalReminders: res.clearReminder,
      snoozeOptions: res.snoozeOptions,
    );
  }

  Future<void> _openDeadlinePicker() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: (widget.task.deadline ?? widget.controller.today).toDateTime(),
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
    );
    if (picked != null && mounted) {
      widget.controller.setTaskDeadline(widget.task.id, LocalDate.fromDateTime(picked));
    }
  }

  Future<void> _openRepeatDialog() async {
    final t = widget.task;
    final res = await RepeatRuleDialog.show(
      context,
      initialRule: t.recurrenceRule,
      defaultFirstDate: t.nextOccurrenceDate ?? t.startDate ?? widget.controller.today,
    );
    if (res != null && mounted) {
      widget.controller.setTaskRecurrence(t.id, res.rule, res.firstOccurrenceDate);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.task;
    final c = widget.controller;
    final isExpanded = c.expandedTaskId == t.id;
    final isSelected = c.selectedTaskId == t.id;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final cardBg = isExpanded
        ? (isDark ? SereneAgendaColors.darkCardExpanded : SereneAgendaColors.lightCardExpanded)
        : (isSelected
            ? (isDark ? SereneAgendaColors.darkSelectedRow : SereneAgendaColors.lightSelectedRow)
            : Colors.transparent);

    final border = isExpanded
        ? Border.all(color: isDark ? SereneAgendaColors.darkBorder : SereneAgendaColors.lightBorder)
        : null;

    final deadlineOverdue = t.isDeadlineOverdue(c.today);
    final deadlineToday = t.isDeadlineToday(c.today);

    return AnimatedSize(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: Container(
        margin: EdgeInsets.symmetric(vertical: isExpanded ? 6 : 1),
        padding: EdgeInsets.symmetric(
          horizontal: isExpanded ? 14 : 10,
          vertical: isExpanded ? 12 : 6,
        ),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(isExpanded ? 12 : 8),
          border: border,
          boxShadow: isExpanded
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.3 : 0.06),
                    blurRadius: 14,
                    offset: const Offset(0, 4),
                  ),
                ]
              : null,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            InkWell(
              borderRadius: BorderRadius.circular(6),
              onTap: () => c.toggleExpandTask(t.id),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  _TaskCheckbox(
                    task: t,
                    onComplete: () {
                      if (t.isOpen) {
                        c.completeTask(t.id);
                      } else {
                        c.reopenTask(t.id);
                      }
                    },
                    onCancel: () => c.cancelTask(t.id),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: isExpanded
                        ? TextField(
                            controller: _titleController,
                            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                            decoration: const InputDecoration(
                              isDense: true,
                              border: InputBorder.none,
                              contentPadding: EdgeInsets.zero,
                            ),
                            onChanged: (v) => c.updateTaskTitle(t.id, v),
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  if (t.scheduleBucket == ScheduleBucket.today && t.startDate == c.today)
                                    const Padding(
                                      padding: EdgeInsets.only(right: 4),
                                      child: Icon(Icons.star, size: 13, color: SereneAgendaColors.todayGold),
                                    ),
                                  if (t.scheduleBucket == ScheduleBucket.thisEvening)
                                    const Padding(
                                      padding: EdgeInsets.only(right: 4),
                                      child: Icon(Icons.nights_stay, size: 13, color: SereneAgendaColors.repeatingIndigo),
                                    ),
                                  Flexible(
                                    child: Text(
                                      t.title,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 14,
                                        decoration: (t.isCompleted || t.isCanceled)
                                            ? TextDecoration.lineThrough
                                            : null,
                                        color: (t.isCompleted || t.isCanceled)
                                            ? Theme.of(context).textTheme.bodySmall?.color
                                            : null,
                                      ),
                                    ),
                                  ),
                                  if (t.isRepeatingCopy || t.isRepeatingTemplate) ...[
                                    const SizedBox(width: 6),
                                    Icon(
                                      Icons.repeat,
                                      size: 13,
                                      color: t.isRepeatingTemplate
                                          ? SereneAgendaColors.inboxBlue
                                          : Theme.of(context).textTheme.bodySmall?.color,
                                    ),
                                  ],
                                  if (t.hasAnyReminder && t.isOpen) ...[
                                    const SizedBox(width: 5),
                                    const Icon(
                                      Icons.notifications_active_outlined,
                                      size: 13,
                                      color: SereneAgendaColors.inboxBlue,
                                    ),
                                    if (t.allScheduledReminderTimes.length > 1) ...[
                                      const SizedBox(width: 2),
                                      Text(
                                        '${t.allScheduledReminderTimes.length}',
                                        style: const TextStyle(
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w600,
                                          color: SereneAgendaColors.inboxBlue,
                                        ),
                                      ),
                                    ],
                                  ],
                                ],
                              ),
                              if (widget.showProjectLabel &&
                                  (t.projectTitle != null || t.effectiveTags.isNotEmpty || t.checklistItems.isNotEmpty))
                                Padding(
                                  padding: const EdgeInsets.only(top: 2),
                                  child: Wrap(
                                    spacing: 8,
                                    children: [
                                      if (t.projectTitle != null)
                                        Text(
                                          t.projectTitle!,
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            color: Theme.of(context).textTheme.bodySmall?.color,
                                          ),
                                        ),
                                      if (t.checklistItems.isNotEmpty)
                                        Text(
                                          '${t.checklistItems.where((i) => i.completed).length}/${t.checklistItems.length}',
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            color: Theme.of(context).textTheme.bodySmall?.color,
                                          ),
                                        ),
                                      for (final tag in t.effectiveTags.take(3))
                                        Text(
                                          '#${tag.name}',
                                          style: const TextStyle(
                                            fontSize: 11,
                                            color: SereneAgendaColors.anytimeTeal,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                  ),
                  if (t.deadline != null && !isExpanded)
                    Padding(
                      padding: const EdgeInsets.only(left: 8),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.flag,
                            size: 13,
                            color: (deadlineOverdue || deadlineToday)
                                ? SereneAgendaColors.deadlineRed
                                : Theme.of(context).textTheme.bodySmall?.color,
                          ),
                          const SizedBox(width: 3),
                          Text(
                            t.deadline!.toJapaneseLabel(includeWeekday: false),
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: (deadlineOverdue || deadlineToday)
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                              color: (deadlineOverdue || deadlineToday)
                                  ? SereneAgendaColors.deadlineRed
                                  : Theme.of(context).textTheme.bodySmall?.color,
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (t.estimatedMinutes != null && !isExpanded)
                    Padding(
                      padding: const EdgeInsets.only(left: 8),
                      child: Text(
                        '${t.estimatedMinutes}分',
                        style: TextStyle(
                          fontSize: 11,
                          color: Theme.of(context).textTheme.bodySmall?.color,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            if (isExpanded) ...[
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.only(left: 28),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    MarkdownNoteEditor(
                      initialText: t.notes,
                      onChanged: (v) => c.updateTaskNotes(t.id, v),
                    ),
                    const SizedBox(height: 6),
                    // Checklist items
                    for (final item in t.checklistItems)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Row(
                          children: [
                            InkWell(
                              onTap: () => c.toggleChecklistItem(item.id, !item.completed),
                              onLongPress: () => c.cancelChecklistItem(item.id, !item.canceled),
                              child: Icon(
                                item.canceled
                                    ? Icons.cancel_outlined
                                    : (item.completed
                                        ? Icons.check_circle
                                        : Icons.radio_button_unchecked),
                                size: 16,
                                color: item.completed
                                    ? SereneAgendaColors.inboxBlue
                                    : Theme.of(context).textTheme.bodySmall?.color,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                item.title,
                                style: TextStyle(
                                  fontSize: 13,
                                  decoration: (item.completed || item.canceled)
                                      ? TextDecoration.lineThrough
                                      : null,
                                ),
                              ),
                            ),
                            IconButton(
                              icon: const Icon(Icons.close, size: 14),
                              visualDensity: VisualDensity.compact,
                              onPressed: () => c.deleteChecklistItem(item.id),
                            ),
                          ],
                        ),
                      ),
                    Row(
                      children: [
                        const Icon(Icons.add, size: 16, color: SereneAgendaColors.lightTextSecondary),
                        const SizedBox(width: 6),
                        Expanded(
                          child: TextField(
                            controller: _checklistController,
                            style: const TextStyle(fontSize: 13),
                            decoration: const InputDecoration(
                              hintText: 'チェックリスト項目を追加...',
                              border: InputBorder.none,
                              isDense: true,
                            ),
                            onSubmitted: (val) {
                              if (val.trim().isNotEmpty) {
                                c.addChecklistItem(t.id, val);
                                _checklistController.clear();
                              }
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    // Tags row
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        for (final tag in t.tags)
                          InputChip(
                            label: Text(tag.name, style: const TextStyle(fontSize: 11.5)),
                            visualDensity: VisualDensity.compact,
                            onDeleted: () => c.toggleTaskTag(t.id, tag.id),
                          ),
                        if (_addingTag)
                          SizedBox(
                            width: 110,
                            child: TextField(
                              controller: _tagController,
                              autofocus: true,
                              style: const TextStyle(fontSize: 12),
                              decoration: const InputDecoration(
                                hintText: 'タグ名',
                                isDense: true,
                                border: OutlineInputBorder(),
                                contentPadding: EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                              ),
                              onSubmitted: (v) {
                                c.createAndAttachTag(t.id, v);
                                _tagController.clear();
                                setState(() => _addingTag = false);
                              },
                            ),
                          )
                        else
                          ActionChip(
                            avatar: const Icon(Icons.local_offer_outlined, size: 13),
                            label: const Text('タグ', style: TextStyle(fontSize: 11.5)),
                            visualDensity: VisualDensity.compact,
                            onPressed: () => setState(() => _addingTag = true),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    const Divider(height: 12),
                    // Action bar
                    Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        TextButton.icon(
                          style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                          onPressed: _openWhenPicker,
                          icon: const Icon(Icons.calendar_today, size: 14),
                          label: Text(
                            t.scheduleBucket == ScheduleBucket.thisEvening
                                ? '今夜'
                                : (t.startDate != null
                                    ? t.startDate!.toJapaneseLabel(includeWeekday: false)
                                    : (t.scheduleBucket == ScheduleBucket.someday ? 'いつか' : '開始日')),
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                        TextButton.icon(
                          style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                          onPressed: _openDeadlinePicker,
                          icon: Icon(
                            Icons.flag_outlined,
                            size: 14,
                            color: deadlineOverdue || deadlineToday ? SereneAgendaColors.deadlineRed : null,
                          ),
                          label: Text(
                            t.deadline != null ? t.deadline!.toJapaneseLabel(includeWeekday: false) : '締切',
                            style: TextStyle(
                              fontSize: 12,
                              color: deadlineOverdue || deadlineToday ? SereneAgendaColors.deadlineRed : null,
                            ),
                          ),
                        ),
                        if (t.deadline != null)
                          IconButton(
                            icon: const Icon(Icons.clear, size: 14),
                            tooltip: '締切クリア',
                            visualDensity: VisualDensity.compact,
                            onPressed: () => c.setTaskDeadline(t.id, null),
                          ),
                        TextButton.icon(
                          style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                          onPressed: _openRepeatDialog,
                          icon: const Icon(Icons.repeat, size: 14),
                          label: Text(
                            t.recurrenceRule != null ? '定期設定済' : '定期',
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                        if (t.hasAnyReminder && t.isOpen)
                          PopupMenuButton<SnoozeOption>(
                            tooltip: 'スヌーズ',
                            child: const Padding(
                              padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.snooze, size: 14),
                                  SizedBox(width: 4),
                                  Text('スヌーズ', style: TextStyle(fontSize: 12)),
                                ],
                              ),
                            ),
                            onSelected: (option) => c.snoozeReminderWithOption(t.id, option),
                            itemBuilder: (_) => [
                              for (final option in t.effectiveSnoozeOptions)
                                PopupMenuItem(
                                  value: option,
                                  child: Text(option.labelJa),
                                ),
                            ],
                          ),
                        PopupMenuButton<String>(
                          tooltip: 'プロジェクト / エリアへ移動',
                          child: const Padding(
                            padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.drive_file_move_outlined, size: 14),
                                SizedBox(width: 4),
                                Text('移動', style: TextStyle(fontSize: 12)),
                              ],
                            ),
                          ),
                          onSelected: (val) {
                            if (val == 'clear') {
                              c.moveTask(t.id, clearParent: true);
                            } else if (val.startsWith('p:')) {
                              c.moveTask(t.id, projectId: val.substring(2));
                            } else if (val.startsWith('a:')) {
                              c.moveTask(t.id, areaId: val.substring(2));
                            }
                          },
                          itemBuilder: (_) => [
                            const PopupMenuItem(value: 'clear', child: Text('所属なし')),
                            for (final p in c.allOpenProjects)
                              PopupMenuItem(value: 'p:${p.id}', child: Text('プロジェクト: ${p.title}')),
                            for (final a in c.areas)
                              PopupMenuItem(value: 'a:${a.id}', child: Text('エリア: ${a.title}')),
                          ],
                        ),
                        PopupMenuButton<int>(
                          tooltip: '見積時間',
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.timer_outlined, size: 14),
                                const SizedBox(width: 4),
                                Text(
                                  t.estimatedMinutes != null ? '${t.estimatedMinutes}分' : '見積',
                                  style: const TextStyle(fontSize: 12),
                                ),
                              ],
                            ),
                          ),
                          onSelected: (m) => c.updateTaskEstimate(t.id, m == 0 ? null : m),
                          itemBuilder: (_) => const [
                            PopupMenuItem(value: 0, child: Text('未設定')),
                            PopupMenuItem(value: 10, child: Text('10分')),
                            PopupMenuItem(value: 15, child: Text('15分')),
                            PopupMenuItem(value: 25, child: Text('25分')),
                            PopupMenuItem(value: 45, child: Text('45分')),
                            PopupMenuItem(value: 60, child: Text('60分')),
                            PopupMenuItem(value: 90, child: Text('90分')),
                          ],
                        ),
                        IconButton(
                          icon: const Icon(Icons.cancel_outlined, size: 16),
                          tooltip: 'キャンセル済みにする',
                          visualDensity: VisualDensity.compact,
                          onPressed: () => c.cancelTask(t.id),
                        ),
                        IconButton(
                          icon: const Icon(Icons.delete_outline, size: 16),
                          tooltip: 'ゴミ箱へ移動',
                          visualDensity: VisualDensity.compact,
                          onPressed: () => c.trashTask(t.id),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _TaskCheckbox extends StatelessWidget {
  final Task task;
  final VoidCallback onComplete;
  final VoidCallback onCancel;

  const _TaskCheckbox({
    required this.task,
    required this.onComplete,
    required this.onCancel,
  });

  @override
  Widget build(BuildContext context) {
    final borderColor = task.isCompleted
        ? SereneAgendaColors.inboxBlue
        : (task.isCanceled
            ? SereneAgendaColors.trashGray
            : Theme.of(context).textTheme.bodySmall?.color ?? Colors.grey);

    return GestureDetector(
      onTap: onComplete,
      onSecondaryTap: onCancel,
      onLongPress: onCancel,
      child: Container(
        width: 18,
        height: 18,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(5),
          color: task.isCompleted ? SereneAgendaColors.inboxBlue : Colors.transparent,
          border: Border.all(color: borderColor, width: 1.5),
        ),
        child: task.isCompleted
            ? const Icon(Icons.check, size: 13, color: Colors.white)
            : (task.isCanceled
                ? const Icon(Icons.close, size: 12, color: SereneAgendaColors.trashGray)
                : null),
      ),
    );
  }
}
