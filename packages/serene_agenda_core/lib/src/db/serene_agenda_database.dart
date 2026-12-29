import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

import 'schema.dart';

// REQ-0023: SQLCipher AES-256暗号化と鍵形式検証
/// Opens and manages the Serene Agenda SQLite / SQLCipher database connection.
class SereneAgendaDatabase {
  final Database raw;
  final bool isEncrypted;
  final String? filePath;

  static final RegExp _hexKeyPattern = RegExp(r'^[0-9a-fA-F]{64}$');

  SereneAgendaDatabase._({
    required this.raw,
    required this.isEncrypted,
    required this.filePath,
  });

  /// Opens a file-backed database.
  ///
  /// When [encryptionKeyHex] is provided (64 hex chars = 256-bit raw key) and
  /// SQLCipher is loaded, `PRAGMA key` is applied before any schema query.
  /// When [requireEncryption] is true, opening fails loudly if SQLCipher is
  /// unavailable (preventing silent plaintext fallback in production builds).
  factory SereneAgendaDatabase.openFile(
    String path, {
    String? encryptionKeyHex,
    bool requireEncryption = false,
  }) {
    final parent = Directory(p.dirname(path));
    if (!parent.existsSync()) {
      parent.createSync(recursive: true);
    }
    final db = sqlite3.open(path);
    return _initialize(
      db,
      filePath: path,
      encryptionKeyHex: encryptionKeyHex,
      requireEncryption: requireEncryption,
    );
  }

  /// Opens an ephemeral in-memory database (used for unit and widget tests).
  factory SereneAgendaDatabase.inMemory({
    String? encryptionKeyHex,
    bool requireEncryption = false,
  }) {
    final db = sqlite3.openInMemory();
    return _initialize(
      db,
      filePath: null,
      encryptionKeyHex: encryptionKeyHex,
      requireEncryption: requireEncryption,
    );
  }

  static SereneAgendaDatabase _initialize(
    Database db, {
    required String? filePath,
    required String? encryptionKeyHex,
    required bool requireEncryption,
  }) {
    final cipherAvailable = _hasSqlCipher(db);
    var encrypted = false;

    if (requireEncryption && !cipherAvailable) {
      db.dispose();
      throw StateError(
        'SQLCipher library is not available; refusing to open an unencrypted database.',
      );
    }

    if (encryptionKeyHex != null) {
      if (!_hexKeyPattern.hasMatch(encryptionKeyHex)) {
        db.dispose();
        throw ArgumentError(
          'encryptionKeyHex must be exactly 64 hexadecimal characters (256-bit key).',
        );
      }
      if (cipherAvailable) {
        // Use SQLCipher's single-quoted passphrase literal for full SQLITE_DQS=0
        // compatibility across Windows, macOS, and Linux (256-bit key entropy).
        db.execute("PRAGMA key = '$encryptionKeyHex';");
        // Verify key validity immediately by querying sqlite_master.
        db.select('SELECT count(*) FROM sqlite_master;');
        encrypted = true;
      } else if (requireEncryption) {
        db.dispose();
        throw StateError('Encryption required but SQLCipher is not loaded.');
      }
    } else if (requireEncryption) {
      db.dispose();
      throw ArgumentError(
        'encryptionKeyHex must be provided when requireEncryption is true.',
      );
    }

    db.execute('PRAGMA foreign_keys = ON;');
    if (filePath != null) {
      db.execute('PRAGMA journal_mode = WAL;');
    }
    db.execute('PRAGMA busy_timeout = 5000;');

    for (final stmt in SereneAgendaSchema.createStatements) {
      db.execute(stmt);
    }

    _migrateSchema(db);

    db.execute(
      'INSERT OR REPLACE INTO schema_meta (key, value) VALUES (?, ?);',
      ['schema_version', SereneAgendaSchema.currentVersion.toString()],
    );

    return SereneAgendaDatabase._(
      raw: db,
      isEncrypted: encrypted,
      filePath: filePath,
    );
  }

  // REQ-0026, REQ-0027, REQ-0028: Idempotent v1 -> v2 (sync_version) and v2 -> v3 (multi-reminder & snooze options) migrations.
  static void _migrateSchema(Database db) {
    for (final table in ['headings', 'checklist_items', 'tags']) {
      final cols = db.select('PRAGMA table_info($table);').map((r) => r['name']).toSet();
      if (!cols.contains('sync_version')) {
        db.execute(
          'ALTER TABLE $table ADD COLUMN sync_version INTEGER NOT NULL DEFAULT 1;',
        );
      }
    }
    final taskCols = db.select('PRAGMA table_info(tasks);').map((r) => r['name']).toSet();
    if (!taskCols.contains('additional_reminders_json')) {
      db.execute('ALTER TABLE tasks ADD COLUMN additional_reminders_json TEXT;');
    }
    if (!taskCols.contains('snooze_options_json')) {
      db.execute('ALTER TABLE tasks ADD COLUMN snooze_options_json TEXT;');
    }
  }

  static bool _hasSqlCipher(Database db) {
    try {
      final rows = db.select('PRAGMA cipher_version;');
      return rows.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  void transaction(void Function() action) {
    raw.execute('BEGIN IMMEDIATE;');
    try {
      action();
      raw.execute('COMMIT;');
    } catch (_) {
      raw.execute('ROLLBACK;');
      rethrow;
    }
  }

  void close() {
    raw.dispose();
  }
}
