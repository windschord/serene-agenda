import '../db/serene_agenda_repository.dart';
import '../models/local_date.dart';
import '../models/project.dart';
import '../models/recurrence_rule.dart';
import '../models/reminder_schedule.dart';
import '../models/task.dart';

/// Recurrence engine implementing repeating tasks & projects semantics.
class RecurrenceEngine {
  final SereneAgendaRepository repo;

  const RecurrenceEngine(this.repo);

  // REQ-0010: 定期的（Regularly）ルールと事前表示
  /// Computes the next nominal date strictly after [afterDate] for [rule].
  /// Returns null if the next date exceeds [rule.endDate].
  static LocalDate? computeNextNominalDate(
    RecurrenceRule rule,
    LocalDate afterDate,
  ) {
    final interval = rule.interval < 1 ? 1 : rule.interval;
    late final LocalDate candidate;

    switch (rule.frequency) {
      case RecurrenceFrequency.daily:
        candidate = afterDate.addDays(interval);
        break;
      case RecurrenceFrequency.weekly:
        candidate = _nextWeeklyDate(afterDate, interval, rule.weekdays);
        break;
      case RecurrenceFrequency.monthly:
        candidate = _nextMonthlyDate(
          afterDate,
          interval,
          monthlyDay: rule.monthlyDay,
          nthWeekday: rule.monthlyNthWeekday,
        );
        break;
      case RecurrenceFrequency.yearly:
        final month = (rule.yearlyMonth ?? afterDate.month).clamp(1, 12);
        final prefDay = rule.yearlyDay ?? afterDate.day;
        final targetYear = afterDate.year + interval;
        final maxDay = LocalDate.daysInMonth(targetYear, month);
        candidate = LocalDate(targetYear, month, prefDay.clamp(1, maxDay));
        break;
    }

    if (rule.endDate != null && candidate.isAfter(rule.endDate!)) {
      return null;
    }
    return candidate;
  }

  static LocalDate _nextWeeklyDate(
    LocalDate afterDate,
    int interval,
    List<int> weekdays,
  ) {
    if (weekdays.isEmpty) {
      return afterDate.addDays(7 * interval);
    }
    final sorted = weekdays.toSet().toList()..sort();
    // Look for a later weekday within the same ISO week.
    for (final wd in sorted) {
      if (wd > afterDate.weekday) {
        return afterDate.addDays(wd - afterDate.weekday);
      }
    }
    // Jump to the start of the week `interval` weeks ahead and pick first weekday.
    final mondayOfCurrentWeek = afterDate.addDays(-(afterDate.weekday - 1));
    final mondayOfTargetWeek = mondayOfCurrentWeek.addDays(7 * interval);
    return mondayOfTargetWeek.addDays(sorted.first - 1);
  }

  static LocalDate _nextMonthlyDate(
    LocalDate afterDate,
    int interval, {
    int? monthlyDay,
    MonthlyNthWeekday? nthWeekday,
  }) {
    final targetMonthDate = afterDate.addMonths(interval, preferredDay: 1);
    final year = targetMonthDate.year;
    final month = targetMonthDate.month;
    final maxDay = LocalDate.daysInMonth(year, month);

    if (nthWeekday != null) {
      final resolved = _nthWeekdayOfMonth(year, month, nthWeekday.nth, nthWeekday.weekday);
      return resolved ?? LocalDate(year, month, maxDay);
    }
    if (monthlyDay == -1) {
      return LocalDate(year, month, maxDay);
    }
    final pref = monthlyDay ?? afterDate.day;
    return LocalDate(year, month, pref.clamp(1, maxDay));
  }

  static LocalDate? _nthWeekdayOfMonth(int year, int month, int nth, int weekday) {
    final maxDay = LocalDate.daysInMonth(year, month);
    final matches = <LocalDate>[];
    for (var d = 1; d <= maxDay; d++) {
      final date = LocalDate(year, month, d);
      if (date.weekday == weekday) matches.add(date);
    }
    if (matches.isEmpty) return null;
    if (nth == -1) return matches.last;
    if (nth >= 1 && nth <= matches.length) return matches[nth - 1];
    return matches.last;
  }

  /// Creates copies for all active repeating task & project templates whose
  /// appear date (`nominalDate - daysEarlier`) is on or before [today].
  List<Task> materializeDueOccurrences(LocalDate today) {
    final createdTasks = <Task>[];

    // 1. Task templates
    for (final template in repo.getRepeatingTaskTemplates()) {
      final rule = template.recurrenceRule;
      if (template.recurrencePaused || rule == null) continue;

      final nominal = template.nextOccurrenceDate;
      if (nominal == null) continue;
      if (rule.endDate != null && nominal.isAfter(rule.endDate!)) continue;

      final appearDate = nominal.addDays(-rule.daysEarlier);
      if (appearDate.isAfter(today)) continue;

      if (rule.mode == RecurrenceMode.afterCompletion) {
        // Only materialize a single pending open copy at a time.
        if (_hasOpenCopyForTemplate(template.id)) continue;
        createdTasks.add(_spawnTaskCopy(template, nominal, appearDate, today));
      } else {
        // Regular schedule: spawn copy if not already created for this nominal date,
        // then advance nextOccurrenceDate strictly past today's appear threshold (avoid flooding).
        if (!_hasCopyForDate(template.id, appearDate, nominal)) {
          createdTasks.add(_spawnTaskCopy(template, nominal, appearDate, today));
        }
        var next = computeNextNominalDate(rule, nominal);
        var guard = 0;
        while (next != null && next.addDays(-rule.daysEarlier).isOnOrBefore(today) && guard < 400) {
          next = computeNextNominalDate(rule, next);
          guard++;
        }
        repo.updateTask(
          template.id,
          nextOccurrenceDate: next,
          clearNextOccurrenceDate: next == null,
        );
      }
    }

    // 2. Project templates
    for (final template in repo.getRepeatingProjectTemplates()) {
      final rule = template.recurrenceRule;
      if (template.recurrencePaused || rule == null) continue;

      final nominal = template.nextOccurrenceDate;
      if (nominal == null) continue;
      if (rule.endDate != null && nominal.isAfter(rule.endDate!)) continue;

      final appearDate = nominal.addDays(-rule.daysEarlier);
      if (appearDate.isAfter(today)) continue;

      if (rule.mode == RecurrenceMode.afterCompletion) {
        if (_hasOpenProjectCopyForTemplate(template.id)) continue;
        _spawnProjectCopy(template, nominal, appearDate, today);
      } else {
        if (!_hasProjectCopyForDate(template.id, appearDate)) {
          _spawnProjectCopy(template, nominal, appearDate, today);
        }
        var next = computeNextNominalDate(rule, nominal);
        var guard = 0;
        while (next != null && next.addDays(-rule.daysEarlier).isOnOrBefore(today) && guard < 400) {
          next = computeNextNominalDate(rule, next);
          guard++;
        }
        repo.updateProject(
          template.id,
          nextOccurrenceDate: next,
          clearNextOccurrenceDate: next == null,
        );
      }
    }

    return createdTasks;
  }

  /// Creates the next occurrence copy ahead of time ("Create Next Copy").
  Task? createNextTaskCopyEarly(String templateId, {LocalDate? today}) {
    final template = repo.getTask(templateId);
    if (template == null || !template.isRepeatingTemplate || template.recurrenceRule == null) {
      return null;
    }
    final rule = template.recurrenceRule!;
    final currentDay = today ?? LocalDate.today();
    final nominal = template.nextOccurrenceDate ?? currentDay;
    final appearDate = nominal.addDays(-rule.daysEarlier);
    final copy = _spawnTaskCopy(template, nominal, appearDate, currentDay);
    if (rule.mode == RecurrenceMode.regular) {
      final next = computeNextNominalDate(rule, nominal);
      repo.updateTask(
        template.id,
        nextOccurrenceDate: next,
        clearNextOccurrenceDate: next == null,
      );
    }
    return copy;
  }

  // REQ-0013: 定期プロジェクトの一括複製
  Project? createNextProjectCopyEarly(String templateId, {LocalDate? today}) {
    final template = repo.getProject(templateId);
    if (template == null || !template.isRepeatingTemplate || template.recurrenceRule == null) {
      return null;
    }
    final rule = template.recurrenceRule!;
    final currentDay = today ?? LocalDate.today();
    final nominal = template.nextOccurrenceDate ?? currentDay;
    final appearDate = nominal.addDays(-rule.daysEarlier);
    final copy = _spawnProjectCopy(template, nominal, appearDate, currentDay);
    if (rule.mode == RecurrenceMode.regular) {
      final next = computeNextNominalDate(rule, nominal);
      repo.updateProject(
        template.id,
        nextOccurrenceDate: next,
        clearNextOccurrenceDate: next == null,
      );
    }
    return copy;
  }

  /// Converts an existing task into a repeating template and spawns or schedules its next copy.
  Task convertTaskToRepeating({
    required String taskId,
    required RecurrenceRule rule,
    required LocalDate firstOccurrenceDate,
  }) {
    final task = repo.getTask(taskId);
    if (task == null) throw StateError('Task not found: $taskId');
    return repo.updateTask(
      taskId,
      isRepeatingTemplate: true,
      recurrenceRule: rule,
      recurrencePaused: false,
      nextOccurrenceDate: firstOccurrenceDate,
      scheduleBucket: ScheduleBucket.scheduled,
    );
  }

  /// Converts an existing project into a repeating project template.
  Project convertProjectToRepeating({
    required String projectId,
    required RecurrenceRule rule,
    required LocalDate firstOccurrenceDate,
  }) {
    final project = repo.getProject(projectId);
    if (project == null) throw StateError('Project not found: $projectId');
    return repo.updateProject(
      projectId,
      isRepeatingTemplate: true,
      recurrenceRule: rule,
      recurrencePaused: false,
      nextOccurrenceDate: firstOccurrenceDate,
      scheduleBucket: ScheduleBucket.scheduled,
    );
  }

  // REQ-0011: 完了後（After Completion）定期ルール
  /// Completes a task; if it is an `afterCompletion` repeating copy, schedules the
  /// next occurrence relative to [completedAt]. Regular repeating copies can be
  /// completed early without shifting the template rule.
  Task completeTaskWithRecurrence(String taskId, DateTime completedAt) {
    final task = repo.getTask(taskId);
    if (task == null) throw StateError('Task not found: $taskId');

    final completed = repo.updateTask(
      taskId,
      status: TaskStatus.completed,
      completedAt: completedAt.toUtc(),
    );

    final templateId = task.repeatingTemplateId;
    if (templateId != null && !task.isRepeatingTemplate) {
      final template = repo.getTask(templateId);
      final rule = template?.recurrenceRule;
      if (template != null &&
          rule != null &&
          !template.recurrencePaused &&
          rule.mode == RecurrenceMode.afterCompletion) {
        final next = computeNextNominalDate(
          rule,
          LocalDate.fromDateTime(completedAt),
        );
        repo.updateTask(
          template.id,
          nextOccurrenceDate: next,
          clearNextOccurrenceDate: next == null,
        );
      }
    }
    return completed;
  }

  // REQ-0012: 早期完了・例外移動・ルール更新の制御
  /// Reschedules a copy of a repeating task ("Make Exception" vs "Update Rule").
  Task rescheduleRepeatingCopy(
    String taskId,
    LocalDate newDate,
    RescheduleChoice choice, {
    LocalDate? today,
  }) {
    final copy = repo.getTask(taskId);
    if (copy == null) throw StateError('Task not found: $taskId');
    final currentDay = today ?? LocalDate.today();
    final bucket = newDate.isOnOrBefore(currentDay)
        ? ScheduleBucket.today
        : ScheduleBucket.scheduled;

    final templateId = copy.repeatingTemplateId;
    if (templateId == null) {
      return repo.updateTask(taskId, startDate: newDate, scheduleBucket: bucket);
    }

    final template = repo.getTask(templateId);
    final rule = template?.recurrenceRule;
    if (template == null || rule == null || rule.mode == RecurrenceMode.afterCompletion) {
      return repo.updateTask(taskId, startDate: newDate, scheduleBucket: bucket);
    }

    if (choice == RescheduleChoice.makeException) {
      return repo.updateTask(
        taskId,
        startDate: newDate,
        scheduleBucket: bucket,
        recurrenceExceptionDate: copy.startDate ?? currentDay,
      );
    }

    // RescheduleChoice.updateRule: adjust rule anchor to match newDate.
    RecurrenceRule updatedRule = rule;
    switch (rule.frequency) {
      case RecurrenceFrequency.daily:
        break;
      case RecurrenceFrequency.weekly:
        if (rule.weekdays.length <= 1) {
          updatedRule = rule.copyWith(weekdays: [newDate.weekday]);
        } else {
          final oldWd = copy.startDate?.weekday;
          final nextSet = {...rule.weekdays};
          if (oldWd != null) nextSet.remove(oldWd);
          nextSet.add(newDate.weekday);
          final sorted = nextSet.toList()..sort();
          updatedRule = rule.copyWith(weekdays: sorted);
        }
        break;
      case RecurrenceFrequency.monthly:
        if (rule.monthlyNthWeekday != null) {
          final nth = ((newDate.day - 1) ~/ 7) + 1;
          updatedRule = rule.copyWith(
            monthlyNthWeekday: MonthlyNthWeekday(nth: nth, weekday: newDate.weekday),
          );
        } else {
          final maxDay = LocalDate.daysInMonth(newDate.year, newDate.month);
          updatedRule = rule.copyWith(
            monthlyDay: (rule.monthlyDay == -1 && newDate.day == maxDay) ? -1 : newDate.day,
          );
        }
        break;
      case RecurrenceFrequency.yearly:
        updatedRule = rule.copyWith(
          yearlyMonth: newDate.month,
          yearlyDay: newDate.day,
        );
        break;
    }

    final newNominalForCopy = newDate.addDays(updatedRule.daysEarlier);
    final nextAfter = computeNextNominalDate(updatedRule, newNominalForCopy);
    repo.updateTask(
      template.id,
      recurrenceRule: updatedRule,
      nextOccurrenceDate: nextAfter,
      clearNextOccurrenceDate: nextAfter == null,
    );

    return repo.updateTask(
      taskId,
      startDate: newDate,
      deadline: updatedRule.addDeadline ? newNominalForCopy : copy.deadline,
      scheduleBucket: bucket,
      clearRecurrenceExceptionDate: true,
    );
  }

  void pauseTaskTemplate(String templateId, bool paused) {
    repo.updateTask(templateId, recurrencePaused: paused);
  }

  void stopTaskTemplate(String templateId) {
    repo.updateTask(
      templateId,
      isRepeatingTemplate: false,
      clearRecurrenceRule: true,
      clearNextOccurrenceDate: true,
      recurrencePaused: false,
      scheduleBucket: ScheduleBucket.anytime,
    );
  }

  void pauseProjectTemplate(String templateId, bool paused) {
    repo.updateProject(templateId, recurrencePaused: paused);
  }

  void stopProjectTemplate(String templateId) {
    repo.updateProject(
      templateId,
      isRepeatingTemplate: false,
      clearRecurrenceRule: true,
      clearNextOccurrenceDate: true,
      recurrencePaused: false,
      scheduleBucket: ScheduleBucket.anytime,
    );
  }

  /// Projects virtual upcoming occurrences for [UpcomingView] without mutating DB.
  List<VirtualRepeatingOccurrence> projectUpcomingOccurrences({
    required LocalDate from,
    required LocalDate to,
  }) {
    final result = <VirtualRepeatingOccurrence>[];

    for (final template in repo.getRepeatingTaskTemplates()) {
      final rule = template.recurrenceRule;
      if (template.recurrencePaused || rule == null) continue;
      var cursor = template.nextOccurrenceDate;
      var guard = 0;
      while (cursor != null && guard < 120) {
        guard++;
        final appear = cursor.addDays(-rule.daysEarlier);
        if (appear.isAfter(to)) break;
        if (appear.isOnOrAfter(from)) {
          result.add(
            VirtualRepeatingOccurrence(
              templateId: template.id,
              isProjectTemplate: false,
              title: template.title,
              appearDate: appear,
              nominalDate: cursor,
              hasDeadline: rule.addDeadline,
              rule: rule,
            ),
          );
        }
        if (rule.mode == RecurrenceMode.afterCompletion) break;
        cursor = computeNextNominalDate(rule, cursor);
      }
    }

    for (final template in repo.getRepeatingProjectTemplates()) {
      final rule = template.recurrenceRule;
      if (template.recurrencePaused || rule == null) continue;
      var cursor = template.nextOccurrenceDate;
      var guard = 0;
      while (cursor != null && guard < 40) {
        guard++;
        final appear = cursor.addDays(-rule.daysEarlier);
        if (appear.isAfter(to)) break;
        if (appear.isOnOrAfter(from)) {
          result.add(
            VirtualRepeatingOccurrence(
              templateId: template.id,
              isProjectTemplate: true,
              title: template.title,
              appearDate: appear,
              nominalDate: cursor,
              hasDeadline: rule.addDeadline,
              rule: rule,
            ),
          );
        }
        if (rule.mode == RecurrenceMode.afterCompletion) break;
        cursor = computeNextNominalDate(rule, cursor);
      }
    }

    result.sort((a, b) => a.appearDate.compareTo(b.appearDate));
    return result;
  }

  // ---------------------------------------------------------------------------
  // Private helpers
  // ---------------------------------------------------------------------------

  bool _hasOpenCopyForTemplate(String templateId) {
    final rows = repo.db.raw.select(
      '''
      SELECT 1 FROM tasks
      WHERE repeating_template_id = ? AND is_repeating_template = 0
        AND status = 'open' AND trashed_at IS NULL AND deleted_at IS NULL
      LIMIT 1;
      ''',
      [templateId],
    );
    return rows.isNotEmpty;
  }

  bool _hasCopyForDate(String templateId, LocalDate appearDate, LocalDate nominalDate) {
    final rows = repo.db.raw.select(
      '''
      SELECT 1 FROM tasks
      WHERE repeating_template_id = ? AND is_repeating_template = 0
        AND deleted_at IS NULL
        AND (
          start_date = ?
          OR recurrence_exception_date = ?
          OR deadline = ?
        )
      LIMIT 1;
      ''',
      [
        templateId,
        appearDate.toIsoString(),
        appearDate.toIsoString(),
        nominalDate.toIsoString(),
      ],
    );
    return rows.isNotEmpty;
  }

  bool _hasOpenProjectCopyForTemplate(String templateId) {
    final rows = repo.db.raw.select(
      '''
      SELECT 1 FROM projects
      WHERE repeating_template_id = ? AND is_repeating_template = 0
        AND status = 'open' AND trashed_at IS NULL AND deleted_at IS NULL
      LIMIT 1;
      ''',
      [templateId],
    );
    return rows.isNotEmpty;
  }

  bool _hasProjectCopyForDate(String templateId, LocalDate appearDate) {
    final rows = repo.db.raw.select(
      '''
      SELECT 1 FROM projects
      WHERE repeating_template_id = ? AND is_repeating_template = 0
        AND deleted_at IS NULL AND start_date = ?
      LIMIT 1;
      ''',
      [templateId, appearDate.toIsoString()],
    );
    return rows.isNotEmpty;
  }

  Task _spawnTaskCopy(
    Task template,
    LocalDate nominalDate,
    LocalDate appearDate,
    LocalDate today,
  ) {
    final rule = template.recurrenceRule!;
    final bucket = appearDate.isOnOrBefore(today)
        ? ScheduleBucket.today
        : ScheduleBucket.scheduled;
    final reminderAt = rule.hasReminderTime
        ? appearDate.toDateTime(rule.reminderHour!, rule.reminderMinute!)
        : null;
    final relativeReminders = template.additionalReminders
        .where((e) => e.kind == ReminderTimeKind.relativeMinutes)
        .toList();
    return repo.createTask(
      title: template.title,
      notes: template.notes,
      areaId: template.areaId,
      projectId: template.projectId,
      headingId: template.headingId,
      scheduleBucket: bucket,
      startDate: appearDate,
      reminderAt: reminderAt,
      additionalReminders: relativeReminders,
      snoozeOptions: template.snoozeOptions,
      deadline: rule.addDeadline ? nominalDate : null,
      estimatedMinutes: template.estimatedMinutes,
      repeatingTemplateId: template.id,
      tagIds: template.tags.map((t) => t.id).toList(),
      checklistTitles: template.checklistItems.map((c) => c.title).toList(),
    );
  }

  Project _spawnProjectCopy(
    Project template,
    LocalDate nominalDate,
    LocalDate appearDate,
    LocalDate today,
  ) {
    final rule = template.recurrenceRule!;
    final detail = repo.getProjectDetail(template.id, today: today);
    final bucket = appearDate.isOnOrBefore(today)
        ? ScheduleBucket.today
        : ScheduleBucket.scheduled;
    final spawned = repo.createProject(
      title: template.title,
      areaId: template.areaId,
      notes: template.notes,
      scheduleBucket: bucket,
      startDate: appearDate,
      deadline: rule.addDeadline ? nominalDate : null,
      repeatingTemplateId: template.id,
      tagIds: template.tags.map((t) => t.id).toList(),
    );

    if (detail != null) {
      for (final task in detail.unheadedTasks) {
        repo.createTask(
          title: task.title,
          notes: task.notes,
          projectId: spawned.id,
          scheduleBucket: ScheduleBucket.anytime,
          estimatedMinutes: task.estimatedMinutes,
          tagIds: task.tags.map((t) => t.id).toList(),
          checklistTitles: task.checklistItems.map((c) => c.title).toList(),
        );
      }
      for (final group in detail.headingGroups) {
        final newHeading = repo.createHeading(
          projectId: spawned.id,
          title: group.heading.title,
        );
        for (final task in group.tasks) {
          repo.createTask(
            title: task.title,
            notes: task.notes,
            projectId: spawned.id,
            headingId: newHeading.id,
            scheduleBucket: ScheduleBucket.anytime,
            estimatedMinutes: task.estimatedMinutes,
            tagIds: task.tags.map((t) => t.id).toList(),
            checklistTitles: task.checklistItems.map((c) => c.title).toList(),
          );
        }
      }
    }

    return spawned;
  }
}
