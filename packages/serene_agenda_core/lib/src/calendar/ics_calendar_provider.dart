import 'dart:io';

import 'package:http/http.dart' as http;

import '../models/calendar_models.dart';
import 'calendar_provider.dart';
import 'ics_parser.dart';

/// Reads events from an HTTPS/HTTP ICS subscription URL or a local `.ics` file.
class IcsCalendarProvider implements CalendarProvider {
  final String sourceId;
  final String displayName;
  final String? url;
  final String? filePath;
  final String? colorHex;
  final http.Client _client;

  IcsCalendarProvider({
    required this.sourceId,
    required this.displayName,
    this.url,
    this.filePath,
    this.colorHex,
    http.Client? client,
  }) : _client = client ?? http.Client();

  @override
  CalendarProviderType get providerType =>
      filePath != null ? CalendarProviderType.icsFile : CalendarProviderType.icsUrl;

  @override
  Future<List<ExternalCalendarInfo>> listCalendars() async {
    return [
      ExternalCalendarInfo(
        externalId: sourceId,
        name: displayName,
        colorHex: colorHex,
      ),
    ];
  }

  @override
  Future<List<CalendarEvent>> fetchEvents({
    required DateTime windowStart,
    required DateTime windowEnd,
    required List<String> calendarIds,
  }) async {
    String content;
    if (filePath != null && filePath!.isNotEmpty) {
      final file = File(filePath!);
      if (!file.existsSync()) {
        throw FileSystemException('ICS file not found', filePath);
      }
      content = await file.readAsString();
    } else if (url != null && url!.isNotEmpty) {
      final normalized = url!.replaceFirst(RegExp(r'^webcal://', caseSensitive: false), 'https://');
      final uri = Uri.parse(normalized);
      if (uri.scheme != 'https' && uri.scheme != 'http') {
        throw ArgumentError('Only http/https/webcal ICS URLs are allowed.');
      }
      final resp = await _client.get(uri);
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        throw HttpException('ICS fetch failed with status ${resp.statusCode}', uri: uri);
      }
      content = resp.body;
    } else {
      throw ArgumentError('Either url or filePath must be configured for IcsCalendarProvider.');
    }

    return IcsParser.parse(
      icsContent: content,
      sourceId: sourceId,
      calendarName: displayName,
      colorHex: colorHex,
      windowStart: windowStart,
      windowEnd: windowEnd,
    );
  }
}
