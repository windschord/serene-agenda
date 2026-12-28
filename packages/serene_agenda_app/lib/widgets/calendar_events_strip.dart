import 'package:serene_agenda_core/serene_agenda_core.dart';
import 'package:material_ui/material_ui.dart';

/// Displays synced read-only calendar events above tasks in Today / Upcoming views.
class CalendarEventsStrip extends StatelessWidget {
  final List<CalendarEvent> events;
  final bool compact;

  const CalendarEventsStrip({
    super.key,
    required this.events,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    if (events.isEmpty) return const SizedBox.shrink();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF1F2430) : const Color(0xFFF6F8FB);
    final border = isDark ? const Color(0xFF2E3545) : const Color(0xFFE5EAF2);

    return Container(
      margin: EdgeInsets.only(bottom: compact ? 8 : 16),
      padding: EdgeInsets.symmetric(
        horizontal: 12,
        vertical: compact ? 6 : 8,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: events.map((ev) {
          final color = _parseHexColor(ev.colorHex) ?? const Color(0xFF2B7CE9);
          final timeLabel = ev.allDay ? '終日' : _formatTimeRange(ev.startAt, ev.endAt);
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(
              children: [
                Container(
                  width: 3.5,
                  height: 16,
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: ev.allDay ? 44 : 92,
                  child: Text(
                    timeLabel,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: Theme.of(context).textTheme.bodySmall?.color,
                    ),
                  ),
                ),
                Expanded(
                  child: Text(
                    ev.title,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
                  ),
                ),
                if (ev.calendarName.isNotEmpty && !compact) ...[
                  const SizedBox(width: 8),
                  Text(
                    ev.calendarName,
                    style: TextStyle(
                      fontSize: 11,
                      color: Theme.of(context).textTheme.bodySmall?.color,
                    ),
                  ),
                ],
              ],
            ),
          );
        }).toList(),
      ),
    );
  }

  static String _formatTimeRange(DateTime start, DateTime end) {
    final s = start.toLocal();
    final e = end.toLocal();
    String fmt(DateTime dt) =>
        '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
    return '${fmt(s)}–${fmt(e)}';
  }

  static Color? _parseHexColor(String? hex) {
    if (hex == null || hex.isEmpty) return null;
    final clean = hex.replaceAll('#', '');
    if (clean.length == 6) {
      final val = int.tryParse('FF$clean', radix: 16);
      if (val != null) return Color(val);
    }
    return null;
  }
}
