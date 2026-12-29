import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:serene_agenda_core/serene_agenda_core.dart';

typedef ReminderActionCallback = void Function(String taskId, String actionId);
typedef MacOsCategoryRegistrar = Future<bool> Function(
  String categoryId,
  List<Map<String, String>> actions,
);

// REQ-0027, REQ-0028: 複数リマインダー30秒ポーリングとタスク別カスタムスヌーズOSネイティブ通知
/// Cross-platform desktop local notifications service with 30-second polling,
/// multi-reminder deduplication, and native per-task snooze actions (macOS, Windows, Linux).
class NotificationService {
  static const String snooze15m = 'snooze_15m';
  static const String snooze1h = 'snooze_1h';
  static const String snoozeTomorrow = 'snooze_tomorrow';
  static const String markDone = 'mark_done';

  static const String defaultCategoryId = 'serene_agenda_reminder';
  static const String macOsChannelName = 'dev.windschord.serene_agenda/notifications';
  static const String windowsSnoozeInputId = 'snooze_option';
  static const int maxNativeSnoozeOptions = 5;
  static const String snoozeActionPrefix = 'snooze|';
  static const String windowsSnoozeArgPrefix = 'win_snooze:';
  static const String windowsDoneArgPrefix = 'win_done:';

  static const MethodChannel _macOsChannel = MethodChannel(macOsChannelName);

  final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  final MacOsCategoryRegistrar _registerMacOsCategory;
  final Set<String> _deliveredIds = {};
  Timer? _pollTimer;
  bool _initialized = false;

  ReminderActionCallback? onAction;

  NotificationService({MacOsCategoryRegistrar? registerMacOsCategory})
      : _registerMacOsCategory = registerMacOsCategory ?? _defaultMacOsCategoryRegistrar;

  static Future<bool> _defaultMacOsCategoryRegistrar(
    String categoryId,
    List<Map<String, String>> actions,
  ) async {
    if (!Platform.isMacOS) return false;
    try {
      final result = await _macOsChannel.invokeMethod<bool>(
        'registerCategory',
        {
          'categoryId': categoryId,
          'actions': actions,
        },
      );
      return result ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Returns up to [maxNativeSnoozeOptions] snooze choices for native OS notifications.
  static List<SnoozeOption> nativeSnoozeOptionsForTask(Task task) {
    return task.effectiveSnoozeOptions.take(maxNativeSnoozeOptions).toList();
  }

  /// Deterministic macOS `UNNotificationCategory` identifier for [task].
  static String macOsCategoryIdForTask(Task task) {
    if (task.snoozeOptions.isEmpty) return defaultCategoryId;
    final options = nativeSnoozeOptionsForTask(task);
    final signature = options.map((o) => '${o.encodeActionToken()}:${o.labelJa}').join('|');
    final digest = sha256.convert(utf8.encode(signature)).toString().substring(0, 12);
    return 'serene_agenda_snooze_$digest';
  }

  /// Builds macOS `UNNotificationAction` definitions for [task] (up to 5 snooze options + done).
  static List<Map<String, String>> buildMacOsActionsForTask(Task task) {
    final options = nativeSnoozeOptionsForTask(task);
    return [
      for (final opt in options)
        {
          'id': '$snoozeActionPrefix${opt.encodeActionToken()}',
          'title': opt.actionLabelJa,
        },
      {
        'id': markDone,
        'title': '完了',
      },
    ];
  }

  /// Builds Windows Toast XML details containing a native `<input type="selection">`
  /// dropdown (up to 5 choices) plus "スヌーズ" and "完了" buttons.
  static WindowsNotificationDetails buildWindowsDetailsForTask(Task task) {
    final options = nativeSnoozeOptionsForTask(task);
    final firstToken = options.first.encodeActionToken();
    return WindowsNotificationDetails(
      inputs: [
        WindowsSelectionInput(
          id: windowsSnoozeInputId,
          title: 'スヌーズ時間',
          defaultItem: firstToken,
          items: [
            for (final opt in options)
              WindowsSelection(
                id: opt.encodeActionToken(),
                content: opt.labelJa,
              ),
          ],
        ),
      ],
      actions: [
        WindowsAction(
          content: 'スヌーズ',
          arguments: '$windowsSnoozeArgPrefix${task.id}',
          inputId: windowsSnoozeInputId,
        ),
        WindowsAction(
          content: '完了',
          arguments: '$windowsDoneArgPrefix${task.id}',
        ),
      ],
    );
  }

  /// Normalizes notification action responses across Windows, macOS, and Linux.
  static ({String taskId, String actionId})? parseNotificationResponse(
    NotificationResponse response,
  ) {
    final rawAction = response.actionId;
    if (rawAction != null && rawAction.startsWith(windowsSnoozeArgPrefix)) {
      final taskId = rawAction.substring(windowsSnoozeArgPrefix.length);
      final token = response.data[windowsSnoozeInputId]?.toString();
      if (taskId.isEmpty || token == null || token.isEmpty) return null;
      return (taskId: taskId, actionId: '$snoozeActionPrefix$token');
    }
    if (rawAction != null && rawAction.startsWith(windowsDoneArgPrefix)) {
      final taskId = rawAction.substring(windowsDoneArgPrefix.length);
      if (taskId.isEmpty) return null;
      return (taskId: taskId, actionId: markDone);
    }
    final payload = response.payload;
    if (payload != null && payload.isNotEmpty && rawAction != null && rawAction.isNotEmpty) {
      return (taskId: payload, actionId: rawAction);
    }
    return null;
  }

  /// Resolves an action identifier (custom encoded token or legacy fixed ID) to a UTC snooze target.
  static DateTime? resolveSnoozeAction(String actionId, {DateTime? now}) {
    final refNow = now ?? DateTime.now();
    if (actionId.startsWith(snoozeActionPrefix)) {
      final token = actionId.substring(snoozeActionPrefix.length);
      return SnoozeOption.decodeActionToken(token)?.resolveTarget(refNow);
    }
    if (actionId == snooze15m) {
      return refNow.toUtc().add(const Duration(minutes: 15));
    }
    if (actionId == snooze1h) {
      return refNow.toUtc().add(const Duration(hours: 1));
    }
    if (actionId == snoozeTomorrow) {
      final local = refNow.toLocal();
      return DateTime(local.year, local.month, local.day + 1, 9, 0).toUtc();
    }
    return null;
  }

  /// Registers a dynamic macOS notification category when [task] defines custom snooze options.
  /// Falls back to [defaultCategoryId] if dynamic registration fails.
  Future<String> prepareMacOsCategoryForTask(Task task) async {
    final categoryId = macOsCategoryIdForTask(task);
    if (task.snoozeOptions.isNotEmpty) {
      final registered = await _registerMacOsCategory(categoryId, buildMacOsActionsForTask(task));
      if (!registered) return defaultCategoryId;
    }
    return categoryId;
  }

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
              defaultCategoryId,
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
          final parsed = parseNotificationResponse(response);
          if (parsed != null) {
            this.onAction?.call(parsed.taskId, parsed.actionId);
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
    DateTime? now,
    void Function(Task task)? onDueInApp,
  }) async {
    final effectiveNow = now ?? DateTime.now();
    final pending = repo.getPendingReminders(effectiveNow);
    for (final task in pending) {
      for (final dueAt in task.dueReminderTimes(effectiveNow)) {
        final stamp = '${task.id}@${dueAt.toUtc().toIso8601String()}';
        if (!_deliveredIds.add(stamp)) continue;
        onDueInApp?.call(task);
        await showReminder(task, dueAt: dueAt);
      }
    }
  }

  Future<void> showReminder(Task task, {DateTime? dueAt}) async {
    if (!_initialized) return;
    try {
      final categoryId = Platform.isMacOS
          ? await prepareMacOsCategoryForTask(task)
          : macOsCategoryIdForTask(task);
      final details = NotificationDetails(
        macOS: DarwinNotificationDetails(
          categoryIdentifier: categoryId,
          presentAlert: true,
          presentSound: true,
        ),
        linux: const LinuxNotificationDetails(
          urgency: LinuxNotificationUrgency.normal,
        ),
        windows: buildWindowsDetailsForTask(task),
      );
      final body = task.notes.trim().isNotEmpty
          ? task.notes.trim()
          : (task.deadline != null ? '締切: ${task.deadline!.toJapaneseLabel()}' : '着手時刻になりました');
      final notifId = dueAt != null
          ? Object.hash(task.id, dueAt.toUtc().millisecondsSinceEpoch) & 0x7fffffff
          : task.id.hashCode & 0x7fffffff;
      await _plugin.show(
        id: notifId,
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
