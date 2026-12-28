import 'dart:convert';
import 'dart:io';

import 'mcp_server.dart';

// REQ-0021: 任意ローカルHTTP MCPサーバーの防御制御
/// Opt-in localhost-only HTTP JSON-RPC 2.0 endpoint for local AI clients.
///
/// Security controls:
/// - Bound strictly to `InternetAddress.loopbackIPv4` (`127.0.0.1`)
/// - Requires `Authorization: Bearer <token>` (constant-time comparison)
/// - Rejects non-localhost `Origin` headers to mitigate DNS rebinding / CSRF
class SereneAgendaMcpHttpServer {
  final SereneAgendaMcpServer mcp;
  final String bearerToken;
  HttpServer? _server;

  SereneAgendaMcpHttpServer({
    required this.mcp,
    required this.bearerToken,
  });

  bool get isRunning => _server != null;
  int? get port => _server?.port;

  Future<int> start({int port = 47821}) async {
    if (_server != null) return _server!.port;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
    _server = server;
    server.listen(_handleRequest);
    return server.port;
  }

  Future<void> stop() async {
    final s = _server;
    _server = null;
    if (s != null) {
      await s.close(force: true);
    }
  }

  Future<void> _handleRequest(HttpRequest req) async {
    // Reject cross-origin browser requests from non-localhost origins.
    final origin = req.headers.value('origin');
    if (origin != null && origin.isNotEmpty) {
      final uri = Uri.tryParse(origin);
      final host = uri?.host.toLowerCase() ?? '';
      if (host != '127.0.0.1' && host != 'localhost') {
        req.response
          ..statusCode = HttpStatus.forbidden
          ..headers.contentType = ContentType.json
          ..write(jsonEncode({'error': 'Forbidden origin'}));
        await req.response.close();
        return;
      }
    }

    if (req.method != 'POST' || req.uri.path != '/mcp') {
      req.response
        ..statusCode = HttpStatus.notFound
        ..headers.contentType = ContentType.json
        ..write(jsonEncode({'error': 'Not found'}));
      await req.response.close();
      return;
    }

    final authHeader = req.headers.value(HttpHeaders.authorizationHeader) ?? '';
    final expected = 'Bearer $bearerToken';
    if (bearerToken.isEmpty || !_constantTimeEquals(authHeader, expected)) {
      req.response
        ..statusCode = HttpStatus.unauthorized
        ..headers.contentType = ContentType.json
        ..write(jsonEncode({'error': 'Unauthorized'}));
      await req.response.close();
      return;
    }

    try {
      final body = await utf8.decoder.bind(req).join();
      final decoded = jsonDecode(body) as Map<String, dynamic>;
      final reply = await mcp.handleMessage(decoded);
      req.response.headers.contentType = ContentType.json;
      if (reply == null) {
        req.response.statusCode = HttpStatus.noContent;
      } else {
        req.response.statusCode = HttpStatus.ok;
        req.response.write(jsonEncode(reply));
      }
    } catch (e) {
      req.response
        ..statusCode = HttpStatus.badRequest
        ..headers.contentType = ContentType.json
        ..write(jsonEncode({
          'jsonrpc': '2.0',
          'id': null,
          'error': {'code': -32700, 'message': 'Parse error: $e'},
        }));
    }
    await req.response.close();
  }

  static bool _constantTimeEquals(String a, String b) {
    final ab = utf8.encode(a);
    final bb = utf8.encode(b);
    if (ab.length != bb.length) return false;
    var diff = 0;
    for (var i = 0; i < ab.length; i++) {
      diff |= ab[i] ^ bb[i];
    }
    return diff == 0;
  }
}
