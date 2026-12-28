import 'package:crypto/crypto.dart';
import 'dart:convert';

import '../models/calendar_models.dart';
import '../models/local_date.dart';

// REQ-0017: ICS購読・ローカルファイルおよびCalDAV連携
/// Pure-Dart RFC 5545 iCalendar (`.ics`) parser with RRULE expansion.
class IcsParser {
  static List<CalendarEvent> parse({
    required String icsContent,
    required String sourceId,
    required DateTime windowStart,
    required DateTime windowEnd,
    String calendarName = '',
    String? colorHex,
  }) {
    final unfolded = _unfoldLines(icsContent);
    final events = <CalendarEvent>[];

    var inEvent = false;
    final props = <_IcsProp>[];
    String? calName = calendarName.isNotEmpty ? calendarName : null;

    for (final line in unfolded) {
      if (line == 'BEGIN:VEVENT') {
        inEvent = true;
        props.clear();
        continue;
      }
      if (line == 'END:VEVENT') {
        if (inEvent) {
          events.addAll(
            _buildEventsFromProps(
              props: props,
              sourceId: sourceId,
              calendarName: calName ?? 'Calendar',
              colorHex: colorHex,
              windowStart: windowStart,
              windowEnd: windowEnd,
            ),
          );
        }
        inEvent = false;
        props.clear();
        continue;
      }
      if (!inEvent) {
        if (line.startsWith('X-WR-CALNAME:') && (calName == null || calName.isEmpty)) {
          calName = _unescape(line.substring('X-WR-CALNAME:'.length));
        }
        continue;
      }
      final parsed = _parseLine(line);
      if (parsed != null) props.add(parsed);
    }

    return events;
  }

  static List<String> _unfoldLines(String raw) {
    final normalized = raw.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final lines = normalized.split('\n');
    final result = <String>[];
    for (final line in lines) {
      if (line.isEmpty) continue;
      if ((line.startsWith(' ') || line.startsWith('\t')) && result.isNotEmpty) {
        result[result.length - 1] = result.last + line.substring(1);
      } else {
        result.add(line);
      }
    }
    return result;
  }

  static _IcsProp? _parseLine(String line) {
    final colonIdx = line.indexOf(':');
    if (colonIdx <= 0) return null;
    final left = line.substring(0, colonIdx);
    final value = line.substring(colonIdx + 1);
    final parts = left.split(';');
    final name = parts.first.toUpperCase();
    final params = <String, String>{};
    for (final p in parts.skip(1)) {
      final eq = p.indexOf('=');
      if (eq > 0) {
        params[p.substring(0, eq).toUpperCase()] = p.substring(eq + 1);
      }
    }
    return _IcsProp(name: name, params: params, value: value);
  }

  static List<CalendarEvent> _buildEventsFromProps({
    required List<_IcsProp> props,
    required String sourceId,
    required String calendarName,
    required String? colorHex,
    required DateTime windowStart,
    required DateTime windowEnd,
  }) {
    _IcsProp? first(String name) {
      for (final p in props) {
        if (p.name == name) return p;
      }
      return null;
    }

    final startProp = first('DTSTART');
    if (startProp == null) return const [];
    final startParsed = _parseIcsDate(startProp);
    if (startParsed == null) return const [];

    final endProp = first('DTEND');
    final startAt = startParsed.dateTime;
    final allDay = startParsed.allDay;
    DateTime endAt;
    if (endProp != null) {
      final endParsed = _parseIcsDate(endProp);
      endAt = endParsed?.dateTime ?? (allDay ? startAt.add(const Duration(days: 1)) : startAt.add(const Duration(hours: 1)));
    } else {
      endAt = allDay ? startAt.add(const Duration(days: 1)) : startAt.add(const Duration(hours: 1));
    }
    final duration = endAt.difference(startAt);

    final uid = first('UID')?.value ?? '${sourceId}_${startAt.toIso8601String()}_${first('SUMMARY')?.value ?? ''}';
    final title = _unescape(first('SUMMARY')?.value ?? '(無題の予定)');
    final location = first('LOCATION') != null ? _unescape(first('LOCATION')!.value) : null;
    final notes = first('DESCRIPTION') != null ? _unescape(first('DESCRIPTION')!.value) : null;

    final exDates = <LocalDate>{};
    for (final p in props.where((e) => e.name == 'EXDATE')) {
      for (final token in p.value.split(',')) {
        final parsed = _parseIcsDateValue(token.trim(), p.params);
        if (parsed != null) {
          exDates.add(LocalDate.fromDateTime(parsed.dateTime));
        }
      }
    }

    final rruleProp = first('RRULE');
    if (rruleProp == null) {
      if (endAt.isAfter(windowStart) && startAt.isBefore(windowEnd)) {
        return [
          CalendarEvent(
            id: _eventId(sourceId, uid, startAt),
            sourceId: sourceId,
            externalId: uid,
            calendarName: calendarName,
            colorHex: colorHex,
            title: title,
            startAt: startAt,
            endAt: endAt,
            allDay: allDay,
            location: location,
            notes: notes,
          ),
        ];
      }
      return const [];
    }

    return _expandRRule(
      rruleValue: rruleProp.value,
      sourceId: sourceId,
      uid: uid,
      calendarName: calendarName,
      colorHex: colorHex,
      title: title,
      initialStart: startAt,
      duration: duration,
      allDay: allDay,
      location: location,
      notes: notes,
      exDates: exDates,
      windowStart: windowStart,
      windowEnd: windowEnd,
    );
  }

  static List<CalendarEvent> _expandRRule({
    required String rruleValue,
    required String sourceId,
    required String uid,
    required String calendarName,
    required String? colorHex,
    required String title,
    required DateTime initialStart,
    required Duration duration,
    required bool allDay,
    required String? location,
    required String? notes,
    required Set<LocalDate> exDates,
    required DateTime windowStart,
    required DateTime windowEnd,
  }) {
    final map = <String, String>{};
    for (final part in rruleValue.split(';')) {
      final eq = part.indexOf('=');
      if (eq > 0) {
        map[part.substring(0, eq).toUpperCase()] = part.substring(eq + 1);
      }
    }
    final freq = map['FREQ']?.toUpperCase();
    if (freq == null) return const [];
    final interval = (int.tryParse(map['INTERVAL'] ?? '1') ?? 1).clamp(1, 365);
    final count = map['COUNT'] != null ? int.tryParse(map['COUNT']!) : null;
    DateTime? until;
    if (map['UNTIL'] != null) {
      until = _parseIcsDateValue(map['UNTIL']!, const {})?.dateTime;
    }
    final byDays = map['BYDAY']?.split(',').map((e) => e.trim().toUpperCase()).toList() ?? const [];

    final out = <CalendarEvent>[];
    var emitted = 0;
    var guard = 0;
    final startLocal = initialStart;

    void tryAdd(DateTime occStart) {
      if (until != null && occStart.isAfter(until)) return;
      final occDate = LocalDate.fromDateTime(occStart);
      if (exDates.contains(occDate)) return;
      final occEnd = occStart.add(duration);
      if (occEnd.isAfter(windowStart) && occStart.isBefore(windowEnd)) {
        out.add(
          CalendarEvent(
            id: _eventId(sourceId, uid, occStart),
            sourceId: sourceId,
            externalId: '$uid@${occDate.toIsoString()}',
            calendarName: calendarName,
            colorHex: colorHex,
            title: title,
            startAt: occStart,
            endAt: occEnd,
            allDay: allDay,
            location: location,
            notes: notes,
          ),
        );
      }
    }

    if (freq == 'WEEKLY' && byDays.isNotEmpty) {
      final weekdays = byDays
          .map((code) => _icsWeekdayToIso(code.substring(code.length - 2)))
          .whereType<int>()
          .toSet()
          .toList()
        ..sort();
      final baseMonday = LocalDate.fromDateTime(startLocal).addDays(-(startLocal.weekday - 1));
      var weekOffset = 0;
      while (guard < 520) {
        guard++;
        final weekStart = baseMonday.addDays(weekOffset * 7 * interval);
        if (weekStart.toDateTime().isAfter(windowEnd)) break;
        for (final wd in weekdays) {
          final day = weekStart.addDays(wd - 1);
          final occStart = initialStart.isUtc
              ? DateTime.utc(day.year, day.month, day.day, initialStart.hour, initialStart.minute, initialStart.second)
              : DateTime(day.year, day.month, day.day, initialStart.hour, initialStart.minute, initialStart.second);
          if (occStart.isBefore(initialStart)) continue;
          if (until != null && occStart.isAfter(until)) return out;
          emitted++;
          if (count != null && emitted > count) return out;
          tryAdd(occStart);
        }
        weekOffset++;
      }
      return out;
    }

    var cursor = initialStart;
    while (guard < 1000) {
      guard++;
      if (until != null && cursor.isAfter(until)) break;
      if (cursor.isAfter(windowEnd)) break;
      emitted++;
      if (count != null && emitted > count) break;
      tryAdd(cursor);

      switch (freq) {
        case 'DAILY':
          cursor = _shiftDays(cursor, interval);
          break;
        case 'WEEKLY':
          cursor = _shiftDays(cursor, 7 * interval);
          break;
        case 'MONTHLY':
          final nextD = LocalDate.fromDateTime(cursor).addMonths(interval, preferredDay: initialStart.day);
          cursor = initialStart.isUtc
              ? DateTime.utc(nextD.year, nextD.month, nextD.day, initialStart.hour, initialStart.minute, initialStart.second)
              : DateTime(nextD.year, nextD.month, nextD.day, initialStart.hour, initialStart.minute, initialStart.second);
          break;
        case 'YEARLY':
          final nextD = LocalDate.fromDateTime(cursor).addYears(interval, preferredDay: initialStart.day);
          cursor = initialStart.isUtc
              ? DateTime.utc(nextD.year, nextD.month, nextD.day, initialStart.hour, initialStart.minute, initialStart.second)
              : DateTime(nextD.year, nextD.month, nextD.day, initialStart.hour, initialStart.minute, initialStart.second);
          break;
        default:
          return out;
      }
    }
    return out;
  }

  static DateTime _shiftDays(DateTime dt, int days) {
    final d = LocalDate.fromDateTime(dt).addDays(days);
    return dt.isUtc
        ? DateTime.utc(d.year, d.month, d.day, dt.hour, dt.minute, dt.second)
        : DateTime(d.year, d.month, d.day, dt.hour, dt.minute, dt.second);
  }

  static int? _icsWeekdayToIso(String code) {
    return switch (code) {
      'MO' => DateTime.monday,
      'TU' => DateTime.tuesday,
      'WE' => DateTime.wednesday,
      'TH' => DateTime.thursday,
      'FR' => DateTime.friday,
      'SA' => DateTime.saturday,
      'SU' => DateTime.sunday,
      _ => null,
    };
  }

  static _ParsedIcsDate? _parseIcsDate(_IcsProp prop) =>
      _parseIcsDateValue(prop.value.trim(), prop.params);

  static _ParsedIcsDate? _parseIcsDateValue(String raw, Map<String, String> params) {
    if (params['VALUE']?.toUpperCase() == 'DATE' || RegExp(r'^\d{8}$').hasMatch(raw)) {
      final m = RegExp(r'^(\d{4})(\d{2})(\d{2})$').firstMatch(raw);
      if (m == null) return null;
      return _ParsedIcsDate(
        DateTime(int.parse(m.group(1)!), int.parse(m.group(2)!), int.parse(m.group(3)!)),
        allDay: true,
      );
    }
    final m = RegExp(r'^(\d{4})(\d{2})(\d{2})T(\d{2})(\d{2})(\d{2})(Z)?$').firstMatch(raw);
    if (m == null) return null;
    final y = int.parse(m.group(1)!);
    final mo = int.parse(m.group(2)!);
    final d = int.parse(m.group(3)!);
    final h = int.parse(m.group(4)!);
    final min = int.parse(m.group(5)!);
    final s = int.parse(m.group(6)!);
    final isUtc = m.group(7) == 'Z';
    return _ParsedIcsDate(
      isUtc ? DateTime.utc(y, mo, d, h, min, s) : DateTime(y, mo, d, h, min, s),
      allDay: false,
    );
  }

  static String _unescape(String raw) {
    return raw
        .replaceAll(r'\n', '\n')
        .replaceAll(r'\N', '\n')
        .replaceAll(r'\,', ',')
        .replaceAll(r'\;', ';')
        .replaceAll(r'\\', r'\');
  }

  static String _eventId(String sourceId, String uid, DateTime startAt) {
    final hash = sha256.convert(utf8.encode('$sourceId|$uid|${startAt.toUtc().toIso8601String()}')).toString();
    return 'cal_${hash.substring(0, 24)}';
  }
}

class _IcsProp {
  final String name;
  final Map<String, String> params;
  final String value;

  const _IcsProp({required this.name, required this.params, required this.value});
}

class _ParsedIcsDate {
  final DateTime dateTime;
  final bool allDay;

  const _ParsedIcsDate(this.dateTime, {required this.allDay});
}
