import 'package:serene_agenda_core/serene_agenda_core.dart';
import 'package:material_ui/material_ui.dart';

import '../state/serene_agenda_controller.dart';
import '../theme/serene_agenda_theme.dart';
import '../widgets/calendar_events_strip.dart';
import '../widgets/task_card.dart';

// REQ-0003: 組み込みスマートリストとToday表示切替
/// Shared view for Inbox, Today (+ This Evening), Anytime, and Someday.
class SmartListView extends StatefulWidget {
  final SereneAgendaController controller;
  final SereneAgendaNavKind kind;

  const SmartListView({
    super.key,
    required this.controller,
    required this.kind,
  });

  @override
  State<SmartListView> createState() => _SmartListViewState();
}

class _SmartListViewState extends State<SmartListView> {
  final _quickAddCtrl = TextEditingController();

  @override
  void dispose() {
    _quickAddCtrl.dispose();
    super.dispose();
  }

  void _quickAdd() {
    final raw = _quickAddCtrl.text.trim();
    if (raw.isEmpty) return;
    final c = widget.controller;
    final parsed = NaturalDateParser.parse(raw, referenceDate: c.today);
    final title = (parsed != null && parsed.remainingText.isNotEmpty) ? parsed.remainingText : raw;

    ScheduleBucket bucket;
    LocalDate? startDate;
    if (parsed != null) {
      bucket = parsed.bucket ??
          (parsed.date != null && parsed.date!.isOnOrBefore(c.today)
              ? ScheduleBucket.today
              : ScheduleBucket.scheduled);
      startDate = parsed.date;
    } else {
      bucket = switch (widget.kind) {
        SereneAgendaNavKind.today => ScheduleBucket.today,
        SereneAgendaNavKind.anytime => ScheduleBucket.anytime,
        SereneAgendaNavKind.someday => ScheduleBucket.someday,
        _ => ScheduleBucket.inbox,
      };
      if (bucket == ScheduleBucket.today) startDate = c.today;
    }

    c.createTask(
      title: title,
      bucket: bucket,
      startDate: startDate,
      reminderAt: parsed?.toReminderDateTime(c.today),
    );
    _quickAddCtrl.clear();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final tags = c.tags;

    final (icon, iconColor, title) = switch (widget.kind) {
      SereneAgendaNavKind.inbox => (Icons.inbox_rounded, SereneAgendaColors.inboxBlue, 'Inbox'),
      SereneAgendaNavKind.today => (Icons.star_rounded, SereneAgendaColors.todayGold, 'Today'),
      SereneAgendaNavKind.anytime => (Icons.layers_rounded, SereneAgendaColors.anytimeTeal, 'Anytime'),
      SereneAgendaNavKind.someday => (Icons.inventory_2_outlined, SereneAgendaColors.somedayTan, 'Someday'),
      _ => (Icons.list, SereneAgendaColors.inboxBlue, ''),
    };

    TodayBuckets? todayBuckets;
    List<Task> tasks = const [];
    if (widget.kind == SereneAgendaNavKind.today) {
      todayBuckets = c.getTodayBuckets();
    } else if (widget.kind == SereneAgendaNavKind.inbox) {
      tasks = c.getInboxTasks();
    } else if (widget.kind == SereneAgendaNavKind.anytime) {
      tasks = c.getAnytimeTasks();
    } else if (widget.kind == SereneAgendaNavKind.someday) {
      tasks = c.getSomedayTasks();
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(36, 28, 36, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 28, color: iconColor),
              const SizedBox(width: 10),
              Text(title, style: Theme.of(context).textTheme.headlineMedium),
              const Spacer(),
              if (widget.kind == SereneAgendaNavKind.inbox && c.inboxCount > 0)
                FilledButton.tonalIcon(
                  onPressed: () {
                    c.openAiDrawer(tabIndex: 0);
                    c.runAiInboxTriage();
                  },
                  icon: const Icon(Icons.auto_awesome, size: 15),
                  label: const Text('AIで整理'),
                ),
              if (widget.kind == SereneAgendaNavKind.today) ...[
                IconButton(
                  tooltip: c.groupTodayByProject ? 'フラット表示に戻す' : 'プロジェクト別に表示',
                  icon: Icon(
                    c.groupTodayByProject ? Icons.view_agenda_outlined : Icons.folder_copy_outlined,
                    size: 19,
                  ),
                  onPressed: c.toggleTodayGrouping,
                ),
                IconButton(
                  tooltip: 'AI 今日の計画',
                  icon: const Icon(Icons.auto_awesome, size: 19, color: SereneAgendaColors.aiAccent),
                  onPressed: () {
                    c.openAiDrawer(tabIndex: 2);
                    c.runAiTodayPlan();
                  },
                ),
                IconButton(
                  tooltip: 'カレンダーを同期',
                  icon: const Icon(Icons.sync, size: 19),
                  onPressed: c.syncingCalendars ? null : c.syncAllCalendars,
                ),
              ],
            ],
          ),
          if (tags.isNotEmpty) ...[
            const SizedBox(height: 12),
            SizedBox(
              height: 30,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  for (final tag in tags)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: FilterChip(
                        label: Text('#${tag.name}', style: const TextStyle(fontSize: 11.5)),
                        selected: c.activeTagFilterId == tag.id,
                        visualDensity: VisualDensity.compact,
                        onSelected: (_) => c.setTagFilter(tag.id),
                      ),
                    ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 14),
          Expanded(
            child: ListView(
              children: [
                if (widget.kind == SereneAgendaNavKind.today && todayBuckets != null) ...[
                  CalendarEventsStrip(events: todayBuckets.events),
                  if (c.groupTodayByProject)
                    ..._buildGroupedToday(todayBuckets.daytime, c)
                  else if (todayBuckets.daytime.isNotEmpty)
                    ReorderableListView.builder(
                      shrinkWrap: true,
                      buildDefaultDragHandles: false,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: todayBuckets.daytime.length,
                      onReorderItem: (oldIdx, newIdx) {
                        final list = todayBuckets!.daytime.map((t) => t.id).toList();
                        final moved = list.removeAt(oldIdx);
                        list.insert(newIdx, moved);
                        c.reorderTasks(list, todayOrder: true);
                      },
                      itemBuilder: (_, idx) {
                        final t = todayBuckets!.daytime[idx];
                        return ReorderableDragStartListener(
                          key: ValueKey('today_${t.id}'),
                          index: idx,
                          child: TaskCard(task: t, controller: c),
                        );
                      },
                    ),
                  if (todayBuckets.evening.isNotEmpty) ...[
                    const SizedBox(height: 22),
                    Row(
                      children: [
                        const Icon(Icons.nights_stay, size: 16, color: SereneAgendaColors.repeatingIndigo),
                        const SizedBox(width: 6),
                        Text(
                          '今夜（This Evening）',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: Theme.of(context).textTheme.bodySmall?.color,
                          ),
                        ),
                      ],
                    ),
                    const Divider(height: 14),
                    for (final t in todayBuckets.evening)
                      TaskCard(key: ValueKey(t.id), task: t, controller: c),
                  ],
                  if (todayBuckets.daytime.isEmpty &&
                      todayBuckets.evening.isEmpty &&
                      todayBuckets.events.isEmpty)
                    _EmptyState(message: '今日のタスクはすべて完了しています！'),
                ] else ...[
                  if (tasks.isEmpty)
                    _EmptyState(
                      message: widget.kind == SereneAgendaNavKind.inbox
                          ? 'Inbox は空です。下の入力欄から素早く追加できます。'
                          : '表示するタスクがありません。',
                    )
                  else
                    for (final t in tasks)
                      TaskCard(key: ValueKey(t.id), task: t, controller: c),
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
                    controller: _quickAddCtrl,
                    style: const TextStyle(fontSize: 14),
                    decoration: InputDecoration(
                      hintText: '$title に素早く追加（例: 明日 14時 資料確認）...',
                      border: InputBorder.none,
                      isDense: true,
                    ),
                    onSubmitted: (_) => _quickAdd(),
                  ),
                ),
                TextButton(onPressed: _quickAdd, child: const Text('追加')),
              ],
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildGroupedToday(List<Task> tasks, SereneAgendaController c) {
    final grouped = <String, List<Task>>{};
    for (final t in tasks) {
      final key = t.projectTitle ?? t.areaTitle ?? 'その他';
      grouped.putIfAbsent(key, () => []).add(t);
    }
    final widgets = <Widget>[];
    for (final entry in grouped.entries) {
      widgets.add(
        Padding(
          padding: const EdgeInsets.only(top: 12, bottom: 4),
          child: Text(
            entry.key,
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: SereneAgendaColors.inboxBlue,
            ),
          ),
        ),
      );
      widgets.add(const Divider(height: 6));
      for (final t in entry.value) {
        widgets.add(TaskCard(key: ValueKey(t.id), task: t, controller: c, showProjectLabel: false));
      }
    }
    return widgets;
  }
}

class _EmptyState extends StatelessWidget {
  final String message;

  const _EmptyState({required this.message});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 48),
      child: Center(
        child: Text(
          message,
          style: TextStyle(fontSize: 13.5, color: Theme.of(context).textTheme.bodySmall?.color),
        ),
      ),
    );
  }
}
