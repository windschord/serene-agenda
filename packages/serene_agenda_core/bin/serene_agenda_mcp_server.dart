import 'dart:convert';
import 'dart:io';

import 'package:serene_agenda_core/serene_agenda_core.dart';

/// Standalone native MCP stdio server executable (`serene-agenda-mcp`).
///
/// Protocol messages are written strictly to stdout; diagnostics go to stderr.
Future<void> main(List<String> args) async {
  String? dbPath;
  for (var i = 0; i < args.length; i++) {
    if (args[i] == '--db' && i + 1 < args.length) {
      dbPath = args[i + 1];
      i++;
    } else if (args[i] == '--help' || args[i] == '-h') {
      stderr.writeln('Usage: serene-agenda-mcp --db <path-to-serene_agenda.db>');
      stderr.writeln('Optional env: SERENE_AGENDA_DB_KEY=<64-hex-char SQLCipher key>');
      exit(0);
    }
  }

  if (dbPath == null || dbPath.trim().isEmpty) {
    stderr.writeln('Error: --db <path> is required.');
    exit(64);
  }

  final keyHex = Platform.environment['SERENE_AGENDA_DB_KEY'];
  final db = SereneAgendaDatabase.openFile(
    dbPath,
    encryptionKeyHex: (keyHex != null && keyHex.isNotEmpty) ? keyHex : null,
  );
  final repo = SereneAgendaRepository(db);
  final mcp = SereneAgendaMcpServer(repo: repo);

  stderr.writeln('serene-agenda-mcp started on stdio (encrypted=${db.isEncrypted})');

  await for (final line in stdin.transform(utf8.decoder).transform(const LineSplitter())) {
    final trimmed = line.trim();
    if (trimmed.isEmpty) continue;
    try {
      final msg = jsonDecode(trimmed) as Map<String, dynamic>;
      final response = await mcp.handleMessage(msg);
      if (response != null) {
        stdout.writeln(jsonEncode(response));
      }
    } catch (e) {
      stderr.writeln('serene-agenda-mcp parse error: $e');
      stdout.writeln(jsonEncode({
        'jsonrpc': '2.0',
        'id': null,
        'error': {'code': -32700, 'message': 'Parse error'},
      }));
    }
  }

  db.close();
}
