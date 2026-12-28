import 'package:material_ui/material_ui.dart';

import '../state/serene_agenda_controller.dart';
import '../widgets/progress_pie.dart';
import '../widgets/task_card.dart';

/// Displays an Area with its active Projects (ProgressPie) and standalone tasks.
class AreaDetailView extends StatelessWidget {
  final SereneAgendaController controller;
  final String areaId;

  const AreaDetailView({
    super.key,
    required this.controller,
    required this.areaId,
  });

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final detail = c.getAreaDetail(areaId);
    if (detail == null) {
      return const Center(child: Text('エリアが見つかりません'));
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(36, 28, 36, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.inventory_2_rounded, size: 26, color: Color(0xFF64A587)),
              const SizedBox(width: 10),
              Text(detail.area.title, style: Theme.of(context).textTheme.headlineMedium),
              const Spacer(),
              FilledButton.tonalIcon(
                icon: const Icon(Icons.add, size: 16),
                label: const Text('プロジェクト作成'),
                onPressed: () async {
                  final ctrl = TextEditingController();
                  final name = await showDialog<String>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: const Text('新しいプロジェクト'),
                      content: TextField(
                        controller: ctrl,
                        autofocus: true,
                        onSubmitted: (v) => Navigator.of(ctx).pop(v),
                      ),
                      actions: [
                        TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('キャンセル')),
                        FilledButton(onPressed: () => Navigator.of(ctx).pop(ctrl.text), child: const Text('作成')),
                      ],
                    ),
                  );
                  ctrl.dispose();
                  if (name != null && name.trim().isNotEmpty) {
                    c.createProject(title: name.trim(), areaId: areaId);
                  }
                },
              ),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: ListView(
              children: [
                if (detail.projects.isNotEmpty) ...[
                  const Text('プロジェクト', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                  const Divider(height: 12),
                  for (final p in detail.projects)
                    ListTile(
                      dense: true,
                      leading: ProgressPie(progress: p.progress.ratio, size: 16),
                      title: Text(p.title, style: const TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: Text('${p.progress.completed}/${p.progress.total} 完了'),
                      onTap: () => c.navigate(SereneAgendaNavTarget.project(p.id)),
                    ),
                  const SizedBox(height: 16),
                ],
                if (detail.tasks.isNotEmpty) ...[
                  const Text('タスク', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                  const Divider(height: 12),
                  for (final t in detail.tasks)
                    TaskCard(key: ValueKey(t.id), task: t, controller: c, showProjectLabel: false),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
