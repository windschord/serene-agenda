import 'dart:io';

import 'package:serene_agenda_core/serene_agenda_core.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

void main() {
  late SereneAgendaDatabase db;
  late SereneAgendaRepository repo;
  final today = const LocalDate(2026, 12, 27);

  setUp(() {
    db = SereneAgendaDatabase.inMemory();
    repo = SereneAgendaRepository(db);
  });

  tearDown(() => db.close());

  // REQ-0023
  test('SQLCipher key validation rejects malformed keys', () {
    expect(
      () => SereneAgendaDatabase.inMemory(encryptionKeyHex: 'too-short'),
      throwsArgumentError,
    );
  });

  // REQ-0003
  test('Smart lists follow GTD semantics (Today, This Evening, Deadline, Anytime, Someday)', () {
    final inbox = repo.createTask(title: 'Inbox item', scheduleBucket: ScheduleBucket.inbox);
    final tToday = repo.createTask(title: 'Today task', scheduleBucket: ScheduleBucket.today, startDate: today);
    final tEvening = repo.createTask(title: 'Evening task', scheduleBucket: ScheduleBucket.thisEvening, startDate: today);
    final tDeadlineToday = repo.createTask(
      title: 'Due today from project',
      scheduleBucket: ScheduleBucket.anytime,
      deadline: today,
    );
    final tFuture = repo.createTask(
      title: 'Future task',
      scheduleBucket: ScheduleBucket.scheduled,
      startDate: today.addDays(3),
    );
    final tSomedayDue = repo.createTask(
      title: 'Someday task with deadline',
      scheduleBucket: ScheduleBucket.someday,
      deadline: today,
    );

    expect(repo.getInbox().map((t) => t.id), [inbox.id]);

    final todayBuckets = repo.getToday(today);
    expect(todayBuckets.daytime.map((t) => t.id), containsAll([tToday.id, tDeadlineToday.id]));
    expect(todayBuckets.daytime.map((t) => t.id), isNot(contains(tFuture.id)));
    expect(todayBuckets.daytime.map((t) => t.id), isNot(contains(tSomedayDue.id)));
    expect(todayBuckets.evening.map((t) => t.id), [tEvening.id]);

    final anytime = repo.getAnytime(today);
    expect(anytime.map((t) => t.id), contains(tDeadlineToday.id));
    expect(anytime.map((t) => t.id), isNot(contains(inbox.id)));
    expect(anytime.map((t) => t.id), isNot(contains(tFuture.id)));

    expect(repo.getSomeday().map((t) => t.id), [tSomedayDue.id]);
  });

  // REQ-0001, REQ-0002
  test('Project progress excludes canceled tasks and supports headings and tag inheritance', () {
    final parentTag = repo.createTag(name: 'Work');
    final childTag = repo.createTag(name: 'Urgent', parentId: parentTag.id);

    final area = repo.createArea(title: '仕事', tagIds: [parentTag.id]);
    final project = repo.createProject(title: 'Launch', areaId: area.id);
    final h1 = repo.createHeading(projectId: project.id, title: 'Phase 1');

    final t1 = repo.createTask(title: 'Done', projectId: project.id, headingId: h1.id, status: TaskStatus.completed);
    final t2 = repo.createTask(title: 'Open', projectId: project.id, headingId: h1.id, tagIds: [childTag.id]);
    repo.createTask(title: 'Canceled', projectId: project.id, headingId: h1.id, status: TaskStatus.canceled);

    final detail = repo.getProjectDetail(project.id, today: today)!;
    expect(detail.progress.completed, 1);
    expect(detail.progress.total, 2);
    expect(detail.progress.ratio, closeTo(0.5, 0.001));
    expect(detail.headingGroups.first.tasks.map((t) => t.id), [t2.id]);
    expect(detail.completedTasks.where((t) => t.isCompleted).map((t) => t.id), [t1.id]);
    expect(detail.completedTasks.where((t) => t.isCanceled), hasLength(1));

    // Area tag inheritance + hierarchical filtering
    final hydrated = repo.getTask(t2.id)!;
    expect(hydrated.effectiveTags.map((t) => t.name), containsAll(['Work', 'Urgent']));
    expect(repo.filterTasksByTag([hydrated], parentTag.id), hasLength(1));
  });

  // REQ-0005
  test('Quick Find searches tasks, notes, checklists, headings, projects, areas, tags', () {
    final proj = repo.createProject(title: 'Alpha Project');
    repo.createHeading(projectId: proj.id, title: 'Beta Section');
    repo.createTask(
      title: 'Deploy app',
      projectId: proj.id,
      checklistTitles: ['Verify signature'],
    );
    expect(repo.search('signature').any((h) => h.kind == SearchHitKind.task), isTrue);
    expect(repo.search('beta').any((h) => h.kind == SearchHitKind.heading), isTrue);
    expect(repo.search('alpha').any((h) => h.kind == SearchHitKind.project), isTrue);
  });

  // REQ-0007
  test('Trash, restore, emptyTrash, and logbook work properly', () {
    final t = repo.createTask(title: 'Temp task', scheduleBucket: ScheduleBucket.today, startDate: today);
    repo.trashTask(t.id);
    expect(repo.getTrash().map((x) => x.id), [t.id]);
    expect(repo.getToday(today).daytime, isEmpty);

    repo.restoreTask(t.id);
    expect(repo.getTrash(), isEmpty);
    expect(repo.getToday(today).daytime, hasLength(1));

    repo.trashTask(t.id);
    repo.emptyTrash();
    expect(repo.getTrash(), isEmpty);
    expect(repo.getTask(t.id), isNull);

    final done = repo.createTask(title: 'Done task', status: TaskStatus.completed);
    expect(repo.logCompletedTasks(), 1);
    expect(repo.getLogbook().map((x) => x.id), contains(done.id));
  });

  // REQ-0027
  test('Multi-reminder schedules fire relative and absolute times and respect snooze', () {
    final base = DateTime.utc(2026, 12, 29, 10, 0);
    final absSecond = DateTime.utc(2026, 12, 29, 11, 30);
    final t = repo.createTask(
      title: 'Call dentist',
      reminderAt: base,
      additionalReminders: [
        ReminderScheduleEntry.relativeMinutes(15), // 10:15
        ReminderScheduleEntry.absolute(absSecond), // 11:30
      ],
    );

    // Before first reminder.
    expect(repo.getPendingReminders(base.subtract(const Duration(minutes: 1))), isEmpty);
    // At base reminder (10:00).
    expect(repo.getPendingReminders(base).single.activeDueReminderAt(base), base);

    // Snooze until 10:20 suppresses the 10:15 relative reminder.
    final snoozeTarget = DateTime.utc(2026, 12, 29, 10, 20);
    repo.snoozeReminder(t.id, snoozeTarget);
    expect(repo.getPendingReminders(DateTime.utc(2026, 12, 29, 10, 15)), isEmpty);
    // Fires again at snooze target (10:20).
    expect(repo.getPendingReminders(snoozeTarget).single.activeDueReminderAt(snoozeTarget), snoozeTarget);
    // Later absolute reminder (11:30) becomes the latest due timestamp.
    expect(repo.getPendingReminders(absSecond).single.activeDueReminderAt(absSecond), absSecond);

    // Completed and trashed tasks must not trigger reminders.
    final completed = repo.createTask(
      title: 'Done reminder',
      status: TaskStatus.completed,
      reminderAt: base,
    );
    final trashed = repo.createTask(title: 'Trashed reminder', reminderAt: base);
    repo.trashTask(trashed.id);
    final futureOnly = repo.createTask(
      title: 'Future reminder',
      reminderAt: absSecond.add(const Duration(hours: 2)),
    );
    final pendingIds = repo.getPendingReminders(absSecond).map((x) => x.id).toSet();
    expect(pendingIds, contains(t.id));
    expect(pendingIds, isNot(contains(completed.id)));
    expect(pendingIds, isNot(contains(trashed.id)));
    expect(pendingIds, isNot(contains(futureOnly.id)));

    // Two distinct timestamps inside one 30s polling window must both be returned.
    final burstBase = DateTime.utc(2026, 12, 29, 9, 0, 0);
    final burstSecond = DateTime.utc(2026, 12, 29, 9, 0, 15);
    final burstTask = repo.createTask(
      title: 'Burst reminders',
      reminderAt: burstBase,
      additionalReminders: [ReminderScheduleEntry.absolute(burstSecond)],
    );
    expect(
      burstTask.dueReminderTimes(DateTime.utc(2026, 12, 29, 9, 0, 30)),
      [burstBase, burstSecond],
    );
  });

  // REQ-0026
  test('Schema v2 includes sync_version on all 6 core tables and increments on updates and soft deletes', () {
    final versionRow = db.raw.select("SELECT value FROM schema_meta WHERE key = 'schema_version';");
    expect(versionRow.single['value'], '3');

    for (final table in ['areas', 'projects', 'headings', 'tasks', 'checklist_items', 'tags']) {
      final cols = db.raw.select('PRAGMA table_info($table);').map((r) => r['name']).toSet();
      expect(cols, contains('sync_version'), reason: '$table must have sync_version');
    }

    final project = repo.createProject(title: 'Sync PJ');
    final heading = repo.createHeading(projectId: project.id, title: 'Section 1');
    final updatedHeading = repo.updateHeading(heading.id, title: 'Section 1B');
    expect(updatedHeading.syncVersion, 2);
    repo.deleteHeading(heading.id);
    final deletedHeadingVer =
        (db.raw.select('SELECT sync_version FROM headings WHERE id = ?;', [heading.id]).single['sync_version'] as num)
            .toInt();
    expect(deletedHeadingVer, 3);

    final task = repo.createTask(title: 'Checklist host', projectId: project.id, checklistTitles: ['Step 1']);
    final item = task.checklistItems.single;
    expect(item.syncVersion, 1);
    repo.updateChecklistItem(item.id, completed: true);
    final updatedItem = repo.getTask(task.id)!.checklistItems.single;
    expect(updatedItem.syncVersion, 2);
    repo.deleteChecklistItem(item.id);
    final deletedItemVer =
        (db.raw.select('SELECT sync_version FROM checklist_items WHERE id = ?;', [item.id]).single['sync_version']
                as num)
            .toInt();
    expect(deletedItemVer, 3);

    final parentTag = repo.createTag(name: 'ParentTag');
    final childTag = repo.createTag(name: 'ChildTag', parentId: parentTag.id);
    expect(parentTag.syncVersion, 1);
    expect(childTag.syncVersion, 1);
    repo.deleteTag(parentTag.id);
    final childAfterParentDelete = repo.getTag(childTag.id)!;
    expect(childAfterParentDelete.parentId, isNull);
    expect(childAfterParentDelete.syncVersion, 2);
    final deletedParentVer =
        (db.raw.select('SELECT sync_version FROM tags WHERE id = ?;', [parentTag.id]).single['sync_version'] as num)
            .toInt();
    expect(deletedParentVer, 2);

    // JSON export/fromJson handles both v2 syncVersion and legacy entries lacking it.
    final exported = ExportService(repo).exportJson();
    expect(exported, contains('"syncVersion"'));
    final legacyHeading = Heading.fromJson({
      'id': 'h-legacy',
      'projectId': 'p-legacy',
      'title': 'Legacy',
      'createdAt': '2026-12-27T00:00:00.000Z',
      'updatedAt': '2026-12-27T00:00:00.000Z',
    });
    expect(legacyHeading.syncVersion, 1);
  });

  // REQ-0026
  test('Opening legacy v1 DB migrates headings, checklist_items, and tags to sync_version idempotently', () {
    final tempDir = Directory.systemTemp.createTempSync('serene_agenda_mig_');
    addTearDown(() => tempDir.deleteSync(recursive: true));
    final dbPath = '${tempDir.path}/legacy_v1.db';

    final raw = sqlite3.open(dbPath);
    raw.execute("CREATE TABLE schema_meta (key TEXT PRIMARY KEY, value TEXT NOT NULL);");
    raw.execute("INSERT INTO schema_meta (key, value) VALUES ('schema_version', '1');");
    raw.execute(
      "CREATE TABLE projects (id TEXT PRIMARY KEY, area_id TEXT, title TEXT NOT NULL, notes TEXT NOT NULL DEFAULT '', status TEXT NOT NULL DEFAULT 'open', schedule_bucket TEXT NOT NULL DEFAULT 'anytime', start_date TEXT, deadline TEXT, completed_at TEXT, trashed_at TEXT, sort_order INTEGER NOT NULL DEFAULT 0, is_repeating_template INTEGER NOT NULL DEFAULT 0, repeating_template_id TEXT, recurrence_rule_json TEXT, recurrence_paused INTEGER NOT NULL DEFAULT 0, next_occurrence_date TEXT, created_at TEXT NOT NULL, updated_at TEXT NOT NULL, deleted_at TEXT, sync_version INTEGER NOT NULL DEFAULT 1);",
    );
    raw.execute(
      "CREATE TABLE tasks (id TEXT PRIMARY KEY, title TEXT NOT NULL, notes TEXT NOT NULL DEFAULT '', status TEXT NOT NULL DEFAULT 'open', area_id TEXT, project_id TEXT, heading_id TEXT, schedule_bucket TEXT NOT NULL DEFAULT 'inbox', start_date TEXT, reminder_at TEXT, reminder_snoozed_until TEXT, deadline TEXT, estimated_minutes INTEGER, completed_at TEXT, trashed_at TEXT, logged_at TEXT, sort_order INTEGER NOT NULL DEFAULT 0, today_sort_order INTEGER NOT NULL DEFAULT 0, is_repeating_template INTEGER NOT NULL DEFAULT 0, repeating_template_id TEXT, recurrence_rule_json TEXT, recurrence_paused INTEGER NOT NULL DEFAULT 0, next_occurrence_date TEXT, recurrence_exception_date TEXT, ai_metadata_json TEXT, created_at TEXT NOT NULL, updated_at TEXT NOT NULL, deleted_at TEXT, sync_version INTEGER NOT NULL DEFAULT 1);",
    );
    raw.execute(
      'CREATE TABLE headings (id TEXT PRIMARY KEY, project_id TEXT NOT NULL, title TEXT NOT NULL, collapsed INTEGER NOT NULL DEFAULT 0, archived INTEGER NOT NULL DEFAULT 0, sort_order INTEGER NOT NULL DEFAULT 0, created_at TEXT NOT NULL, updated_at TEXT NOT NULL, deleted_at TEXT);',
    );
    raw.execute(
      'CREATE TABLE checklist_items (id TEXT PRIMARY KEY, task_id TEXT NOT NULL, title TEXT NOT NULL, completed INTEGER NOT NULL DEFAULT 0, canceled INTEGER NOT NULL DEFAULT 0, sort_order INTEGER NOT NULL DEFAULT 0, created_at TEXT NOT NULL, updated_at TEXT NOT NULL, deleted_at TEXT);',
    );
    raw.execute(
      'CREATE TABLE tags (id TEXT PRIMARY KEY, name TEXT NOT NULL, parent_id TEXT, shortcut TEXT, sort_order INTEGER NOT NULL DEFAULT 0, created_at TEXT NOT NULL, updated_at TEXT NOT NULL, deleted_at TEXT);',
    );
    raw.execute(
      "INSERT INTO projects (id, title, created_at, updated_at) VALUES ('p1', 'Legacy PJ', '2026-12-01T00:00:00Z', '2026-12-01T00:00:00Z');",
    );
    raw.execute(
      "INSERT INTO headings (id, project_id, title, created_at, updated_at) VALUES ('h1', 'p1', 'Legacy H', '2026-12-01T00:00:00Z', '2026-12-01T00:00:00Z');",
    );
    raw.execute(
      "INSERT INTO tasks (id, title, project_id, created_at, updated_at) VALUES ('t1', 'Legacy T', 'p1', '2026-12-01T00:00:00Z', '2026-12-01T00:00:00Z');",
    );
    raw.execute(
      "INSERT INTO checklist_items (id, task_id, title, created_at, updated_at) VALUES ('c1', 't1', 'Legacy C', '2026-12-01T00:00:00Z', '2026-12-01T00:00:00Z');",
    );
    raw.execute(
      "INSERT INTO tags (id, name, created_at, updated_at) VALUES ('g1', 'LegacyTag', '2026-12-01T00:00:00Z', '2026-12-01T00:00:00Z');",
    );
    raw.dispose();

    final migrated = SereneAgendaDatabase.openFile(dbPath);
    expect(
      migrated.raw.select("SELECT value FROM schema_meta WHERE key = 'schema_version';").single['value'],
      '3',
    );
    final migratedTaskCols =
        migrated.raw.select('PRAGMA table_info(tasks);').map((r) => r['name']).toSet();
    expect(migratedTaskCols, containsAll(['additional_reminders_json', 'snooze_options_json']));
    expect(
      migrated.raw.select("SELECT title, sync_version FROM headings WHERE id = 'h1';").single['sync_version'],
      1,
    );
    expect(
      migrated.raw.select("SELECT title, sync_version FROM checklist_items WHERE id = 'c1';").single['sync_version'],
      1,
    );
    expect(
      migrated.raw.select("SELECT name, sync_version FROM tags WHERE id = 'g1';").single['sync_version'],
      1,
    );
    migrated.close();

    // Reopening must be idempotent without errors or data loss.
    final reopened = SereneAgendaDatabase.openFile(dbPath);
    expect(
      reopened.raw.select("SELECT title FROM headings WHERE id = 'h1';").single['title'],
      'Legacy H',
    );
    expect(
      reopened.raw.select("SELECT title FROM checklist_items WHERE id = 'c1';").single['title'],
      'Legacy C',
    );
    expect(
      reopened.raw.select("SELECT name FROM tags WHERE id = 'g1';").single['name'],
      'LegacyTag',
    );
    reopened.close();
  });

  // REQ-0028
  test('Task custom snooze options persist, export/import, and copy on recurrence', () {
    final defaultTask = repo.createTask(title: 'Default options');
    expect(defaultTask.snoozeOptions, isEmpty);
    expect(defaultTask.effectiveSnoozeOptions, SnoozeOption.defaults);

    final absTarget = DateTime.utc(2026, 12, 30, 15, 0);
    final options = [
      SnoozeOption.relativeMinutes(5),
      SnoozeOption.timeOfDay(hour: 14, minute: 30),
      SnoozeOption.timeOfDay(hour: 9, minute: 0, dayOffset: 1),
      SnoozeOption.absolute(absTarget),
    ];
    final task = repo.createTask(
      title: 'Custom snooze task',
      reminderAt: DateTime.utc(2026, 12, 29, 9, 0),
      additionalReminders: [
        ReminderScheduleEntry.relativeMinutes(20),
        ReminderScheduleEntry.absolute(DateTime.utc(2026, 12, 29, 12, 0)),
      ],
      snoozeOptions: options,
    );

    final reloaded = repo.getTask(task.id)!;
    expect(reloaded.snoozeOptions, options);
    expect(reloaded.additionalReminders, hasLength(2));

    // Encode/decode tokens round-trip and reject malformed inputs.
    for (final opt in options) {
      expect(SnoozeOption.decodeActionToken(opt.encodeActionToken()), opt);
    }
    expect(SnoozeOption.decodeActionToken('rel:0'), isNull);
    expect(SnoozeOption.decodeActionToken('tod:0:25:00'), isNull);
    expect(SnoozeOption.decodeActionToken('invalid'), isNull);

    // timeOfDay rolls over to next day when already passed today.
    final nowLocal = DateTime(2026, 12, 29, 15, 0);
    final rolled = SnoozeOption.timeOfDay(hour: 14, minute: 30).resolveTarget(nowLocal).toLocal();
    expect(rolled, DateTime(2026, 12, 30, 14, 30));

    // snoozeReminderWithOption sets reminderSnoozedUntil using relative option.
    final baseUtc = DateTime.utc(2026, 12, 29, 9, 0);
    final snoozed = repo.snoozeReminderWithOption(task.id, options.first, now: baseUtc);
    expect(snoozed.reminderSnoozedUntil, DateTime.utc(2026, 12, 29, 9, 5));

    // Export/import preserves additionalReminders and snoozeOptions.
    final json = ExportService(repo).exportJson();
    final importDb = SereneAgendaDatabase.inMemory();
    addTearDown(importDb.close);
    final importRepo = SereneAgendaRepository(importDb);
    ExportService(importRepo).importJson(json);
    final imported = importRepo.getTask(task.id)!;
    expect(imported.snoozeOptions, options);
    expect(imported.additionalReminders, hasLength(2));

    // Recurrence materialization copies snoozeOptions and relative additionalReminders only.
    const today = LocalDate(2026, 12, 29);
    final template = repo.createTask(
      title: 'Repeating reminder',
      isRepeatingTemplate: true,
      nextOccurrenceDate: today,
      recurrenceRule: const RecurrenceRule(
        mode: RecurrenceMode.regular,
        frequency: RecurrenceFrequency.daily,
        interval: 1,
        reminderHour: 8,
        reminderMinute: 0,
      ),
      additionalReminders: [
        ReminderScheduleEntry.relativeMinutes(30),
        ReminderScheduleEntry.absolute(DateTime.utc(2026, 12, 29, 13, 0)),
      ],
      snoozeOptions: options,
    );
    RecurrenceEngine(repo).materializeDueOccurrences(today);
    final spawned = repo.listAllTasks().singleWhere((t) => t.repeatingTemplateId == template.id);
    expect(spawned.snoozeOptions, options);
    expect(spawned.additionalReminders, [ReminderScheduleEntry.relativeMinutes(30)]);
  });
}
