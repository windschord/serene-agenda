import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:serene_agenda_app/main.dart';
import 'package:serene_agenda_app/platform/secure_secret_store.dart';
import 'package:serene_agenda_app/state/serene_agenda_controller.dart';
import 'package:serene_agenda_app/widgets/when_popover_dialog.dart';
import 'package:serene_agenda_core/serene_agenda_core.dart';

void main() {
  const fixedToday = LocalDate(2026, 12, 29);

  // REQ-0027, REQ-0028
  testWidgets(
    'WhenPopoverDialog and HomeShell support per-task multiple reminders and custom snooze options',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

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
                    initialBucket: ScheduleBucket.today,
                    initialDate: fixedToday,
                    initialReminderAt: DateTime(2026, 12, 29, 9, 0),
                  );
                },
                child: const Text('OpenWhen'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('OpenWhen'));
      await tester.pumpAndSettle();

      // Add a relative additional reminder (+10分).
      await tester.tap(find.text('+相対時間'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('+10分'));
      await tester.pumpAndSettle();
      expect(find.text('+10分'), findsOneWidget);

      // Add two relative custom snooze options (5分後, 30分後).
      await tester.tap(find.text('+相対スヌーズ'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('5分後'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('+相対スヌーズ'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('30分後'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('決定'));
      await tester.pumpAndSettle();

      expect(result, isNotNull);
      expect(result!.additionalReminders, [ReminderScheduleEntry.relativeMinutes(10)]);
      expect(
        result!.snoozeOptions,
        [SnoozeOption.relativeMinutes(5), SnoozeOption.relativeMinutes(30)],
      );

      // Verify HomeShell due reminder banner exposes all 6 custom snooze options
      // (exceeding OS native limit of 5) and snoozes the task when tapped.
      final db = SereneAgendaDatabase.inMemory();
      addTearDown(db.close);
      final repo = SereneAgendaRepository(db);
      final sixOptions = [
        SnoozeOption.relativeMinutes(5),
        SnoozeOption.relativeMinutes(10),
        SnoozeOption.relativeMinutes(20),
        SnoozeOption.relativeMinutes(30),
        SnoozeOption.relativeMinutes(60),
        SnoozeOption.relativeMinutes(180),
      ];
      final task = repo.createTask(
        title: 'Multi snooze task',
        scheduleBucket: ScheduleBucket.today,
        startDate: fixedToday,
        reminderAt: DateTime.utc(2026, 12, 29, 9, 0),
        additionalReminders: [ReminderScheduleEntry.relativeMinutes(15)],
        snoozeOptions: sixOptions,
      );
      final controller = SereneAgendaController(
        database: db,
        secretStore: InMemorySecretStore(),
        todayOverride: fixedToday,
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(SereneAgendaApp(controller: controller));
      await tester.pumpAndSettle();

      // Task card shows multi-reminder count badge '2'.
      expect(find.text('2'), findsOneWidget);

      // Trigger in-app due reminder banner and confirm all 6 options render.
      controller.showDueReminder(task);
      await tester.pumpAndSettle();
      final banner = find.byKey(const Key('due_reminder_banner'));
      expect(banner, findsOneWidget);
      for (final opt in sixOptions) {
        expect(find.descendant(of: banner, matching: find.text(opt.labelJa)), findsOneWidget);
      }

      // Tap the 6th option ('3時間後') and verify DB snooze timestamp updated to ~now+3h.
      final beforeTap = DateTime.now().toUtc();
      await tester.tap(find.descendant(of: banner, matching: find.text('3時間後')));
      await tester.pumpAndSettle();
      final afterTap = DateTime.now().toUtc();
      expect(find.byKey(const Key('due_reminder_banner')), findsNothing);
      final updated = repo.getTask(task.id)!;
      expect(updated.reminderSnoozedUntil, isNotNull);
      final snoozedUtc = updated.reminderSnoozedUntil!.toUtc();
      expect(
        snoozedUtc.isBefore(beforeTap.add(const Duration(hours: 3)).subtract(const Duration(seconds: 2))),
        isFalse,
      );
      expect(
        snoozedUtc.isAfter(afterTap.add(const Duration(hours: 3)).add(const Duration(seconds: 2))),
        isFalse,
      );

      // Editing only snoozeOptions via scheduleTask must preserve reminderSnoozedUntil.
      controller.scheduleTask(
        task.id,
        bucket: updated.scheduleBucket,
        startDate: updated.startDate,
        reminderAt: updated.reminderAt,
        additionalReminders: updated.additionalReminders,
        snoozeOptions: [...sixOptions, SnoozeOption.relativeMinutes(240)],
      );
      expect(
        repo.getTask(task.id)!.reminderSnoozedUntil?.toUtc(),
        snoozedUtc,
      );

      // Simultaneous due reminders display FIFO without overwriting earlier banners.
      final taskA = repo.createTask(
        title: 'Due A',
        scheduleBucket: ScheduleBucket.today,
        startDate: fixedToday,
        reminderAt: DateTime.utc(2026, 12, 29, 8, 0),
      );
      final taskB = repo.createTask(
        title: 'Due B',
        scheduleBucket: ScheduleBucket.today,
        startDate: fixedToday,
        reminderAt: DateTime.utc(2026, 12, 29, 8, 5),
      );
      controller.showDueReminder(taskA);
      controller.showDueReminder(taskB);
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(const Key('due_reminder_banner')),
          matching: find.textContaining('Due A'),
        ),
        findsOneWidget,
      );
      controller.completeTask(taskA.id);
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(const Key('due_reminder_banner')),
          matching: find.textContaining('Due B'),
        ),
        findsOneWidget,
      );
      controller.completeTask(taskB.id);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('due_reminder_banner')), findsNothing);

      // Expanded TaskCard snooze menu also exposes all 6+ options.
      await tester.tap(find.text('Multi snooze task'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('スヌーズ'));
      await tester.pumpAndSettle();
      for (final opt in sixOptions) {
        expect(find.text(opt.labelJa), findsWidgets);
      }
    },
  );
}
