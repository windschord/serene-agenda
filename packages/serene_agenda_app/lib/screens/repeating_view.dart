import 'package:material_ui/material_ui.dart';

import '../state/serene_agenda_controller.dart';
import '../theme/serene_agenda_theme.dart';
import '../widgets/repeat_rule_dialog.dart';

/// Displays all repeating Task and Project templates with Things 3.23 controls:
/// Pause/Resume, Create Next Copy early, Edit Rule, and Stop.
class RepeatingView extends StatelessWidget {
  final SereneAgendaController controller;

  const RepeatingView({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final taskTemplates = c.repo.getRepeatingTaskTemplates();
    final projectTemplates = c.repo.getRepeatingProjectTemplates();

    return Padding(
      padding: const EdgeInsets.fromLTRB(36, 28, 36, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.repeat_rounded, size: 28, color: SereneAgendaColors.repeatingIndigo),
              const SizedBox(width: 10),
              Text('定期スケジュール', style: Theme.of(context).textTheme.headlineMedium),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: ListView(
              children: [
                if (taskTemplates.isEmpty && projectTemplates.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(40),
                    child: Center(child: Text('定期タスク・プロジェクトはまだありません。')),
                  ),
                if (taskTemplates.isNotEmpty) ...[
                  const Text('定期タスク', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
                  const Divider(height: 12),
                  for (final t in taskTemplates)
                    Card(
                      elevation: 0,
                      margin: const EdgeInsets.only(bottom: 8),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                        side: BorderSide(color: Theme.of(context).dividerColor),
                      ),
                      child: ListTile(
                        leading: Icon(
                          Icons.repeat,
                          color: t.recurrencePaused ? SereneAgendaColors.trashGray : SereneAgendaColors.inboxBlue,
                        ),
                        title: Text(
                          t.title,
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            color: t.recurrencePaused ? SereneAgendaColors.trashGray : null,
                          ),
                        ),
                        subtitle: Text(
                          '${t.recurrenceRule?.describeJa() ?? ''}'
                          '${t.nextOccurrenceDate != null ? '  |  次回: ${t.nextOccurrenceDate!.toJapaneseLabel()}' : ''}'
                          '${t.recurrencePaused ? '  [一時停止中]' : ''}',
                          style: const TextStyle(fontSize: 12),
                        ),
                        trailing: Wrap(
                          spacing: 2,
                          children: [
                            IconButton(
                              tooltip: '次回コピーを前倒し作成',
                              icon: const Icon(Icons.add_circle_outline, size: 18),
                              onPressed: () => c.createNextTaskCopyEarly(t.id),
                            ),
                            IconButton(
                              tooltip: 'ルール編集',
                              icon: const Icon(Icons.edit_outlined, size: 18),
                              onPressed: () async {
                                final res = await RepeatRuleDialog.show(
                                  context,
                                  initialRule: t.recurrenceRule,
                                  defaultFirstDate: t.nextOccurrenceDate ?? c.today,
                                );
                                if (res != null) {
                                  c.setTaskRecurrence(t.id, res.rule, res.firstOccurrenceDate);
                                }
                              },
                            ),
                            IconButton(
                              tooltip: t.recurrencePaused ? '再開' : '一時停止',
                              icon: Icon(t.recurrencePaused ? Icons.play_arrow : Icons.pause, size: 18),
                              onPressed: () => c.pauseTaskTemplate(t.id, !t.recurrencePaused),
                            ),
                            IconButton(
                              tooltip: '定期停止（通常タスクへ戻す）',
                              icon: const Icon(Icons.stop_circle_outlined, size: 18),
                              onPressed: () => c.stopTaskTemplate(t.id),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
                if (projectTemplates.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  const Text('定期プロジェクト', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
                  const Divider(height: 12),
                  for (final p in projectTemplates)
                    Card(
                      elevation: 0,
                      margin: const EdgeInsets.only(bottom: 8),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                        side: BorderSide(color: Theme.of(context).dividerColor),
                      ),
                      child: ListTile(
                        leading: const Icon(Icons.folder_special_outlined, color: SereneAgendaColors.repeatingIndigo),
                        title: Text(p.title, style: const TextStyle(fontWeight: FontWeight.w600)),
                        subtitle: Text(p.recurrenceRule?.describeJa() ?? ''),
                        trailing: Wrap(
                          spacing: 2,
                          children: [
                            IconButton(
                              tooltip: '次回PJコピーを作成',
                              icon: const Icon(Icons.add_circle_outline, size: 18),
                              onPressed: () => c.createNextProjectCopyEarly(p.id),
                            ),
                            IconButton(
                              tooltip: p.recurrencePaused ? '再開' : '一時停止',
                              icon: Icon(p.recurrencePaused ? Icons.play_arrow : Icons.pause, size: 18),
                              onPressed: () => c.pauseProjectTemplate(p.id, !p.recurrencePaused),
                            ),
                            IconButton(
                              tooltip: '定期停止',
                              icon: const Icon(Icons.stop_circle_outlined, size: 18),
                              onPressed: () => c.stopProjectTemplate(p.id),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
