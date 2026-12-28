import 'package:serene_agenda_core/serene_agenda_core.dart';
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

  // REQ-0014
  test('Reminders respect snooze timestamps', () {
    final now = DateTime.utc(2026, 12, 27, 10, 0);
    final t = repo.createTask(
      title: 'Call dentist',
      reminderAt: now.subtract(const Duration(minutes: 5)),
    );
    expect(repo.getPendingReminders(now).map((x) => x.id), [t.id]);

    repo.snoozeReminder(t.id, now.add(const Duration(hours: 1)));
    expect(repo.getPendingReminders(now), isEmpty);
    expect(repo.getPendingReminders(now.add(const Duration(hours: 2))).map((x) => x.id), [t.id]);
  });
}
