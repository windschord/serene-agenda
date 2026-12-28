// REQ-0009: タイムゾーン非依存LocalDate（YYYY-MM-DD）
/// Pure calendar date without time-of-day or timezone offset drift.
///
/// Serialized as ISO-8601 `YYYY-MM-DD`.
class LocalDate implements Comparable<LocalDate> {
  final int year;
  final int month;
  final int day;

  const LocalDate(this.year, this.month, this.day);

  factory LocalDate.today() {
    final now = DateTime.now();
    return LocalDate(now.year, now.month, now.day);
  }

  factory LocalDate.fromDateTime(DateTime dt) {
    return LocalDate(dt.year, dt.month, dt.day);
  }

  /// Parses an ISO date string (`YYYY-MM-DD` or full ISO-8601 timestamp prefix).
  factory LocalDate.parse(String raw) {
    final trimmed = raw.trim();
    final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(trimmed);
    if (match == null) {
      throw FormatException('Invalid LocalDate string: $raw');
    }
    final y = int.parse(match.group(1)!);
    final m = int.parse(match.group(2)!);
    final d = int.parse(match.group(3)!);
    if (m < 1 || m > 12 || d < 1 || d > daysInMonth(y, m)) {
      throw FormatException('Out-of-range LocalDate: $raw');
    }
    return LocalDate(y, m, d);
  }

  static LocalDate? tryParse(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      return LocalDate.parse(raw);
    } on FormatException {
      return null;
    }
  }

  static bool isLeapYear(int year) =>
      (year % 4 == 0 && year % 100 != 0) || (year % 400 == 0);

  static int daysInMonth(int year, int month) {
    switch (month) {
      case 1:
      case 3:
      case 5:
      case 7:
      case 8:
      case 10:
      case 12:
        return 31;
      case 4:
      case 6:
      case 9:
      case 11:
        return 30;
      case 2:
        return isLeapYear(year) ? 29 : 28;
      default:
        throw ArgumentError.value(month, 'month', 'Must be 1..12');
    }
  }

  /// ISO weekday: 1 = Monday, ..., 7 = Sunday.
  int get weekday => DateTime.utc(year, month, day).weekday;

  DateTime toDateTime([int hour = 0, int minute = 0, int second = 0]) =>
      DateTime(year, month, day, hour, minute, second);

  DateTime toUtcDateTime([int hour = 0, int minute = 0, int second = 0]) =>
      DateTime.utc(year, month, day, hour, minute, second);

  String toIsoString() =>
      '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')}';

  /// Returns `YYYY-MM` key used in Upcoming monthly buckets.
  String toYearMonthKey() =>
      '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}';

  /// Returns localized Japanese short label such as `12月27日(日)`.
  String toJapaneseLabel({bool includeWeekday = true}) {
    if (!includeWeekday) return '$month月$day日';
    const weekdays = ['月', '火', '水', '木', '金', '土', '日'];
    return '$month月$day日(${weekdays[weekday - 1]})';
  }

  LocalDate addDays(int days) {
    final dt = DateTime.utc(year, month, day).add(Duration(days: days));
    return LocalDate(dt.year, dt.month, dt.day);
  }

  LocalDate addMonths(int months, {int? preferredDay}) {
    final totalMonths = (year * 12 + (month - 1)) + months;
    final targetYear = totalMonths ~/ 12;
    var targetMonth = (totalMonths % 12) + 1;
    var adjustedYear = targetYear;
    if (targetMonth <= 0) {
      targetMonth += 12;
      adjustedYear -= 1;
    }
    final maxDay = daysInMonth(adjustedYear, targetMonth);
    final rawDay = preferredDay ?? day;
    final clampedDay = rawDay < 1 ? 1 : (rawDay > maxDay ? maxDay : rawDay);
    return LocalDate(adjustedYear, targetMonth, clampedDay);
  }

  LocalDate addYears(int years, {int? preferredDay}) {
    final targetYear = year + years;
    final maxDay = daysInMonth(targetYear, month);
    final rawDay = preferredDay ?? day;
    final clampedDay = rawDay < 1 ? 1 : (rawDay > maxDay ? maxDay : rawDay);
    return LocalDate(targetYear, month, clampedDay);
  }

  int differenceInDays(LocalDate other) {
    final a = DateTime.utc(year, month, day);
    final b = DateTime.utc(other.year, other.month, other.day);
    return a.difference(b).inDays;
  }

  bool isBefore(LocalDate other) => compareTo(other) < 0;
  bool isAfter(LocalDate other) => compareTo(other) > 0;
  bool isOnOrBefore(LocalDate other) => compareTo(other) <= 0;
  bool isOnOrAfter(LocalDate other) => compareTo(other) >= 0;

  bool operator <(LocalDate other) => compareTo(other) < 0;
  bool operator <=(LocalDate other) => compareTo(other) <= 0;
  bool operator >(LocalDate other) => compareTo(other) > 0;
  bool operator >=(LocalDate other) => compareTo(other) >= 0;

  @override
  int compareTo(LocalDate other) {
    if (year != other.year) return year.compareTo(other.year);
    if (month != other.month) return month.compareTo(other.month);
    return day.compareTo(other.day);
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LocalDate &&
          year == other.year &&
          month == other.month &&
          day == other.day;

  @override
  int get hashCode => Object.hash(year, month, day);

  @override
  String toString() => toIsoString();
}
