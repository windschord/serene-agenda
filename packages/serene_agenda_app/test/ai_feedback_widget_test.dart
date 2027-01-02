import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:serene_agenda_app/platform/secure_secret_store.dart';
import 'package:serene_agenda_app/state/serene_agenda_controller.dart';
import 'package:serene_agenda_app/widgets/ai_assistant_drawer.dart';
import 'package:serene_agenda_app/widgets/quick_entry_dialog.dart';
import 'package:serene_agenda_app/widgets/settings_dialog.dart';
import 'package:serene_agenda_core/serene_agenda_core.dart';

void main() {
  const fixedToday = LocalDate(2026, 12, 31);

  void configureViewport(WidgetTester tester) {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  }

  // REQ-0033
  testWidgets('REQ-0033 AiAssistantDrawer shows guidance on empty input or zero inbox items and preserves existing proposals', (tester) async {
    configureViewport(tester);
    final db = SereneAgendaDatabase.inMemory();
    final controller = SereneAgendaController(
      database: db,
      secretStore: InMemorySecretStore(),
      todayOverride: fixedToday,
    );
    addTearDown(() {
      controller.dispose();
      db.close();
    });

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.centerRight,
            child: ListenableBuilder(
              listenable: controller,
              builder: (_, _) => AiAssistantDrawer(controller: controller),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 0-item Inbox triage shows guidance inside drawer.
    await tester.tap(find.textContaining('Inbox を自動トリアージ (0件)'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Inbox に未処理のタスクがありません'), findsOneWidget);

    // Valid Brain Dump produces 2 proposals and completion banner.
    final dumpField = find.widgetWithText(TextField, 'ブレインダンプ（雑メモを分解）');
    await tester.enterText(dumpField, '明日 9時 見積書を送る\n経費を精算する');
    await tester.tap(find.text('メモを Next Action 化'));
    await tester.pumpAndSettle();
    expect(controller.aiTriageProposals, hasLength(2));
    expect(find.textContaining('2件'), findsWidgets);

    // Clearing Brain Dump shows warning and preserves existing proposals.
    await tester.enterText(dumpField, '');
    await tester.tap(find.text('メモを Next Action 化'));
    await tester.pumpAndSettle();
    expect(find.textContaining('ブレインダンプ欄が空です'), findsOneWidget);
    expect(controller.aiTriageProposals, hasLength(2));

    // Re-running Inbox triage with 0 items also preserves existing proposals.
    await tester.tap(find.textContaining('Inbox を自動トリアージ (0件)'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Inbox に未処理のタスクがありません'), findsOneWidget);
    expect(controller.aiTriageProposals, hasLength(2));
  });

  // REQ-0033
  testWidgets('REQ-0033 AiAssistantDrawer prefills active project in breakdown tab and updates completion feedback on every run', (tester) async {
    configureViewport(tester);
    final db = SereneAgendaDatabase.inMemory();
    final controller = SereneAgendaController(
      database: db,
      secretStore: InMemorySecretStore(),
      todayOverride: fixedToday,
    );
    addTearDown(() {
      controller.dispose();
      db.close();
    });

    final project = controller.repo.createProject(
      title: '四半期計画策定',
      notes: '来週金曜までに初稿作成',
    );
    controller.navigate(SereneAgendaNavTarget.project(project.id));
    controller.openAiDrawer(tabIndex: 1);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.centerRight,
            child: ListenableBuilder(
              listenable: controller,
              builder: (_, _) => AiAssistantDrawer(controller: controller),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final goalFinder = find.widgetWithText(TextField, '達成したいゴール・プロジェクト名');
    final notesFinder = find.widgetWithText(TextField, '背景・制約（任意）');
    expect(tester.widget<TextField>(goalFinder).controller?.text, '四半期計画策定');
    expect(tester.widget<TextField>(notesFinder).controller?.text, '来週金曜までに初稿作成');

    await tester.tap(find.text('開いているPJへ分解追加'));
    await tester.pumpAndSettle();
    expect(controller.aiBreakdownProposals, hasLength(1));
    expect(find.textContaining('実行 #1'), findsOneWidget);
    expect(find.textContaining('セクション'), findsOneWidget);

    await tester.tap(find.text('開いているPJへ分解追加'));
    await tester.pumpAndSettle();
    expect(find.textContaining('実行 #2'), findsOneWidget);

    await tester.enterText(goalFinder, '');
    await tester.tap(find.text('開いているPJへ分解追加'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('達成したいゴール・プロジェクト名を入力してから実行してください。'),
      findsOneWidget,
    );
    expect(controller.aiBreakdownProposals, hasLength(1));
  });

  // REQ-0033
  testWidgets('REQ-0033 QuickEntryDialog and SettingsDialog provide inline feedback for local heuristic analysis', (tester) async {
    configureViewport(tester);
    final db = SereneAgendaDatabase.inMemory();
    final controller = SereneAgendaController(
      database: db,
      secretStore: InMemorySecretStore(),
      todayOverride: fixedToday,
    );
    addTearDown(() {
      controller.dispose();
      db.close();
    });

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: QuickEntryDialog(controller: controller),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('ブレインダンプ → AI分解'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('AIで分解提案'));
    await tester.pumpAndSettle();
    expect(find.byType(QuickEntryDialog), findsOneWidget);
    expect(find.textContaining('分解したいメモを入力してください'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'x');
    await tester.tap(find.text('AIで分解提案'));
    await tester.pumpAndSettle();
    expect(find.byType(QuickEntryDialog), findsOneWidget);
    expect(find.textContaining('2文字以上'), findsOneWidget);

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
    expect(find.text('ローカル解析の動作確認'), findsOneWidget);

    await tester.tap(find.text('ローカル解析の動作確認'));
    await tester.pumpAndSettle();
    expect(find.textContaining('ローカル解析は正常に動作しています'), findsOneWidget);
  });

  // REQ-0033
  testWidgets('REQ-0033 handles secret store failure, full project switch prefill reset, and online brain dump lines', (tester) async {
    configureViewport(tester);

    // 1. Throwing SecretStore is caught inside runAiBrainDump and surfaced as error feedback.
    final errDb = SereneAgendaDatabase.inMemory();
    final errController = SereneAgendaController(
      database: errDb,
      secretStore: _ThrowingSecretStore(),
      todayOverride: fixedToday,
    );
    addTearDown(() {
      errController.dispose();
      errDb.close();
    });
    errController.repo.setSetting('ai_provider', AiProviderType.claude.name);
    final ok = await errController.runAiBrainDump('明日 資料を送る');
    expect(ok, isFalse);
    expect(errController.aiError, contains('Keychain read failed'));
    expect(errController.aiFeedback?.severity, AiFeedbackSeverity.error);

    // 2. Editing only title on project A and switching to project B updates BOTH title and notes to B.
    final db = SereneAgendaDatabase.inMemory();
    final controller = SereneAgendaController(
      database: db,
      secretStore: InMemorySecretStore(),
      todayOverride: fixedToday,
    );
    addTearDown(() {
      controller.dispose();
      db.close();
    });
    final projectA = controller.repo.createProject(title: 'プロジェクトA', notes: 'メモA');
    final projectB = controller.repo.createProject(title: 'プロジェクトB', notes: 'メモB');
    controller.navigate(SereneAgendaNavTarget.project(projectA.id));
    controller.openAiDrawer(tabIndex: 1);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.centerRight,
            child: ListenableBuilder(
              listenable: controller,
              builder: (_, _) => AiAssistantDrawer(controller: controller),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final goalFinder = find.widgetWithText(TextField, '達成したいゴール・プロジェクト名');
    final notesFinder = find.widgetWithText(TextField, '背景・制約（任意）');
    await tester.enterText(goalFinder, '編集済みタイトルA');
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(goalFinder).controller?.text, '編集済みタイトルA');

    controller.navigate(SereneAgendaNavTarget.project(projectB.id));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(goalFinder).controller?.text, 'プロジェクトB');
    expect(tester.widget<TextField>(notesFinder).controller?.text, 'メモB');

    // 3. Online provider (Ollama) in QuickEntryDialog does not reject 1-char lines like "米\n酢".
    controller.repo.setSetting('ai_provider', AiProviderType.ollama.name);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () => QuickEntryDialog.show(ctx, controller),
              child: const Text('OpenQuickEntry'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('OpenQuickEntry'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ブレインダンプ → AI分解'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '米\n酢');
    await tester.tap(find.text('AIで分解提案'));
    await tester.pumpAndSettle();
    expect(find.byType(QuickEntryDialog), findsNothing);
    expect(controller.aiDrawerOpen, isTrue);
  });
}

class _ThrowingSecretStore implements SecureSecretStore {
  @override
  Future<void> delete(String key) async {}

  @override
  Future<String?> read(String key) async => throw StateError('Keychain read failed');

  @override
  Future<void> write(String key, String value) async {}
}

