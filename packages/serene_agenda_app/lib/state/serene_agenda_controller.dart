import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:serene_agenda_core/serene_agenda_core.dart';
import 'package:material_ui/material_ui.dart';

import '../platform/eventkit_channel.dart';
import '../platform/notification_service.dart';
import '../platform/secure_secret_store.dart';

enum SereneAgendaNavKind {
  inbox,
  today,
  upcoming,
  anytime,
  someday,
  logbook,
  repeating,
  trash,
  project,
  area,
}

class SereneAgendaNavTarget {
  final SereneAgendaNavKind kind;
  final String? entityId;

  const SereneAgendaNavTarget(this.kind, [this.entityId]);

  const SereneAgendaNavTarget.inbox() : this(SereneAgendaNavKind.inbox);
  const SereneAgendaNavTarget.today() : this(SereneAgendaNavKind.today);
  const SereneAgendaNavTarget.upcoming() : this(SereneAgendaNavKind.upcoming);
  const SereneAgendaNavTarget.anytime() : this(SereneAgendaNavKind.anytime);
  const SereneAgendaNavTarget.someday() : this(SereneAgendaNavKind.someday);
  const SereneAgendaNavTarget.logbook() : this(SereneAgendaNavKind.logbook);
  const SereneAgendaNavTarget.repeating() : this(SereneAgendaNavKind.repeating);
  const SereneAgendaNavTarget.trash() : this(SereneAgendaNavKind.trash);
  const SereneAgendaNavTarget.project(String id) : this(SereneAgendaNavKind.project, id);
  const SereneAgendaNavTarget.area(String id) : this(SereneAgendaNavKind.area, id);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SereneAgendaNavTarget && kind == other.kind && entityId == other.entityId;

  @override
  int get hashCode => Object.hash(kind, entityId);
}

// REQ-0033: ローカル解析を含むAI実行時の視覚的フィードバックモデル
enum AiFeedbackSeverity { info, success, warning, error }

class AiRunFeedback {
  final int tabIndex;
  final int runSequence;
  final AiFeedbackSeverity severity;
  final String message;
  final int proposalCount;
  final DateTime completedAt;

  const AiRunFeedback({
    required this.tabIndex,
    required this.runSequence,
    required this.severity,
    required this.message,
    required this.proposalCount,
    required this.completedAt,
  });

  String get formattedTime {
    final l = completedAt.toLocal();
    final hh = l.hour.toString().padLeft(2, '0');
    final mm = l.minute.toString().padLeft(2, '0');
    final ss = l.second.toString().padLeft(2, '0');
    return '$hh:$mm:$ss';
  }
}

/// Central reactive controller connecting `serene_agenda_core` and platform services to the UI.
class SereneAgendaController extends ChangeNotifier {
  final SereneAgendaDatabase database;
  final SereneAgendaRepository repo;
  final RecurrenceEngine recurrence;
  final SecureSecretStore secretStore;
  final NotificationService notifications;
  final ExportService exporter;

  SereneAgendaNavTarget _nav = const SereneAgendaNavTarget.today();
  String? _selectedTaskId;
  String? _expandedTaskId;
  String? _activeTagFilterId;
  bool _groupTodayByProject = false;
  bool _aiDrawerOpen = false;
  int _aiDrawerTabIndex = 0;
  ThemeMode _themeMode = ThemeMode.light;
  String? _statusMessage;
  final List<String> _dueReminderTaskIds = [];
  bool _syncingCalendars = false;
  SereneAgendaMcpHttpServer? _mcpHttpServer;
  final Set<String> _collapsedAreaIds = {};
  LocalDate _today;
  Timer? _dayRolloverTimer;

  // Cached AI state
  List<AiProposal> aiTriageProposals = const [];
  List<AiProposal> aiBreakdownProposals = const [];
  TodayPlanSummary? aiTodayPlan;
  WeeklyReviewSummary? aiWeeklyReview;
  bool aiLoading = false;
  String? aiError;
  AiRunFeedback? aiFeedback;
  int _aiRunSeq = 0;

  factory SereneAgendaController({
    required SereneAgendaDatabase database,
    required SecureSecretStore secretStore,
    NotificationService? notifications,
    LocalDate? todayOverride,
  }) {
    final repo = SereneAgendaRepository(database);
    return SereneAgendaController._(
      todayOverride ?? LocalDate.today(),
      database: database,
      repo: repo,
      secretStore: secretStore,
      notifications: notifications ?? NotificationService(),
    );
  }

  SereneAgendaController._(
    this._today, {
    required this.database,
    required this.repo,
    required this.secretStore,
    required this.notifications,
  })  : recurrence = RecurrenceEngine(repo),
        exporter = ExportService(repo) {
    _groupTodayByProject = repo.getSetting('today_group_by_project') == 'true';
    final savedTheme = repo.getSetting('theme_mode');
    if (savedTheme == 'dark') _themeMode = ThemeMode.dark;
    if (savedTheme == 'system') _themeMode = ThemeMode.system;
  }

  // REQ-0027, REQ-0028: ネイティブ通知アクション応答および複数スヌーズ状態管理
  Future<void> initPlatformServices({bool startTimers = true}) async {
    recurrence.materializeDueOccurrences(_today);
    await notifications.initialize(
      onAction: (taskId, actionId) {
        if (actionId == NotificationService.markDone) {
          completeTask(taskId);
          return;
        }
        final target = NotificationService.resolveSnoozeAction(actionId);
        if (target != null) {
          snoozeReminder(taskId, target);
        }
      },
    );
    if (startTimers) {
      notifications.startPolling(repo, onDueInApp: showDueReminder);
      _dayRolloverTimer = Timer.periodic(const Duration(minutes: 5), (_) {
        final nowDay = LocalDate.today();
        if (nowDay != _today) {
          _today = nowDay;
          recurrence.materializeDueOccurrences(_today);
          notifyListeners();
        }
      });
    }
    notifyListeners();
  }

  // Getters
  LocalDate get today => _today;
  SereneAgendaNavTarget get nav => _nav;
  String? get selectedTaskId => _selectedTaskId;
  String? get expandedTaskId => _expandedTaskId;
  String? get activeTagFilterId => _activeTagFilterId;
  bool get groupTodayByProject => _groupTodayByProject;
  bool get aiDrawerOpen => _aiDrawerOpen;
  int get aiDrawerTabIndex => _aiDrawerTabIndex;
  ThemeMode get themeMode => _themeMode;
  String? get statusMessage => _statusMessage;
  Task? get activeDueReminderTask {
    final nowUtc = DateTime.now().toUtc();
    for (final id in _dueReminderTaskIds) {
      final task = repo.getTask(id);
      if (task == null || !task.isOpen || task.isTrashed || !task.hasAnyReminder) {
        continue;
      }
      final snoozeUtc = task.reminderSnoozedUntil?.toUtc();
      if (snoozeUtc != null && snoozeUtc.isAfter(nowUtc)) {
        continue;
      }
      return task;
    }
    return null;
  }
  bool get syncingCalendars => _syncingCalendars;
  bool get isMcpHttpRunning => _mcpHttpServer?.isRunning ?? false;
  int? get mcpHttpPort => _mcpHttpServer?.port;
  bool get isDatabaseEncrypted => database.isEncrypted;

  bool isAreaCollapsed(String areaId) => _collapsedAreaIds.contains(areaId);

  List<Area> get areas => repo.listAreas();
  List<Project> get activeProjects => repo.listProjects(includeHibernating: false, today: _today);
  List<Project> get allOpenProjects => repo.listProjects(includeHibernating: true, today: _today);
  List<Tag> get tags => repo.listTags();

  int get inboxCount => repo.getInbox().length;
  int get todayCount => repo.getToday(_today).totalOpenCount;
  int get overdueCount => repo
      .getToday(_today)
      .daytime
      .where((t) => t.isDeadlineOverdue(_today) || (t.startDate != null && t.startDate!.isBefore(_today)))
      .length;

  TodayBuckets getTodayBuckets() {
    final raw = repo.getToday(_today);
    return TodayBuckets(
      daytime: repo.filterTasksByTag(raw.daytime, _activeTagFilterId),
      evening: repo.filterTasksByTag(raw.evening, _activeTagFilterId),
      events: raw.events,
    );
  }

  List<Task> getInboxTasks() => repo.filterTasksByTag(repo.getInbox(), _activeTagFilterId);
  List<Task> getAnytimeTasks() => repo.filterTasksByTag(repo.getAnytime(_today), _activeTagFilterId);
  List<Task> getSomedayTasks() => repo.filterTasksByTag(repo.getSomeday(), _activeTagFilterId);
  List<Task> getLogbookTasks() => repo.getLogbook();
  List<Task> getTrashTasks() => repo.getTrash();

  UpcomingSchedule getUpcomingSchedule() {
    final projected = recurrence.projectUpcomingOccurrences(
      from: _today.addDays(1),
      to: _today.addDays(180),
    );
    return repo.getUpcoming(_today, days: 7, months: 6, projectedRepeats: projected);
  }

  ProjectDetail? getProjectDetail(String id) => repo.getProjectDetail(id, today: _today);
  AreaDetail? getAreaDetail(String id) => repo.getAreaDetail(id, today: _today);

  AiProviderType get aiProviderType =>
      AiProviderType.fromString(repo.getSetting('ai_provider') ?? 'offlineHeuristic');

  // Navigation & UI state
  void navigate(SereneAgendaNavTarget target) {
    _nav = target;
    _expandedTaskId = null;
    _selectedTaskId = null;
    notifyListeners();
  }

  void selectTask(String? id) {
    _selectedTaskId = id;
    notifyListeners();
  }

  void toggleExpandTask(String id) {
    _expandedTaskId = (_expandedTaskId == id) ? null : id;
    _selectedTaskId = id;
    notifyListeners();
  }

  void collapseExpandedTask() {
    if (_expandedTaskId != null) {
      _expandedTaskId = null;
      notifyListeners();
    }
  }

  void toggleAreaCollapsed(String areaId) {
    if (!_collapsedAreaIds.remove(areaId)) {
      _collapsedAreaIds.add(areaId);
    }
    notifyListeners();
  }

  void setTagFilter(String? tagId) {
    _activeTagFilterId = (_activeTagFilterId == tagId) ? null : tagId;
    notifyListeners();
  }

  void toggleTodayGrouping() {
    _groupTodayByProject = !_groupTodayByProject;
    repo.setSetting('today_group_by_project', _groupTodayByProject.toString());
    notifyListeners();
  }

  void setThemeMode(ThemeMode mode) {
    _themeMode = mode;
    repo.setSetting('theme_mode', mode.name);
    notifyListeners();
  }

  void openAiDrawer({int tabIndex = 0}) {
    _aiDrawerOpen = true;
    _aiDrawerTabIndex = tabIndex;
    notifyListeners();
  }

  void closeAiDrawer() {
    _aiDrawerOpen = false;
    notifyListeners();
  }

  void toggleAiDrawer() {
    _aiDrawerOpen = !_aiDrawerOpen;
    notifyListeners();
  }

  void setAiDrawerTab(int index) {
    _aiDrawerTabIndex = index;
    notifyListeners();
  }

  void showStatus(String msg) {
    _statusMessage = msg;
    notifyListeners();
  }

  void clearStatus() {
    _statusMessage = null;
    notifyListeners();
  }

  void _pruneDueReminderQueue() {
    final nowUtc = DateTime.now().toUtc();
    _dueReminderTaskIds.removeWhere((id) {
      final task = repo.getTask(id);
      if (task == null || !task.isOpen || task.isTrashed || !task.hasAnyReminder) {
        return true;
      }
      final snoozeUtc = task.reminderSnoozedUntil?.toUtc();
      return snoozeUtc != null && snoozeUtc.isAfter(nowUtc);
    });
  }

  void showDueReminder(Task task) {
    if (!_dueReminderTaskIds.contains(task.id)) {
      _dueReminderTaskIds.add(task.id);
    }
    _pruneDueReminderQueue();
    _statusMessage = 'リマインダー: ${task.title}';
    notifyListeners();
  }

  void dismissActiveDueReminder([String? taskId]) {
    if (taskId != null) {
      _dueReminderTaskIds.remove(taskId);
    } else if (_dueReminderTaskIds.isNotEmpty) {
      _dueReminderTaskIds.removeAt(0);
    }
    _pruneDueReminderQueue();
    notifyListeners();
  }

  // Task CRUD
  Task createTask({
    required String title,
    String notes = '',
    String? areaId,
    String? projectId,
    String? headingId,
    ScheduleBucket? bucket,
    LocalDate? startDate,
    DateTime? reminderAt,
    LocalDate? deadline,
    int? estimatedMinutes,
    List<String> checklistTitles = const [],
  }) {
    final task = repo.createTask(
      title: title,
      notes: notes,
      areaId: areaId,
      projectId: projectId,
      headingId: headingId,
      scheduleBucket: bucket,
      startDate: startDate,
      reminderAt: reminderAt,
      deadline: deadline,
      estimatedMinutes: estimatedMinutes,
      checklistTitles: checklistTitles,
    );
    notifyListeners();
    return task;
  }

  void updateTaskTitle(String id, String title) {
    if (title.trim().isEmpty) return;
    repo.updateTask(id, title: title);
    notifyListeners();
  }

  void updateTaskNotes(String id, String notes) {
    repo.updateTask(id, notes: notes);
    notifyListeners();
  }

  void updateTaskEstimate(String id, int? minutes) {
    repo.updateTask(id, estimatedMinutes: minutes, clearEstimatedMinutes: minutes == null);
    notifyListeners();
  }

  void completeTask(String id) {
    recurrence.completeTaskWithRecurrence(id, DateTime.now());
    if (_expandedTaskId == id) _expandedTaskId = null;
    _dueReminderTaskIds.remove(id);
    _pruneDueReminderQueue();
    showStatus('タスクを完了しました');
  }

  void reopenTask(String id) {
    repo.updateTask(id, status: TaskStatus.open, clearCompletedAt: true, clearLoggedAt: true);
    notifyListeners();
  }

  void cancelTask(String id) {
    repo.updateTask(id, status: TaskStatus.canceled);
    if (_expandedTaskId == id) _expandedTaskId = null;
    _dueReminderTaskIds.remove(id);
    _pruneDueReminderQueue();
    showStatus('タスクをキャンセル済みにしました');
  }

  void trashTask(String id) {
    repo.trashTask(id);
    if (_expandedTaskId == id) _expandedTaskId = null;
    _dueReminderTaskIds.remove(id);
    _pruneDueReminderQueue();
    showStatus('ゴミ箱へ移動しました');
  }

  void restoreTask(String id) {
    repo.restoreTask(id);
    showStatus('復元しました');
  }

  void emptyTrash() {
    repo.emptyTrash();
    _pruneDueReminderQueue();
    showStatus('ゴミ箱を空にしました');
  }

  void logCompleted() {
    final count = repo.logCompletedTasks();
    showStatus('$count件をログブックに記録しました');
  }

  bool _didReminderScheduleChange(
    Task? existing, {
    DateTime? reminderAt,
    bool clearReminderAt = false,
    List<ReminderScheduleEntry>? additionalReminders,
    bool clearAdditionalReminders = false,
  }) {
    if (existing == null) return clearReminderAt || clearAdditionalReminders;
    final nextReminderAt =
        clearReminderAt ? null : (reminderAt?.toUtc() ?? existing.reminderAt?.toUtc());
    final nextAdditional = clearAdditionalReminders
        ? const <ReminderScheduleEntry>[]
        : (additionalReminders ?? existing.additionalReminders);
    final primaryChanged =
        existing.reminderAt?.toUtc() != nextReminderAt;
    final additionalChanged =
        !listEquals(existing.additionalReminders, nextAdditional);
    return primaryChanged || additionalChanged;
  }

  void scheduleTask(
    String id, {
    required ScheduleBucket bucket,
    LocalDate? startDate,
    bool clearStartDate = false,
    DateTime? reminderAt,
    bool clearReminderAt = false,
    List<ReminderScheduleEntry>? additionalReminders,
    bool clearAdditionalReminders = false,
    List<SnoozeOption>? snoozeOptions,
  }) {
    final existing = repo.getTask(id);
    final reminderChanged = _didReminderScheduleChange(
      existing,
      reminderAt: reminderAt,
      clearReminderAt: clearReminderAt,
      additionalReminders: additionalReminders,
      clearAdditionalReminders: clearAdditionalReminders,
    );
    repo.updateTask(
      id,
      scheduleBucket: bucket,
      startDate: startDate,
      clearStartDate: clearStartDate,
      reminderAt: reminderAt,
      clearReminderAt: clearReminderAt,
      additionalReminders: additionalReminders,
      clearAdditionalReminders: clearAdditionalReminders,
      snoozeOptions: snoozeOptions,
      clearReminderSnoozedUntil: reminderChanged,
    );
    _pruneDueReminderQueue();
    notifyListeners();
  }

  void updateTaskReminderSettings(
    String id, {
    DateTime? reminderAt,
    bool clearReminderAt = false,
    List<ReminderScheduleEntry>? additionalReminders,
    bool clearAdditionalReminders = false,
    List<SnoozeOption>? snoozeOptions,
  }) {
    final existing = repo.getTask(id);
    final reminderChanged = _didReminderScheduleChange(
      existing,
      reminderAt: reminderAt,
      clearReminderAt: clearReminderAt,
      additionalReminders: additionalReminders,
      clearAdditionalReminders: clearAdditionalReminders,
    );
    repo.updateTask(
      id,
      reminderAt: reminderAt,
      clearReminderAt: clearReminderAt,
      additionalReminders: additionalReminders,
      clearAdditionalReminders: clearAdditionalReminders,
      snoozeOptions: snoozeOptions,
      clearReminderSnoozedUntil: reminderChanged,
    );
    _pruneDueReminderQueue();
    notifyListeners();
  }

  void rescheduleRepeatingCopy(String taskId, LocalDate newDate, RescheduleChoice choice) {
    recurrence.rescheduleRepeatingCopy(taskId, newDate, choice, today: _today);
    showStatus(
      choice == RescheduleChoice.makeException
          ? '今回のタスクのみ ${newDate.toJapaneseLabel()} に移動しました'
          : '定期ルールを更新し ${newDate.toJapaneseLabel()} 基準に変更しました',
    );
  }

  void setTaskDeadline(String id, LocalDate? deadline) {
    repo.updateTask(id, deadline: deadline, clearDeadline: deadline == null);
    notifyListeners();
  }

  void moveTask(
    String id, {
    String? areaId,
    String? projectId,
    String? headingId,
    bool clearParent = false,
  }) {
    repo.updateTask(
      id,
      areaId: areaId,
      projectId: projectId,
      headingId: headingId,
      clearAreaId: clearParent || (projectId != null),
      clearProjectId: clearParent || (areaId != null && projectId == null),
      clearHeadingId: clearParent || headingId == null,
    );
    notifyListeners();
  }

  void toggleTaskTag(String taskId, String tagId) {
    final task = repo.getTask(taskId);
    if (task == null) return;
    final ids = task.tags.map((t) => t.id).toSet();
    if (!ids.remove(tagId)) ids.add(tagId);
    repo.setTaskTags(taskId, ids.toList());
    notifyListeners();
  }

  void createAndAttachTag(String taskId, String name) {
    if (name.trim().isEmpty) return;
    final tag = repo.getOrCreateTag(name.trim());
    final task = repo.getTask(taskId);
    if (task == null) return;
    final ids = {...task.tags.map((t) => t.id), tag.id}.toList();
    repo.setTaskTags(taskId, ids);
    notifyListeners();
  }

  void addChecklistItem(String taskId, String title) {
    repo.addChecklistItem(taskId, title);
    notifyListeners();
  }

  void toggleChecklistItem(String itemId, bool completed) {
    repo.updateChecklistItem(itemId, completed: completed, canceled: false);
    notifyListeners();
  }

  void cancelChecklistItem(String itemId, bool canceled) {
    repo.updateChecklistItem(itemId, canceled: canceled, completed: false);
    notifyListeners();
  }

  void deleteChecklistItem(String itemId) {
    repo.deleteChecklistItem(itemId);
    notifyListeners();
  }

  void snoozeReminder(String taskId, DateTime until) {
    repo.snoozeReminder(taskId, until);
    _dueReminderTaskIds.remove(taskId);
    _pruneDueReminderQueue();
    showStatus('リマインダーをスヌーズしました');
  }

  void snoozeReminderWithOption(String taskId, SnoozeOption option, {DateTime? now}) {
    repo.snoozeReminderWithOption(taskId, option, now: now);
    _dueReminderTaskIds.remove(taskId);
    _pruneDueReminderQueue();
    showStatus('${option.labelJa}にスヌーズしました');
  }

  void reorderTasks(List<String> orderedIds, {bool todayOrder = false}) {
    repo.reorderTaskIds(orderedIds, todayOrder: todayOrder);
    notifyListeners();
  }

  // Repeat operations
  void setTaskRecurrence(String taskId, RecurrenceRule rule, LocalDate firstDate) {
    final existing = repo.getTask(taskId);
    if (existing == null) return;
    if (existing.isRepeatingTemplate) {
      repo.updateTask(
        taskId,
        recurrenceRule: rule,
        nextOccurrenceDate: firstDate,
      );
    } else {
      recurrence.convertTaskToRepeating(
        taskId: taskId,
        rule: rule,
        firstOccurrenceDate: firstDate,
      );
      recurrence.materializeDueOccurrences(_today);
    }
    showStatus('定期ルールを保存しました');
  }

  void setProjectRecurrence(String projectId, RecurrenceRule rule, LocalDate firstDate) {
    final existing = repo.getProject(projectId);
    if (existing == null) return;
    if (existing.isRepeatingTemplate) {
      repo.updateProject(
        projectId,
        recurrenceRule: rule,
        nextOccurrenceDate: firstDate,
      );
    } else {
      recurrence.convertProjectToRepeating(
        projectId: projectId,
        rule: rule,
        firstOccurrenceDate: firstDate,
      );
    }
    showStatus('プロジェクトの定期ルールを保存しました');
  }

  void createNextTaskCopyEarly(String templateId) {
    recurrence.createNextTaskCopyEarly(templateId, today: _today);
    showStatus('次回のコピーを前倒し作成しました');
  }

  void createNextProjectCopyEarly(String templateId) {
    recurrence.createNextProjectCopyEarly(templateId, today: _today);
    showStatus('次回プロジェクトのコピーを前倒し作成しました');
  }

  void pauseTaskTemplate(String id, bool paused) {
    recurrence.pauseTaskTemplate(id, paused);
    showStatus(paused ? '定期タスクを一時停止しました' : '定期タスクを再開しました');
  }

  void stopTaskTemplate(String id) {
    recurrence.stopTaskTemplate(id);
    showStatus('定期ルールを停止し通常タスクに戻しました');
  }

  void pauseProjectTemplate(String id, bool paused) {
    recurrence.pauseProjectTemplate(id, paused);
    notifyListeners();
  }

  void stopProjectTemplate(String id) {
    recurrence.stopProjectTemplate(id);
    notifyListeners();
  }

  // Projects / Areas / Headings
  Project createProject({required String title, String? areaId, String notes = ''}) {
    final p = repo.createProject(title: title, areaId: areaId, notes: notes);
    navigate(SereneAgendaNavTarget.project(p.id));
    return p;
  }

  void updateProject(
    String id, {
    String? title,
    String? notes,
    LocalDate? deadline,
    bool clearDeadline = false,
    TaskStatus? status,
  }) {
    repo.updateProject(
      id,
      title: title,
      notes: notes,
      deadline: deadline,
      clearDeadline: clearDeadline,
      status: status,
    );
    notifyListeners();
  }

  Area createArea(String title) {
    final a = repo.createArea(title: title);
    navigate(SereneAgendaNavTarget.area(a.id));
    return a;
  }

  void createHeading(String projectId, String title) {
    repo.createHeading(projectId: projectId, title: title);
    notifyListeners();
  }

  void toggleHeadingCollapsed(String headingId, bool collapsed) {
    repo.updateHeading(headingId, collapsed: collapsed);
    notifyListeners();
  }

  void deleteHeading(String headingId) {
    repo.deleteHeading(headingId);
    notifyListeners();
  }

  // Calendar Sync
  Future<CalendarProvider?> _buildCalendarProvider(CalendarSource source) async {
    final cfg = source.configJson != null
        ? (jsonDecode(source.configJson!) as Map<String, dynamic>)
        : const <String, dynamic>{};

    switch (source.provider) {
      case CalendarProviderType.eventkit:
        if (!Platform.isMacOS) return null;
        return EventKitCalendarProvider(sourceId: source.id);
      case CalendarProviderType.icsUrl:
        return IcsCalendarProvider(
          sourceId: source.id,
          displayName: source.displayName,
          url: cfg['url'] as String?,
          colorHex: cfg['colorHex'] as String?,
        );
      case CalendarProviderType.icsFile:
        return IcsCalendarProvider(
          sourceId: source.id,
          displayName: source.displayName,
          filePath: cfg['filePath'] as String?,
          colorHex: cfg['colorHex'] as String?,
        );
      case CalendarProviderType.caldav:
        final pw = await secretStore.read(SereneAgendaSecretKeys.caldavPasswordKey(source.id)) ?? '';
        return CalDavCalendarProvider(
          sourceId: source.id,
          displayName: source.displayName,
          serverUrl: cfg['serverUrl'] as String? ?? '',
          username: cfg['username'] as String? ?? '',
          password: pw,
          colorHex: cfg['colorHex'] as String?,
        );
      case CalendarProviderType.microsoftGraph:
        var token = await secretStore.read(SereneAgendaSecretKeys.msGraphAccessToken);
        final refreshToken = await secretStore.read(SereneAgendaSecretKeys.msGraphRefreshToken);
        final clientId = repo.getSetting('ms_graph_client_id');
        final expiresRaw = repo.getSetting('ms_graph_token_expires_at');
        final expiresAt = expiresRaw != null ? DateTime.tryParse(expiresRaw) : null;
        final needsRefresh = token == null ||
            token.isEmpty ||
            (expiresAt != null &&
                DateTime.now().toUtc().isAfter(expiresAt.subtract(const Duration(minutes: 2))));

        if (needsRefresh &&
            refreshToken != null &&
            refreshToken.isNotEmpty &&
            clientId != null &&
            clientId.isNotEmpty) {
          final refreshed = await MicrosoftGraphCalendarProvider.refreshAccessToken(
            clientId: clientId,
            refreshToken: refreshToken,
          );
          token = refreshed.accessToken;
          await secretStore.write(SereneAgendaSecretKeys.msGraphAccessToken, token);
          if (refreshed.refreshToken != null) {
            await secretStore.write(
              SereneAgendaSecretKeys.msGraphRefreshToken,
              refreshed.refreshToken!,
            );
          }
          repo.setSetting(
            'ms_graph_token_expires_at',
            refreshed.expiresAt.toUtc().toIso8601String(),
          );
        }

        if (token == null || token.isEmpty) return null;
        return MicrosoftGraphCalendarProvider(
          sourceId: source.id,
          accessToken: token,
        );
    }
  }

  Future<void> syncAllCalendars() async {
    _syncingCalendars = true;
    notifyListeners();
    try {
      final manager = CalendarSyncManager(
        repo: repo,
        providerFactory: _buildCalendarProvider,
      );
      final results = await manager.syncAll(today: _today);
      final errCount = results.values.where((v) => v != null).length;
      if (results.isEmpty) {
        showStatus('有効なカレンダーソースがありません');
      } else if (errCount == 0) {
        showStatus('カレンダーを同期しました（${results.length}件）');
      } else {
        showStatus('一部カレンダーの同期に失敗しました（$errCount件）');
      }
    } finally {
      _syncingCalendars = false;
      notifyListeners();
    }
  }

  Future<void> addCalendarSource(CalendarSource source, {String? secretPassword}) async {
    repo.upsertCalendarSource(source);
    if (secretPassword != null && secretPassword.isNotEmpty) {
      await secretStore.write(SereneAgendaSecretKeys.caldavPasswordKey(source.id), secretPassword);
    }
    notifyListeners();
  }

  Future<void> removeCalendarSource(String id) async {
    repo.deleteCalendarSource(id);
    await secretStore.delete(SereneAgendaSecretKeys.caldavPasswordKey(id));
    notifyListeners();
  }

  // AI Engine
  Future<LlmProvider> buildActiveLlmProvider() async {
    final kind = aiProviderType;
    switch (kind) {
      case AiProviderType.claude:
        final key = await secretStore.read(SereneAgendaSecretKeys.claudeApiKey) ?? '';
        if (key.isEmpty) return const OfflineHeuristicProvider();
        return ClaudeProvider(
          apiKey: key,
          model: repo.getSetting('ai_claude_model') ?? 'claude-sonnet-4-20250514',
        );
      case AiProviderType.openai:
        final key = await secretStore.read(SereneAgendaSecretKeys.openaiApiKey) ?? '';
        if (key.isEmpty) return const OfflineHeuristicProvider();
        return OpenAiProvider(
          apiKey: key,
          model: repo.getSetting('ai_openai_model') ?? 'gpt-4o-mini',
          baseUrl: repo.getSetting('ai_openai_base_url') ?? 'https://api.openai.com/v1',
        );
      case AiProviderType.gemini:
        final key = await secretStore.read(SereneAgendaSecretKeys.geminiApiKey) ?? '';
        if (key.isEmpty) return const OfflineHeuristicProvider();
        return GeminiProvider(
          apiKey: key,
          model: repo.getSetting('ai_gemini_model') ?? 'gemini-2.5-flash',
        );
      case AiProviderType.ollama:
        return OllamaProvider(
          baseUrl: repo.getSetting('ai_ollama_url') ?? 'http://127.0.0.1:11434',
          model: repo.getSetting('ai_ollama_model') ?? 'llama3.2',
        );
      case AiProviderType.offlineHeuristic:
        return const OfflineHeuristicProvider();
    }
  }

  // REQ-0033: 閲覧中プロジェクト参照とローカル解析を含む各AI実行のフィードバック記録
  Project? get activeProject {
    if (_nav.kind != SereneAgendaNavKind.project || _nav.entityId == null) {
      return null;
    }
    return repo.getProject(_nav.entityId!);
  }

  void _recordAiFeedback({
    required int tabIndex,
    required AiFeedbackSeverity severity,
    required String message,
    required int proposalCount,
  }) {
    _aiRunSeq += 1;
    aiFeedback = AiRunFeedback(
      tabIndex: tabIndex,
      runSequence: _aiRunSeq,
      severity: severity,
      message: message,
      proposalCount: proposalCount,
      completedAt: DateTime.now(),
    );
  }

  Future<String> runLocalHeuristicDiagnostic() async {
    final sw = Stopwatch()..start();
    final sampleCount = await AiGtdService(
      repo: repo,
      provider: const OfflineHeuristicProvider(),
    ).runLocalSelfCheck(today: _today);
    sw.stop();
    final message = 'ローカル解析は正常に動作しています（サンプル抽出: $sampleCount件 / ${sw.elapsedMilliseconds}ms）';
    showStatus(message);
    return message;
  }

  Future<void> runAiInboxTriage() async {
    aiLoading = true;
    aiError = null;
    notifyListeners();
    try {
      final inboxCountNow = repo.getInbox().length;
      if (inboxCountNow == 0) {
        _recordAiFeedback(
          tabIndex: 0,
          severity: AiFeedbackSeverity.warning,
          message: 'Inbox に未処理のタスクがありません。タスクを追加するか、下のブレインダンプから分解してください。',
          proposalCount: 0,
        );
        return;
      }
      final service = AiGtdService(repo: repo, provider: await buildActiveLlmProvider());
      final proposals = await service.triageInbox(today: _today);
      if (proposals.isEmpty) {
        _recordAiFeedback(
          tabIndex: 0,
          severity: AiFeedbackSeverity.info,
          message: 'Inbox トリアージを完了しました（提案: 0件）。',
          proposalCount: 0,
        );
        return;
      }
      aiTriageProposals = proposals;
      _recordAiFeedback(
        tabIndex: 0,
        severity: AiFeedbackSeverity.success,
        message: 'Inbox $inboxCountNow件を解析し、${proposals.length}件の提案を生成しました。',
        proposalCount: proposals.length,
      );
    } catch (e) {
      aiError = e.toString();
      _recordAiFeedback(
        tabIndex: 0,
        severity: AiFeedbackSeverity.error,
        message: 'Inbox 解析に失敗しました: $e',
        proposalCount: 0,
      );
    } finally {
      aiLoading = false;
      notifyListeners();
    }
  }

  Future<bool> runAiBrainDump(String rawText) async {
    final trimmed = rawText.trim();
    if (trimmed.isEmpty) {
      _recordAiFeedback(
        tabIndex: 0,
        severity: AiFeedbackSeverity.warning,
        message: 'ブレインダンプ欄が空です。タスクにしたいメモを改行区切りで入力してください。',
        proposalCount: 0,
      );
      notifyListeners();
      return false;
    }
    aiLoading = true;
    aiError = null;
    notifyListeners();
    try {
      final provider = await buildActiveLlmProvider();
      final isOffline = provider.type == AiProviderType.offlineHeuristic;
      if (trimmed.length < 2 ||
          (isOffline && AiGtdService.extractBrainDumpSegments(trimmed).isEmpty)) {
        _recordAiFeedback(
          tabIndex: 0,
          severity: AiFeedbackSeverity.warning,
          message: '2文字以上のタスク候補を1行以上入力してから実行してください。',
          proposalCount: 0,
        );
        return false;
      }
      final service = AiGtdService(repo: repo, provider: provider);
      final proposals = await service.clarifyBrainDump(trimmed, today: _today);
      if (proposals.isEmpty) {
        _recordAiFeedback(
          tabIndex: 0,
          severity: AiFeedbackSeverity.warning,
          message: '抽出できるタスク候補が見つかりませんでした（提案: 0件）。',
          proposalCount: 0,
        );
        return false;
      }
      aiTriageProposals = proposals;
      _recordAiFeedback(
        tabIndex: 0,
        severity: AiFeedbackSeverity.success,
        message: 'メモから ${proposals.length}件の Next Action 提案を生成しました。',
        proposalCount: proposals.length,
      );
      return true;
    } catch (e) {
      aiError = e.toString();
      _recordAiFeedback(
        tabIndex: 0,
        severity: AiFeedbackSeverity.error,
        message: 'ブレインダンプ解析に失敗しました: $e',
        proposalCount: 0,
      );
      return false;
    } finally {
      aiLoading = false;
      notifyListeners();
    }
  }

  Future<void> runAiProjectBreakdown({
    required String goalTitle,
    String goalNotes = '',
    String? existingProjectId,
  }) async {
    final cleanGoal = goalTitle.trim();
    if (cleanGoal.isEmpty) {
      _recordAiFeedback(
        tabIndex: 1,
        severity: AiFeedbackSeverity.warning,
        message: '達成したいゴール・プロジェクト名を入力してから実行してください。',
        proposalCount: 0,
      );
      notifyListeners();
      return;
    }
    aiLoading = true;
    aiError = null;
    notifyListeners();
    try {
      final service = AiGtdService(repo: repo, provider: await buildActiveLlmProvider());
      final proposals = await service.breakdownProject(
        goalTitle: cleanGoal,
        goalNotes: goalNotes,
        existingProjectId: existingProjectId,
        today: _today,
      );
      if (proposals.isEmpty) {
        _recordAiFeedback(
          tabIndex: 1,
          severity: AiFeedbackSeverity.warning,
          message: 'プロジェクト計画を生成できませんでした（提案: 0件）。',
          proposalCount: 0,
        );
        return;
      }
      aiBreakdownProposals = proposals;
      final headings = (proposals.first.payload['headings'] as List<dynamic>? ?? const [])
          .cast<Map<String, dynamic>>();
      final taskCount = headings.fold<int>(
        0,
        (sum, h) => sum + ((h['tasks'] as List<dynamic>? ?? const []).length),
      );
      _recordAiFeedback(
        tabIndex: 1,
        severity: AiFeedbackSeverity.success,
        message: '「$cleanGoal」を ${headings.length}セクション・$taskCountタスクへ分解しました。',
        proposalCount: proposals.length,
      );
    } catch (e) {
      aiError = e.toString();
      _recordAiFeedback(
        tabIndex: 1,
        severity: AiFeedbackSeverity.error,
        message: 'プロジェクト分解に失敗しました: $e',
        proposalCount: 0,
      );
    } finally {
      aiLoading = false;
      notifyListeners();
    }
  }

  Future<void> runAiTodayPlan() async {
    aiLoading = true;
    aiError = null;
    notifyListeners();
    try {
      final service = AiGtdService(repo: repo, provider: await buildActiveLlmProvider());
      final plan = await service.planToday(_today);
      aiTodayPlan = plan;
      _recordAiFeedback(
        tabIndex: 2,
        severity: plan.isOverloaded ? AiFeedbackSeverity.warning : AiFeedbackSeverity.success,
        message: plan.isOverloaded
            ? '分析完了: 負荷超過を検出（延期提案: ${plan.proposals.length}件）。'
            : '分析完了: 空き時間に対して計画バランスは良好です（延期提案: 0件）。',
        proposalCount: plan.proposals.length,
      );
    } catch (e) {
      aiError = e.toString();
      _recordAiFeedback(
        tabIndex: 2,
        severity: AiFeedbackSeverity.error,
        message: '今日の計画分析に失敗しました: $e',
        proposalCount: 0,
      );
    } finally {
      aiLoading = false;
      notifyListeners();
    }
  }

  Future<void> runAiWeeklyReview() async {
    aiLoading = true;
    aiError = null;
    notifyListeners();
    try {
      final service = AiGtdService(repo: repo, provider: await buildActiveLlmProvider());
      final review = await service.runWeeklyReview(_today);
      aiWeeklyReview = review;
      _recordAiFeedback(
        tabIndex: 3,
        severity: review.proposals.isEmpty ? AiFeedbackSeverity.info : AiFeedbackSeverity.success,
        message: '週次レビュー診断を完了しました（提案: ${review.proposals.length}件）。',
        proposalCount: review.proposals.length,
      );
    } catch (e) {
      aiError = e.toString();
      _recordAiFeedback(
        tabIndex: 3,
        severity: AiFeedbackSeverity.error,
        message: '週次レビュー診断に失敗しました: $e',
        proposalCount: 0,
      );
    } finally {
      aiLoading = false;
      notifyListeners();
    }
  }

  void toggleTriageProposal(String id) {
    aiTriageProposals = aiTriageProposals
        .map((p) => p.id == id ? p.copyWith(selected: !p.selected) : p)
        .toList();
    notifyListeners();
  }

  void applyTriageProposals() {
    final count = AiGtdService(repo: repo).applyProposals(aiTriageProposals);
    aiTriageProposals = const [];
    showStatus('$count件の提案を適用しました');
  }

  void applyBreakdownProposals() {
    final count = AiGtdService(repo: repo).applyProposals(aiBreakdownProposals);
    aiBreakdownProposals = const [];
    showStatus('$count件のプロジェクト計画を作成しました');
  }

  void applyTodayPlanProposals() {
    final plan = aiTodayPlan;
    if (plan == null) return;
    final count = AiGtdService(repo: repo).applyProposals(plan.proposals);
    aiTodayPlan = null;
    showStatus('$count件の日次計画調整を適用しました');
  }

  void applyWeeklyReviewProposals() {
    final review = aiWeeklyReview;
    if (review == null) return;
    final count = AiGtdService(repo: repo).applyProposals(review.proposals);
    aiWeeklyReview = null;
    showStatus('$count件のレビュー提案を適用しました');
  }

  // Local HTTP MCP Server (OFF by default)
  Future<String> getOrCreateMcpToken() async {
    var token = await secretStore.read(SereneAgendaSecretKeys.mcpBearerToken);
    if (token == null || token.isEmpty) {
      token = generateRandomHexKey(byteLength: 24);
      await secretStore.write(SereneAgendaSecretKeys.mcpBearerToken, token);
    }
    return token;
  }

  Future<void> toggleMcpHttpServer(bool enable) async {
    if (!enable) {
      await _mcpHttpServer?.stop();
      _mcpHttpServer = null;
      showStatus('ローカルMCP HTTPサーバーを停止しました');
      return;
    }
    final token = await getOrCreateMcpToken();
    final server = SereneAgendaMcpHttpServer(
      mcp: SereneAgendaMcpServer(repo: repo, recurrence: recurrence),
      bearerToken: token,
    );
    final port = await server.start(port: 47821);
    _mcpHttpServer = server;
    showStatus('ローカルMCPサーバーを起動しました (127.0.0.1:$port)');
  }

  // Export / Import
  String exportJsonBackup() => exporter.exportJson();
  String exportMarkdownBackup() => exporter.exportMarkdown(today: _today);
  int importJsonBackup(String raw) {
    final count = exporter.importJson(raw);
    showStatus('$count件をインポートしました');
    return count;
  }

  @override
  void dispose() {
    _dayRolloverTimer?.cancel();
    notifications.dispose();
    unawaited(_mcpHttpServer?.stop() ?? Future.value());
    super.dispose();
  }
}
