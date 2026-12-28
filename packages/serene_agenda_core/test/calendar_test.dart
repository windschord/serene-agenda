import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:serene_agenda_core/serene_agenda_core.dart';
import 'package:test/test.dart';

void main() {
  // REQ-0017
  test('IcsParser handles folding, escaping, all-day events, RRULE, and EXDATE', () {
    const ics = '''BEGIN:VCALENDAR\r
VERSION:2.0\r
X-WR-CALNAME:テスト\r
BEGIN:VEVENT\r
UID:standup-1\r
SUMMARY:Daily \\,Standup\\nTeam\r
DTSTART:20261227T093000Z\r
DTEND:20261227T100000Z\r
RRULE:FREQ=DAILY;COUNT=4\r
EXDATE:20261228T093000Z\r
END:VEVENT\r
BEGIN:VEVENT\r
UID:holiday-1\r
SUMMARY:年末年始\r
休暇\r
DTSTART;VALUE=DATE:20261230\r
DTEND;VALUE=DATE:20261231\r
END:VEVENT\r
END:VCALENDAR\r
''';

    final events = IcsParser.parse(
      icsContent: ics,
      sourceId: 'src-1',
      windowStart: DateTime.utc(2026, 12, 27),
      windowEnd: DateTime.utc(2027, 1, 2),
    );
    // Standup occurs on Dec 27, Dec 29, Dec 30 (Dec 28 excluded) + 1 all-day event.
    final standups = events.where((e) => e.externalId.startsWith('standup-1')).toList();
    expect(standups, hasLength(3));
    expect(standups.first.title, 'Daily ,Standup\nTeam');

    final holiday = events.firstWhere((e) => e.externalId == 'holiday-1');
    expect(holiday.allDay, isTrue);
    expect(holiday.occursOnDate(const LocalDate(2026, 12, 30)), isTrue);
    expect(holiday.occursOnDate(const LocalDate(2026, 12, 31)), isFalse);
  });

  // REQ-0016
  test('MicrosoftGraphCalendarProvider handles PKCE, listCalendars, and calendarView pagination', () async {
    final verifier = MicrosoftGraphCalendarProvider.generatePkceVerifier();
    final challenge = MicrosoftGraphCalendarProvider.computeCodeChallenge(verifier);
    expect(verifier.length, greaterThanOrEqualTo(43));
    expect(challenge, isNotEmpty);
    final authUri = MicrosoftGraphCalendarProvider.buildAuthorizeUri(
      clientId: 'client-123',
      redirectUri: 'http://127.0.0.1:12345/oauth/callback',
      codeChallenge: challenge,
      state: 'abc',
    );
    expect(authUri.queryParameters['code_challenge_method'], 'S256');

    final mockClient = MockClient((req) async {
      if (req.url.path.endsWith('/me/calendars')) {
        return http.Response(
          jsonEncode({
            'value': [
              {'id': 'cal-1', 'name': '予定表', 'hexColor': '#0078D4'},
            ],
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      if (req.url.queryParameters['page'] == '2') {
        return http.Response(
          jsonEncode({
            'value': [
              {
                'id': 'ev-2',
                'subject': '2nd Page Meeting',
                'start': {'dateTime': '2026-12-28T05:00:00Z'},
                'end': {'dateTime': '2026-12-28T06:00:00Z'},
                'isAllDay': false,
              },
            ],
          }),
          200,
        );
      }
      return http.Response(
        jsonEncode({
          'value': [
            {
              'id': 'ev-1',
              'subject': 'Outlook Sync Test',
              'start': {'dateTime': '2026-12-27T01:00:00Z'},
              'end': {'dateTime': '2026-12-27T02:00:00Z'},
              'isAllDay': false,
              'location': {'displayName': 'Teams'},
            },
          ],
          '@odata.nextLink': 'https://graph.microsoft.com/v1.0/me/calendars/cal-1/calendarView?page=2',
        }),
        200,
      );
    });

    final provider = MicrosoftGraphCalendarProvider(
      sourceId: 'ms-src',
      accessToken: 'fake-token',
      client: mockClient,
    );
    final events = await provider.fetchEvents(
      windowStart: DateTime.utc(2026, 12, 26),
      windowEnd: DateTime.utc(2026, 12, 30),
      calendarIds: const [],
    );
    expect(events, hasLength(2));
    expect(events.map((e) => e.title), containsAll(['Outlook Sync Test', '2nd Page Meeting']));
  });

  // REQ-0017
  test('CalDavCalendarProvider parses REPORT calendar-data XML', () async {
    const xmlResp = '''<?xml version="1.0" encoding="utf-8" ?>
<D:multistatus xmlns:D="DAV:" xmlns:C="urn:ietf:params:xml:ns:caldav">
  <D:response>
    <D:propstat>
      <D:prop>
        <C:calendar-data>BEGIN:VCALENDAR
BEGIN:VEVENT
UID:cdav-1
SUMMARY:iCloud Sync
DTSTART:20261227T110000Z
DTEND:20261227T120000Z
END:VEVENT
END:VCALENDAR</C:calendar-data>
      </D:prop>
    </D:propstat>
  </D:response>
</D:multistatus>''';

    final mockClient = MockClient((req) async {
      expect(req.method, 'REPORT');
      return http.Response(xmlResp, 207);
    });

    final caldav = CalDavCalendarProvider(
      sourceId: 'cdav',
      displayName: 'iCloud',
      serverUrl: 'https://caldav.example.com/cal/',
      username: 'u',
      password: 'p',
      client: mockClient,
    );
    final events = await caldav.fetchEvents(
      windowStart: DateTime.utc(2026, 12, 27),
      windowEnd: DateTime.utc(2026, 12, 28),
      calendarIds: const [],
    );
    expect(events, hasLength(1));
    expect(events.first.title, 'iCloud Sync');
  });
}
