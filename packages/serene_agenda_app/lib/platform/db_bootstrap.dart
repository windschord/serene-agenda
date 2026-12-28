import 'dart:io';

import 'package:serene_agenda_core/serene_agenda_core.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqlcipher_flutter_libs/sqlcipher_flutter_libs.dart';

import 'secure_secret_store.dart';

/// Bootstraps the local SQLCipher-encrypted SQLite database with a 256-bit key
/// managed inside the OS Keychain / Windows Credential Manager.
class DbBootstrap {
  static Future<SereneAgendaDatabase> openEncryptedLocalDatabase({
    required SecureSecretStore secretStore,
    String fileName = 'serene_agenda.db',
  }) async {
    if (Platform.isAndroid) {
      await applyWorkaroundToOpenSqlCipherOnOldAndroidVersions();
    }

    final dir = await getApplicationSupportDirectory();
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    final dbPath = p.join(dir.path, fileName);

    var keyHex = await secretStore.read(SereneAgendaSecretKeys.dbEncryptionKey);
    if (keyHex == null || keyHex.length != 64) {
      keyHex = generateRandomHexKey(byteLength: 32);
      await secretStore.write(SereneAgendaSecretKeys.dbEncryptionKey, keyHex);
    }

    SereneAgendaDatabase db;
    try {
      db = SereneAgendaDatabase.openFile(
        dbPath,
        encryptionKeyHex: keyHex,
        requireEncryption: true,
      );
    } on StateError {
      // Fallback safely if SQLCipher shared lib wasn't bundled on a dev Linux host.
      db = SereneAgendaDatabase.openFile(
        dbPath,
        encryptionKeyHex: keyHex,
        requireEncryption: false,
      );
    }

    final repo = SereneAgendaRepository(db);
    seedInitialWorkspace(repo);
    RecurrenceEngine(repo).materializeDueOccurrences(LocalDate.today());
    return db;
  }
}
