import 'package:material_ui/material_ui.dart';

import '../state/serene_agenda_controller.dart';
import '../theme/serene_agenda_theme.dart';
import '../widgets/task_card.dart';

/// Displays completed/canceled tasks (Logbook) or trashed tasks (Trash).
class LogbookTrashView extends StatelessWidget {
  final SereneAgendaController controller;
  final bool isTrash;

  const LogbookTrashView({
    super.key,
    required this.controller,
    required this.isTrash,
  });

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final items = isTrash ? c.getTrashTasks() : c.getLogbookTasks();

    return Padding(
      padding: const EdgeInsets.fromLTRB(36, 28, 36, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                isTrash ? Icons.delete_outline_rounded : Icons.menu_book_rounded,
                size: 28,
                color: isTrash ? SereneAgendaColors.trashGray : SereneAgendaColors.logbookGreen,
              ),
              const SizedBox(width: 10),
              Text(isTrash ? 'ゴミ箱' : 'Logbook', style: Theme.of(context).textTheme.headlineMedium),
              const Spacer(),
              if (isTrash && items.isNotEmpty)
                OutlinedButton.icon(
                  icon: const Icon(Icons.delete_forever, size: 16),
                  label: const Text('ゴミ箱を空にする'),
                  onPressed: c.emptyTrash,
                )
              else if (!isTrash && items.isNotEmpty)
                FilledButton.tonal(
                  onPressed: c.logCompleted,
                  child: const Text('完了済みを記録'),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: items.isEmpty
                ? Center(
                    child: Text(
                      isTrash ? 'ゴミ箱は空です。' : '完了したタスクがここに記録されます。',
                      style: TextStyle(color: Theme.of(context).textTheme.bodySmall?.color),
                    ),
                  )
                : ListView.builder(
                    itemCount: items.length,
                    itemBuilder: (_, idx) {
                      final t = items[idx];
                      if (isTrash) {
                        return ListTile(
                          title: Text(t.title),
                          trailing: TextButton.icon(
                            icon: const Icon(Icons.restore_from_trash, size: 16),
                            label: const Text('復元'),
                            onPressed: () => c.restoreTask(t.id),
                          ),
                        );
                      }
                      return TaskCard(key: ValueKey('log_${t.id}'), task: t, controller: c);
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
