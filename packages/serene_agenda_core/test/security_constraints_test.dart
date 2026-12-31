import 'dart:io';

import 'package:serene_agenda_core/serene_agenda_core.dart';
import 'package:test/test.dart';

const Set<String> _forbiddenNodeNames = {
  'package.json',
  'package-lock.json',
  'yarn.lock',
  'pnpm-lock.yaml',
  'node_modules',
};

const Set<String> _skipDirs = {
  '.git',
  'graphify-out',
  'build',
};

const List<String> _forbiddenWebViewPackages = [
  'webview_flutter',
  'flutter_inappwebview',
  'webview_windows',
  'desktop_webview_window',
  'webview_cef',
  'flutter_js',
];

// Audited structural non-bindable SQLite expressions (exact raw Dart literal contents).
const Map<String, Set<String>> _expectedAllowlist = {
  'serene_agenda_database.dart': {
    r"PRAGMA key = '$encryptionKeyHex';",
    r'PRAGMA table_info($table);',
    r'ALTER TABLE $table ADD COLUMN sync_version INTEGER NOT NULL DEFAULT 1;',
  },
  'serene_agenda_repository.dart': {
    r"SELECT * FROM projects WHERE ${where.join(' AND ')} ORDER BY sort_order ASC, created_at ASC;",
    r'UPDATE tasks SET $col = ?, updated_at = ? WHERE id = ?;',
    r'SELECT COALESCE(MAX(sort_order), -1) + 1 AS n FROM $table;',
  },
};

Directory _findRepoRoot() {
  var dir = Directory.current.absolute;
  while (true) {
    final specFile = File('${dir.path}/spec/requirements.cue');
    final corePubspec = File('${dir.path}/packages/serene_agenda_core/pubspec.yaml');
    if (specFile.existsSync() && corePubspec.existsSync()) {
      return dir;
    }
    final parent = dir.parent;
    if (parent.path == dir.path) {
      throw StateError('Could not locate repository root from ${Directory.current.path}');
    }
    dir = parent;
  }
}

List<String> _scanNodeArtifactPaths(Iterable<String> relativePaths) {
  final violations = <String>[];
  for (final rel in relativePaths) {
    final segments = rel.split('/');
    if (segments.any(_forbiddenNodeNames.contains)) {
      violations.add(rel);
    }
  }
  return violations;
}

List<String> _collectRepoRelativePaths(Directory root) {
  final paths = <String>[];
  void walk(Directory dir, String prefix) {
    for (final entity in dir.listSync(followLinks: false)) {
      final name = entity.uri.pathSegments.where((s) => s.isNotEmpty).last;
      if (entity is Directory && _skipDirs.contains(name)) {
        continue;
      }
      final rel = prefix.isEmpty ? name : '$prefix/$name';
      paths.add(rel);
      if (entity is Directory) {
        walk(entity, rel);
      }
    }
  }

  walk(root, '');
  return paths;
}

List<String> _scanPubspecContent(
  String relPath,
  String content, {
  required bool forbidSqlite3FlutterLibs,
}) {
  final violations = <String>[];
  final lines = content.split('\n');
  for (var i = 0; i < lines.length; i++) {
    final withoutComment = lines[i].split('#').first;
    final trimmed = withoutComment.trim();
    if (trimmed.isEmpty) continue;
    for (final pkg in _forbiddenWebViewPackages) {
      if (RegExp('^$pkg\\s*:').hasMatch(trimmed)) {
        violations.add('$relPath:${i + 1}: forbidden WebView/JS package "$pkg"');
      }
    }
    if (forbidSqlite3FlutterLibs && RegExp(r'^sqlite3_flutter_libs\s*:').hasMatch(trimmed)) {
      violations.add('$relPath:${i + 1}: forbidden package "sqlite3_flutter_libs"');
    }
  }
  return violations;
}

final List<({RegExp pattern, String reason})> _deprecatedActionPinPatterns = [
  (
    pattern: RegExp(r'\bactions/checkout@v[1-4](?:\.|\b)'),
    reason: 'Use actions/checkout@v7 (Node 24)',
  ),
  (
    pattern: RegExp(r'\bactions/upload-artifact@v[1-4](?:\.|\b)'),
    reason: 'Use actions/upload-artifact@v7 (Node 24)',
  ),
  (
    pattern: RegExp(r'\bactions/setup-python@v[1-5](?:\.|\b)'),
    reason: 'Use actions/setup-python@v7 (Node 24)',
  ),
  (
    pattern: RegExp(r'\bcue-lang/setup-cue@v1(?:\.|\b)'),
    reason: 'Use cue-lang/setup-cue@v2.0.0 (Node 24)',
  ),
  (
    pattern: RegExp(r'\bgoogleapis/release-please-action@v[1-4](?:\.|\b)'),
    reason: 'Use googleapis/release-please-action@v5 (Node 24)',
  ),
  (
    pattern: RegExp(r'\bgithub/codeql-action/[a-z-]+@v[1-3](?:\.|\b)'),
    reason: 'Use github/codeql-action/*@v4 (Node 24)',
  ),
];

List<String> _scanWorkflowActionPins(String relPath, String content) {
  final violations = <String>[];
  final lines = content.split('\n');
  for (var i = 0; i < lines.length; i++) {
    final trimmed = lines[i].trimLeft();
    if (trimmed.startsWith('#')) continue;
    final withoutComment = lines[i].split('#').first;
    for (final entry in _deprecatedActionPinPatterns) {
      if (entry.pattern.hasMatch(withoutComment)) {
        violations.add('$relPath:${i + 1}: deprecated Node.js 20 action pin (${entry.reason})');
      }
    }
  }
  return violations;
}

class _ParsedDartString {
  final String content;
  final int endIndex; // index right after closing quote(s)
  final bool hasInterpolation;

  const _ParsedDartString({
    required this.content,
    required this.endIndex,
    required this.hasInterpolation,
  });
}

_ParsedDartString? _readDartStringLiteral(String src, int start) {
  var i = start;
  var isRaw = false;
  if (i < src.length && (src[i] == 'r' || src[i] == 'R')) {
    if (i + 1 < src.length && (src[i + 1] == "'" || src[i + 1] == '"')) {
      isRaw = true;
      i++;
    } else {
      return null;
    }
  }
  if (i >= src.length || (src[i] != "'" && src[i] != '"')) {
    return null;
  }
  final quote = src[i];
  final isTriple = i + 2 < src.length && src[i + 1] == quote && src[i + 2] == quote;
  final delimLen = isTriple ? 3 : 1;
  i += delimLen;

  final buf = StringBuffer();
  var hasInterpolation = false;
  while (i < src.length) {
    if (!isRaw && src[i] == r'\') {
      if (i + 1 < src.length) {
        buf.write(src[i]);
        buf.write(src[i + 1]);
        i += 2;
        continue;
      }
    }
    if (!isRaw && src[i] == r'$') {
      hasInterpolation = true;
      if (i + 1 < src.length && src[i + 1] == '{') {
        buf.write(r'${');
        i += 2;
        var braceDepth = 1;
        while (i < src.length && braceDepth > 0) {
          final ch = src[i];
          if (ch == "'" || ch == '"') {
            final nested = _readDartStringLiteral(src, i);
            if (nested != null) {
              buf.write(src.substring(i, nested.endIndex));
              i = nested.endIndex;
              continue;
            }
          } else if (ch == '{') {
            braceDepth++;
          } else if (ch == '}') {
            braceDepth--;
          }
          buf.write(ch);
          i++;
        }
        continue;
      }
      buf.write(src[i]);
      i++;
      continue;
    }
    final closes = isTriple
        ? (i + 2 < src.length && src[i] == quote && src[i + 1] == quote && src[i + 2] == quote)
        : src[i] == quote;
    if (closes) {
      return _ParsedDartString(
        content: buf.toString(),
        endIndex: i + delimLen,
        hasInterpolation: hasInterpolation,
      );
    }
    buf.write(src[i]);
    i++;
  }
  return null;
}

int _skipWsAndComments(String src, int start) {
  var i = start;
  while (i < src.length) {
    final ch = src[i];
    if (ch == ' ' || ch == '\t' || ch == '\r' || ch == '\n') {
      i++;
      continue;
    }
    if (ch == '/' && i + 1 < src.length && src[i + 1] == '/') {
      i += 2;
      while (i < src.length && src[i] != '\n') {
        i++;
      }
      continue;
    }
    if (ch == '/' && i + 1 < src.length && src[i + 1] == '*') {
      i += 2;
      while (i + 1 < src.length && !(src[i] == '*' && src[i + 1] == '/')) {
        i++;
      }
      i += 2;
      continue;
    }
    break;
  }
  return i;
}

int _lineNumberAt(String src, int offset) {
  var line = 1;
  for (var i = 0; i < offset && i < src.length; i++) {
    if (src[i] == '\n') line++;
  }
  return line;
}

List<String> _findDoubleQuotedSqlTokens(String sql) {
  final hits = <String>[];
  var i = 0;
  while (i < sql.length) {
    final ch = sql[i];
    if (ch == '-' && i + 1 < sql.length && sql[i + 1] == '-') {
      i += 2;
      while (i < sql.length && sql[i] != '\n') {
        i++;
      }
      continue;
    }
    if (ch == '/' && i + 1 < sql.length && sql[i + 1] == '*') {
      i += 2;
      while (i + 1 < sql.length && !(sql[i] == '*' && sql[i + 1] == '/')) {
        i++;
      }
      i += 2;
      continue;
    }
    if (ch == "'") {
      i++;
      while (i < sql.length) {
        if (sql[i] == "'") {
          if (i + 1 < sql.length && sql[i + 1] == "'") {
            i += 2;
            continue;
          }
          i++;
          break;
        }
        i++;
      }
      continue;
    }
    if (ch == '"') {
      final start = i;
      i++;
      while (i < sql.length && sql[i] != '"') {
        i++;
      }
      final end = i < sql.length ? i + 1 : sql.length;
      hits.add(sql.substring(start, end));
      i = end;
      continue;
    }
    i++;
  }
  return hits;
}

List<String> _auditAppSettingsSource(String relPath, String content) {
  final violations = <String>[];
  final isRepo = relPath.endsWith('packages/serene_agenda_core/lib/src/db/serene_agenda_repository.dart');
  final isSchema = relPath.endsWith('packages/serene_agenda_core/lib/src/db/schema.dart');

  const appSettingsTarget =
      r'(?:(?:\[[^\]]+\]|`[^`]+`|"[^"]+"|[A-Za-z_][A-Za-z0-9_]*)\s*\.\s*)?'
      r'(?:\[app_settings\]|`app_settings`|"app_settings"|app_settings(?![A-Za-z0-9_]))';

  if (!isRepo && !isSchema) {
    final directSql = RegExp(
      r'(INSERT\s+(OR\s+\w+\s+)?INTO|REPLACE\s+INTO|UPDATE(?:\s+OR\s+\w+)?|DELETE\s+FROM|CREATE\s+TABLE(?:\s+IF\s+NOT\s+EXISTS)?)\s+' +
          appSettingsTarget,
      caseSensitive: false,
    );
    if (directSql.hasMatch(content)) {
      violations.add('$relPath: direct SQL write/DDL referencing app_settings outside repository');
    }
  } else if (isSchema) {
    final nonDdl = RegExp(
      r'(INSERT\s+(OR\s+\w+\s+)?INTO|REPLACE\s+INTO|UPDATE(?:\s+OR\s+\w+)?|DELETE\s+FROM)\s+' +
          appSettingsTarget,
      caseSensitive: false,
    );
    if (nonDdl.hasMatch(content)) {
      violations.add('$relPath: unexpected DML referencing app_settings in schema.dart');
    }
  }

  var i = 0;
  final callRe = RegExp(r'\bsetSetting\s*\(');
  while (i < content.length) {
    // Skip comments and string literals while scanning.
    if (content[i] == '/' && i + 1 < content.length && content[i + 1] == '/') {
      i += 2;
      while (i < content.length && content[i] != '\n') {
        i++;
      }
      continue;
    }
    if (content[i] == '/' && i + 1 < content.length && content[i + 1] == '*') {
      i += 2;
      while (i + 1 < content.length && !(content[i] == '*' && content[i + 1] == '/')) {
        i++;
      }
      i += 2;
      continue;
    }
    if (content[i] == "'" || content[i] == '"' || ((content[i] == 'r' || content[i] == 'R') && i + 1 < content.length && (content[i + 1] == "'" || content[i + 1] == '"'))) {
      final lit = _readDartStringLiteral(content, i);
      if (lit != null) {
        i = lit.endIndex;
        continue;
      }
    }

    final match = callRe.matchAsPrefix(content, i);
    if (match != null) {
      final prefixStart = (i - 12).clamp(0, i);
      final prefix = content.substring(prefixStart, i);
      final isDeclaration = RegExp(r'\bvoid\s+$').hasMatch(prefix);
      if (!isDeclaration) {
        final line = _lineNumberAt(content, i);
        final argStart = _skipWsAndComments(content, match.end);
        final lit = _readDartStringLiteral(content, argStart);
        if (lit == null || lit.hasInterpolation) {
          violations.add('$relPath:$line: setSetting key must be a static non-interpolated string literal');
        } else {
          final afterLit = _skipWsAndComments(content, lit.endIndex);
          if (afterLit >= content.length || content[afterLit] != ',') {
            violations.add('$relPath:$line: setSetting key expression must not concatenate strings');
          } else if (SereneAgendaRepository.isForbiddenSecretSettingKey(lit.content)) {
            violations.add('$relPath:$line: forbidden secret key "${lit.content}" passed to setSetting');
          }
        }
      }
      i = match.end;
      continue;
    }
    i++;
  }
  return violations;
}

List<String> _auditSqlCallSites(String relPath, String content) {
  final violations = <String>[];
  final fileName = relPath.split('/').last;
  final allowedForFile = _expectedAllowlist[fileName] ?? const <String>{};
  final callRe = RegExp(r'\.(execute|select|prepare)\s*\(');

  var i = 0;
  while (i < content.length) {
    if (content[i] == '/' && i + 1 < content.length && content[i + 1] == '/') {
      i += 2;
      while (i < content.length && content[i] != '\n') {
        i++;
      }
      continue;
    }
    if (content[i] == '/' && i + 1 < content.length && content[i + 1] == '*') {
      i += 2;
      while (i + 1 < content.length && !(content[i] == '*' && content[i + 1] == '/')) {
        i++;
      }
      i += 2;
      continue;
    }
    if (content[i] == "'" || content[i] == '"' || ((content[i] == 'r' || content[i] == 'R') && i + 1 < content.length && (content[i + 1] == "'" || content[i + 1] == '"'))) {
      final lit = _readDartStringLiteral(content, i);
      if (lit != null) {
        i = lit.endIndex;
        continue;
      }
    }

    final match = callRe.matchAsPrefix(content, i);
    if (match != null) {
      final line = _lineNumberAt(content, i);
      final argStart = _skipWsAndComments(content, match.end);
      final lit = _readDartStringLiteral(content, argStart);
      if (lit == null) {
        final isSchemaLoop = fileName == 'serene_agenda_database.dart' &&
            RegExp(r'^stmt\s*\)').hasMatch(content.substring(argStart)) &&
            content.contains('for (final stmt in SereneAgendaSchema.createStatements)');
        if (!isSchemaLoop) {
          violations.add('$relPath:$line: SQL argument must be a string literal');
        }
      } else {
        final afterLit = _skipWsAndComments(content, lit.endIndex);
        if (afterLit >= content.length || (content[afterLit] != ',' && content[afterLit] != ')')) {
          violations.add('$relPath:$line: SQL argument must not use string concatenation');
        }
        final dqTokens = _findDoubleQuotedSqlTokens(lit.content);
        if (dqTokens.isNotEmpty) {
          violations.add('$relPath:$line: double-quoted SQL token(s) found: $dqTokens');
        }
        if (lit.hasInterpolation) {
          final normalizedSql = lit.content.trim();
          if (!allowedForFile.contains(normalizedSql)) {
            violations.add('$relPath:$line: un-allowlisted SQL interpolation: "$normalizedSql"');
          }
        }
      }
      i = match.end;
      continue;
    }
    i++;
  }
  return violations;
}

List<File> _collectDartLibFiles(Directory root) {
  final files = <File>[];
  for (final relDir in ['packages/serene_agenda_core/lib', 'packages/serene_agenda_app/lib']) {
    final dir = Directory('${root.path}/$relDir');
    if (!dir.existsSync()) continue;
    for (final entity in dir.listSync(recursive: true, followLinks: false)) {
      if (entity is File && entity.path.endsWith('.dart')) {
        files.add(entity);
      }
    }
  }
  files.sort((a, b) => a.path.compareTo(b.path));
  return files;
}

String _toRelativePath(Directory root, File file) {
  final prefix = '${root.path}/'.replaceAll(r'\', '/');
  final path = file.path.replaceAll(r'\', '/');
  return path.startsWith(prefix) ? path.substring(prefix.length) : path;
}

void main() {
  // REQ-0022
  test('REQ-0022 enforces zero Node.js/npm/WebView dependencies and native macOS/Windows CI builds', () {
    final root = _findRepoRoot();

    // Self-test scanners catch synthetic violations.
    expect(_scanNodeArtifactPaths(['packages/app/package.json', 'node_modules/foo']), hasLength(2));
    expect(
      _scanPubspecContent('pubspec.yaml', 'dependencies:\n  webview_flutter: ^4.0.0\n  sqlite3_flutter_libs: ^0.5.0\n', forbidSqlite3FlutterLibs: true),
      hasLength(2),
    );

    final repoPaths = _collectRepoRelativePaths(root);
    expect(_scanNodeArtifactPaths(repoPaths), isEmpty, reason: 'Unexpected Node.js / npm artifacts found in repo.');

    for (final entry in [
      (path: 'packages/serene_agenda_core/pubspec.yaml', forbidSqlite3: false),
      (path: 'packages/serene_agenda_core/pubspec.lock', forbidSqlite3: false),
      (path: 'packages/serene_agenda_app/pubspec.yaml', forbidSqlite3: true),
      (path: 'packages/serene_agenda_app/pubspec.lock', forbidSqlite3: false),
    ]) {
      final content = File('${root.path}/${entry.path}').readAsStringSync();
      expect(
        _scanPubspecContent(entry.path, content, forbidSqlite3FlutterLibs: entry.forbidSqlite3),
        isEmpty,
      );
    }

    final buildYml = File('${root.path}/.github/workflows/build.yml').readAsStringSync();
    for (final required in [
      'Security audit',
      'package.json',
      'package-lock.json',
      'node_modules',
      'build-macos',
      'flutter config --enable-macos-arm64-only',
      '--target-arch=arm64',
      'lipo -archs',
      'serene-agenda-macos-arm64',
      'flutter build macos --release',
      'windows-latest',
      'windows-11-arm',
      '0x8664',
      '0xAA64',
      r'serene-agenda-windows-${{ matrix.arch }}',
      'needs: [build-windows-arch]',
      'build-windows',
      'flutter build windows --release',
      'dart compile exe',
    ]) {
      expect(buildYml, contains(required), reason: 'Missing "$required" in .github/workflows/build.yml');
    }

    // Self-test workflow action pin scanner catches deprecated Node 20 pins.
    expect(
      _scanWorkflowActionPins(
        'sample.yml',
        'steps:\n'
            '  - uses: actions/checkout@v4\n'
            '  - uses: actions/upload-artifact@v4\n'
            '  - uses: actions/setup-python@v5\n'
            '  - uses: cue-lang/setup-cue@v1.0.1\n'
            '  - uses: googleapis/release-please-action@v4\n'
            '  - uses: github/codeql-action/init@v3\n',
      ),
      hasLength(6),
    );
    final codeqlYml = File('${root.path}/.github/workflows/codeql.yml').readAsStringSync();
    for (final required in [
      'language: swift',
      'flutter build macos --debug --config-only',
      'github/codeql-action/init@v4',
      'github/codeql-action/analyze@v4',
    ]) {
      expect(codeqlYml, contains(required), reason: 'Missing "$required" in .github/workflows/codeql.yml');
    }
    final workflowDir = Directory('${root.path}/.github/workflows');
    final workflowFiles = workflowDir
        .listSync(followLinks: false)
        .whereType<File>()
        .where((f) => f.path.endsWith('.yml') || f.path.endsWith('.yaml'))
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    expect(workflowFiles, isNotEmpty);
    final actionPinViolations = <String>[];
    for (final wf in workflowFiles) {
      actionPinViolations.addAll(
        _scanWorkflowActionPins(_toRelativePath(root, wf), wf.readAsStringSync()),
      );
    }
    expect(actionPinViolations, isEmpty, reason: actionPinViolations.join('\n'));

    for (final xcconfigRel in [
      'packages/serene_agenda_app/macos/Runner/Configs/Debug.xcconfig',
      'packages/serene_agenda_app/macos/Runner/Configs/Release.xcconfig',
    ]) {
      final content = File('${root.path}/$xcconfigRel').readAsStringSync();
      expect(content, contains('ARCHS = arm64'), reason: 'Missing ARCHS = arm64 in $xcconfigRel');
      expect(
        content,
        contains('EXCLUDED_ARCHS = x86_64'),
        reason: 'Missing EXCLUDED_ARCHS = x86_64 in $xcconfigRel',
      );
    }
  });

  // REQ-0024
  test('REQ-0024 rejects secret keys from app_settings while allowing non-secret settings', () {
    final db = SereneAgendaDatabase.inMemory();
    addTearDown(db.close);
    final repo = SereneAgendaRepository(db);

    const forbiddenKeys = [
      'serene_agenda.db.encryption_key_hex',
      'db_encryption_key',
      'dbEncryptionKey',
      'db_passphrase',
      'serene_agenda.ai.claude_api_key',
      'serene_agenda.ai.openai_api_key',
      'serene_agenda.ai.gemini_api_key',
      'claudeApiKey',
      'openai_api_key',
      'serene_agenda.calendar.msgraph_access_token',
      'serene_agenda.calendar.msgraph_refresh_token',
      'accessToken',
      'oauth_token',
      'serene_agenda.calendar.caldav_pw.work',
      'caldavPassword',
      'serene_agenda.mcp.bearer_token',
      'mcpBearerToken',
      'client_secret',
      'token',
    ];

    for (final key in forbiddenKeys) {
      expect(
        () => repo.setSetting(key, 'dummy-secret'),
        throwsA(isA<ArgumentError>()),
        reason: 'Expected setSetting to reject secret key "$key"',
      );
    }
    expect(repo.getAllSettings(), isEmpty);

    const allowedSettings = {
      'seeded_v1': 'true',
      'today_group_by_project': 'false',
      'theme_mode': 'system',
      'ms_graph_client_id': 'client-id-123',
      'ms_graph_token_expires_at': '2027-01-01T00:00:00.000Z',
      'ai_provider': 'claude',
      'ai_claude_model': 'claude-sonnet-4-20250514',
      'ai_openai_model': 'gpt-4o-mini',
      'ai_openai_base_url': 'https://api.openai.com/v1',
      'ai_gemini_model': 'gemini-2.5-flash',
      'ai_ollama_url': 'http://127.0.0.1:11434',
      'ai_ollama_model': 'llama3.2',
    };

    for (final entry in allowedSettings.entries) {
      repo.setSetting(entry.key, entry.value);
      expect(repo.getSetting(entry.key), entry.value);
    }
    expect(repo.getAllSettings(), equals(allowedSettings));

    final exportedJson = ExportService(repo).exportJson();
    expect(exportedJson, isNot(contains('ms_graph_client_id')));
    expect(exportedJson, isNot(contains('client-id-123')));
    expect(exportedJson, isNot(contains('ms_graph_token_expires_at')));
  });

  // REQ-0024
  test('REQ-0024 static audit ensures all app_settings writes use non-secret keys only', () {
    final root = _findRepoRoot();

    // Self-tests proving the scanner rejects forbidden patterns.
    expect(
      _toRelativePath(
        Directory(r'C:\repo\serene-agenda'),
        File(r'C:\repo\serene-agenda\packages/serene_agenda_core/lib\src\db\serene_agenda_repository.dart'),
      ),
      'packages/serene_agenda_core/lib/src/db/serene_agenda_repository.dart',
    );
    expect(
      _auditAppSettingsSource('sample.dart', "repo.setSetting(SereneAgendaSecretKeys.claudeApiKey, 'x');"),
      isNotEmpty,
    );
    expect(
      _auditAppSettingsSource('sample.dart', "repo.setSetting('openai_api_key', 'x');"),
      isNotEmpty,
    );
    expect(
      _auditAppSettingsSource('sample.dart', 'db.raw.execute("INSERT INTO app_settings VALUES (\'k\',\'v\');");'),
      isNotEmpty,
    );
    expect(
      _auditAppSettingsSource('sample.dart', "db.raw.execute('INSERT INTO [app_settings] (key, value) VALUES (?, ?);', ['k', 'v']);"),
      isNotEmpty,
    );
    expect(
      _auditAppSettingsSource('sample.dart', "db.raw.execute('INSERT INTO `app_settings` (key, value) VALUES (?, ?);', ['k', 'v']);"),
      isNotEmpty,
    );
    expect(
      _auditAppSettingsSource('sample.dart', "db.raw.execute('INSERT INTO \"app_settings\" (key, value) VALUES (?, ?);', ['k', 'v']);"),
      isNotEmpty,
    );
    expect(
      _auditAppSettingsSource('sample.dart', "db.raw.execute('REPLACE INTO main.[app_settings] (key, value) VALUES (?, ?);', ['k', 'v']);"),
      isNotEmpty,
    );

    final violations = <String>[];
    for (final file in _collectDartLibFiles(root)) {
      final rel = _toRelativePath(root, file);
      violations.addAll(_auditAppSettingsSource(rel, file.readAsStringSync()));
    }
    expect(violations, isEmpty, reason: violations.join('\n'));
  });

  // REQ-0025
  test('REQ-0025 static audit enforces single-quoted SQL literals and prepared statements across all SQL call sites', () {
    final root = _findRepoRoot();

    // Self-tests proving the scanner catches double quotes, interpolation, and concatenation.
    expect(
      _auditSqlCallSites('sample.dart', 'db.raw.select(\'SELECT * FROM tasks WHERE status = "open";\');'),
      isNotEmpty,
    );
    expect(
      _auditSqlCallSites('sample.dart', 'db.raw.select("SELECT * FROM tasks WHERE title = \'\$input\';");'),
      isNotEmpty,
    );
    expect(
      _auditSqlCallSites('sample.dart', "db.raw.select('SELECT * FROM tasks WHERE id = ' + id);"),
      isNotEmpty,
    );

    final schemaViolations = <String>[];
    for (var idx = 0; idx < SereneAgendaSchema.createStatements.length; idx++) {
      final stmt = SereneAgendaSchema.createStatements[idx];
      final dq = _findDoubleQuotedSqlTokens(stmt);
      if (dq.isNotEmpty) {
        schemaViolations.add('SereneAgendaSchema.createStatements[$idx]: double-quoted SQL token(s): $dq');
      }
    }
    expect(schemaViolations, isEmpty, reason: schemaViolations.join('\n'));

    final violations = <String>[];
    for (final file in _collectDartLibFiles(root)) {
      final rel = _toRelativePath(root, file);
      violations.addAll(_auditSqlCallSites(rel, file.readAsStringSync()));
    }
    expect(violations, isEmpty, reason: violations.join('\n'));
  });

  // REQ-0025
  test('REQ-0025 runtime prepared statements resist SQL injection payloads', () {
    final db = SereneAgendaDatabase.inMemory();
    addTearDown(db.close);
    final repo = SereneAgendaRepository(db);

    final baseArea = repo.createArea(title: 'Baseline Area');
    final baseProject = repo.createProject(title: 'Baseline Project', areaId: baseArea.id);
    final baseTag = repo.createTag(name: 'baseline-tag');
    final baseTask = repo.createTask(
      title: 'Baseline Task',
      areaId: baseArea.id,
      projectId: baseProject.id,
      tagIds: [baseTag.id],
    );

    const payloads = [
      "'; DROP TABLE tasks; --",
      "' OR '1'='1",
      '" OR "1"="1',
      "x'; UPDATE tasks SET title='pwned'; --",
    ];

    for (var i = 0; i < payloads.length; i++) {
      final payload = payloads[i];
      final area = repo.createArea(title: payload);
      expect(repo.getArea(area.id)?.title, payload);

      final project = repo.createProject(title: payload, notes: payload, areaId: area.id);
      expect(repo.getProject(project.id)?.title, payload);

      final heading = repo.createHeading(projectId: project.id, title: payload);
      expect(heading.title, payload);

      final tag = repo.createTag(name: 'tag-$i-$payload');
      expect(repo.findTagByName('tag-$i-$payload')?.id, tag.id);

      final task = repo.createTask(
        title: payload,
        notes: payload,
        projectId: project.id,
        headingId: heading.id,
        tagIds: [tag.id],
      );
      repo.addChecklistItem(task.id, payload);
      final loaded = repo.getTask(task.id)!;
      expect(loaded.title, payload);
      expect(loaded.notes, payload);
      expect(loaded.checklistItems.single.title, payload);

      repo.setSetting('injection_check_$i', payload);
      expect(repo.getSetting('injection_check_$i'), payload);

      repo.upsertCalendarSource(
        CalendarSource(
          id: 'cal-$i',
          provider: CalendarProviderType.icsUrl,
          displayName: payload,
          enabled: false,
          configJson: '{"url":"https://example.invalid"}',
        ),
      );
    }

    // Verify wildcard/tautology search does not return baseline task.
    final tautologyHits = repo.search("' OR '1'='1");
    expect(tautologyHits.where((h) => h.id == baseTask.id), isEmpty);
    expect(repo.findTagByName("' OR '1'='1"), isNull);

    // Verify baseline data and schema remain completely intact.
    expect(repo.getTask(baseTask.id)?.title, 'Baseline Task');
    expect(repo.getProject(baseProject.id)?.title, 'Baseline Project');
    expect(repo.getArea(baseArea.id)?.title, 'Baseline Area');
    expect(repo.getTag(baseTag.id)?.name, 'baseline-tag');
    expect(repo.listCalendarSources(), hasLength(payloads.length));
  });
}
