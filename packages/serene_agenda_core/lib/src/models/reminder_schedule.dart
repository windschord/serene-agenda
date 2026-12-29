import 'dart:convert';

// REQ-0027, REQ-0028: タスクごとの複数リマインダー時刻およびカスタムスヌーズ候補モデル
enum ReminderTimeKind {
  relativeMinutes,
  absoluteDateTime;

  static ReminderTimeKind fromString(String value) {
    return ReminderTimeKind.values.firstWhere(
      (k) => k.name == value,
      orElse: () => ReminderTimeKind.relativeMinutes,
    );
  }
}

/// An additional scheduled reminder attached to a task.
///
/// Relative entries are resolved against the task's base [reminderAt], while
/// absolute entries fire at a fixed UTC timestamp.
class ReminderScheduleEntry {
  final ReminderTimeKind kind;
  final int? offsetMinutes;
  final DateTime? at;

  ReminderScheduleEntry.relativeMinutes(int minutes)
      : kind = ReminderTimeKind.relativeMinutes,
        offsetMinutes = _validatePositiveMinutes(minutes, 'minutes'),
        at = null;

  ReminderScheduleEntry.absolute(DateTime timestamp)
      : kind = ReminderTimeKind.absoluteDateTime,
        offsetMinutes = null,
        at = timestamp.toUtc();

  static int _validatePositiveMinutes(int value, String name) {
    if (value <= 0) {
      throw RangeError.value(value, name, 'Must be a positive number of minutes');
    }
    return value;
  }

  /// Resolves this entry to a UTC [DateTime].
  ///
  /// Relative entries return `null` when [baseReminderAt] is absent.
  DateTime? resolve({DateTime? baseReminderAt}) {
    return switch (kind) {
      ReminderTimeKind.relativeMinutes =>
        baseReminderAt?.toUtc().add(Duration(minutes: offsetMinutes!)),
      ReminderTimeKind.absoluteDateTime => at!.toUtc(),
    };
  }

  String get labelJa {
    return switch (kind) {
      ReminderTimeKind.relativeMinutes => '+${_formatMinutesJa(offsetMinutes!)}',
      ReminderTimeKind.absoluteDateTime => _formatShortDateTimeJa(at!.toLocal()),
    };
  }

  Map<String, dynamic> toJson() => {
        'kind': kind.name,
        if (offsetMinutes != null) 'offsetMinutes': offsetMinutes,
        if (at != null) 'at': at!.toUtc().toIso8601String(),
      };

  factory ReminderScheduleEntry.fromJson(Map<String, dynamic> json) {
    final kind = ReminderTimeKind.fromString(json['kind'] as String? ?? '');
    if (kind == ReminderTimeKind.absoluteDateTime) {
      final rawAt = json['at'] as String?;
      if (rawAt == null) {
        throw const FormatException('ReminderScheduleEntry.absolute requires "at"');
      }
      return ReminderScheduleEntry.absolute(DateTime.parse(rawAt));
    }
    final minutes = (json['offsetMinutes'] as num?)?.toInt();
    if (minutes == null || minutes <= 0) {
      throw const FormatException(
        'ReminderScheduleEntry.relativeMinutes requires positive "offsetMinutes"',
      );
    }
    return ReminderScheduleEntry.relativeMinutes(minutes);
  }

  static String? encodeList(List<ReminderScheduleEntry> entries) {
    if (entries.isEmpty) return null;
    return jsonEncode(entries.map((e) => e.toJson()).toList());
  }

  static List<ReminderScheduleEntry> decodeList(String? raw) {
    if (raw == null || raw.trim().isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List<dynamic>) return const [];
      final result = <ReminderScheduleEntry>[];
      for (final item in decoded) {
        if (item is Map<String, dynamic>) {
          try {
            result.add(ReminderScheduleEntry.fromJson(item));
          } catch (_) {
            // Skip malformed entries rather than failing task hydration.
          }
        }
      }
      return result;
    } catch (_) {
      return const [];
    }
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is ReminderScheduleEntry &&
            other.kind == kind &&
            other.offsetMinutes == offsetMinutes &&
            other.at == at);
  }

  @override
  int get hashCode => Object.hash(kind, offsetMinutes, at);
}

enum SnoozeOptionKind {
  relativeMinutes,
  timeOfDay,
  absoluteDateTime;

  static SnoozeOptionKind fromString(String value) {
    return SnoozeOptionKind.values.firstWhere(
      (k) => k.name == value,
      orElse: () => SnoozeOptionKind.relativeMinutes,
    );
  }
}

/// A configurable snooze choice attached to a task.
///
/// Supports relative offsets (e.g. 5m, 1h), local time-of-day targets
/// (e.g. 14:30 or tomorrow 09:00), and fixed absolute timestamps.
class SnoozeOption {
  final SnoozeOptionKind kind;
  final int? minutes;
  final int? hour;
  final int? minute;
  final int? dayOffset;
  final DateTime? at;
  final String? customLabel;

  const SnoozeOption._({
    required this.kind,
    this.minutes,
    this.hour,
    this.minute,
    this.dayOffset,
    this.at,
    this.customLabel,
  });

  factory SnoozeOption.relativeMinutes(int minutes, {String? customLabel}) {
    if (minutes <= 0) {
      throw RangeError.value(minutes, 'minutes', 'Must be a positive number of minutes');
    }
    return SnoozeOption._(
      kind: SnoozeOptionKind.relativeMinutes,
      minutes: minutes,
      customLabel: _cleanLabel(customLabel),
    );
  }

  factory SnoozeOption.timeOfDay({
    required int hour,
    required int minute,
    int dayOffset = 0,
    String? customLabel,
  }) {
    if (hour < 0 || hour > 23) {
      throw RangeError.value(hour, 'hour', 'Must be between 0 and 23');
    }
    if (minute < 0 || minute > 59) {
      throw RangeError.value(minute, 'minute', 'Must be between 0 and 59');
    }
    if (dayOffset < 0) {
      throw RangeError.value(dayOffset, 'dayOffset', 'Must be >= 0');
    }
    return SnoozeOption._(
      kind: SnoozeOptionKind.timeOfDay,
      hour: hour,
      minute: minute,
      dayOffset: dayOffset,
      customLabel: _cleanLabel(customLabel),
    );
  }

  factory SnoozeOption.absolute(DateTime timestamp, {String? customLabel}) {
    return SnoozeOption._(
      kind: SnoozeOptionKind.absoluteDateTime,
      at: timestamp.toUtc(),
      customLabel: _cleanLabel(customLabel),
    );
  }

  static String? _cleanLabel(String? value) {
    final trimmed = value?.trim();
    return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }

  /// Default snooze choices used when a task has no custom configuration.
  static const List<SnoozeOption> defaults = [
    SnoozeOption._(kind: SnoozeOptionKind.relativeMinutes, minutes: 15),
    SnoozeOption._(kind: SnoozeOptionKind.relativeMinutes, minutes: 60),
    SnoozeOption._(
      kind: SnoozeOptionKind.timeOfDay,
      hour: 9,
      minute: 0,
      dayOffset: 1,
    ),
  ];

  /// Computes the target UTC snooze timestamp relative to [now].
  DateTime resolveTarget(DateTime now) {
    return switch (kind) {
      SnoozeOptionKind.relativeMinutes =>
        now.toUtc().add(Duration(minutes: minutes!)),
      SnoozeOptionKind.timeOfDay => () {
          final localNow = now.toLocal();
          final offset = dayOffset ?? 0;
          var targetLocal = DateTime(
            localNow.year,
            localNow.month,
            localNow.day + offset,
            hour!,
            minute!,
          );
          if (offset == 0 && !targetLocal.isAfter(localNow)) {
            targetLocal = DateTime(
              localNow.year,
              localNow.month,
              localNow.day + 1,
              hour!,
              minute!,
            );
          }
          return targetLocal.toUtc();
        }(),
      SnoozeOptionKind.absoluteDateTime => at!.toUtc(),
    };
  }

  String get labelJa {
    if (customLabel != null) return customLabel!;
    return switch (kind) {
      SnoozeOptionKind.relativeMinutes => '${_formatMinutesJa(minutes!)}後',
      SnoozeOptionKind.timeOfDay => () {
          final hh = hour!.toString().padLeft(2, '0');
          final mm = minute!.toString().padLeft(2, '0');
          final offset = dayOffset ?? 0;
          if (offset == 0) return '$hh:$mm';
          if (offset == 1) return '翌日 $hh:$mm';
          return '$offset日後 $hh:$mm';
        }(),
      SnoozeOptionKind.absoluteDateTime => _formatShortDateTimeJa(at!.toLocal()),
    };
  }

  String get actionLabelJa => '$labelJaにスヌーズ';

  /// Encodes this option into a compact OS-safe notification action token.
  String encodeActionToken() {
    return switch (kind) {
      SnoozeOptionKind.relativeMinutes => 'rel:$minutes',
      SnoozeOptionKind.timeOfDay =>
        'tod:${dayOffset ?? 0}:${hour!.toString().padLeft(2, '0')}:${minute!.toString().padLeft(2, '0')}',
      SnoozeOptionKind.absoluteDateTime => 'abs:${at!.toUtc().millisecondsSinceEpoch}',
    };
  }

  /// Decodes a token produced by [encodeActionToken], returning `null` if invalid.
  static SnoozeOption? decodeActionToken(String token) {
    final trimmed = token.trim();
    if (trimmed.startsWith('rel:')) {
      final mins = int.tryParse(trimmed.substring(4));
      if (mins == null || mins <= 0) return null;
      return SnoozeOption.relativeMinutes(mins);
    }
    if (trimmed.startsWith('tod:')) {
      final parts = trimmed.substring(4).split(':');
      if (parts.length != 3) return null;
      final offset = int.tryParse(parts[0]);
      final h = int.tryParse(parts[1]);
      final m = int.tryParse(parts[2]);
      if (offset == null || offset < 0) return null;
      if (h == null || h < 0 || h > 23) return null;
      if (m == null || m < 0 || m > 59) return null;
      return SnoozeOption.timeOfDay(hour: h, minute: m, dayOffset: offset);
    }
    if (trimmed.startsWith('abs:')) {
      final ms = int.tryParse(trimmed.substring(4));
      if (ms == null) return null;
      return SnoozeOption.absolute(
        DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true),
      );
    }
    return null;
  }

  Map<String, dynamic> toJson() => {
        'kind': kind.name,
        if (minutes != null) 'minutes': minutes,
        if (hour != null) 'hour': hour,
        if (minute != null) 'minute': minute,
        if (dayOffset != null) 'dayOffset': dayOffset,
        if (at != null) 'at': at!.toUtc().toIso8601String(),
        if (customLabel != null) 'customLabel': customLabel,
      };

  factory SnoozeOption.fromJson(Map<String, dynamic> json) {
    final kind = SnoozeOptionKind.fromString(json['kind'] as String? ?? '');
    final customLabel = json['customLabel'] as String?;
    return switch (kind) {
      SnoozeOptionKind.relativeMinutes => () {
          final mins = (json['minutes'] as num?)?.toInt();
          if (mins == null || mins <= 0) {
            throw const FormatException('SnoozeOption.relativeMinutes requires positive "minutes"');
          }
          return SnoozeOption.relativeMinutes(mins, customLabel: customLabel);
        }(),
      SnoozeOptionKind.timeOfDay => () {
          final h = (json['hour'] as num?)?.toInt();
          final m = (json['minute'] as num?)?.toInt();
          final offset = (json['dayOffset'] as num?)?.toInt() ?? 0;
          if (h == null || m == null) {
            throw const FormatException('SnoozeOption.timeOfDay requires "hour" and "minute"');
          }
          return SnoozeOption.timeOfDay(
            hour: h,
            minute: m,
            dayOffset: offset,
            customLabel: customLabel,
          );
        }(),
      SnoozeOptionKind.absoluteDateTime => () {
          final rawAt = json['at'] as String?;
          if (rawAt == null) {
            throw const FormatException('SnoozeOption.absolute requires "at"');
          }
          return SnoozeOption.absolute(
            DateTime.parse(rawAt),
            customLabel: customLabel,
          );
        }(),
    };
  }

  static String? encodeList(List<SnoozeOption> options) {
    if (options.isEmpty) return null;
    return jsonEncode(options.map((o) => o.toJson()).toList());
  }

  static List<SnoozeOption> decodeList(String? raw) {
    if (raw == null || raw.trim().isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List<dynamic>) return const [];
      final result = <SnoozeOption>[];
      for (final item in decoded) {
        if (item is Map<String, dynamic>) {
          try {
            result.add(SnoozeOption.fromJson(item));
          } catch (_) {
            // Skip malformed entries rather than failing task hydration.
          }
        }
      }
      return result;
    } catch (_) {
      return const [];
    }
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is SnoozeOption &&
            other.kind == kind &&
            other.minutes == minutes &&
            other.hour == hour &&
            other.minute == minute &&
            other.dayOffset == dayOffset &&
            other.at == at &&
            other.customLabel == customLabel);
  }

  @override
  int get hashCode =>
      Object.hash(kind, minutes, hour, minute, dayOffset, at, customLabel);
}

String _formatMinutesJa(int totalMinutes) {
  if (totalMinutes % 1440 == 0) {
    return '${totalMinutes ~/ 1440}日';
  }
  final hours = totalMinutes ~/ 60;
  final mins = totalMinutes % 60;
  if (hours == 0) return '$mins分';
  if (mins == 0) return '$hours時間';
  return '$hours時間$mins分';
}

String _formatShortDateTimeJa(DateTime local) {
  final hh = local.hour.toString().padLeft(2, '0');
  final mm = local.minute.toString().padLeft(2, '0');
  return '${local.month}/${local.day} $hh:$mm';
}
