import 'package:material_ui/material_ui.dart';
import 'package:serene_agenda_core/serene_agenda_core.dart';

import '../theme/serene_agenda_theme.dart';

// REQ-0027, REQ-0028: 複数リマインダー時刻およびタスク別カスタムスヌーズ候補の編集ダイアログ
class WhenSelection {
  final ScheduleBucket bucket;
  final LocalDate? startDate;
  final DateTime? reminderAt;
  final List<ReminderScheduleEntry> additionalReminders;
  final List<SnoozeOption> snoozeOptions;
  final bool clearDate;
  final bool clearReminder;
  final bool clearPrimaryReminder;

  const WhenSelection({
    required this.bucket,
    this.startDate,
    this.reminderAt,
    this.additionalReminders = const [],
    this.snoozeOptions = const [],
    this.clearDate = false,
    this.clearReminder = false,
    this.clearPrimaryReminder = false,
  });
}

/// "When" popover with Japanese/English natural language input,
/// quick buckets, calendar date picker, multiple reminder times,
/// and per-task custom snooze options.
class WhenPopoverDialog extends StatefulWidget {
  final LocalDate today;
  final ScheduleBucket initialBucket;
  final LocalDate? initialDate;
  final DateTime? initialReminderAt;
  final List<ReminderScheduleEntry> initialAdditionalReminders;
  final List<SnoozeOption> initialSnoozeOptions;

  const WhenPopoverDialog({
    super.key,
    required this.today,
    required this.initialBucket,
    this.initialDate,
    this.initialReminderAt,
    this.initialAdditionalReminders = const [],
    this.initialSnoozeOptions = const [],
  });

  static Future<WhenSelection?> show(
    BuildContext context, {
    required LocalDate today,
    required ScheduleBucket initialBucket,
    LocalDate? initialDate,
    DateTime? initialReminderAt,
    List<ReminderScheduleEntry> initialAdditionalReminders = const [],
    List<SnoozeOption> initialSnoozeOptions = const [],
  }) {
    return showDialog<WhenSelection>(
      context: context,
      builder: (_) => WhenPopoverDialog(
        today: today,
        initialBucket: initialBucket,
        initialDate: initialDate,
        initialReminderAt: initialReminderAt,
        initialAdditionalReminders: initialAdditionalReminders,
        initialSnoozeOptions: initialSnoozeOptions,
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
  late List<ReminderScheduleEntry> _additionalReminders;
  late List<SnoozeOption> _snoozeOptions;
  ParsedSchedule? _parsedPreview;

  @override
  void initState() {
    super.initState();
    _selectedDate = widget.initialDate ?? widget.today;
    if (widget.initialReminderAt != null) {
      final local = widget.initialReminderAt!.toLocal();
      _reminderTime = TimeOfDay(hour: local.hour, minute: local.minute);
    }
    _additionalReminders = List<ReminderScheduleEntry>.from(
      widget.initialAdditionalReminders,
    );
    _snoozeOptions = List<SnoozeOption>.from(widget.initialSnoozeOptions);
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

  void _addRelativeReminder(int minutes) {
    final entry = ReminderScheduleEntry.relativeMinutes(minutes);
    setState(() {
      // Ensure a base reminder time exists so relative offsets resolve meaningfully.
      _reminderTime ??= const TimeOfDay(hour: 9, minute: 0);
      if (!_additionalReminders.contains(entry)) {
        _additionalReminders.add(entry);
      }
    });
  }

  void _addAbsoluteReminder(TimeOfDay picked) {
    final dt = _selectedDate.toDateTime(picked.hour, picked.minute);
    final entry = ReminderScheduleEntry.absolute(dt);
    setState(() {
      if (!_additionalReminders.contains(entry)) {
        _additionalReminders.add(entry);
      }
    });
  }

  void _addSnoozeOption(SnoozeOption option) {
    setState(() {
      if (!_snoozeOptions.contains(option)) {
        _snoozeOptions.add(option);
      }
    });
  }

  Future<int?> _promptCustomMinutes({required String title, required String hint}) async {
    final controller = TextEditingController();
    final result = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title, style: const TextStyle(fontSize: 15)),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(
            hintText: hint,
            suffixText: '分',
            isDense: true,
            border: const OutlineInputBorder(),
          ),
          onSubmitted: (value) {
            final parsed = int.tryParse(value.trim());
            if (parsed != null && parsed > 0) {
              Navigator.of(ctx).pop(parsed);
            }
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('キャンセル'),
          ),
          FilledButton(
            onPressed: () {
              final parsed = int.tryParse(controller.text.trim());
              if (parsed != null && parsed > 0) {
                Navigator.of(ctx).pop(parsed);
              }
            },
            child: const Text('追加'),
          ),
        ],
      ),
    );
    controller.dispose();
    return result;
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
          additionalReminders: _additionalReminders,
          snoozeOptions: _snoozeOptions,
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
        additionalReminders: _additionalReminders,
        snoozeOptions: _snoozeOptions,
        clearReminder: _reminderTime == null && _additionalReminders.isEmpty,
        clearPrimaryReminder: _reminderTime == null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Flexible(
                child: SingleChildScrollView(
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
                        additionalReminders: _additionalReminders,
                        snoozeOptions: _snoozeOptions,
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
                        reminderAt: _reminderTime != null
                            ? widget.today.toDateTime(_reminderTime!.hour, _reminderTime!.minute)
                            : null,
                        additionalReminders: _additionalReminders,
                        snoozeOptions: _snoozeOptions,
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
                        reminderAt: _reminderTime != null
                            ? widget.today.addDays(1).toDateTime(_reminderTime!.hour, _reminderTime!.minute)
                            : null,
                        additionalReminders: _additionalReminders,
                        snoozeOptions: _snoozeOptions,
                      ),
                    ),
                  ),
                  _QuickChip(
                    icon: Icons.archive_outlined,
                    color: SereneAgendaColors.somedayTan,
                    label: 'いつか',
                    onTap: () => Navigator.of(context).pop(
                      WhenSelection(
                        bucket: ScheduleBucket.someday,
                        clearDate: true,
                        clearReminder: true,
                        additionalReminders: const [],
                        snoozeOptions: _snoozeOptions,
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
                      onPressed: () => setState(() {
                        _reminderTime = null;
                        _additionalReminders.removeWhere(
                          (e) => e.kind == ReminderTimeKind.relativeMinutes,
                        );
                      }),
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
              const SizedBox(height: 6),
              // Additional scheduled reminder times (relative + absolute).
              Row(
                children: [
                  const Icon(Icons.alarm_add, size: 16),
                  const SizedBox(width: 6),
                  const Expanded(
                    child: Text(
                      '追加リマインダー',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                  ),
                  PopupMenuButton<int>(
                    tooltip: '相対時間で追加リマインダーを登録',
                    onSelected: (value) async {
                      if (value == -1) {
                        final custom = await _promptCustomMinutes(
                          title: '追加リマインダー（基準時刻からの分数）',
                          hint: '例: 20',
                        );
                        if (custom != null && mounted) {
                          _addRelativeReminder(custom);
                        }
                      } else {
                        _addRelativeReminder(value);
                      }
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 5, child: Text('+5分')),
                      PopupMenuItem(value: 10, child: Text('+10分')),
                      PopupMenuItem(value: 15, child: Text('+15分')),
                      PopupMenuItem(value: 30, child: Text('+30分')),
                      PopupMenuItem(value: 60, child: Text('+1時間')),
                      PopupMenuItem(value: -1, child: Text('分数を入力...')),
                    ],
                    child: const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                      child: Text(
                        '+相対時間',
                        style: TextStyle(
                          fontSize: 12,
                          color: SereneAgendaColors.inboxBlue,
                        ),
                      ),
                    ),
                  ),
                  TextButton(
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                    ),
                    onPressed: () async {
                      final picked = await showTimePicker(
                        context: context,
                        initialTime: _reminderTime ?? const TimeOfDay(hour: 10, minute: 0),
                      );
                      if (picked != null && mounted) {
                        _addAbsoluteReminder(picked);
                      }
                    },
                    child: const Text('+時刻', style: TextStyle(fontSize: 12)),
                  ),
                ],
              ),
              if (_additionalReminders.isNotEmpty) ...[
                const SizedBox(height: 4),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    for (final entry in _additionalReminders)
                      InputChip(
                        label: Text(entry.labelJa, style: const TextStyle(fontSize: 11.5)),
                        visualDensity: VisualDensity.compact,
                        onDeleted: () => setState(() => _additionalReminders.remove(entry)),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 8),
              // Per-task custom snooze options (relative + timeOfDay/absolute).
              Row(
                children: [
                  const Icon(Icons.snooze, size: 16),
                  const SizedBox(width: 6),
                  const Expanded(
                    child: Text(
                      'スヌーズ候補',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                  ),
                  PopupMenuButton<int>(
                    tooltip: '相対時間でスヌーズ候補を追加',
                    onSelected: (value) async {
                      if (value == -1) {
                        final custom = await _promptCustomMinutes(
                          title: 'スヌーズ候補（分数）',
                          hint: '例: 25',
                        );
                        if (custom != null && mounted) {
                          _addSnoozeOption(SnoozeOption.relativeMinutes(custom));
                        }
                      } else {
                        _addSnoozeOption(SnoozeOption.relativeMinutes(value));
                      }
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 5, child: Text('5分後')),
                      PopupMenuItem(value: 10, child: Text('10分後')),
                      PopupMenuItem(value: 15, child: Text('15分後')),
                      PopupMenuItem(value: 30, child: Text('30分後')),
                      PopupMenuItem(value: 60, child: Text('1時間後')),
                      PopupMenuItem(value: 120, child: Text('2時間後')),
                      PopupMenuItem(value: -1, child: Text('分数を入力...')),
                    ],
                    child: const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                      child: Text(
                        '+相対スヌーズ',
                        style: TextStyle(
                          fontSize: 12,
                          color: SereneAgendaColors.inboxBlue,
                        ),
                      ),
                    ),
                  ),
                  PopupMenuButton<String>(
                    tooltip: '時刻指定でスヌーズ候補を追加',
                    onSelected: (mode) async {
                      final picked = await showTimePicker(
                        context: context,
                        initialTime: const TimeOfDay(hour: 9, minute: 0),
                      );
                      if (picked == null || !mounted) return;
                      if (mode == 'today_tod') {
                        _addSnoozeOption(
                          SnoozeOption.timeOfDay(hour: picked.hour, minute: picked.minute),
                        );
                      } else if (mode == 'tomorrow_tod') {
                        _addSnoozeOption(
                          SnoozeOption.timeOfDay(
                            hour: picked.hour,
                            minute: picked.minute,
                            dayOffset: 1,
                          ),
                        );
                      } else if (mode == 'selected_abs') {
                        _addSnoozeOption(
                          SnoozeOption.absolute(
                            _selectedDate.toDateTime(picked.hour, picked.minute),
                          ),
                        );
                      }
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'today_tod', child: Text('毎日時刻指定 (例: 14:30)')),
                      PopupMenuItem(value: 'tomorrow_tod', child: Text('翌日時刻指定 (例: 翌日 09:00)')),
                      PopupMenuItem(value: 'selected_abs', child: Text('選択日の日時指定')),
                    ],
                    child: const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                      child: Text(
                        '+時刻スヌーズ',
                        style: TextStyle(
                          fontSize: 12,
                          color: SereneAgendaColors.inboxBlue,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              if (_snoozeOptions.isEmpty)
                Text(
                  '既定: 15分後 / 1時間後 / 翌日 09:00',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: Theme.of(context).textTheme.bodySmall?.color,
                  ),
                )
              else ...[
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    for (final option in _snoozeOptions)
                      InputChip(
                        label: Text(option.labelJa, style: const TextStyle(fontSize: 11.5)),
                        visualDensity: VisualDensity.compact,
                        onDeleted: () => setState(() => _snoozeOptions.remove(option)),
                      ),
                  ],
                ),
                if (_snoozeOptions.length > 5)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      'OS通知には先頭5件を反映（アプリ内では全件選択可）',
                      style: TextStyle(
                        fontSize: 11,
                        color: Theme.of(context).textTheme.bodySmall?.color,
                      ),
                    ),
                  ),
              ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(
                      WhenSelection(
                        bucket: ScheduleBucket.anytime,
                        clearDate: true,
                        clearReminder: true,
                        additionalReminders: const [],
                        snoozeOptions: _snoozeOptions,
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
      label: Text(label, style: const TextStyle(fontSize: 12)),
      visualDensity: VisualDensity.compact,
      onPressed: onTap,
    );
  }
}
