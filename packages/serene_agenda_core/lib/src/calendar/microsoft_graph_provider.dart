import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import '../models/calendar_models.dart';
import 'calendar_provider.dart';

class OAuthTokenResult {
  final String accessToken;
  final String? refreshToken;
  final DateTime expiresAt;

  const OAuthTokenResult({
    required this.accessToken,
    this.refreshToken,
    required this.expiresAt,
  });

  bool get isExpired => DateTime.now().toUtc().isAfter(expiresAt.subtract(const Duration(minutes: 2)));
}

// REQ-0016: Windows向けMicrosoft Graph OAuth 2.0 PKCE連携
/// Microsoft Graph Calendar provider for Windows New Outlook / Microsoft 365
/// with built-in OAuth 2.0 PKCE (S256) loopback helpers.
class MicrosoftGraphCalendarProvider implements CalendarProvider {
  static const String defaultTenant = 'common';
  static const String graphBaseUrl = 'https://graph.microsoft.com/v1.0';
  static const String defaultScopes = 'offline_access Calendars.Read';

  final String sourceId;
  final String accessToken;
  final http.Client _client;

  MicrosoftGraphCalendarProvider({
    required this.sourceId,
    required this.accessToken,
    http.Client? client,
  }) : _client = client ?? http.Client();

  @override
  CalendarProviderType get providerType => CalendarProviderType.microsoftGraph;

  Map<String, String> get _headers => {
        'Authorization': 'Bearer $accessToken',
        'Accept': 'application/json',
        'Prefer': 'outlook.timezone="UTC"',
      };

  @override
  Future<List<ExternalCalendarInfo>> listCalendars() async {
    final uri = Uri.parse('$graphBaseUrl/me/calendars?\$select=id,name,hexColor');
    final resp = await _client.get(uri, headers: _headers);
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw HttpException('Graph listCalendars failed with status ${resp.statusCode}', uri: uri);
    }
    final json = jsonDecode(resp.body) as Map<String, dynamic>;
    final values = (json['value'] as List<dynamic>? ?? const []).cast<Map<String, dynamic>>();
    return values
        .map(
          (c) => ExternalCalendarInfo(
            externalId: c['id'] as String,
            name: c['name'] as String? ?? 'Outlook',
            colorHex: c['hexColor'] as String?,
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
    final targets = calendarIds.isNotEmpty
        ? calendarIds
        : (await listCalendars()).map((c) => c.externalId).toList();

    final events = <CalendarEvent>[];
    for (final calId in targets) {
      Uri? nextUri = Uri.parse(
        '$graphBaseUrl/me/calendars/${Uri.encodeComponent(calId)}/calendarView'
        '?startDateTime=${Uri.encodeQueryComponent(windowStart.toUtc().toIso8601String())}'
        '&endDateTime=${Uri.encodeQueryComponent(windowEnd.toUtc().toIso8601String())}'
        '&\$top=250'
        '&\$select=id,subject,start,end,isAllDay,location,bodyPreview,isCancelled',
      );
      var pageGuard = 0;
      while (nextUri != null && pageGuard < 20) {
        pageGuard++;
        final resp = await _client.get(nextUri, headers: _headers);
        if (resp.statusCode < 200 || resp.statusCode >= 300) {
          throw HttpException('Graph calendarView failed with status ${resp.statusCode}', uri: nextUri);
        }
        final json = jsonDecode(resp.body) as Map<String, dynamic>;
        final items = (json['value'] as List<dynamic>? ?? const []).cast<Map<String, dynamic>>();
        for (final item in items) {
          if (item['isCancelled'] == true) continue;
          final extId = item['id'] as String? ?? '';
          final startMap = item['start'] as Map<String, dynamic>?;
          final endMap = item['end'] as Map<String, dynamic>?;
          if (startMap == null || endMap == null) continue;
          final startAt = _parseGraphDateTime(startMap['dateTime'] as String);
          final endAt = _parseGraphDateTime(endMap['dateTime'] as String);
          final loc = (item['location'] as Map<String, dynamic>?)?['displayName'] as String?;
          final hash = sha256.convert(utf8.encode('$sourceId|$calId|$extId')).toString();
          events.add(
            CalendarEvent(
              id: 'ms_${hash.substring(0, 24)}',
              sourceId: sourceId,
              externalId: extId,
              calendarName: 'Outlook',
              title: item['subject'] as String? ?? '(無題の予定)',
              startAt: startAt,
              endAt: endAt,
              allDay: item['isAllDay'] == true,
              location: (loc != null && loc.isNotEmpty) ? loc : null,
              notes: item['bodyPreview'] as String?,
            ),
          );
        }
        final nextLink = json['@odata.nextLink'] as String?;
        nextUri = nextLink != null ? Uri.parse(nextLink) : null;
      }
    }
    return events;
  }

  static DateTime _parseGraphDateTime(String raw) {
    final normalized = raw.endsWith('Z') ? raw : '${raw}Z';
    return DateTime.parse(normalized).toUtc();
  }

  // ---------------------------------------------------------------------------
  // OAuth 2.0 PKCE (S256) helpers for desktop loopback sign-in
  // ---------------------------------------------------------------------------

  static String generatePkceVerifier() {
    final rng = Random.secure();
    final bytes = List<int>.generate(32, (_) => rng.nextInt(256));
    return base64UrlEncode(bytes).replaceAll('=', '');
  }

  static String computeCodeChallenge(String verifier) {
    final digest = sha256.convert(ascii.encode(verifier));
    return base64UrlEncode(digest.bytes).replaceAll('=', '');
  }

  static Uri buildAuthorizeUri({
    required String clientId,
    required String redirectUri,
    required String codeChallenge,
    required String state,
    String tenant = defaultTenant,
    String scopes = defaultScopes,
  }) {
    return Uri.https(
      'login.microsoftonline.com',
      '/$tenant/oauth2/v2.0/authorize',
      {
        'client_id': clientId,
        'response_type': 'code',
        'redirect_uri': redirectUri,
        'response_mode': 'query',
        'scope': scopes,
        'state': state,
        'code_challenge': codeChallenge,
        'code_challenge_method': 'S256',
      },
    );
  }

  /// Starts a temporary localhost loopback server strictly on `127.0.0.1` to receive
  /// the OAuth authorization code.
  static Future<({HttpServer server, String redirectUri, Future<String> codeFuture})>
      startLoopbackListener({
    required String expectedState,
    Duration timeout = const Duration(minutes: 3),
  }) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final redirectUri = 'http://127.0.0.1:${server.port}/oauth/callback';
    final completer = Completer<String>();
    final timer = Timer(timeout, () {
      if (!completer.isCompleted) {
        completer.completeError(TimeoutException('OAuth loopback timed out.'));
        server.close(force: true);
      }
    });

    server.listen((req) async {
      final params = req.uri.queryParameters;
      if (params['state'] != expectedState) {
        req.response
          ..statusCode = HttpStatus.badRequest
          ..headers.contentType = ContentType.html
          ..write('<h3>Invalid state parameter.</h3>');
        await req.response.close();
        return;
      }
      final err = params['error'];
      final code = params['code'];
      if (err != null) {
        req.response
          ..statusCode = HttpStatus.badRequest
          ..headers.contentType = ContentType.html
          ..write('<h3>Authentication cancelled.</h3>');
        await req.response.close();
        if (!completer.isCompleted) completer.completeError(StateError('OAuth error: $err'));
      } else if (code != null && code.isNotEmpty) {
        req.response
          ..statusCode = HttpStatus.ok
          ..headers.contentType = ContentType.html
          ..write('<html><body><h3>Serene Agenda との連携が完了しました。このタブを閉じてアプリに戻ってください。</h3></body></html>');
        await req.response.close();
        if (!completer.isCompleted) completer.complete(code);
      } else {
        req.response.statusCode = HttpStatus.notFound;
        await req.response.close();
        return;
      }
      timer.cancel();
      await server.close(force: true);
    });

    return (server: server, redirectUri: redirectUri, codeFuture: completer.future);
  }

  static Future<OAuthTokenResult> exchangeCodeForTokens({
    required String clientId,
    required String code,
    required String redirectUri,
    required String codeVerifier,
    String tenant = defaultTenant,
    http.Client? client,
  }) async {
    final httpClient = client ?? http.Client();
    final uri = Uri.https('login.microsoftonline.com', '/$tenant/oauth2/v2.0/token');
    final resp = await httpClient.post(
      uri,
      headers: {'Content-Type': 'application/x-www-form-urlencoded'},
      body: {
        'client_id': clientId,
        'grant_type': 'authorization_code',
        'code': code,
        'redirect_uri': redirectUri,
        'code_verifier': codeVerifier,
        'scope': defaultScopes,
      },
    );
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw HttpException('OAuth token exchange failed: ${resp.statusCode}', uri: uri);
    }
    return _parseTokenResponse(resp.body);
  }

  static Future<OAuthTokenResult> refreshAccessToken({
    required String clientId,
    required String refreshToken,
    String tenant = defaultTenant,
    http.Client? client,
  }) async {
    final httpClient = client ?? http.Client();
    final uri = Uri.https('login.microsoftonline.com', '/$tenant/oauth2/v2.0/token');
    final resp = await httpClient.post(
      uri,
      headers: {'Content-Type': 'application/x-www-form-urlencoded'},
      body: {
        'client_id': clientId,
        'grant_type': 'refresh_token',
        'refresh_token': refreshToken,
        'scope': defaultScopes,
      },
    );
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw HttpException('OAuth token refresh failed: ${resp.statusCode}', uri: uri);
    }
    return _parseTokenResponse(resp.body);
  }

  static OAuthTokenResult _parseTokenResponse(String body) {
    final json = jsonDecode(body) as Map<String, dynamic>;
    final expiresIn = (json['expires_in'] as num?)?.toInt() ?? 3600;
    return OAuthTokenResult(
      accessToken: json['access_token'] as String,
      refreshToken: json['refresh_token'] as String?,
      expiresAt: DateTime.now().toUtc().add(Duration(seconds: expiresIn)),
    );
  }
}
