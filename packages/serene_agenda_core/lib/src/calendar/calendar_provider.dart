import '../models/calendar_models.dart';

/// Unified read-only calendar provider interface across macOS EventKit,
/// Windows Microsoft Graph (New Outlook), CalDAV, and ICS feeds.
abstract interface class CalendarProvider {
  CalendarProviderType get providerType;

  Future<List<ExternalCalendarInfo>> listCalendars();

  Future<List<CalendarEvent>> fetchEvents({
    required DateTime windowStart,
    required DateTime windowEnd,
    required List<String> calendarIds,
  });
}
