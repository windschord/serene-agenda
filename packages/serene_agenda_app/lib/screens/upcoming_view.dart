import 'package:material_ui/material_ui.dart';

import '../state/serene_agenda_controller.dart';
import '../theme/serene_agenda_theme.dart';
import '../widgets/calendar_events_strip.dart';
import '../widgets/progress_pie.dart';
import '../widgets/task_card.dart';

/// Things 3-style Upcoming timeline: next 7 days day-by-day + monthly sections ahead.
class UpcomingView extends StatelessWidget {
  final SereneAgendaController controller;

  const UpcomingView({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final schedule = c.getUpcomingSchedule();
    final subtle = Theme.of(context).textTheme.bodySmall?.color;

    return Padding(
      padding: const EdgeInsets.fromLTRB(36, 28, 36, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.calendar_month_rounded, size: 28, color: SereneAgendaColors.upcomingRed),
              const SizedBox(width: 10),
              Text('Upcoming', style: Theme.of(context).textTheme.headlineMedium),
              const Spacer(),
              IconButton(
                tooltip: 'カレンダーを同期',
                icon: const Icon(Icons.sync, size: 19),
                onPressed: c.syncingCalendars ? null : c.syncAllCalendars,
              ),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: ListView(
              children: [
                for (final day in schedule.days) ...[
                  Padding(
                    padding: const EdgeInsets.only(top: 10, bottom: 4),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Text(
                          '${day.date.day}',
                          style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          day.date.toJapaneseLabel(),
                          style: TextStyle(fontSize: 13, color: subtle, fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 8),
                  if (day.events.isNotEmpty) CalendarEventsStrip(events: day.events, compact: true),
                  for (final p in day.projects)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 8),
                      child: Row(
                        children: [
                          ProgressPie(progress: p.progress.ratio, size: 14),
                          const SizedBox(width: 8),
                          Text('開始プロジェクト: ${p.title}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                        ],
                      ),
                    ),
                  for (final t in day.tasks)
                    TaskCard(key: ValueKey('u_${t.id}'), task: t, controller: c),
                  for (final dt in day.deadlineTasks)
                    TaskCard(key: ValueKey('ud_${dt.id}'), task: dt, controller: c),
                  for (final r in day.projectedRepeats)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3, horizontal: 10),
                      child: Row(
                        children: [
                          const Icon(Icons.repeat, size: 14, color: SereneAgendaColors.repeatingIndigo),
                          const SizedBox(width: 8),
                          Text(
                            '${r.title}${r.isProjectTemplate ? ' (定期PJ)' : ''}',
                            style: TextStyle(fontSize: 13, color: subtle),
                          ),
                          const Spacer(),
                          Text(r.rule.describeJa(), style: TextStyle(fontSize: 11, color: subtle)),
                        ],
                      ),
                    ),
                  const SizedBox(height: 8),
                ],
                if (schedule.months.isNotEmpty) ...[
                  const SizedBox(height: 18),
                  for (final m in schedule.months) ...[
                    Padding(
                      padding: const EdgeInsets.only(top: 10, bottom: 4),
                      child: Text(
                        m.labelJa,
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                      ),
                    ),
                    const Divider(height: 8),
                    for (final t in m.tasks)
                      TaskCard(key: ValueKey('um_${t.id}'), task: t, controller: c),
                    for (final r in m.projectedRepeats)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3, horizontal: 10),
                        child: Row(
                          children: [
                            const Icon(Icons.repeat, size: 14, color: SereneAgendaColors.repeatingIndigo),
                            const SizedBox(width: 8),
                            Text(
                              '${r.appearDate.toJapaneseLabel(includeWeekday: false)}  ${r.title}',
                              style: TextStyle(fontSize: 13, color: subtle),
                            ),
                          ],
                        ),
                      ),
                    const SizedBox(height: 8),
                  ],
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
