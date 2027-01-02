import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:serene_agenda_app/platform/secure_secret_store.dart';
import 'package:serene_agenda_app/state/serene_agenda_controller.dart';
import 'package:serene_agenda_app/widgets/settings_dialog.dart';
import 'package:serene_agenda_core/serene_agenda_core.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // REQ-0024
  test('REQ-0024 SereneAgendaSecretKeys cover all secret categories and are rejected by app_settings', () {
    final db = SereneAgendaDatabase.inMemory();
    addTearDown(db.close);
    final repo = SereneAgendaRepository(db);

    final keys = [
      SereneAgendaSecretKeys.dbEncryptionKey,
      SereneAgendaSecretKeys.claudeApiKey,
      SereneAgendaSecretKeys.openaiApiKey,
      SereneAgendaSecretKeys.geminiApiKey,
      SereneAgendaSecretKeys.msGraphAccessToken,
      SereneAgendaSecretKeys.msGraphRefreshToken,
      SereneAgendaSecretKeys.mcpBearerToken,
      SereneAgendaSecretKeys.caldavPasswordKey('work'),
    ];

    expect(keys.toSet(), hasLength(keys.length));
    for (final key in keys) {
      expect(key, isNotEmpty);
      expect(SereneAgendaRepository.isForbiddenSecretSettingKey(key), isTrue, reason: 'Key: $key');
      expect(() => repo.setSetting(key, 'secret-value'), throwsA(isA<ArgumentError>()));
    }
    expect(repo.getAllSettings(), isEmpty);

    final hexKey1 = generateRandomHexKey(byteLength: 32);
    final hexKey2 = generateRandomHexKey(byteLength: 32);
    expect(hexKey1, matches(RegExp(r'^[0-9a-f]{64}$')));
    expect(hexKey2, matches(RegExp(r'^[0-9a-f]{64}$')));
    expect(hexKey1, isNot(equals(hexKey2)));

    final encryptedCandidate = SereneAgendaDatabase.inMemory(encryptionKeyHex: hexKey1);
    encryptedCandidate.close();
  });

  // REQ-0024
  test('REQ-0024 OsSecureSecretStore delegates read, write, and delete to FlutterSecureStorage', () async {
    FlutterSecureStorage.setMockInitialValues({});
    addTearDown(() => FlutterSecureStorage.setMockInitialValues({}));

    const store = OsSecureSecretStore();
    final samples = {
      SereneAgendaSecretKeys.dbEncryptionKey: 'a' * 64,
      SereneAgendaSecretKeys.claudeApiKey: 'sk-ant-mock',
      SereneAgendaSecretKeys.msGraphAccessToken: 'ms-access-mock',
      SereneAgendaSecretKeys.caldavPasswordKey('src-1'): 'caldav-pw-mock',
      SereneAgendaSecretKeys.mcpBearerToken: 'mcp-bearer-mock',
    };

    for (final entry in samples.entries) {
      expect(await store.read(entry.key), isNull);
      await store.write(entry.key, entry.value);
      expect(await store.read(entry.key), entry.value);
      await store.delete(entry.key);
      expect(await store.read(entry.key), isNull);
    }
  });

  // REQ-0033
  test('REQ-0033 OsSecureSecretStore disables macOS data protection keychain for ad-hoc signing compatibility', () {
    const store = OsSecureSecretStore();
    expect(store.macOsOptions.toMap()['useDataProtectionKeyChain'], 'false');
    expect(store.macOsOptions.toMap()['accountName'], 'dev.windschord.serene_agenda.secrets');
  });

  // REQ-0024
  test('REQ-0024 SereneAgendaController stores CalDAV passwords, MCP tokens, and LLM API keys only in SecureSecretStore', () async {
    final db = SereneAgendaDatabase.inMemory();
    final secretStore = InMemorySecretStore();
    final controller = SereneAgendaController(
      database: db,
      secretStore: secretStore,
      todayOverride: const LocalDate(2026, 12, 30),
    );
    addTearDown(() {
      controller.dispose();
      db.close();
    });

    await controller.addCalendarSource(
      const CalendarSource(
        id: 'caldav-work',
        provider: CalendarProviderType.caldav,
        displayName: 'Work CalDAV',
        enabled: true,
        configJson: '{"serverUrl":"https://cal.example.invalid","username":"alice"}',
      ),
      secretPassword: 'caldav-secret-999',
    );

    expect(
      await secretStore.read(SereneAgendaSecretKeys.caldavPasswordKey('caldav-work')),
      'caldav-secret-999',
    );
    final storedSource = controller.repo.listCalendarSources().single;
    expect(storedSource.configJson, isNot(contains('caldav-secret-999')));
    expect(controller.repo.getAllSettings().values, isNot(contains('caldav-secret-999')));

    await controller.removeCalendarSource('caldav-work');
    expect(
      await secretStore.read(SereneAgendaSecretKeys.caldavPasswordKey('caldav-work')),
      isNull,
    );

    final token1 = await controller.getOrCreateMcpToken();
    final token2 = await controller.getOrCreateMcpToken();
    expect(token1, matches(RegExp(r'^[0-9a-f]{48}$')));
    expect(token2, token1);
    expect(await secretStore.read(SereneAgendaSecretKeys.mcpBearerToken), token1);
    expect(controller.repo.getAllSettings().values, isNot(contains(token1)));

    await secretStore.write(SereneAgendaSecretKeys.claudeApiKey, 'sk-claude-test');
    controller.repo.setSetting('ai_provider', AiProviderType.claude.name);
    expect(await controller.buildActiveLlmProvider(), isA<ClaudeProvider>());

    await secretStore.write(SereneAgendaSecretKeys.openaiApiKey, 'sk-openai-test');
    controller.repo.setSetting('ai_provider', AiProviderType.openai.name);
    expect(await controller.buildActiveLlmProvider(), isA<OpenAiProvider>());

    await secretStore.write(SereneAgendaSecretKeys.geminiApiKey, 'gm-gemini-test');
    controller.repo.setSetting('ai_provider', AiProviderType.gemini.name);
    expect(await controller.buildActiveLlmProvider(), isA<GeminiProvider>());

    final allSettings = controller.repo.getAllSettings();
    for (final k in allSettings.keys) {
      expect(SereneAgendaRepository.isForbiddenSecretSettingKey(k), isFalse);
    }
    for (final forbiddenVal in ['sk-claude-test', 'sk-openai-test', 'gm-gemini-test']) {
      expect(allSettings.values, isNot(contains(forbiddenVal)));
    }
  });

  // REQ-0024
  testWidgets('REQ-0024 SettingsDialog saves LLM API key only to SecureSecretStore and keeps app_settings secret-free', (tester) async {
    final db = SereneAgendaDatabase.inMemory();
    final secretStore = InMemorySecretStore();
    final controller = SereneAgendaController(
      database: db,
      secretStore: secretStore,
      todayOverride: const LocalDate(2026, 12, 30),
    );
    addTearDown(() {
      controller.dispose();
      db.close();
    });

    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SettingsDialog(controller: controller),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('AI設定'));
    await tester.pumpAndSettle();

    await tester.tap(find.byType(DropdownButtonFormField<AiProviderType>));
    await tester.pumpAndSettle();
    await tester.tap(find.text(AiProviderType.claude.labelJa).last);
    await tester.pumpAndSettle();

    const apiKey = 'sk-ant-secret-test-key';
    await tester.enterText(
      find.widgetWithText(TextField, 'APIキー（OSキーチェーンに暗号化保存）'),
      apiKey,
    );
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(await secretStore.read(SereneAgendaSecretKeys.claudeApiKey), apiKey);
    expect(controller.repo.getSetting('ai_provider'), 'claude');
    expect(controller.repo.getSetting('ai_claude_model'), isNotEmpty);
    expect(controller.repo.getAllSettings().values, isNot(contains(apiKey)));
    for (final k in controller.repo.getAllSettings().keys) {
      expect(SereneAgendaRepository.isForbiddenSecretSettingKey(k), isFalse);
    }
  });
}
