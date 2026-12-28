import 'dart:async';
import 'dart:io';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:serene_agenda_core/serene_agenda_core.dart';

typedef ReminderActionCallback = void Function(String taskId, String actionId);

// REQ-0014: 30秒ポーリングのリマインダー通知とスヌーズ
/// Cross-platform desktop local notifications service with in-app polling
/// and snooze action handling (macOS, Windows, Linux).
class NotificationService {
  static const String snooze15m = 'snooze_15m';
  static const String snooze1h = 'snooze_1h';
  static const String snoozeTomorrow = 'snooze_tomorrow';
  static const String markDone = 'mark_done';

  final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  final Set<String> _deliveredIds = {};
  Timer? _pollTimer;
  bool _initialized = false;

  ReminderActionCallback? onAction;

  Future<void> initialize({ReminderActionCallback? onAction}) async {
    this.onAction = onAction;
    if (_initialized) return;
    if (!(Platform.isMacOS || Platform.isWindows || Platform.isLinux)) return;

    try {
      final settings = InitializationSettings(
        macOS: DarwinInitializationSettings(
          requestAlertPermission: true,
          requestBadgePermission: true,
          requestSoundPermission: true,
          notificationCategories: [
            DarwinNotificationCategory(
              'serene_agenda_reminder',
              actions: [
                DarwinNotificationAction.plain(snooze15m, '15分後にスヌーズ'),
                DarwinNotificationAction.plain(snooze1h, '1時間後にスヌーズ'),
                DarwinNotificationAction.plain(snoozeTomorrow, '明日 9:00'),
                DarwinNotificationAction.plain(markDone, '完了'),
              ],
            ),
          ],
        ),
        windows: WindowsInitializationSettings(
          appName: 'Serene Agenda',
          appUserModelId: 'dev.windschord.sereneagenda.desktop',
          guid: '9a2d7c41-4a7f-4b9f-9f0c-8f0c857d3b21',
          groupName: 'SereneAgenda',
        ),
        linux: LinuxInitializationSettings(
          defaultActionName: '開く',
        ),
      );

      await _plugin.initialize(
        settings: settings,
        onDidReceiveNotificationResponse: (response) {
          final taskId = response.payload;
          final actionId = response.actionId;
          if (taskId != null && actionId != null && actionId.isNotEmpty) {
            this.onAction?.call(taskId, actionId);
          }
        },
      );
      _initialized = true;
    } catch (_) {
      // Gracefully tolerate missing notification daemon in headless environments.
    }
  }

  void startPolling(SereneAgendaRepository repo, {void Function(Task task)? onDueInApp}) {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      checkDueReminders(repo, onDueInApp: onDueInApp);
    });
  }

  Future<void> checkDueReminders(
    SereneAgendaRepository repo, {
    void Function(Task task)? onDueInApp,
  }) async {
    final now = DateTime.now();
    final pending = repo.getPendingReminders(now);
    for (final task in pending) {
      final stamp = '${task.id}@${task.effectiveReminderAt?.toIso8601String()}';
      if (!_deliveredIds.add(stamp)) continue;
      onDueInApp?.call(task);
      await showReminder(task);
    }
  }

  Future<void> showReminder(Task task) async {
    if (!_initialized) return;
    try {
      const details = NotificationDetails(
        macOS: DarwinNotificationDetails(
          categoryIdentifier: 'serene_agenda_reminder',
          presentAlert: true,
          presentSound: true,
        ),
        linux: LinuxNotificationDetails(
          urgency: LinuxNotificationUrgency.normal,
        ),
        windows: WindowsNotificationDetails(),
      );
      final body = task.notes.trim().isNotEmpty
          ? task.notes.trim()
          : (task.deadline != null ? '締切: ${task.deadline!.toJapaneseLabel()}' : '着手時刻になりました');
      await _plugin.show(
        id: task.id.hashCode & 0x7fffffff,
        title: task.title,
        body: body,
        notificationDetails: details,
        payload: task.id,
      );
    } catch (_) {
      // Ignore notification delivery errors when OS notification center is disabled.
    }
  }

  void dispose() {
    _pollTimer?.cancel();
    _pollTimer = null;
  }
}
