import '../models/calendar_models.dart';
import '../models/local_date.dart';
import '../models/recurrence_rule.dart';
import '../models/task.dart';
import 'serene_agenda_repository.dart';

/// Seeds a friendly Japanese starter workspace on first launch when the DB is empty.
void seedInitialWorkspace(SereneAgendaRepository repo, {LocalDate? today}) {
  if (repo.getSetting('seeded_v1') == 'true') return;
  if (repo.listAreas().isNotEmpty || repo.listProjects().isNotEmpty || repo.listAllTasks().isNotEmpty) {
    repo.setSetting('seeded_v1', 'true');
    return;
  }

  final d = today ?? LocalDate.today();

  final tagDeep = repo.createTag(name: '集中作業');
  final tagShort = repo.createTag(name: '5分で終わる', shortcut: 'q');
  final tagReview = repo.createTag(name: 'レビュー');
  repo.createTag(name: 'PC', parentId: tagDeep.id);

  final workArea = repo.createArea(title: '仕事', tagIds: []);
  final personalArea = repo.createArea(title: 'プライベート');

  final launchProject = repo.createProject(
    title: 'Serene Agenda リリース準備',
    areaId: workArea.id,
    notes: '**AIネイティブGTD** デスクトップアプリ「Serene Agenda」の初期リリース計画。\n- macOS EventKit カレンダー連携\n- Windows Outlook / ICS 連携\n- ::ローカルMCPサーバー:: の動作確認',
    deadline: d.addDays(14),
    tagIds: [tagDeep.id],
  );
  final hDesign = repo.createHeading(projectId: launchProject.id, title: '設計・検証');
  final hRelease = repo.createHeading(projectId: launchProject.id, title: '配布・運用');

  repo.createTask(
    title: 'カレンダー連携の同期範囲を確認する',
    projectId: launchProject.id,
    headingId: hDesign.id,
    scheduleBucket: ScheduleBucket.today,
    startDate: d,
    reminderAt: d.toDateTime(10, 0),
    estimatedMinutes: 30,
    notes: 'macOS は **EventKit**、Windows は Graph API / ICS を確認。',
    checklistTitles: ['Apple Calendar 権限メッセージ確認', 'ICS 購読URLでテスト', '休日の終日予定表示確認'],
    tagIds: [tagDeep.id],
  );
  repo.createTask(
    title: 'プライバシーと暗号化キー管理を見直す',
    projectId: launchProject.id,
    headingId: hDesign.id,
    scheduleBucket: ScheduleBucket.today,
    startDate: d,
    estimatedMinutes: 25,
    status: TaskStatus.completed,
  );
  repo.createTask(
    title: 'Claude Desktop 用 MCP 設定ガイドをまとめる',
    projectId: launchProject.id,
    headingId: hRelease.id,
    scheduleBucket: ScheduleBucket.scheduled,
    startDate: d.addDays(2),
    deadline: d.addDays(5),
    estimatedMinutes: 40,
  );
  repo.createTask(
    title: '週次バックアップのエクスポート形式を試す',
    projectId: launchProject.id,
    headingId: hRelease.id,
    scheduleBucket: ScheduleBucket.someday,
    estimatedMinutes: 20,
  );

  final homeProject = repo.createProject(
    title: '住まいと手続き',
    areaId: personalArea.id,
    notes: '暮らしまわりの整理プロジェクト',
  );
  repo.createTask(
    title: '来月の固定費明細をチェックする',
    projectId: homeProject.id,
    scheduleBucket: ScheduleBucket.thisEvening,
    startDate: d,
    estimatedMinutes: 15,
    tagIds: [tagShort.id],
  );

  // Inbox items for trying AI triage right away
  repo.createTask(
    title: '明日 15時 歯科検診の予約電話を入れる',
    scheduleBucket: ScheduleBucket.inbox,
    notes: '保険証と診察券を手元に用意する。',
  );
  repo.createTask(
    title: '四半期レポートの構成案を整理して資料作成する',
    scheduleBucket: ScheduleBucket.inbox,
    notes: '売上推移・KPI・来期の改善提案をまとめる必要あり。',
  );

  // Repeating task template + active copy
  final weeklyRule = const RecurrenceRule(
    mode: RecurrenceMode.regular,
    frequency: RecurrenceFrequency.weekly,
    interval: 1,
    weekdays: [DateTime.friday],
    reminderHour: 16,
    reminderMinute: 0,
  );
  final weeklyTemplate = repo.createTask(
    title: '週次レビューを実施する',
    areaId: workArea.id,
    notes: 'Inboxを空にして、停滞プロジェクトと来週のカレンダーを確認する。',
    scheduleBucket: ScheduleBucket.scheduled,
    isRepeatingTemplate: true,
    recurrenceRule: weeklyRule,
    nextOccurrenceDate: d.addDays((DateTime.friday - d.weekday + 7) % 7 == 0 ? 7 : (DateTime.friday - d.weekday + 7) % 7),
    estimatedMinutes: 30,
    checklistTitles: ['Inbox をすべてトリアージ', '期限切れタスクを再スケジュール', '停滞プロジェクトを見直す', 'AI週次レビューを実行'],
    tagIds: [tagReview.id],
  );
  repo.createTask(
    title: '経費精算の提出',
    areaId: workArea.id,
    scheduleBucket: ScheduleBucket.scheduled,
    isRepeatingTemplate: true,
    recurrenceRule: const RecurrenceRule(
      mode: RecurrenceMode.regular,
      frequency: RecurrenceFrequency.monthly,
      monthlyDay: 25,
      addDeadline: true,
      daysEarlier: 5,
    ),
    nextOccurrenceDate: d.day < 25 ? LocalDate(d.year, d.month, 25) : LocalDate(d.year, d.month, 25).addMonths(1, preferredDay: 25),
    estimatedMinutes: 20,
  );
  repo.createTask(
    title: '観葉植物に水をやる',
    areaId: personalArea.id,
    scheduleBucket: ScheduleBucket.scheduled,
    isRepeatingTemplate: true,
    recurrenceRule: const RecurrenceRule(
      mode: RecurrenceMode.afterCompletion,
      frequency: RecurrenceFrequency.daily,
      interval: 4,
    ),
    nextOccurrenceDate: d.addDays(4),
    estimatedMinutes: 5,
  );
  // Ensure one copy exists referencing the template if none materialized yet
  if (weeklyTemplate.nextOccurrenceDate == d) {
    // will be handled by RecurrenceEngine
  }

  // Sample local calendar source so Today view shows calendar strip immediately
  const sampleSourceId = 'sample-local-calendar';
  repo.upsertCalendarSource(
    CalendarSource(
      id: sampleSourceId,
      provider: CalendarProviderType.icsFile,
      displayName: 'サンプル予定（デモ用）',
      enabled: false,
      lastSyncedAt: DateTime.now().toUtc(),
    ),
  );
  repo.replaceCalendarEventsInWindow(
    sourceId: sampleSourceId,
    windowStart: d.toDateTime(0, 0),
    windowEnd: d.addDays(2).toDateTime(0, 0),
    events: [
      CalendarEvent(
        id: 'sample-ev-1',
        sourceId: sampleSourceId,
        externalId: 'demo-standup',
        calendarName: '仕事',
        colorHex: '#2F7CF6',
        title: '朝会・進捗確認',
        startAt: d.toDateTime(9, 30),
        endAt: d.toDateTime(10, 0),
      ),
      CalendarEvent(
        id: 'sample-ev-2',
        sourceId: sampleSourceId,
        externalId: 'demo-design',
        calendarName: '仕事',
        colorHex: '#2F7CF6',
        title: '設計レビュー',
        startAt: d.toDateTime(14, 0),
        endAt: d.toDateTime(15, 0),
      ),
      CalendarEvent(
        id: 'sample-ev-3',
        sourceId: sampleSourceId,
        externalId: 'demo-tomorrow',
        calendarName: 'プライベート',
        colorHex: '#34A853',
        title: 'ランチミーティング',
        startAt: d.addDays(1).toDateTime(12, 0),
        endAt: d.addDays(1).toDateTime(13, 0),
      ),
    ],
  );

  repo.setSetting('seeded_v1', 'true');
}
