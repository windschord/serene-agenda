import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:serene_agenda_core/serene_agenda_core.dart';
import 'package:test/test.dart';

void main() {
  late SereneAgendaDatabase db;
  late SereneAgendaRepository repo;
  const today = LocalDate(2026, 12, 27);

  setUp(() {
    db = SereneAgendaDatabase.inMemory();
    repo = SereneAgendaRepository(db);
  });

  tearDown(() => db.close());

  // REQ-0018, REQ-0019
  test('AiGtdService offline workflows triage inbox, clarify brain dump, plan today, and breakdown project', () async {
    repo.createTask(title: '明日 10時 歯医者の予約電話をする', scheduleBucket: ScheduleBucket.inbox);
    final service = AiGtdService(repo: repo);

    final triage = await service.triageInbox(today: today);
    expect(triage, hasLength(1));
    expect(triage.first.payload['startDate'], '2026-12-28');
    expect(service.applyProposals(triage), 1);
    expect(repo.getInbox(), isEmpty);

    final dump = await service.clarifyBrainDump('牛乳を買う\n明日 資料を送る', today: today);
    expect(dump, hasLength(2));
    expect(service.applyProposals(dump), 2);

    final breakdown = await service.breakdownProject(goalTitle: 'ブログ公開', today: today);
    expect(breakdown, hasLength(1));
    expect(service.applyProposals(breakdown), 1);
    expect(repo.listProjects().any((p) => p.title == 'ブログ公開'), isTrue);

    // Calendar overload detection
    repo.upsertCalendarSource(
      const CalendarSource(id: 's1', provider: CalendarProviderType.icsFile, displayName: 'Work'),
    );
    repo.replaceCalendarEventsInWindow(
      sourceId: 's1',
      windowStart: today.toDateTime(0, 0),
      windowEnd: today.addDays(1).toDateTime(0, 0),
      events: [
        CalendarEvent(
          id: 'e1',
          sourceId: 's1',
          externalId: 'e1',
          title: 'All-day Workshop',
          startAt: today.toDateTime(9, 0),
          endAt: today.toDateTime(18, 0),
        ),
      ],
    );
    repo.createTask(title: 'Long task', scheduleBucket: ScheduleBucket.today, startDate: today, estimatedMinutes: 120);
    final plan = await service.planToday(today);
    expect(plan.isOverloaded, isTrue);
    expect(plan.proposals, isNotEmpty);

    final review = await service.runWeeklyReview(today);
    expect(review.narrativeSummary, isNotEmpty);
  });

  // REQ-0019
  test('Claude, OpenAI, Gemini, and Ollama providers parse fenced JSON responses', () async {
    final mockClaude = MockClient((_) async => http.Response(
          jsonEncode({
            'content': [
              {'type': 'text', 'text': '```json\n{"ok":true}\n```'},
            ],
          }),
          200,
        ));
    expect(await ClaudeProvider(apiKey: 'k', client: mockClaude).testConnection(), isTrue);

    final mockOpenAi = MockClient((_) async => http.Response(
          jsonEncode({
            'choices': [
              {
                'message': {'content': '{"ok":true}'},
              },
            ],
          }),
          200,
        ));
    expect(await OpenAiProvider(apiKey: 'k', client: mockOpenAi).testConnection(), isTrue);

    final mockGemini = MockClient((_) async => http.Response(
          jsonEncode({
            'candidates': [
              {
                'content': {
                  'parts': [
                    {'text': '{"ok":true}'},
                  ],
                },
              },
            ],
          }),
          200,
        ));
    expect(await GeminiProvider(apiKey: 'k', client: mockGemini).testConnection(), isTrue);

    final mockOllama = MockClient((req) async {
      if (req.url.path.endsWith('/api/tags')) {
        return http.Response(jsonEncode({'models': [{'name': 'llama3.2'}]}), 200);
      }
      return http.Response(jsonEncode({'message': {'content': '{"ok":true}'}}), 200);
    });
    final ollama = OllamaProvider(client: mockOllama);
    expect(await ollama.listModels(), ['llama3.2']);
    expect(await ollama.completeJson(systemPrompt: 's', userPrompt: 'u'), '{"ok":true}');
  });

  // REQ-0020
  test('SereneAgendaMcpServer handles initialize, tools/list, create_task, and list_view', () async {
    final mcp = SereneAgendaMcpServer(repo: repo);
    final init = await mcp.handleMessage({'jsonrpc': '2.0', 'id': 1, 'method': 'initialize'});
    expect(init!['result']['serverInfo']['name'], 'serene-agenda-mcp');

    final tools = await mcp.handleMessage({'jsonrpc': '2.0', 'id': 2, 'method': 'tools/list'});
    final names = (tools!['result']['tools'] as List).map((e) => (e as Map)['name']).toList();
    expect(names, containsAll(['create_task', 'list_view', 'create_project_with_plan']));

    final created = await mcp.handleMessage({
      'jsonrpc': '2.0',
      'id': 3,
      'method': 'tools/call',
      'params': {
        'name': 'create_task',
        'arguments': {'title': 'MCP Created Task', 'bucket': 'inbox'},
      },
    });
    expect(created!['result']['content'][0]['text'], contains('MCP Created Task'));
    expect(repo.getInbox().map((t) => t.title), contains('MCP Created Task'));
  });

  // REQ-0021
  test('SereneAgendaMcpHttpServer binds loopback, requires Bearer token, and blocks foreign Origin', () async {
    final mcp = SereneAgendaMcpServer(repo: repo);
    final server = SereneAgendaMcpHttpServer(mcp: mcp, bearerToken: 'secret-token-123');
    final port = await server.start(port: 0);
    addTearDown(server.stop);

    final client = http.Client();
    addTearDown(client.close);
    final uri = Uri.parse('http://127.0.0.1:$port/mcp');

    final unauth = await client.post(uri, body: '{"jsonrpc":"2.0","id":1,"method":"ping"}');
    expect(unauth.statusCode, 401);

    final badOrigin = await client.post(
      uri,
      headers: {'Authorization': 'Bearer secret-token-123', 'Origin': 'https://evil.example'},
      body: '{"jsonrpc":"2.0","id":1,"method":"ping"}',
    );
    expect(badOrigin.statusCode, 403);

    final ok = await client.post(
      uri,
      headers: {'Authorization': 'Bearer secret-token-123', 'Content-Type': 'application/json'},
      body: '{"jsonrpc":"2.0","id":1,"method":"ping"}',
    );
    expect(ok.statusCode, 200);
    expect(jsonDecode(ok.body)['result'], isA<Map>());
  });

  // REQ-0008
  test('ExportService round-trips JSON backup and produces Markdown export', () {
    final p = repo.createProject(title: 'BackupProj');
    final h = repo.createHeading(projectId: p.id, title: 'Step1');
    final t = repo.createTask(
      title: 'Export me',
      projectId: p.id,
      headingId: h.id,
      checklistTitles: ['Check A'],
    );

    final exporter = ExportService(repo);
    final jsonBackup = exporter.exportJson();
    final md = exporter.exportMarkdown(today: today);
    expect(md, contains('BackupProj'));
    expect(md, contains('Check A'));

    final db2 = SereneAgendaDatabase.inMemory();
    final repo2 = SereneAgendaRepository(db2);
    final importedCount = ExportService(repo2).importJson(jsonBackup);
    expect(importedCount, greaterThanOrEqualTo(3));
    expect(repo2.getTask(t.id)?.checklistItems.map((c) => c.title), ['Check A']);
    db2.close();
  });

  // REQ-0033
  test('REQ-0033 clarifyBrainDump, breakdownProject, and runLocalSelfCheck handle empty or short input safely', () async {
    expect(AiGtdService.extractBrainDumpSegments(''), isEmpty);
    expect(AiGtdService.extractBrainDumpSegments('   '), isEmpty);
    expect(AiGtdService.extractBrainDumpSegments('- a\n・1'), isEmpty);
    expect(AiGtdService.extractBrainDumpSegments('- 牛乳を買う\n明日 9時 連絡'), hasLength(2));

    final service = AiGtdService(repo: repo);
    expect(await service.clarifyBrainDump('   ', today: today), isEmpty);
    expect(await service.clarifyBrainDump('あ', today: today), isEmpty);
    expect(await service.breakdownProject(goalTitle: '   ', today: today), isEmpty);

    final sampleCount = await service.runLocalSelfCheck(today: today);
    expect(sampleCount, greaterThanOrEqualTo(2));
    expect(repo.listAllTasks(), isEmpty);
  });
}

