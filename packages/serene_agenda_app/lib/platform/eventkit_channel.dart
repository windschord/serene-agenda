import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:serene_agenda_core/serene_agenda_core.dart';
import 'dart:convert';

// REQ-0015: macOS EventKit読み取り専用ミラー
/// Read-only macOS Apple Calendar provider backed by native Swift `EventKitBridge`
/// inside `macos/Runner/MainFlutterWindow.swift`.
class EventKitCalendarProvider implements CalendarProvider {
  static const MethodChannel _channel = MethodChannel('dev.windschord.serene_agenda/eventkit');

  final String sourceId;

  const EventKitCalendarProvider({required this.sourceId});

  static bool get isSupported => Platform.isMacOS;

  @override
  CalendarProviderType get providerType => CalendarProviderType.eventkit;

  Future<String> authorizationStatus() async {
    if (!isSupported) return 'unsupported';
    final status = await _channel.invokeMethod<String>('authorizationStatus');
    return status ?? 'unknown';
  }

  Future<bool> requestAccess() async {
    if (!isSupported) return false;
    final granted = await _channel.invokeMethod<bool>('requestAccess');
    return granted ?? false;
  }

  @override
  Future<List<ExternalCalendarInfo>> listCalendars() async {
    if (!isSupported) return const [];
    final raw = await _channel.invokeListMethod<Map<Object?, Object?>>('listCalendars');
    if (raw == null) return const [];
    return raw
        .map(
          (entry) => ExternalCalendarInfo(
            externalId: entry['externalId'] as String? ?? '',
            name: entry['name'] as String? ?? 'Calendar',
            colorHex: entry['colorHex'] as String?,
          ),
        )
        .toList();
  }

  @override
  Future<List<CalendarEvent>> fetchEvents({
    required DateTime windowStart,
    required DateTime windowEnd,
    required List<String> calendarIds,
  }) async {
    if (!isSupported) return const [];
    final raw = await _channel.invokeListMethod<Map<Object?, Object?>>(
      'fetchEvents',
      {
        'startIso': windowStart.toUtc().toIso8601String(),
        'endIso': windowEnd.toUtc().toIso8601String(),
        'calendarIds': calendarIds,
      },
    );
    if (raw == null) return const [];
    return raw.map((entry) {
      final extId = entry['externalId'] as String? ?? '';
      final startAt = DateTime.parse(entry['startAt'] as String);
      final endAt = DateTime.parse(entry['endAt'] as String);
      final hash = sha256.convert(utf8.encode('$sourceId|$extId|${startAt.toUtc().toIso8601String()}')).toString();
      return CalendarEvent(
        id: 'ek_${hash.substring(0, 24)}',
        sourceId: sourceId,
        externalId: extId,
        calendarName: entry['calendarName'] as String? ?? '',
        colorHex: entry['colorHex'] as String?,
        title: entry['title'] as String? ?? '(無題の予定)',
        startAt: startAt,
        endAt: endAt,
        allDay: entry['allDay'] as bool? ?? false,
        location: entry['location'] as String?,
        notes: entry['notes'] as String?,
      );
    }).toList();
  }
}
