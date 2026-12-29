import 'package:flutter_local_notifications/flutter_local_notifications.dart';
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

  // REQ-0027
  test('checkDueReminders notifies once per scheduled reminder timestamp and respects snooze', () async {
    final base = DateTime.utc(2026, 12, 29, 9, 0);
    final rel15 = base.add(const Duration(minutes: 15));
    final abs1030 = DateTime.utc(2026, 12, 29, 10, 30);

    final dueTask = repo.createTask(
      title: 'Send report',
      reminderAt: base,
      additionalReminders: [
        ReminderScheduleEntry.relativeMinutes(15),
        ReminderScheduleEntry.absolute(abs1030),
      ],
    );
    final snoozedTask = repo.createTask(
      title: 'Snoozed call',
      reminderAt: base,
    );
    final snoozedTaskTarget = base.add(const Duration(hours: 3));
    repo.snoozeReminder(snoozedTask.id, snoozedTaskTarget);

    final delivered = <String>[];
    await service.checkDueReminders(
      repo,
      now: base,
      onDueInApp: (t) => delivered.add(t.id),
    );
    expect(delivered, [dueTask.id]);

    // Second poll for the same reminder timestamp must not duplicate delivery.
    await service.checkDueReminders(
      repo,
      now: base.add(const Duration(seconds: 30)),
      onDueInApp: (t) => delivered.add(t.id),
    );
    expect(delivered, [dueTask.id]);

    // Relative +15m reminder fires once.
    await service.checkDueReminders(
      repo,
      now: rel15,
      onDueInApp: (t) => delivered.add(t.id),
    );
    expect(delivered, [dueTask.id, dueTask.id]);

    // Snoozing past 10:00 suppresses until 10:05.
    final snoozeTarget = DateTime.utc(2026, 12, 29, 10, 5);
    repo.snoozeReminder(dueTask.id, snoozeTarget);
    await service.checkDueReminders(
      repo,
      now: DateTime.utc(2026, 12, 29, 10, 0),
      onDueInApp: (t) => delivered.add(t.id),
    );
    expect(delivered, [dueTask.id, dueTask.id]);

    // Snooze target triggers once, then absolute 10:30 triggers once.
    await service.checkDueReminders(
      repo,
      now: snoozeTarget,
      onDueInApp: (t) => delivered.add(t.id),
    );
    expect(delivered, [dueTask.id, dueTask.id, dueTask.id]);

    await service.checkDueReminders(
      repo,
      now: abs1030,
      onDueInApp: (t) => delivered.add(t.id),
    );
    expect(delivered, [dueTask.id, dueTask.id, dueTask.id, dueTask.id]);

    // Separate snoozedTask fires once its 3h snooze elapses.
    await service.checkDueReminders(
      repo,
      now: snoozedTaskTarget,
      onDueInApp: (t) => delivered.add(t.id),
    );
    expect(delivered, [dueTask.id, dueTask.id, dueTask.id, dueTask.id, snoozedTask.id]);

    // Two distinct timestamps arriving within one 30s polling window both fire once.
    final burstBase = DateTime.utc(2026, 12, 30, 9, 0, 0);
    final burstSecond = DateTime.utc(2026, 12, 30, 9, 0, 15);
    final burstTask = repo.createTask(
      title: 'Burst task',
      reminderAt: burstBase,
      additionalReminders: [ReminderScheduleEntry.absolute(burstSecond)],
    );
    final burstDelivered = <String>[];
    final burstPoll = DateTime.utc(2026, 12, 30, 9, 0, 30);
    await service.checkDueReminders(
      repo,
      now: burstPoll,
      onDueInApp: (t) => burstDelivered.add(t.id),
    );
    expect(burstDelivered, [burstTask.id, burstTask.id]);
    await service.checkDueReminders(
      repo,
      now: burstPoll.add(const Duration(seconds: 30)),
      onDueInApp: (t) => burstDelivered.add(t.id),
    );
    expect(burstDelivered, [burstTask.id, burstTask.id]);
  });

  // REQ-0028
  test('NotificationService builds native Windows selection actions and registers macOS categories', () async {
    String? registeredCatId;
    List<Map<String, String>>? registeredActions;
    var shouldSucceed = true;
    final customService = NotificationService(
      registerMacOsCategory: (categoryId, actions) async {
        registeredCatId = categoryId;
        registeredActions = actions;
        return shouldSucceed;
      },
    );
    addTearDown(customService.dispose);

    final options = [
      SnoozeOption.relativeMinutes(5),
      SnoozeOption.relativeMinutes(10),
      SnoozeOption.timeOfDay(hour: 14, minute: 30),
      SnoozeOption.timeOfDay(hour: 9, minute: 0, dayOffset: 1),
      SnoozeOption.absolute(DateTime.utc(2026, 12, 30, 12, 0)),
      SnoozeOption.relativeMinutes(180), // 6th option: excluded from native OS limit of 5
    ];
    final task = repo.createTask(
      title: 'Prepare demo',
      reminderAt: DateTime.utc(2026, 12, 29, 9, 0),
      snoozeOptions: options,
    );
    final defaultTask = repo.createTask(
      title: 'Default snooze',
      reminderAt: DateTime.utc(2026, 12, 29, 9, 0),
    );

    // Windows Toast native selection input & actions cap at 5 options.
    final winDetails = NotificationService.buildWindowsDetailsForTask(task);
    expect(winDetails.inputs, hasLength(1));
    final selectionInput = winDetails.inputs.single as WindowsSelectionInput;
    expect(selectionInput.id, NotificationService.windowsSnoozeInputId);
    expect(selectionInput.items, hasLength(5));
    expect(selectionInput.items.first.content, '5分後');
    expect(selectionInput.defaultItem, 'rel:5');
    expect(winDetails.actions, hasLength(2));
    expect(winDetails.actions[0].content, 'スヌーズ');
    expect(winDetails.actions[0].inputId, NotificationService.windowsSnoozeInputId);
    expect(winDetails.actions[1].content, '完了');

    // Response parsing across Windows and macOS formats.
    final winSnoozeParsed = NotificationService.parseNotificationResponse(
      NotificationResponse(
        notificationResponseType: NotificationResponseType.selectedNotificationAction,
        actionId: '${NotificationService.windowsSnoozeArgPrefix}${task.id}',
        data: {NotificationService.windowsSnoozeInputId: 'rel:10'},
      ),
    );
    expect(winSnoozeParsed, (taskId: task.id, actionId: 'snooze|rel:10'));
    final refNow = DateTime.utc(2026, 12, 29, 9, 0);
    expect(
      NotificationService.resolveSnoozeAction(winSnoozeParsed!.actionId, now: refNow),
      DateTime.utc(2026, 12, 29, 9, 10),
    );

    final winDoneParsed = NotificationService.parseNotificationResponse(
      NotificationResponse(
        notificationResponseType: NotificationResponseType.selectedNotificationAction,
        actionId: '${NotificationService.windowsDoneArgPrefix}${task.id}',
      ),
    );
    expect(winDoneParsed, (taskId: task.id, actionId: NotificationService.markDone));

    final macParsed = NotificationService.parseNotificationResponse(
      NotificationResponse(
        notificationResponseType: NotificationResponseType.selectedNotificationAction,
        payload: task.id,
        actionId: 'snooze|tod:0:14:30',
      ),
    );
    expect(macParsed, (taskId: task.id, actionId: 'snooze|tod:0:14:30'));

    // Dynamic macOS category registration (5 snooze actions + Done).
    final customCatId = await customService.prepareMacOsCategoryForTask(task);
    expect(customCatId, startsWith('serene_agenda_snooze_'));
    expect(registeredCatId, customCatId);
    expect(registeredActions, hasLength(6));
    expect(registeredActions!.first['id'], 'snooze|rel:5');
    expect(registeredActions!.last['id'], NotificationService.markDone);

    // Falls back to defaultCategoryId if dynamic registration fails.
    shouldSucceed = false;
    final fallbackCatId = await customService.prepareMacOsCategoryForTask(task);
    expect(fallbackCatId, NotificationService.defaultCategoryId);

    // Default task uses the static default category without dynamic registration override.
    registeredCatId = null;
    final defaultCatId = await customService.prepareMacOsCategoryForTask(defaultTask);
    expect(defaultCatId, NotificationService.defaultCategoryId);
    expect(registeredCatId, isNull);
  });
}
