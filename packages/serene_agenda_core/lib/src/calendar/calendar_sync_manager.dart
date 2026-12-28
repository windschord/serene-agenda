import '../db/serene_agenda_repository.dart';
import '../models/calendar_models.dart';
import '../models/local_date.dart';
import 'calendar_provider.dart';

/// Factory returning a live [CalendarProvider] for a configured [CalendarSource].
typedef CalendarProviderFactory = Future<CalendarProvider?> Function(CalendarSource source);

/// Coordinates calendar synchronization into local encrypted SQLite storage.
class CalendarSyncManager {
  final SereneAgendaRepository repo;
  final CalendarProviderFactory providerFactory;

  const CalendarSyncManager({
    required this.repo,
    required this.providerFactory,
  });

  /// Syncs every enabled [CalendarSource] over `[today - 1d, today + daysAhead]`.
  Future<Map<String, String?>> syncAll({
    LocalDate? today,
    int daysAhead = 60,
  }) async {
    final d = today ?? LocalDate.today();
    final windowStart = d.addDays(-1).toDateTime(0, 0, 0);
    final windowEnd = d.addDays(daysAhead).toDateTime(23, 59, 59);
    final results = <String, String?>{};

    for (final source in repo.listCalendarSources()) {
      if (!source.enabled) continue;
      results[source.id] = await syncSource(
        source,
        windowStart: windowStart,
        windowEnd: windowEnd,
      );
    }
    return results;
  }

  /// Syncs one [CalendarSource] and returns null on success or an error message.
  Future<String?> syncSource(
    CalendarSource source, {
    required DateTime windowStart,
    required DateTime windowEnd,
  }) async {
    try {
      final provider = await providerFactory(source);
      if (provider == null) {
        final msg = 'この環境では ${source.provider.labelJa} を利用できません。';
        repo.upsertCalendarSource(source.copyWith(lastError: msg));
        return msg;
      }
      final events = await provider.fetchEvents(
        windowStart: windowStart,
        windowEnd: windowEnd,
        calendarIds: source.selectedCalendarIds,
      );
      repo.replaceCalendarEventsInWindow(
        sourceId: source.id,
        windowStart: windowStart,
        windowEnd: windowEnd,
        events: events,
      );
      repo.upsertCalendarSource(
        source.copyWith(
          lastSyncedAt: DateTime.now().toUtc(),
          clearLastError: true,
        ),
      );
      return null;
    } catch (e) {
      final msg = e.toString();
      repo.upsertCalendarSource(source.copyWith(lastError: msg));
      return msg;
    }
  }
}
