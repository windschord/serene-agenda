import 'package:serene_agenda_core/serene_agenda_core.dart';
import 'package:material_ui/material_ui.dart';

import '../state/serene_agenda_controller.dart';

// REQ-0005: クイック検索（Quick Find）
/// Quick Find / Type Travel dialog (`Cmd/Ctrl + K`).
class QuickFindDialog extends StatefulWidget {
  final SereneAgendaController controller;

  const QuickFindDialog({super.key, required this.controller});

  static Future<void> show(BuildContext context, SereneAgendaController controller) {
    return showDialog<void>(
      context: context,
      builder: (_) => QuickFindDialog(controller: controller),
    );
  }

  @override
  State<QuickFindDialog> createState() => _QuickFindDialogState();
}

class _QuickFindDialogState extends State<QuickFindDialog> {
  final _ctrl = TextEditingController();
  List<SearchHit> _hits = const [];

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _onSearch(String query) {
    setState(() {
      _hits = widget.controller.repo.search(query);
    });
  }

  void _selectHit(SearchHit hit) {
    final c = widget.controller;
    switch (hit.kind) {
      case SearchHitKind.project:
        c.navigate(SereneAgendaNavTarget.project(hit.id));
        break;
      case SearchHitKind.area:
        c.navigate(SereneAgendaNavTarget.area(hit.id));
        break;
      case SearchHitKind.heading:
        if (hit.parentProjectId != null) {
          c.navigate(SereneAgendaNavTarget.project(hit.parentProjectId!));
        }
        break;
      case SearchHitKind.tag:
        c.navigate(const SereneAgendaNavTarget.anytime());
        c.setTagFilter(hit.id);
        break;
      case SearchHitKind.task:
        if (hit.parentProjectId != null) {
          c.navigate(SereneAgendaNavTarget.project(hit.parentProjectId!));
        } else {
          c.navigate(const SereneAgendaNavTarget.anytime());
        }
        c.toggleExpandTask(hit.id);
        break;
    }
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480, maxHeight: 440),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: _ctrl,
                autofocus: true,
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText: 'タスク・プロジェクト・見出し・タグを検索...',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                  isDense: true,
                ),
                onChanged: _onSearch,
              ),
              const SizedBox(height: 10),
              if (_ctrl.text.trim().isEmpty)
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final entry in [
                      ('Inbox', const SereneAgendaNavTarget.inbox()),
                      ('Today', const SereneAgendaNavTarget.today()),
                      ('Upcoming', const SereneAgendaNavTarget.upcoming()),
                      ('Anytime', const SereneAgendaNavTarget.anytime()),
                      ('Someday', const SereneAgendaNavTarget.someday()),
                      ('定期', const SereneAgendaNavTarget.repeating()),
                      ('Logbook', const SereneAgendaNavTarget.logbook()),
                    ])
                      ActionChip(
                        label: Text(entry.$1),
                        onPressed: () {
                          widget.controller.navigate(entry.$2);
                          Navigator.of(context).pop();
                        },
                      ),
                  ],
                )
              else if (_hits.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Text('該当する項目が見つかりません'),
                )
              else
                Flexible(
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: _hits.length,
                    itemBuilder: (_, idx) {
                      final h = _hits[idx];
                      final icon = switch (h.kind) {
                        SearchHitKind.task => Icons.check_box_outline_blank,
                        SearchHitKind.project => Icons.pie_chart_outline,
                        SearchHitKind.area => Icons.inventory_2_outlined,
                        SearchHitKind.heading => Icons.title,
                        SearchHitKind.tag => Icons.local_offer_outlined,
                      };
                      return ListTile(
                        dense: true,
                        leading: Icon(icon, size: 18),
                        title: Text(h.title, overflow: TextOverflow.ellipsis),
                        subtitle: h.subtitle.isNotEmpty ? Text(h.subtitle) : null,
                        onTap: () => _selectHit(h),
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
