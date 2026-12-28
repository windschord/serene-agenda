import 'local_date.dart';

enum CalendarProviderType {
  eventkit,
  microsoftGraph,
  caldav,
  icsUrl,
  icsFile;

  static CalendarProviderType fromString(String value) {
    return CalendarProviderType.values.firstWhere(
      (p) => p.name == value,
      orElse: () => CalendarProviderType.icsUrl,
    );
  }

  String get labelJa => switch (this) {
        CalendarProviderType.eventkit => 'Apple カレンダー (EventKit)',
        CalendarProviderType.microsoftGraph => 'Microsoft Outlook (Graph API)',
        CalendarProviderType.caldav => 'CalDAV (iCloud / Nextcloud 等)',
        CalendarProviderType.icsUrl => 'ICS 購読URL',
        CalendarProviderType.icsFile => 'ローカル .ics ファイル',
      };
}

class ExternalCalendarInfo {
  final String externalId;
  final String name;
  final String? colorHex;

  const ExternalCalendarInfo({
    required this.externalId,
    required this.name,
    this.colorHex,
  });

  Map<String, dynamic> toJson() => {
        'externalId': externalId,
        'name': name,
        if (colorHex != null) 'colorHex': colorHex,
      };
}

class CalendarSource {
  final String id;
  final CalendarProviderType provider;
  final String displayName;
  final bool enabled;
  final String? configJson;
  final List<String> selectedCalendarIds;
  final DateTime? lastSyncedAt;
  final String? lastError;

  const CalendarSource({
    required this.id,
    required this.provider,
    required this.displayName,
    this.enabled = true,
    this.configJson,
    this.selectedCalendarIds = const [],
    this.lastSyncedAt,
    this.lastError,
  });

  CalendarSource copyWith({
    String? displayName,
    bool? enabled,
    String? configJson,
    List<String>? selectedCalendarIds,
    DateTime? lastSyncedAt,
    String? lastError,
    bool clearLastError = false,
  }) {
    return CalendarSource(
      id: id,
      provider: provider,
      displayName: displayName ?? this.displayName,
      enabled: enabled ?? this.enabled,
      configJson: configJson ?? this.configJson,
      selectedCalendarIds: selectedCalendarIds ?? this.selectedCalendarIds,
      lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
      lastError: clearLastError ? null : (lastError ?? this.lastError),
    );
  }
}

class CalendarEvent {
  final String id;
  final String sourceId;
  final String externalId;
  final String calendarName;
  final String? colorHex;
  final String title;
  final DateTime startAt;
  final DateTime endAt;
  final bool allDay;
  final String? location;
  final String? notes;

  const CalendarEvent({
    required this.id,
    required this.sourceId,
    required this.externalId,
    this.calendarName = '',
    this.colorHex,
    required this.title,
    required this.startAt,
    required this.endAt,
    this.allDay = false,
    this.location,
    this.notes,
  });

  /// Returns true if this event overlaps the given calendar date in local time.
  bool occursOnDate(LocalDate date) {
    final dayStart = date.toDateTime(0, 0, 0);
    final dayEnd = date.addDays(1).toDateTime(0, 0, 0);
    final localStart = startAt.toLocal();
    final localEnd = endAt.toLocal();
    if (allDay) {
      final startDay = LocalDate(startAt.year, startAt.month, startAt.day);
      var endDay = LocalDate(endAt.year, endAt.month, endAt.day);
      if (endAt.hour == 0 && endAt.minute == 0 && endAt.second == 0 && endDay > startDay) {
        endDay = endDay.addDays(-1);
      }
      return date >= startDay && date <= endDay;
    }
    return localStart.isBefore(dayEnd) && localEnd.isAfter(dayStart);
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'sourceId': sourceId,
        'externalId': externalId,
        'calendarName': calendarName,
        if (colorHex != null) 'colorHex': colorHex,
        'title': title,
        'startAt': startAt.toUtc().toIso8601String(),
        'endAt': endAt.toUtc().toIso8601String(),
        'allDay': allDay,
        if (location != null) 'location': location,
        if (notes != null) 'notes': notes,
      };
}
