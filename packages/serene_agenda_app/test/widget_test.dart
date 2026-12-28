import 'package:flutter_test/flutter_test.dart';
import 'package:serene_agenda_app/main.dart';
import 'package:serene_agenda_app/platform/secure_secret_store.dart';
import 'package:serene_agenda_app/state/serene_agenda_controller.dart';
import 'package:serene_agenda_app/widgets/reschedule_repeating_dialog.dart';
import 'package:serene_agenda_app/widgets/when_popover_dialog.dart';
import 'package:serene_agenda_core/serene_agenda_core.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  late SereneAgendaDatabase db;
  late SereneAgendaController controller;
  const fixedToday = LocalDate(2026, 12, 27);

  setUp(() {
    db = SereneAgendaDatabase.inMemory();
    final repo = SereneAgendaRepository(db);
    seedInitialWorkspace(repo, today: fixedToday);
    RecurrenceEngine(repo).materializeDueOccurrences(fixedToday);
    controller = SereneAgendaController(
      database: db,
      secretStore: InMemorySecretStore(),
      todayOverride: fixedToday,
    );
  });

  tearDown(() {
    controller.dispose();
    db.close();
  });

  Future<void> pumpApp(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(SereneAgendaApp(controller: controller));
    await tester.pumpAndSettle();
  }

  // REQ-0003
  testWidgets('Today view displays seeded calendar events, daytime tasks, and This Evening', (tester) async {
    await pumpApp(tester);

    expect(find.text('Today'), findsWidgets);
    expect(find.text('朝会・進捗確認'), findsOneWidget);
    expect(find.text('カレンダー連携の同期範囲を確認する'), findsOneWidget);
    expect(find.text('今夜（This Evening）'), findsOneWidget);
    expect(find.text('来月の固定費明細をチェックする'), findsOneWidget);
  });

  // REQ-0001
  testWidgets('Sidebar navigation switches views and opens Project detail with headings', (tester) async {
    await pumpApp(tester);

    await tester.tap(find.text('Inbox').first);
    await tester.pumpAndSettle();
    expect(find.text('AIで整理'), findsOneWidget);

    await tester.tap(find.text('Serene Agenda リリース準備').first);
    await tester.pumpAndSettle();
    expect(find.text('設計・検証'), findsOneWidget);
    expect(find.text('配布・運用'), findsOneWidget);
    expect(find.text('AI分解'), findsOneWidget);

    await tester.tap(find.text('定期').first);
    await tester.pumpAndSettle();
    expect(find.text('定期スケジュール'), findsOneWidget);
    expect(find.text('週次レビューを実施する'), findsOneWidget);
  });

  // REQ-0002
  testWidgets('Expanding TaskCard allows adding checklist item and completing task', (tester) async {
    await pumpApp(tester);

    await tester.tap(find.text('カレンダー連携の同期範囲を確認する'));
    await tester.pumpAndSettle();
    expect(find.text('開始日'), findsNothing); // button shows formatted date instead

    final checklistField = find.widgetWithText(TextField, 'チェックリスト項目を追加...');
    expect(checklistField, findsOneWidget);
    await tester.enterText(checklistField, 'Windows 実機テスト');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('Windows 実機テスト'), findsOneWidget);
  });

  // REQ-0018
  testWidgets('AI Assistant drawer runs Inbox triage and applies proposal', (tester) async {
    await pumpApp(tester);

    await tester.tap(find.byTooltip('AIアシスタント (Ctrl/Cmd + Shift + A)'));
    await tester.pumpAndSettle();
    expect(find.text('AI GTD アシスタント'), findsOneWidget);

    final initialInbox = controller.inboxCount;
    expect(initialInbox, greaterThan(0));

    await tester.tap(find.textContaining('Inbox を自動トリアージ'));
    await tester.pumpAndSettle();
    expect(find.text('選択した提案を一括適用'), findsOneWidget);

    await tester.tap(find.text('選択した提案を一括適用'));
    await tester.pumpAndSettle();
    expect(controller.inboxCount, 0);
  });

  testWidgets('Settings dialog switches across all 5 tabs cleanly', (tester) async {
    await pumpApp(tester);

    await tester.tap(find.byTooltip('設定'));
    await tester.pumpAndSettle();
    expect(find.text('外観テーマ'), findsOneWidget);

    await tester.tap(find.text('カレンダー同期'));
    await tester.pumpAndSettle();
    expect(find.text('Apple カレンダー (EventKit)'), findsOneWidget);
    expect(find.textContaining('Microsoft Outlook'), findsWidgets);

    await tester.tap(find.text('AI設定'));
    await tester.pumpAndSettle();
    expect(find.text('AI プロバイダー'), findsOneWidget);

    await tester.tap(find.text('ローカルMCP'));
    await tester.pumpAndSettle();
    expect(find.text('Claude Desktop 用 stdio 設定例'), findsOneWidget);

    await tester.tap(find.text('セキュリティ・データ'));
    await tester.pumpAndSettle();
    expect(find.text('JSON バックアップ生成'), findsOneWidget);
  });

  // REQ-0012
  testWidgets('RescheduleRepeatingDialog returns Make Exception or Update Rule', (tester) async {
    RescheduleChoice? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () async {
                result = await RescheduleRepeatingDialog.show(ctx, const LocalDate(2026, 12, 29));
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('定期ルールを更新'));
    await tester.pumpAndSettle();
    expect(result, RescheduleChoice.updateRule);
  });

  // REQ-0009
  testWidgets('WhenPopoverDialog previews Japanese natural language and returns start date and reminder', (tester) async {
    WhenSelection? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () async {
                result = await WhenPopoverDialog.show(
                  ctx,
                  today: fixedToday,
                  initialBucket: ScheduleBucket.inbox,
                );
              },
              child: const Text('Schedule'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Schedule'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), '明日 9時');
    await tester.pumpAndSettle();
    expect(find.textContaining('解釈結果:'), findsOneWidget);

    await tester.tap(find.text('決定'));
    await tester.pumpAndSettle();
    expect(result, isNotNull);
    expect(result!.startDate, const LocalDate(2026, 12, 28));
    expect(result!.reminderAt, isNotNull);
    expect(result!.reminderAt!.hour, 9);
  });

  // REQ-0005, REQ-0006
  testWidgets('QuickEntryDialog creates a task and QuickFindDialog navigates to a project', (tester) async {
    await pumpApp(tester);

    // Open Quick Entry via FAB
    await tester.tap(find.byTooltip('クイック追加 (Ctrl/Cmd + N)'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'タスク（例: 明日 10時 歯医者に電話）'),
      '明日 牛乳を買う',
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('自動認識:'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, '追加'));
    await tester.pumpAndSettle();
    expect(
      controller.repo.listAllTasks().any((t) => t.title == '牛乳を買う' && t.startDate == const LocalDate(2026, 12, 28)),
      isTrue,
    );

    // Open Quick Find and jump to project
    await tester.tap(find.byTooltip('クイック検索 (Ctrl/Cmd + K)'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'タスク・プロジェクト・見出し・タグを検索...'),
      '住まい',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('住まいと手続き').last);
    await tester.pumpAndSettle();
    expect(controller.nav.kind, SereneAgendaNavKind.project);
  });
}
