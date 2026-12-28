import 'package:serene_agenda_core/serene_agenda_core.dart';
import 'package:test/test.dart';

void main() {
  late SereneAgendaDatabase db;
  late SereneAgendaRepository repo;
  late RecurrenceEngine engine;

  setUp(() {
    db = SereneAgendaDatabase.inMemory();
    repo = SereneAgendaRepository(db);
    engine = RecurrenceEngine(repo);
  });

  tearDown(() => db.close());

  // REQ-0010
  test('computeNextNominalDate handles multi-weekday weekly, month-end, nth-weekday, and leap years', () {
    // Mon -> Wed -> Fri -> next Mon
    const weeklyRule = RecurrenceRule(
      mode: RecurrenceMode.regular,
      frequency: RecurrenceFrequency.weekly,
      weekdays: [DateTime.monday, DateTime.wednesday, DateTime.friday],
    );
    expect(
      RecurrenceEngine.computeNextNominalDate(weeklyRule, const LocalDate(2026, 12, 21)), // Mon
      const LocalDate(2026, 12, 23), // Wed
    );
    expect(
      RecurrenceEngine.computeNextNominalDate(weeklyRule, const LocalDate(2026, 12, 25)), // Fri
      const LocalDate(2026, 12, 28), // Mon
    );

    // Monthly 31st clamps cleanly in February
    const month31 = RecurrenceRule(frequency: RecurrenceFrequency.monthly, monthlyDay: 31);
    expect(
      RecurrenceEngine.computeNextNominalDate(month31, const LocalDate(2026, 1, 31)),
      const LocalDate(2026, 2, 28),
    );
    expect(
      RecurrenceEngine.computeNextNominalDate(month31, const LocalDate(2028, 1, 31)),
      const LocalDate(2028, 2, 29),
    );

    // 3rd Wednesday of month
    const thirdWed = RecurrenceRule(
      frequency: RecurrenceFrequency.monthly,
      monthlyNthWeekday: MonthlyNthWeekday(nth: 3, weekday: DateTime.wednesday),
    );
    expect(
      RecurrenceEngine.computeNextNominalDate(thirdWed, const LocalDate(2026, 12, 16)),
      const LocalDate(2027, 1, 20),
    );

    // Yearly leap day clamped in non-leap year
    const leap = RecurrenceRule(frequency: RecurrenceFrequency.yearly, yearlyMonth: 2, yearlyDay: 29);
    expect(
      RecurrenceEngine.computeNextNominalDate(leap, const LocalDate(2024, 2, 29)),
      const LocalDate(2025, 2, 28),
    );

    // End date cutoff
    const capped = RecurrenceRule(
      frequency: RecurrenceFrequency.daily,
      endDate: LocalDate(2026, 12, 28),
    );
    expect(
      RecurrenceEngine.computeNextNominalDate(capped, const LocalDate(2026, 12, 28)),
      isNull,
    );
  });

  // REQ-0010
  test('daysEarlier spawns copy early with deadline set to nominal date and reminder time', () {
    final template = repo.createTask(
      title: '経費精算',
      isRepeatingTemplate: true,
      scheduleBucket: ScheduleBucket.scheduled,
      recurrenceRule: const RecurrenceRule(
        mode: RecurrenceMode.regular,
        frequency: RecurrenceFrequency.monthly,
        monthlyDay: 15,
        addDeadline: true,
        daysEarlier: 5,
        reminderHour: 9,
        reminderMinute: 30,
      ),
      nextOccurrenceDate: const LocalDate(2027, 1, 15),
    );

    // On Jan 9 it should NOT spawn yet
    expect(engine.materializeDueOccurrences(const LocalDate(2027, 1, 9)), isEmpty);

    // On Jan 10 (5 days earlier) it MUST spawn with deadline Jan 15
    final created = engine.materializeDueOccurrences(const LocalDate(2027, 1, 10));
    expect(created, hasLength(1));
    final copy = created.first;
    expect(copy.startDate, const LocalDate(2027, 1, 10));
    expect(copy.deadline, const LocalDate(2027, 1, 15));
    expect(copy.reminderAt, isNotNull);
    expect(copy.repeatingTemplateId, template.id);

    // Template advances to Feb 15
    final updatedTemplate = repo.getTask(template.id)!;
    expect(updatedTemplate.nextOccurrenceDate, const LocalDate(2027, 2, 15));

    // Re-running on Jan 10 does not duplicate
    expect(engine.materializeDueOccurrences(const LocalDate(2027, 1, 10)), isEmpty);
  });

  // REQ-0011
  test('afterCompletion creates single copy and advances next date from completion date', () {
    final template = repo.createTask(
      title: '水やり',
      isRepeatingTemplate: true,
      scheduleBucket: ScheduleBucket.scheduled,
      recurrenceRule: const RecurrenceRule(
        mode: RecurrenceMode.afterCompletion,
        frequency: RecurrenceFrequency.daily,
        interval: 3,
      ),
      nextOccurrenceDate: const LocalDate(2026, 12, 27),
    );

    final spawned = engine.materializeDueOccurrences(const LocalDate(2026, 12, 27));
    expect(spawned, hasLength(1));
    // Still won't spawn a second open copy
    expect(engine.materializeDueOccurrences(const LocalDate(2026, 12, 30)), isEmpty);

    // Completing on Dec 29 schedules next copy for Jan 1 (+3 days from completion!)
    engine.completeTaskWithRecurrence(spawned.first.id, DateTime(2026, 12, 29, 10, 0));
    expect(repo.getTask(template.id)!.nextOccurrenceDate, const LocalDate(2027, 1, 1));
  });

  // REQ-0012
  test('Rescheduling regular repeating copy supports Make Exception vs Update Rule', () {
    final monday = const LocalDate(2026, 12, 21);
    final template = repo.createTask(
      title: '定例MTG準備',
      isRepeatingTemplate: true,
      scheduleBucket: ScheduleBucket.scheduled,
      recurrenceRule: const RecurrenceRule(
        mode: RecurrenceMode.regular,
        frequency: RecurrenceFrequency.weekly,
        weekdays: [DateTime.monday],
      ),
      nextOccurrenceDate: monday,
    );

    final copy = engine.materializeDueOccurrences(monday).first;
    // Exception: move copy to Tuesday, rule stays Monday
    final tuesday = const LocalDate(2026, 12, 22);
    final movedExc = engine.rescheduleRepeatingCopy(
      copy.id,
      tuesday,
      RescheduleChoice.makeException,
      today: monday,
    );
    expect(movedExc.startDate, tuesday);
    expect(movedExc.recurrenceExceptionDate, monday);
    expect(repo.getTask(template.id)!.recurrenceRule!.weekdays, [DateTime.monday]);

    // Update Rule: move copy to Wednesday -> rule switches to Wednesday
    final wednesday = const LocalDate(2026, 12, 23);
    final movedRule = engine.rescheduleRepeatingCopy(
      copy.id,
      wednesday,
      RescheduleChoice.updateRule,
      today: monday,
    );
    expect(movedRule.startDate, wednesday);
    expect(repo.getTask(template.id)!.recurrenceRule!.weekdays, [DateTime.wednesday]);
    expect(repo.getTask(template.id)!.nextOccurrenceDate, const LocalDate(2026, 12, 30));
  });

  // REQ-0013
  test('Repeating project clones headings, tasks, and checklists', () {
    final projTpl = repo.createProject(
      title: '月次締め',
      isRepeatingTemplate: true,
      scheduleBucket: ScheduleBucket.scheduled,
      recurrenceRule: const RecurrenceRule(
        frequency: RecurrenceFrequency.monthly,
        monthlyDay: 1,
      ),
      nextOccurrenceDate: const LocalDate(2027, 1, 1),
    );
    final h = repo.createHeading(projectId: projTpl.id, title: '請求処理');
    repo.createTask(
      title: '請求書送付',
      projectId: projTpl.id,
      headingId: h.id,
      isRepeatingTemplate: true,
      checklistTitles: ['PDF出力', 'メール送信'],
    );

    final spawnedProj = engine.createNextProjectCopyEarly(projTpl.id, today: const LocalDate(2026, 12, 27));
    expect(spawnedProj, isNotNull);
    final detail = repo.getProjectDetail(spawnedProj!.id, today: const LocalDate(2026, 12, 27))!;
    expect(detail.headingGroups, hasLength(1));
    expect(detail.headingGroups.first.heading.title, '請求処理');
    expect(detail.headingGroups.first.tasks, hasLength(1));
    expect(detail.headingGroups.first.tasks.first.checklistItems, hasLength(2));
  });
}
