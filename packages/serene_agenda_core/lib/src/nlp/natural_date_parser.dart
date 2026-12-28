import '../models/local_date.dart';
import '../models/task.dart';

class ParsedSchedule {
  final LocalDate? date;
  final int? hour;
  final int? minute;
  final ScheduleBucket? bucket;
  final String matchedText;
  final String remainingText;

  const ParsedSchedule({
    this.date,
    this.hour,
    this.minute,
    this.bucket,
    this.matchedText = '',
    this.remainingText = '',
  });

  bool get hasDate => date != null || bucket != null;
  bool get hasTime => hour != null && minute != null;

  DateTime? toReminderDateTime(LocalDate fallbackToday) {
    if (!hasTime) return null;
    final d = date ?? fallbackToday;
    return d.toDateTime(hour!, minute!);
  }

  String describeJa() {
    final parts = <String>[];
    if (bucket == ScheduleBucket.thisEvening) {
      parts.add('今夜');
    } else if (bucket == ScheduleBucket.someday) {
      parts.add('いつか');
    } else if (date != null) {
      parts.add(date!.toJapaneseLabel());
    }
    if (hasTime) {
      parts.add(
        '${hour!.toString().padLeft(2, '0')}:${minute!.toString().padLeft(2, '0')}',
      );
    }
    return parts.join(' ');
  }
}

// REQ-0009: 開始日と締切の分離および日英自然言語入力
/// Japanese & English natural language date/time parser for When input.
class NaturalDateParser {
  static const Map<String, int> _jaWeekdays = {
    '月': DateTime.monday,
    '火': DateTime.tuesday,
    '水': DateTime.wednesday,
    '木': DateTime.thursday,
    '金': DateTime.friday,
    '土': DateTime.saturday,
    '日': DateTime.sunday,
  };

  static const Map<String, int> _enWeekdays = {
    'mon': DateTime.monday,
    'monday': DateTime.monday,
    'tue': DateTime.tuesday,
    'tues': DateTime.tuesday,
    'tuesday': DateTime.tuesday,
    'wed': DateTime.wednesday,
    'wednesday': DateTime.wednesday,
    'thu': DateTime.thursday,
    'thurs': DateTime.thursday,
    'thursday': DateTime.thursday,
    'fri': DateTime.friday,
    'friday': DateTime.friday,
    'sat': DateTime.saturday,
    'saturday': DateTime.saturday,
    'sun': DateTime.sunday,
    'sunday': DateTime.sunday,
  };

  /// Parses date, bucket, and optional time from [input].
  /// Returns null if nothing schedulable is recognized.
  static ParsedSchedule? parse(String input, {LocalDate? referenceDate}) {
    final today = referenceDate ?? LocalDate.today();
    var working = input.trim();
    if (working.isEmpty) return null;

    LocalDate? parsedDate;
    ScheduleBucket? parsedBucket;
    int? parsedHour;
    int? parsedMinute;
    final matchedTokens = <String>[];

    // Helper to extract and remove first regex match.
    RegExpMatch? consume(RegExp regex) {
      final m = regex.firstMatch(working);
      if (m == null) return null;
      matchedTokens.add(m.group(0)!.trim());
      working = '${working.substring(0, m.start)} ${working.substring(m.end)}'
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      return m;
    }

    // 1. Absolute ISO date: 2026-12-31
    final isoMatch = consume(RegExp(r'\b(\d{4})-(\d{1,2})-(\d{1,2})\b'));
    if (isoMatch != null) {
      final y = int.parse(isoMatch.group(1)!);
      final mo = int.parse(isoMatch.group(2)!);
      final d = int.parse(isoMatch.group(3)!);
      if (mo >= 1 && mo <= 12 && d >= 1 && d <= LocalDate.daysInMonth(y, mo)) {
        parsedDate = LocalDate(y, mo, d);
      }
    }

    // 2. Japanese absolute date: 1月15日
    if (parsedDate == null) {
      final jaAbs = consume(RegExp(r'(\d{1,2})月(\d{1,2})日'));
      if (jaAbs != null) {
        final mo = int.parse(jaAbs.group(1)!);
        final d = int.parse(jaAbs.group(2)!);
        parsedDate = _resolveMonthDay(today, mo, d);
      }
    }

    // 3. Slash date: 12/25
    if (parsedDate == null) {
      final slash = consume(RegExp(r'(?<!\d)(\d{1,2})/(\d{1,2})(?!\d)'));
      if (slash != null) {
        final mo = int.parse(slash.group(1)!);
        final d = int.parse(slash.group(2)!);
        parsedDate = _resolveMonthDay(today, mo, d);
      }
    }

    // 4. Relative Japanese durations: 3日後, 2週間後, 1か月後
    if (parsedDate == null) {
      final relJa = consume(RegExp(r'(\d+)\s*(日後|週間後|週後|か月後|ヶ月後|カ月後|年後)'));
      if (relJa != null) {
        final n = int.parse(relJa.group(1)!);
        final unit = relJa.group(2)!;
        if (unit == '日後') {
          parsedDate = today.addDays(n);
        } else if (unit == '週間後' || unit == '週後') {
          parsedDate = today.addDays(n * 7);
        } else if (unit == '年後') {
          parsedDate = today.addYears(n);
        } else {
          parsedDate = today.addMonths(n);
        }
      }
    }

    // 5. Relative English durations: in 5 days, 17d, 2w, 3mo
    if (parsedDate == null) {
      final relEn = consume(
        RegExp(r'\bin\s+(\d+)\s*(days?|d|weeks?|w|months?|mo|years?|y)\b', caseSensitive: false),
      );
      if (relEn != null) {
        final n = int.parse(relEn.group(1)!);
        final unit = relEn.group(2)!.toLowerCase();
        if (unit.startsWith('d')) {
          parsedDate = today.addDays(n);
        } else if (unit.startsWith('w')) {
          parsedDate = today.addDays(n * 7);
        } else if (unit.startsWith('y')) {
          parsedDate = today.addYears(n);
        } else {
          parsedDate = today.addMonths(n);
        }
      }
    }

    // 6. Japanese named dates
    if (parsedDate == null) {
      if (consume(RegExp(r'(今夜|今晩|今日の夜)')) != null) {
        parsedDate = today;
        parsedBucket = ScheduleBucket.thisEvening;
      } else if (consume(RegExp(r'(明後日|あさって)')) != null) {
        parsedDate = today.addDays(2);
      } else if (consume(RegExp(r'(明日|あした)')) != null) {
        parsedDate = today.addDays(1);
      } else if (consume(RegExp(r'(今日|きょう)')) != null) {
        parsedDate = today;
        parsedBucket = ScheduleBucket.today;
      } else if (consume(RegExp(r'(いつか|そのうち)')) != null) {
        parsedBucket = ScheduleBucket.someday;
      } else if (consume(RegExp(r'月末')) != null) {
        parsedDate = LocalDate(today.year, today.month, LocalDate.daysInMonth(today.year, today.month));
      } else {
        final jaWd = consume(RegExp(r'(来週|今週)?([月火水木金土日])曜?日?'));
        if (jaWd != null) {
          final qualifier = jaWd.group(1);
          final targetWd = _jaWeekdays[jaWd.group(2)!]!;
          if (qualifier == '来週') {
            final nextMonday = today.addDays(8 - today.weekday);
            parsedDate = nextMonday.addDays(targetWd - 1);
          } else {
            var diff = targetWd - today.weekday;
            if (diff <= 0) diff += 7;
            parsedDate = today.addDays(diff);
          }
        } else if (consume(RegExp(r'来週')) != null) {
          parsedDate = today.addDays(8 - today.weekday);
        }
      }
    }

    // 7. English named dates
    if (parsedDate == null && parsedBucket == null) {
      if (consume(RegExp(r'\b(tonight|this\s+evening)\b', caseSensitive: false)) != null) {
        parsedDate = today;
        parsedBucket = ScheduleBucket.thisEvening;
      } else if (consume(RegExp(r'\b(tomorrow|tmr|tom)\b', caseSensitive: false)) != null) {
        parsedDate = today.addDays(1);
      } else if (consume(RegExp(r'\b(today|tod)\b', caseSensitive: false)) != null) {
        parsedDate = today;
        parsedBucket = ScheduleBucket.today;
      } else if (consume(RegExp(r'\bsomeday\b', caseSensitive: false)) != null) {
        parsedBucket = ScheduleBucket.someday;
      } else {
        final enWd = consume(
          RegExp(
            r'\b(?:(next)\s+)?(monday|mon|tuesday|tues|tue|wednesday|wed|thursday|thurs|thu|friday|fri|saturday|sat|sunday|sun)\b',
            caseSensitive: false,
          ),
        );
        if (enWd != null) {
          final isNext = enWd.group(1) != null;
          final targetWd = _enWeekdays[enWd.group(2)!.toLowerCase()]!;
          if (isNext) {
            final nextMonday = today.addDays(8 - today.weekday);
            parsedDate = nextMonday.addDays(targetWd - 1);
          } else {
            var diff = targetWd - today.weekday;
            if (diff <= 0) diff += 7;
            parsedDate = today.addDays(diff);
          }
        } else if (consume(RegExp(r'\bnext\s+week\b', caseSensitive: false)) != null) {
          parsedDate = today.addDays(8 - today.weekday);
        }
      }
    }

    // 8. Time extraction (Japanese 午後2時30分, 9時, 14:30, English 9am, 2:30pm)
    final jaAmPm = consume(RegExp(r'(午前|午後)\s*(\d{1,2})時(?:\s*(\d{1,2})分|半)?'));
    if (jaAmPm != null) {
      final isPm = jaAmPm.group(1) == '午後';
      var h = int.parse(jaAmPm.group(2)!);
      final rawMin = jaAmPm.group(0)!.endsWith('半')
          ? 30
          : (jaAmPm.group(3) != null ? int.parse(jaAmPm.group(3)!) : 0);
      if (isPm && h < 12) h += 12;
      if (!isPm && h == 12) h = 0;
      if (h >= 0 && h <= 23 && rawMin >= 0 && rawMin <= 59) {
        parsedHour = h;
        parsedMinute = rawMin;
      }
    } else {
      final jaTime = consume(RegExp(r'(\d{1,2})時(?:\s*(\d{1,2})分|半)?'));
      if (jaTime != null) {
        final h = int.parse(jaTime.group(1)!);
        final rawMin = jaTime.group(0)!.endsWith('半')
            ? 30
            : (jaTime.group(2) != null ? int.parse(jaTime.group(2)!) : 0);
        if (h >= 0 && h <= 23 && rawMin >= 0 && rawMin <= 59) {
          parsedHour = h;
          parsedMinute = rawMin;
        }
      } else {
        final en12 = consume(RegExp(r'\b(\d{1,2})(?::(\d{2}))?\s*(am|pm|a|p)\b', caseSensitive: false));
        if (en12 != null) {
          var h = int.parse(en12.group(1)!);
          final m = en12.group(2) != null ? int.parse(en12.group(2)!) : 0;
          final ampm = en12.group(3)!.toLowerCase();
          if (ampm.startsWith('p') && h < 12) h += 12;
          if (ampm.startsWith('a') && h == 12) h = 0;
          if (h >= 0 && h <= 23 && m >= 0 && m <= 59) {
            parsedHour = h;
            parsedMinute = m;
          }
        } else {
          final colon24 = consume(RegExp(r'\b([01]?\d|2[0-3]):([0-5]\d)\b'));
          if (colon24 != null) {
            parsedHour = int.parse(colon24.group(1)!);
            parsedMinute = int.parse(colon24.group(2)!);
          }
        }
      }
    }

    if (parsedDate == null && parsedBucket == null && parsedHour == null) {
      return null;
    }

    if (parsedBucket == null && parsedDate != null) {
      parsedBucket = parsedDate.isOnOrBefore(today)
          ? ScheduleBucket.today
          : ScheduleBucket.scheduled;
    }
    if (parsedDate == null && parsedHour != null && parsedBucket == null) {
      parsedDate = today;
      parsedBucket = ScheduleBucket.today;
    }

    return ParsedSchedule(
      date: parsedDate,
      hour: parsedHour,
      minute: parsedMinute,
      bucket: parsedBucket,
      matchedText: matchedTokens.join(' '),
      remainingText: working,
    );
  }

  static LocalDate? _resolveMonthDay(LocalDate today, int month, int day) {
    if (month < 1 || month > 12) return null;
    var year = today.year;
    if (day < 1 || day > LocalDate.daysInMonth(year, month)) {
      // Check next year for Feb 29
      if (month == 2 && day == 29 && LocalDate.isLeapYear(year + 1)) {
        return LocalDate(year + 1, 2, 29);
      }
      return null;
    }
    var candidate = LocalDate(year, month, day);
    if (candidate.isBefore(today)) {
      year += 1;
      final clampedDay = day.clamp(1, LocalDate.daysInMonth(year, month));
      candidate = LocalDate(year, month, clampedDay);
    }
    return candidate;
  }
}
