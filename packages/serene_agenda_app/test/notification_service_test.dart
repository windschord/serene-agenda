import 'package:flutter_test/flutter_test.dart';
import 'package:serene_agenda_app/platform/notification_service.dart';
import 'package:serene_agenda_core/serene_agenda_core.dart';

void main() {
  late SereneAgendaDatabase db;
  late SereneAgendaRepository repo;
  late NotificationService service;

  setUp(() {
    db = SereneAgendaDatabase.inMemory();
    repo = SereneAgendaRepository(db);
    service = NotificationService();
  });

  tearDown(() {
    service.dispose();
    db.close();
  });

  // REQ-0014
  test('checkDueReminders notifies once per reminder timestamp and respects snooze', () async {
    final dueTask = repo.createTask(
      title: 'Send report',
      reminderAt: DateTime.now().subtract(const Duration(minutes: 2)),
    );
    final snoozedTask = repo.createTask(
      title: 'Snoozed call',
      reminderAt: DateTime.now().subtract(const Duration(minutes: 5)),
    );
    repo.snoozeReminder(snoozedTask.id, DateTime.now().add(const Duration(hours: 1)));

    final delivered = <String>[];
    await service.checkDueReminders(repo, onDueInApp: (t) => delivered.add(t.id));
    expect(delivered, [dueTask.id]);

    // Second poll for the same reminder timestamp must not duplicate delivery.
    await service.checkDueReminders(repo, onDueInApp: (t) => delivered.add(t.id));
    expect(delivered, [dueTask.id]);

    // After snoozing into the past, the updated effectiveReminderAt triggers once again.
    repo.snoozeReminder(dueTask.id, DateTime.now().subtract(const Duration(seconds: 5)));
    await service.checkDueReminders(repo, onDueInApp: (t) => delivered.add(t.id));
    expect(delivered, [dueTask.id, dueTask.id]);
  });
}
