import 'dart:convert';

import 'local_date.dart';

enum RecurrenceMode {
  regular,
  afterCompletion;

  static RecurrenceMode fromString(String value) =>
      value == 'afterCompletion' ? RecurrenceMode.afterCompletion : RecurrenceMode.regular;
}

enum RecurrenceFrequency {
  daily,
  weekly,
  monthly,
  yearly;

  static RecurrenceFrequency fromString(String value) {
    return RecurrenceFrequency.values.firstWhere(
      (f) => f.name == value,
      orElse: () => RecurrenceFrequency.daily,
    );
  }
}

/// Choice shown when rescheduling a copy of a regularly repeating task (Things 3.23+).
enum RescheduleChoice {
  makeException,
  updateRule,
}

/// Specifies rules like "3rd Wednesday" (`nth: 3, weekday: 3`) or "last Friday" (`nth: -1, weekday: 5`).
class MonthlyNthWeekday {
  /// 1..5 for Nth occurrence, or -1 for last occurrence in month.
  final int nth;

  /// ISO weekday: 1 = Monday, ..., 7 = Sunday.
  final int weekday;

  const MonthlyNthWeekday({required this.nth, required this.weekday});

  Map<String, dynamic> toJson() => {
        'nth': nth,
        'weekday': weekday,
      };

  factory MonthlyNthWeekday.fromJson(Map<String, dynamic> json) =>
      MonthlyNthWeekday(
        nth: (json['nth'] as num).toInt(),
        weekday: (json['weekday'] as num).toInt(),
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MonthlyNthWeekday && nth == other.nth && weekday == other.weekday;

  @override
  int get hashCode => Object.hash(nth, weekday);
}

/// Repeating rule supporting both Regular schedules and After Completion (Things 3.23 parity).
class RecurrenceRule {
  final RecurrenceMode mode;
  final RecurrenceFrequency frequency;
  final int interval;

  /// ISO weekdays (1=Mon..7=Sun) for `weekly` frequency.
  final List<int> weekdays;

  /// 1..31 or -1 for last day of month (`monthly` frequency).
  final int? monthlyDay;

  /// Optional Nth weekday rule for `monthly` frequency.
  final MonthlyNthWeekday? monthlyNthWeekday;

  /// Optional month (1..12) for `yearly` frequency.
  final int? yearlyMonth;

  /// Optional day (1..31) for `yearly` frequency.
  final int? yearlyDay;

  /// Optional inclusive end date after which no more occurrences are generated.
  final LocalDate? endDate;

  /// If true, generated copies set `deadline = nominalDate`.
  final bool addDeadline;

  /// Shows the copy in Today N days before the nominal date (Things 3 "days earlier").
  final int daysEarlier;

  /// Optional reminder time attached to generated copies.
  final int? reminderHour;
  final int? reminderMinute;

  const RecurrenceRule({
    this.mode = RecurrenceMode.regular,
    this.frequency = RecurrenceFrequency.daily,
    this.interval = 1,
    this.weekdays = const [],
    this.monthlyDay,
    this.monthlyNthWeekday,
    this.yearlyMonth,
    this.yearlyDay,
    this.endDate,
    this.addDeadline = false,
    this.daysEarlier = 0,
    this.reminderHour,
    this.reminderMinute,
  });

  bool get hasReminderTime => reminderHour != null && reminderMinute != null;

  RecurrenceRule copyWith({
    RecurrenceMode? mode,
    RecurrenceFrequency? frequency,
    int? interval,
    List<int>? weekdays,
    int? monthlyDay,
    bool clearMonthlyDay = false,
    MonthlyNthWeekday? monthlyNthWeekday,
    bool clearMonthlyNthWeekday = false,
    int? yearlyMonth,
    bool clearYearlyMonth = false,
    int? yearlyDay,
    bool clearYearlyDay = false,
    LocalDate? endDate,
    bool clearEndDate = false,
    bool? addDeadline,
    int? daysEarlier,
    int? reminderHour,
    int? reminderMinute,
    bool clearReminderTime = false,
  }) {
    return RecurrenceRule(
      mode: mode ?? this.mode,
      frequency: frequency ?? this.frequency,
      interval: interval ?? this.interval,
      weekdays: weekdays ?? this.weekdays,
      monthlyDay: clearMonthlyDay ? null : (monthlyDay ?? this.monthlyDay),
      monthlyNthWeekday: clearMonthlyNthWeekday
          ? null
          : (monthlyNthWeekday ?? this.monthlyNthWeekday),
      yearlyMonth: clearYearlyMonth ? null : (yearlyMonth ?? this.yearlyMonth),
      yearlyDay: clearYearlyDay ? null : (yearlyDay ?? this.yearlyDay),
      endDate: clearEndDate ? null : (endDate ?? this.endDate),
      addDeadline: addDeadline ?? this.addDeadline,
      daysEarlier: daysEarlier ?? this.daysEarlier,
      reminderHour: clearReminderTime ? null : (reminderHour ?? this.reminderHour),
      reminderMinute:
          clearReminderTime ? null : (reminderMinute ?? this.reminderMinute),
    );
  }

  Map<String, dynamic> toJson() => {
        'mode': mode.name,
        'frequency': frequency.name,
        'interval': interval,
        'weekdays': weekdays,
        if (monthlyDay != null) 'monthlyDay': monthlyDay,
        if (monthlyNthWeekday != null)
          'monthlyNthWeekday': monthlyNthWeekday!.toJson(),
        if (yearlyMonth != null) 'yearlyMonth': yearlyMonth,
        if (yearlyDay != null) 'yearlyDay': yearlyDay,
        if (endDate != null) 'endDate': endDate!.toIsoString(),
        'addDeadline': addDeadline,
        'daysEarlier': daysEarlier,
        if (reminderHour != null) 'reminderHour': reminderHour,
        if (reminderMinute != null) 'reminderMinute': reminderMinute,
      };

  String toJsonString() => jsonEncode(toJson());

  factory RecurrenceRule.fromJson(Map<String, dynamic> json) {
    return RecurrenceRule(
      mode: RecurrenceMode.fromString(json['mode'] as String? ?? 'regular'),
      frequency:
          RecurrenceFrequency.fromString(json['frequency'] as String? ?? 'daily'),
      interval: ((json['interval'] as num?)?.toInt() ?? 1).clamp(1, 3650),
      weekdays: ((json['weekdays'] as List<dynamic>?) ?? const [])
          .map((e) => (e as num).toInt())
          .where((d) => d >= 1 && d <= 7)
          .toList()
        ..sort(),
      monthlyDay: (json['monthlyDay'] as num?)?.toInt(),
      monthlyNthWeekday: json['monthlyNthWeekday'] is Map<String, dynamic>
          ? MonthlyNthWeekday.fromJson(
              json['monthlyNthWeekday'] as Map<String, dynamic>,
            )
          : null,
      yearlyMonth: (json['yearlyMonth'] as num?)?.toInt(),
      yearlyDay: (json['yearlyDay'] as num?)?.toInt(),
      endDate: LocalDate.tryParse(json['endDate'] as String?),
      addDeadline: json['addDeadline'] as bool? ?? false,
      daysEarlier: ((json['daysEarlier'] as num?)?.toInt() ?? 0).clamp(0, 365),
      reminderHour: (json['reminderHour'] as num?)?.toInt(),
      reminderMinute: (json['reminderMinute'] as num?)?.toInt(),
    );
  }

  static RecurrenceRule? tryFromJsonString(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      return RecurrenceRule.fromJson(map);
    } catch (_) {
      return null;
    }
  }

  /// Human-readable Japanese summary matching Things 3 labels.
  String describeJa() {
    const weekdayNames = ['月', '火', '水', '木', '金', '土', '日'];
    final buffer = StringBuffer();
    if (mode == RecurrenceMode.afterCompletion) {
      final unit = switch (frequency) {
        RecurrenceFrequency.daily => '日',
        RecurrenceFrequency.weekly => '週間',
        RecurrenceFrequency.monthly => 'か月',
        RecurrenceFrequency.yearly => '年',
      };
      buffer.write('完了後 $interval$unitごと');
    } else {
      switch (frequency) {
        case RecurrenceFrequency.daily:
          buffer.write(interval == 1 ? '毎日' : '$interval日ごと');
          break;
        case RecurrenceFrequency.weekly:
          final prefix = interval == 1 ? '毎週' : '$interval週ごと';
          if (weekdays.isNotEmpty) {
            final days = weekdays.map((d) => weekdayNames[d - 1]).join('・');
            buffer.write('$prefix $days');
          } else {
            buffer.write(prefix);
          }
          break;
        case RecurrenceFrequency.monthly:
          final prefix = interval == 1 ? '毎月' : '$intervalか月ごと ';
          if (monthlyNthWeekday != null) {
            final nthLabel = monthlyNthWeekday!.nth == -1
                ? '最終'
                : '第${monthlyNthWeekday!.nth}';
            final wd = weekdayNames[monthlyNthWeekday!.weekday - 1];
            buffer.write('$prefix$nthLabel$wd曜日');
          } else if (monthlyDay == -1) {
            buffer.write('$prefix月末');
          } else if (monthlyDay != null) {
            buffer.write('$prefix$monthlyDay日');
          } else {
            buffer.write(prefix.trim());
          }
          break;
        case RecurrenceFrequency.yearly:
          final prefix = interval == 1 ? '毎年' : '$interval年ごと ';
          if (yearlyMonth != null && yearlyDay != null) {
            buffer.write('$prefix$yearlyMonth月$yearlyDay日');
          } else {
            buffer.write(prefix.trim());
          }
          break;
      }
    }

    final extras = <String>[];
    if (addDeadline) {
      if (daysEarlier > 0) {
        extras.add('$daysEarlier日前に表示・締切あり');
      } else {
        extras.add('締切あり');
      }
    } else if (daysEarlier > 0) {
      extras.add('$daysEarlier日前に表示');
    }
    if (hasReminderTime) {
      extras.add(
        '${reminderHour!.toString().padLeft(2, '0')}:${reminderMinute!.toString().padLeft(2, '0')}通知',
      );
    }
    if (endDate != null) {
      extras.add('${endDate!.toJapaneseLabel(includeWeekday: false)}まで');
    }
    if (extras.isNotEmpty) {
      buffer.write('（${extras.join('・')}）');
    }
    return buffer.toString();
  }
}
