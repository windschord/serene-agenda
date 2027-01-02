import 'dart:math';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Named keys persisted exclusively inside OS Keychain / Windows Credential Manager.
class SereneAgendaSecretKeys {
  static const dbEncryptionKey = 'serene_agenda.db.encryption_key_hex';
  static const claudeApiKey = 'serene_agenda.ai.claude_api_key';
  static const openaiApiKey = 'serene_agenda.ai.openai_api_key';
  static const geminiApiKey = 'serene_agenda.ai.gemini_api_key';
  static const msGraphAccessToken = 'serene_agenda.calendar.msgraph_access_token';
  static const msGraphRefreshToken = 'serene_agenda.calendar.msgraph_refresh_token';
  static const mcpBearerToken = 'serene_agenda.mcp.bearer_token';

  static String caldavPasswordKey(String sourceId) => 'serene_agenda.calendar.caldav_pw.$sourceId';
}

abstract interface class SecureSecretStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

// REQ-0024, REQ-0033: 秘密情報のOSセキュアストレージ分離とad-hoc署名macOS Keychain互換
/// OS-backed encrypted secret storage:
/// - macOS: Keychain Services (file-based keychain for ad-hoc signed builds)
/// - Windows: Credential Manager / DPAPI
/// - Linux: libsecret / Secret Service
class OsSecureSecretStore implements SecureSecretStore {
  static const MacOsOptions defaultMacOsOptions = MacOsOptions(
    accountName: 'dev.windschord.serene_agenda.secrets',
    useDataProtectionKeyChain: false,
  );

  final FlutterSecureStorage _storage;

  const OsSecureSecretStore([
    this._storage = const FlutterSecureStorage(mOptions: defaultMacOsOptions),
  ]);

  MacOsOptions get macOsOptions => _storage.mOptions;

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) => _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

/// Ephemeral in-memory store used in tests and headless environments.
class InMemorySecretStore implements SecureSecretStore {
  final Map<String, String> _map = {};

  @override
  Future<String?> read(String key) async => _map[key];

  @override
  Future<void> write(String key, String value) async {
    _map[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    _map.remove(key);
  }
}

/// Cryptographically secure 32-byte (64-hex-char) random key generator.
String generateRandomHexKey({int byteLength = 32}) {
  final rng = Random.secure();
  final bytes = List<int>.generate(byteLength, (_) => rng.nextInt(256));
  return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
}
