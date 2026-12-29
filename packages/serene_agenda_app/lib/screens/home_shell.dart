import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../state/serene_agenda_controller.dart';
import '../theme/serene_agenda_theme.dart';
import '../widgets/ai_assistant_drawer.dart';
import '../widgets/quick_entry_dialog.dart';
import '../widgets/quick_find_dialog.dart';
import '../widgets/settings_dialog.dart';
import '../widgets/sidebar.dart';
import '../widgets/when_popover_dialog.dart';
import 'area_detail_view.dart';
import 'logbook_trash_view.dart';
import 'project_detail_view.dart';
import 'repeating_view.dart';
import 'smart_list_view.dart';
import 'upcoming_view.dart';

class _QuickFindIntent extends Intent {
  const _QuickFindIntent();
}

class _QuickEntryIntent extends Intent {
  const _QuickEntryIntent();
}

class _ToggleAiIntent extends Intent {
  const _ToggleAiIntent();
}

class _ScheduleSelectedIntent extends Intent {
  const _ScheduleSelectedIntent();
}

class _EscapeIntent extends Intent {
  const _EscapeIntent();
}

class _NavigateIntent extends Intent {
  final SereneAgendaNavTarget target;
  const _NavigateIntent(this.target);
}

// REQ-0006: クイック追加とキーボードショートカット
/// Primary desktop shell hosting Sidebar, main content pane, optional AI Drawer,
/// Magic Plus button, toast banner, and global keyboard shortcuts.
class HomeShell extends StatelessWidget {
  final SereneAgendaController controller;

  const HomeShell({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final c = controller;

        Widget content;
        switch (c.nav.kind) {
          case SereneAgendaNavKind.inbox:
          case SereneAgendaNavKind.today:
          case SereneAgendaNavKind.anytime:
          case SereneAgendaNavKind.someday:
            content = SmartListView(controller: c, kind: c.nav.kind);
            break;
          case SereneAgendaNavKind.upcoming:
            content = UpcomingView(controller: c);
            break;
          case SereneAgendaNavKind.repeating:
            content = RepeatingView(controller: c);
            break;
          case SereneAgendaNavKind.logbook:
            content = LogbookTrashView(controller: c, isTrash: false);
            break;
          case SereneAgendaNavKind.trash:
            content = LogbookTrashView(controller: c, isTrash: true);
            break;
          case SereneAgendaNavKind.project:
            content = ProjectDetailView(controller: c, projectId: c.nav.entityId!);
            break;
          case SereneAgendaNavKind.area:
            content = AreaDetailView(controller: c, areaId: c.nav.entityId!);
            break;
        }

        return Shortcuts(
          shortcuts: const <ShortcutActivator, Intent>{
            SingleActivator(LogicalKeyboardKey.keyK, meta: true): _QuickFindIntent(),
            SingleActivator(LogicalKeyboardKey.keyK, control: true): _QuickFindIntent(),
            SingleActivator(LogicalKeyboardKey.keyF, meta: true): _QuickFindIntent(),
            SingleActivator(LogicalKeyboardKey.keyF, control: true): _QuickFindIntent(),
            SingleActivator(LogicalKeyboardKey.keyN, meta: true): _QuickEntryIntent(),
            SingleActivator(LogicalKeyboardKey.keyN, control: true): _QuickEntryIntent(),
            SingleActivator(LogicalKeyboardKey.keyA, meta: true, shift: true): _ToggleAiIntent(),
            SingleActivator(LogicalKeyboardKey.keyA, control: true, shift: true): _ToggleAiIntent(),
            SingleActivator(LogicalKeyboardKey.keyS, meta: true): _ScheduleSelectedIntent(),
            SingleActivator(LogicalKeyboardKey.keyS, control: true): _ScheduleSelectedIntent(),
            SingleActivator(LogicalKeyboardKey.escape): _EscapeIntent(),
            SingleActivator(LogicalKeyboardKey.digit1, meta: true): _NavigateIntent(SereneAgendaNavTarget.inbox()),
            SingleActivator(LogicalKeyboardKey.digit1, control: true): _NavigateIntent(SereneAgendaNavTarget.inbox()),
            SingleActivator(LogicalKeyboardKey.digit2, meta: true): _NavigateIntent(SereneAgendaNavTarget.today()),
            SingleActivator(LogicalKeyboardKey.digit2, control: true): _NavigateIntent(SereneAgendaNavTarget.today()),
            SingleActivator(LogicalKeyboardKey.digit3, meta: true): _NavigateIntent(SereneAgendaNavTarget.upcoming()),
            SingleActivator(LogicalKeyboardKey.digit3, control: true): _NavigateIntent(SereneAgendaNavTarget.upcoming()),
            SingleActivator(LogicalKeyboardKey.digit4, meta: true): _NavigateIntent(SereneAgendaNavTarget.anytime()),
            SingleActivator(LogicalKeyboardKey.digit4, control: true): _NavigateIntent(SereneAgendaNavTarget.anytime()),
            SingleActivator(LogicalKeyboardKey.digit5, meta: true): _NavigateIntent(SereneAgendaNavTarget.someday()),
            SingleActivator(LogicalKeyboardKey.digit5, control: true): _NavigateIntent(SereneAgendaNavTarget.someday()),
            SingleActivator(LogicalKeyboardKey.digit6, meta: true): _NavigateIntent(SereneAgendaNavTarget.logbook()),
            SingleActivator(LogicalKeyboardKey.digit6, control: true): _NavigateIntent(SereneAgendaNavTarget.logbook()),
          },
          child: Actions(
            actions: <Type, Action<Intent>>{
              _QuickFindIntent: CallbackAction<_QuickFindIntent>(
                onInvoke: (_) {
                  QuickFindDialog.show(context, c);
                  return null;
                },
              ),
              _QuickEntryIntent: CallbackAction<_QuickEntryIntent>(
                onInvoke: (_) {
                  QuickEntryDialog.show(context, c);
                  return null;
                },
              ),
              _ToggleAiIntent: CallbackAction<_ToggleAiIntent>(
                onInvoke: (_) {
                  c.toggleAiDrawer();
                  return null;
                },
              ),
              _ScheduleSelectedIntent: CallbackAction<_ScheduleSelectedIntent>(
                onInvoke: (_) async {
                  final id = c.selectedTaskId;
                  if (id == null) return null;
                  final t = c.repo.getTask(id);
                  if (t == null) return null;
                  final sel = await WhenPopoverDialog.show(
                    context,
                    today: c.today,
                    initialBucket: t.scheduleBucket,
                    initialDate: t.startDate,
                    initialReminderAt: t.reminderAt,
                  );
                  if (sel != null) {
                    c.scheduleTask(
                      id,
                      bucket: sel.bucket,
                      startDate: sel.startDate,
                      clearStartDate: sel.clearDate,
                      reminderAt: sel.reminderAt,
                      clearReminderAt: sel.clearReminder,
                    );
                  }
                  return null;
                },
              ),
              _EscapeIntent: CallbackAction<_EscapeIntent>(
                onInvoke: (_) {
                  if (c.expandedTaskId != null) {
                    c.collapseExpandedTask();
                  } else if (c.aiDrawerOpen) {
                    c.closeAiDrawer();
                  }
                  return null;
                },
              ),
              _NavigateIntent: CallbackAction<_NavigateIntent>(
                onInvoke: (intent) {
                  c.navigate(intent.target);
                  return null;
                },
              ),
            },
            child: Focus(
              autofocus: true,
              child: Scaffold(
                body: Row(
                  children: [
                    SereneAgendaSidebar(
                      controller: c,
                      onOpenQuickFind: () => QuickFindDialog.show(context, c),
                      onOpenSettings: () => SettingsDialog.show(context, c),
                    ),
                    Expanded(
                      child: Stack(
                        children: [
                          Positioned.fill(child: content),
                          if (c.activeDueReminderTask != null)
                            Positioned(
                              bottom: c.statusMessage != null ? 68 : 22,
                              left: 36,
                              right: 88,
                              child: Align(
                                alignment: Alignment.bottomLeft,
                                child: Material(
                                  key: const Key('due_reminder_banner'),
                                  elevation: 6,
                                  borderRadius: BorderRadius.circular(12),
                                  color: Theme.of(context).colorScheme.surfaceContainerHigh,
                                  child: Padding(
                                    padding: const EdgeInsets.all(12),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            const Icon(
                                              Icons.notifications_active,
                                              size: 16,
                                              color: SereneAgendaColors.inboxBlue,
                                            ),
                                            const SizedBox(width: 6),
                                            Flexible(
                                              child: Text(
                                                'リマインダー: ${c.activeDueReminderTask!.title}',
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            TextButton(
                                              style: TextButton.styleFrom(
                                                visualDensity: VisualDensity.compact,
                                              ),
                                              onPressed: () {
                                                final taskId = c.activeDueReminderTask!.id;
                                                c.dismissActiveDueReminder();
                                                c.completeTask(taskId);
                                              },
                                              child: const Text('完了', style: TextStyle(fontSize: 12)),
                                            ),
                                            IconButton(
                                              icon: const Icon(Icons.close, size: 15),
                                              tooltip: '閉じる',
                                              visualDensity: VisualDensity.compact,
                                              onPressed: c.dismissActiveDueReminder,
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 6),
                                        Wrap(
                                          spacing: 6,
                                          runSpacing: 4,
                                          children: [
                                            for (final opt in c.activeDueReminderTask!.effectiveSnoozeOptions)
                                              ActionChip(
                                                label: Text(
                                                  opt.labelJa,
                                                  style: const TextStyle(fontSize: 11.5),
                                                ),
                                                visualDensity: VisualDensity.compact,
                                                onPressed: () => c.snoozeReminderWithOption(
                                                  c.activeDueReminderTask!.id,
                                                  opt,
                                                ),
                                              ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          if (c.statusMessage != null)
                            Positioned(
                              bottom: 22,
                              left: 36,
                              child: Material(
                                elevation: 4,
                                borderRadius: BorderRadius.circular(10),
                                color: Theme.of(context).colorScheme.inverseSurface,
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        c.statusMessage!,
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          color: Theme.of(context).colorScheme.onInverseSurface,
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      InkWell(
                                        onTap: c.clearStatus,
                                        child: Icon(
                                          Icons.close,
                                          size: 14,
                                          color: Theme.of(context).colorScheme.onInverseSurface,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (c.aiDrawerOpen) AiAssistantDrawer(controller: c),
                  ],
                ),
                floatingActionButton: FloatingActionButton(
                  tooltip: 'クイック追加 (Ctrl/Cmd + N)',
                  backgroundColor: SereneAgendaColors.inboxBlue,
                  foregroundColor: Colors.white,
                  shape: const CircleBorder(),
                  onPressed: () => QuickEntryDialog.show(
                    context,
                    c,
                    defaultProjectId: c.nav.kind == SereneAgendaNavKind.project ? c.nav.entityId : null,
                    defaultAreaId: c.nav.kind == SereneAgendaNavKind.area ? c.nav.entityId : null,
                  ),
                  child: const Icon(Icons.add, size: 26),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
