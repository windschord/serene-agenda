import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:xml/xml.dart';

import '../models/calendar_models.dart';
import 'calendar_provider.dart';
import 'ics_parser.dart';

// REQ-0017: CalDAV REPORT calendar-query連携
/// Pure-Dart read-only CalDAV provider (compatible with iCloud, Nextcloud, Fastmail, etc.).
class CalDavCalendarProvider implements CalendarProvider {
  final String sourceId;
  final String displayName;
  final String serverUrl;
  final String username;
  final String password;
  final String? colorHex;
  final http.Client _client;

  CalDavCalendarProvider({
    required this.sourceId,
    required this.displayName,
    required this.serverUrl,
    required this.username,
    required this.password,
    this.colorHex,
    http.Client? client,
  }) : _client = client ?? http.Client();

  @override
  CalendarProviderType get providerType => CalendarProviderType.caldav;

  Map<String, String> get _headers => {
        'Authorization': 'Basic ${base64Encode(utf8.encode('$username:$password'))}',
        'Content-Type': 'application/xml; charset=utf-8',
      };

  @override
  Future<List<ExternalCalendarInfo>> listCalendars() async {
    return [
      ExternalCalendarInfo(
        externalId: serverUrl,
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
    final uri = Uri.parse(serverUrl);
    if (uri.scheme != 'https' && uri.scheme != 'http') {
      throw ArgumentError('Only http/https CalDAV URLs are allowed.');
    }

    final startStr = _toCalDavUtc(windowStart);
    final endStr = _toCalDavUtc(windowEnd);
    final body = '''<?xml version="1.0" encoding="utf-8" ?>
<C:calendar-query xmlns:D="DAV:" xmlns:C="urn:ietf:params:xml:ns:caldav">
  <D:prop>
    <D:getetag/>
    <C:calendar-data/>
  </D:prop>
  <C:filter>
    <C:comp-filter name="VCALENDAR">
      <C:comp-filter name="VEVENT">
        <C:time-range start="$startStr" end="$endStr"/>
      </C:comp-filter>
    </C:comp-filter>
  </C:filter>
</C:calendar-query>''';

    final request = http.Request('REPORT', uri)
      ..headers.addAll({..._headers, 'Depth': '1'})
      ..body = body;
    final streamed = await _client.send(request);
    final resp = await http.Response.fromStream(streamed);
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw HttpException('CalDAV REPORT failed with status ${resp.statusCode}', uri: uri);
    }

    final doc = XmlDocument.parse(resp.body);
    final events = <CalendarEvent>[];
    for (final node in doc.descendants.whereType<XmlElement>()) {
      if (node.name.local == 'calendar-data') {
        final ics = node.innerText.trim();
        if (ics.isEmpty) continue;
        events.addAll(
          IcsParser.parse(
            icsContent: ics,
            sourceId: sourceId,
            calendarName: displayName,
            colorHex: colorHex,
            windowStart: windowStart,
            windowEnd: windowEnd,
          ),
        );
      }
    }
    return events;
  }

  static String _toCalDavUtc(DateTime dt) {
    final u = dt.toUtc();
    return '${u.year.toString().padLeft(4, '0')}'
        '${u.month.toString().padLeft(2, '0')}'
        '${u.day.toString().padLeft(2, '0')}T'
        '${u.hour.toString().padLeft(2, '0')}'
        '${u.minute.toString().padLeft(2, '0')}'
        '${u.second.toString().padLeft(2, '0')}Z';
  }
}
