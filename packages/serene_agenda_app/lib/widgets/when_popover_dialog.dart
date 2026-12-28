import 'package:serene_agenda_core/serene_agenda_core.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/serene_agenda_theme.dart';

class WhenSelection {
  final ScheduleBucket bucket;
  final LocalDate? startDate;
  final DateTime? reminderAt;
  final bool clearDate;
  final bool clearReminder;

  const WhenSelection({
    required this.bucket,
    this.startDate,
    this.reminderAt,
    this.clearDate = false,
    this.clearReminder = false,
  });
}

/// Things 3-inspired "When" popover with Japanese/English natural language input,
/// quick buckets, calendar date picker, and reminder time picker.
class WhenPopoverDialog extends StatefulWidget {
  final LocalDate today;
  final ScheduleBucket initialBucket;
  final LocalDate? initialDate;
  final DateTime? initialReminderAt;

  const WhenPopoverDialog({
    super.key,
    required this.today,
    required this.initialBucket,
    this.initialDate,
    this.initialReminderAt,
  });

  static Future<WhenSelection?> show(
    BuildContext context, {
    required LocalDate today,
    required ScheduleBucket initialBucket,
    LocalDate? initialDate,
    DateTime? initialReminderAt,
  }) {
    return showDialog<WhenSelection>(
      context: context,
      builder: (_) => WhenPopoverDialog(
        today: today,
        initialBucket: initialBucket,
        initialDate: initialDate,
        initialReminderAt: initialReminderAt,
      ),
    );
  }

  @override
  State<WhenPopoverDialog> createState() => _WhenPopoverDialogState();
}

class _WhenPopoverDialogState extends State<WhenPopoverDialog> {
  final _nlpController = TextEditingController();
  late LocalDate _selectedDate;
  TimeOfDay? _reminderTime;
  ParsedSchedule? _parsedPreview;

  @override
  void initState() {
    super.initState();
    _selectedDate = widget.initialDate ?? widget.today;
    if (widget.initialReminderAt != null) {
      final local = widget.initialReminderAt!.toLocal();
      _reminderTime = TimeOfDay(hour: local.hour, minute: local.minute);
    }
  }

  @override
  void dispose() {
    _nlpController.dispose();
    super.dispose();
  }

  void _onNlpChanged(String value) {
    setState(() {
      _parsedPreview = NaturalDateParser.parse(value, referenceDate: widget.today);
      if (_parsedPreview?.date != null) {
        _selectedDate = _parsedPreview!.date!;
      }
      if (_parsedPreview?.hasTime == true) {
        _reminderTime = TimeOfDay(
          hour: _parsedPreview!.hour!,
          minute: _parsedPreview!.minute!,
        );
      }
    });
  }

  void _submitParsedOrSelected() {
    if (_parsedPreview != null) {
      final p = _parsedPreview!;
      final targetDate = p.date;
      final bucket = p.bucket ??
          (targetDate != null && targetDate.isOnOrBefore(widget.today)
              ? ScheduleBucket.today
              : ScheduleBucket.scheduled);
      Navigator.of(context).pop(
        WhenSelection(
          bucket: bucket,
          startDate: targetDate,
          clearDate: bucket == ScheduleBucket.someday,
          reminderAt: p.toReminderDateTime(widget.today),
        ),
      );
      return;
    }

    final bucket = _selectedDate.isOnOrBefore(widget.today)
        ? ScheduleBucket.today
        : ScheduleBucket.scheduled;
    final reminder = _reminderTime != null
        ? _selectedDate.toDateTime(_reminderTime!.hour, _reminderTime!.minute)
        : null;
    Navigator.of(context).pop(
      WhenSelection(
        bucket: bucket,
        startDate: _selectedDate,
        reminderAt: reminder,
        clearReminder: _reminderTime == null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 372),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _nlpController,
                autofocus: true,
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.auto_awesome, size: 18),
                  hintText: '例: 明日 9時 / 来週月曜 / 1/15',
                  isDense: true,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                ),
                onChanged: _onNlpChanged,
                onSubmitted: (_) => _submitParsedOrSelected(),
              ),
              if (_parsedPreview != null) ...[
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: SereneAgendaColors.inboxBlue.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.schedule, size: 14, color: SereneAgendaColors.inboxBlue),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          '解釈結果: ${_parsedPreview!.describeJa()}',
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            color: SereneAgendaColors.inboxBlue,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  _QuickChip(
                    icon: Icons.star,
                    color: SereneAgendaColors.todayGold,
                    label: '今日',
                    onTap: () => Navigator.of(context).pop(
                      WhenSelection(
                        bucket: ScheduleBucket.today,
                        startDate: widget.today,
                        reminderAt: _reminderTime != null
                            ? widget.today.toDateTime(_reminderTime!.hour, _reminderTime!.minute)
                            : null,
                      ),
                    ),
                  ),
                  _QuickChip(
                    icon: Icons.nights_stay,
                    color: SereneAgendaColors.repeatingIndigo,
                    label: '今夜',
                    onTap: () => Navigator.of(context).pop(
                      WhenSelection(
                        bucket: ScheduleBucket.thisEvening,
                        startDate: widget.today,
                      ),
                    ),
                  ),
                  _QuickChip(
                    icon: Icons.wb_sunny_outlined,
                    color: SereneAgendaColors.upcomingRed,
                    label: '明日',
                    onTap: () => Navigator.of(context).pop(
                      WhenSelection(
                        bucket: ScheduleBucket.scheduled,
                        startDate: widget.today.addDays(1),
                      ),
                    ),
                  ),
                  _QuickChip(
                    icon: Icons.archive_outlined,
                    color: SereneAgendaColors.somedayTan,
                    label: 'いつか',
                    onTap: () => Navigator.of(context).pop(
                      const WhenSelection(
                        bucket: ScheduleBucket.someday,
                        clearDate: true,
                        clearReminder: true,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SizedBox(
                height: 236,
                child: CalendarDatePicker(
                  initialDate: _selectedDate.toDateTime(),
                  firstDate: widget.today.addDays(-365).toDateTime(),
                  lastDate: widget.today.addYears(5).toDateTime(),
                  onDateChanged: (dt) {
                    setState(() {
                      _selectedDate = LocalDate.fromDateTime(dt);
                      _parsedPreview = null;
                    });
                  },
                ),
              ),
              const Divider(height: 12),
              Row(
                children: [
                  const Icon(Icons.notifications_none, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _reminderTime != null
                          ? 'リマインダー: ${_reminderTime!.hour.toString().padLeft(2, '0')}:${_reminderTime!.minute.toString().padLeft(2, '0')}'
                          : 'リマインダーを追加',
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
                  if (_reminderTime != null)
                    IconButton(
                      icon: const Icon(Icons.close, size: 16),
                      tooltip: '通知をクリア',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => setState(() => _reminderTime = null),
                    ),
                  TextButton(
                    onPressed: () async {
                      final picked = await showTimePicker(
                        context: context,
                        initialTime: _reminderTime ?? const TimeOfDay(hour: 9, minute: 0),
                      );
                      if (picked != null) {
                        setState(() => _reminderTime = picked);
                      }
                    },
                    child: Text(_reminderTime != null ? '変更' : '時刻設定'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(
                      const WhenSelection(
                        bucket: ScheduleBucket.anytime,
                        clearDate: true,
                        clearReminder: true,
                      ),
                    ),
                    child: const Text('クリア'),
                  ),
                  FilledButton(
                    onPressed: _submitParsedOrSelected,
                    child: const Text('決定'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _QuickChip extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String label;
  final VoidCallback onTap;

  const _QuickChip({
    required this.icon,
    required this.color,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return ActionChip(
      avatar: Icon(icon, size: 15, color: color),
      label: Text(label, style: const TextStyle(fontSize: 12.5)),
      onPressed: onTap,
      visualDensity: VisualDensity.compact,
    );
  }
}
