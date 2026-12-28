import 'package:serene_agenda_core/serene_agenda_core.dart';
import 'package:material_ui/material_ui.dart';

class RepeatRuleResult {
  final RecurrenceRule rule;
  final LocalDate firstOccurrenceDate;

  const RepeatRuleResult({required this.rule, required this.firstOccurrenceDate});
}

/// Things 3.23-parity repeating rule configuration dialog.
class RepeatRuleDialog extends StatefulWidget {
  final RecurrenceRule? initialRule;
  final LocalDate defaultFirstDate;

  const RepeatRuleDialog({
    super.key,
    this.initialRule,
    required this.defaultFirstDate,
  });

  static Future<RepeatRuleResult?> show(
    BuildContext context, {
    RecurrenceRule? initialRule,
    required LocalDate defaultFirstDate,
  }) {
    return showDialog<RepeatRuleResult>(
      context: context,
      builder: (_) => RepeatRuleDialog(
        initialRule: initialRule,
        defaultFirstDate: defaultFirstDate,
      ),
    );
  }

  @override
  State<RepeatRuleDialog> createState() => _RepeatRuleDialogState();
}

class _RepeatRuleDialogState extends State<RepeatRuleDialog> {
  late RecurrenceMode _mode;
  late RecurrenceFrequency _frequency;
  late int _interval;
  late Set<int> _weekdays;
  late int _monthlyDay;
  late bool _addDeadline;
  late int _daysEarlier;
  late LocalDate _firstDate;
  LocalDate? _endDate;
  TimeOfDay? _reminderTime;

  @override
  void initState() {
    super.initState();
    final r = widget.initialRule;
    _mode = r?.mode ?? RecurrenceMode.regular;
    _frequency = r?.frequency ?? RecurrenceFrequency.weekly;
    _interval = r?.interval ?? 1;
    _weekdays = r?.weekdays.isNotEmpty == true
        ? r!.weekdays.toSet()
        : {widget.defaultFirstDate.weekday};
    _monthlyDay = r?.monthlyDay ?? widget.defaultFirstDate.day;
    _addDeadline = r?.addDeadline ?? false;
    _daysEarlier = r?.daysEarlier ?? 0;
    _firstDate = widget.defaultFirstDate;
    _endDate = r?.endDate;
    if (r?.hasReminderTime == true) {
      _reminderTime = TimeOfDay(hour: r!.reminderHour!, minute: r.reminderMinute!);
    }
  }

  RecurrenceRule _buildRule() {
    return RecurrenceRule(
      mode: _mode,
      frequency: _frequency,
      interval: _interval.clamp(1, 365),
      weekdays: _frequency == RecurrenceFrequency.weekly ? (_weekdays.toList()..sort()) : const [],
      monthlyDay: _frequency == RecurrenceFrequency.monthly ? _monthlyDay : null,
      yearlyMonth: _frequency == RecurrenceFrequency.yearly ? _firstDate.month : null,
      yearlyDay: _frequency == RecurrenceFrequency.yearly ? _firstDate.day : null,
      endDate: _endDate,
      addDeadline: _addDeadline,
      daysEarlier: _daysEarlier.clamp(0, 365),
      reminderHour: _reminderTime?.hour,
      reminderMinute: _reminderTime?.minute,
    );
  }

  @override
  Widget build(BuildContext context) {
    final preview = _buildRule().describeJa();
    const dayLabels = ['月', '火', '水', '木', '金', '土', '日'];

    return AlertDialog(
      title: const Text('定期スケジュール設定'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              SegmentedButton<RecurrenceMode>(
                segments: const [
                  ButtonSegment(value: RecurrenceMode.regular, label: Text('定期的')),
                  ButtonSegment(value: RecurrenceMode.afterCompletion, label: Text('完了後')),
                ],
                selected: {_mode},
                onSelectionChanged: (s) => setState(() => _mode = s.first),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  SizedBox(
                    width: 80,
                    child: DropdownButtonFormField<int>(
                      initialValue: _interval,
                      decoration: const InputDecoration(
                        labelText: '間隔',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                      items: [1, 2, 3, 4, 5, 6, 7, 14, 30]
                          .map((n) => DropdownMenuItem(value: n, child: Text('$n')))
                          .toList(),
                      onChanged: (v) => setState(() => _interval = v ?? 1),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: DropdownButtonFormField<RecurrenceFrequency>(
                      initialValue: _frequency,
                      decoration: const InputDecoration(
                        labelText: '単位',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                      items: const [
                        DropdownMenuItem(value: RecurrenceFrequency.daily, child: Text('日')),
                        DropdownMenuItem(value: RecurrenceFrequency.weekly, child: Text('週間')),
                        DropdownMenuItem(value: RecurrenceFrequency.monthly, child: Text('か月')),
                        DropdownMenuItem(value: RecurrenceFrequency.yearly, child: Text('年')),
                      ],
                      onChanged: (v) => setState(() => _frequency = v ?? RecurrenceFrequency.weekly),
                    ),
                  ),
                ],
              ),
              if (_mode == RecurrenceMode.regular && _frequency == RecurrenceFrequency.weekly) ...[
                const SizedBox(height: 12),
                const Text('曜日を選択', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  children: List.generate(7, (idx) {
                    final wd = idx + 1;
                    final selected = _weekdays.contains(wd);
                    return FilterChip(
                      label: Text(dayLabels[idx]),
                      selected: selected,
                      onSelected: (on) {
                        setState(() {
                          if (on) {
                            _weekdays.add(wd);
                          } else if (_weekdays.length > 1) {
                            _weekdays.remove(wd);
                          }
                        });
                      },
                    );
                  }),
                ),
              ],
              if (_mode == RecurrenceMode.regular && _frequency == RecurrenceFrequency.monthly) ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<int>(
                  initialValue: _monthlyDay,
                  decoration: const InputDecoration(
                    labelText: '毎月の日付',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    ...List.generate(31, (i) => i + 1)
                        .map((d) => DropdownMenuItem(value: d, child: Text('$d日'))),
                    const DropdownMenuItem(value: -1, child: Text('月末')),
                  ],
                  onChanged: (v) => setState(() => _monthlyDay = v ?? 1),
                ),
              ],
              const SizedBox(height: 12),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('締切（Deadline）を自動付与', style: TextStyle(fontSize: 13.5)),
                value: _addDeadline,
                onChanged: (v) => setState(() => _addDeadline = v),
              ),
              Row(
                children: [
                  const Text('何日前に Today に表示:', style: TextStyle(fontSize: 13)),
                  const Spacer(),
                  DropdownButton<int>(
                    value: _daysEarlier,
                    items: [0, 1, 2, 3, 5, 7, 14]
                        .map((d) => DropdownMenuItem(value: d, child: Text(d == 0 ? '当日' : '$d日前')))
                        .toList(),
                    onChanged: (v) => setState(() => _daysEarlier = v ?? 0),
                  ),
                ],
              ),
              Row(
                children: [
                  const Text('次回予定日:', style: TextStyle(fontSize: 13)),
                  const Spacer(),
                  TextButton(
                    onPressed: () async {
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: _firstDate.toDateTime(),
                        firstDate: DateTime(2020),
                        lastDate: DateTime(2035),
                      );
                      if (picked != null) {
                        setState(() => _firstDate = LocalDate.fromDateTime(picked));
                      }
                    },
                    child: Text(_firstDate.toJapaneseLabel()),
                  ),
                ],
              ),
              Row(
                children: [
                  const Text('通知時刻:', style: TextStyle(fontSize: 13)),
                  const Spacer(),
                  if (_reminderTime != null)
                    IconButton(
                      icon: const Icon(Icons.close, size: 16),
                      onPressed: () => setState(() => _reminderTime = null),
                    ),
                  TextButton(
                    onPressed: () async {
                      final picked = await showTimePicker(
                        context: context,
                        initialTime: _reminderTime ?? const TimeOfDay(hour: 9, minute: 0),
                      );
                      if (picked != null) setState(() => _reminderTime = picked);
                    },
                    child: Text(
                      _reminderTime != null
                          ? '${_reminderTime!.hour.toString().padLeft(2, '0')}:${_reminderTime!.minute.toString().padLeft(2, '0')}'
                          : 'なし',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.primaryContainer.withValues(alpha: 0.4),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  preview,
                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('キャンセル'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(
            RepeatRuleResult(rule: _buildRule(), firstOccurrenceDate: _firstDate),
          ),
          child: const Text('保存'),
        ),
      ],
    );
  }
}
