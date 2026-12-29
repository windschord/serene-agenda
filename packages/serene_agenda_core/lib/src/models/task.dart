import 'calendar_models.dart';
import 'checklist_item.dart';
import 'local_date.dart';
import 'project.dart';
import 'recurrence_rule.dart';
import 'reminder_schedule.dart';
import 'tag.dart';

enum TaskStatus {
  open,
  completed,
  canceled;

  static TaskStatus fromString(String value) {
    return TaskStatus.values.firstWhere(
      (s) => s.name == value,
      orElse: () => TaskStatus.open,
    );
  }
}

enum ScheduleBucket {
  inbox,
  today,
  thisEvening,
  scheduled,
  anytime,
  someday;

  static ScheduleBucket fromString(String value) {
    return ScheduleBucket.values.firstWhere(
      (b) => b.name == value,
      orElse: () => ScheduleBucket.inbox,
    );
  }
}

/// Core GTD To-Do item (and repeating task template when [isRepeatingTemplate] is true).
class Task {
  final String id;
  final String title;
  final String notes;
  final TaskStatus status;
  final String? areaId;
  final String? projectId;
  final String? headingId;
  final ScheduleBucket scheduleBucket;
  final LocalDate? startDate;
  final DateTime? reminderAt;
  final DateTime? reminderSnoozedUntil;
  final List<ReminderScheduleEntry> additionalReminders;
  final List<SnoozeOption> snoozeOptions;
  final LocalDate? deadline;
  final int? estimatedMinutes;
  final DateTime? completedAt;
  final DateTime? trashedAt;
  final DateTime? loggedAt;
  final int sortOrder;
  final int todaySortOrder;
  final bool isRepeatingTemplate;
  final String? repeatingTemplateId;
  final RecurrenceRule? recurrenceRule;
  final bool recurrencePaused;
  final LocalDate? nextOccurrenceDate;
  final LocalDate? recurrenceExceptionDate;
  final String? aiMetadataJson;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? deletedAt;
  final int syncVersion;

  // Hydrated view fields
  final List<ChecklistItem> checklistItems;
  final List<Tag> tags;
  final List<Tag> inheritedTags;
  final String? projectTitle;
  final String? areaTitle;

  const Task({
    required this.id,
    required this.title,
    this.notes = '',
    this.status = TaskStatus.open,
    this.areaId,
    this.projectId,
    this.headingId,
    this.scheduleBucket = ScheduleBucket.inbox,
    this.startDate,
    this.reminderAt,
    this.reminderSnoozedUntil,
    this.additionalReminders = const [],
    this.snoozeOptions = const [],
    this.deadline,
    this.estimatedMinutes,
    this.completedAt,
    this.trashedAt,
    this.loggedAt,
    this.sortOrder = 0,
    this.todaySortOrder = 0,
    this.isRepeatingTemplate = false,
    this.repeatingTemplateId,
    this.recurrenceRule,
    this.recurrencePaused = false,
    this.nextOccurrenceDate,
    this.recurrenceExceptionDate,
    this.aiMetadataJson,
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
    this.syncVersion = 1,
    this.checklistItems = const [],
    this.tags = const [],
    this.inheritedTags = const [],
    this.projectTitle,
    this.areaTitle,
  });

  bool get isCompleted => status == TaskStatus.completed;
  bool get isCanceled => status == TaskStatus.canceled;
  bool get isOpen => status == TaskStatus.open;
  bool get isTrashed => trashedAt != null;
  bool get isRepeatingCopy => repeatingTemplateId != null && !isRepeatingTemplate;

  // REQ-0027, REQ-0028: 複数リマインダー時刻・カスタムスヌーズ候補の解決
  /// Custom snooze choices configured on this task, falling back to defaults.
  List<SnoozeOption> get effectiveSnoozeOptions =>
      snoozeOptions.isNotEmpty ? snoozeOptions : SnoozeOption.defaults;

  /// All distinct UTC reminder timestamps scheduled on this task in ascending order.
  List<DateTime> get allScheduledReminderTimes {
    final seen = <int>{};
    final result = <DateTime>[];
    void addUnique(DateTime? dt) {
      if (dt == null) return;
      final utc = dt.toUtc();
      if (seen.add(utc.microsecondsSinceEpoch)) {
        result.add(utc);
      }
    }

    addUnique(reminderAt);
    for (final entry in additionalReminders) {
      addUnique(entry.resolve(baseReminderAt: reminderAt));
    }
    result.sort();
    return result;
  }

  /// Whether this task has a primary, additional, or snoozed reminder.
  bool get hasAnyReminder =>
      reminderAt != null ||
      additionalReminders.isNotEmpty ||
      reminderSnoozedUntil != null;

  /// Effective reminder firing time (respecting snooze).
  DateTime? get effectiveReminderAt =>
      reminderSnoozedUntil ??
      (allScheduledReminderTimes.isNotEmpty ? allScheduledReminderTimes.first : null);

  /// Computes all distinct due UTC reminder/snooze timestamps at or before [now].
  ///
  /// While actively snoozed into the future (`reminderSnoozedUntil > now`), returns empty.
  /// Once a snooze target has elapsed, includes `reminderSnoozedUntil` plus any scheduled
  /// reminder strictly after `reminderSnoozedUntil` and at or before [now] (keeping earlier
  /// snooze-suppressed timestamps suppressed).
  static List<DateTime> computeDueReminderTimes({
    required DateTime now,
    DateTime? reminderAt,
    DateTime? reminderSnoozedUntil,
    List<ReminderScheduleEntry> additionalReminders = const [],
  }) {
    final nowUtc = now.toUtc();
    final snoozeUtc = reminderSnoozedUntil?.toUtc();
    if (snoozeUtc != null && snoozeUtc.isAfter(nowUtc)) {
      return const [];
    }
    final seen = <int>{};
    final due = <DateTime>[];
    void addDue(DateTime? dt) {
      if (dt == null) return;
      final utc = dt.toUtc();
      if (utc.isAfter(nowUtc)) return;
      if (snoozeUtc != null && !utc.isAfter(snoozeUtc)) return;
      if (seen.add(utc.microsecondsSinceEpoch)) {
        due.add(utc);
      }
    }

    if (snoozeUtc != null && !snoozeUtc.isAfter(nowUtc)) {
      if (seen.add(snoozeUtc.microsecondsSinceEpoch)) {
        due.add(snoozeUtc);
      }
    }
    addDue(reminderAt);
    for (final entry in additionalReminders) {
      addDue(entry.resolve(baseReminderAt: reminderAt));
    }
    due.sort();
    return due;
  }

  /// All distinct UTC reminder/snooze timestamps due at or before [now].
  List<DateTime> dueReminderTimes(DateTime now) => computeDueReminderTimes(
        now: now,
        reminderAt: reminderAt,
        reminderSnoozedUntil: reminderSnoozedUntil,
        additionalReminders: additionalReminders,
      );

  /// Latest reminder/snooze timestamp that is due at or before [now].
  ///
  /// Returns `null` while actively snoozed into the future or when no reminder is due.
  DateTime? activeDueReminderAt(DateTime now) {
    final due = dueReminderTimes(now);
    return due.isEmpty ? null : due.last;
  }

  /// All tags including those inherited from parent Project or Area.
  List<Tag> get effectiveTags {
    final seen = <String>{};
    final result = <Tag>[];
    for (final t in [...tags, ...inheritedTags]) {
      if (seen.add(t.id)) result.add(t);
    }
    return result;
  }

  bool isDeadlineOverdue(LocalDate today) =>
      isOpen && deadline != null && deadline!.isBefore(today);

  bool isDeadlineToday(LocalDate today) =>
      isOpen && deadline != null && deadline == today;

  Task copyWith({
    String? title,
    String? notes,
    TaskStatus? status,
    String? areaId,
    bool clearAreaId = false,
    String? projectId,
    bool clearProjectId = false,
    String? headingId,
    bool clearHeadingId = false,
    ScheduleBucket? scheduleBucket,
    LocalDate? startDate,
    bool clearStartDate = false,
    DateTime? reminderAt,
    bool clearReminderAt = false,
    DateTime? reminderSnoozedUntil,
    bool clearReminderSnoozedUntil = false,
    List<ReminderScheduleEntry>? additionalReminders,
    List<SnoozeOption>? snoozeOptions,
    LocalDate? deadline,
    bool clearDeadline = false,
    int? estimatedMinutes,
    bool clearEstimatedMinutes = false,
    DateTime? completedAt,
    bool clearCompletedAt = false,
    DateTime? trashedAt,
    bool clearTrashedAt = false,
    DateTime? loggedAt,
    bool clearLoggedAt = false,
    int? sortOrder,
    int? todaySortOrder,
    bool? isRepeatingTemplate,
    String? repeatingTemplateId,
    bool clearRepeatingTemplateId = false,
    RecurrenceRule? recurrenceRule,
    bool clearRecurrenceRule = false,
    bool? recurrencePaused,
    LocalDate? nextOccurrenceDate,
    bool clearNextOccurrenceDate = false,
    LocalDate? recurrenceExceptionDate,
    bool clearRecurrenceExceptionDate = false,
    String? aiMetadataJson,
    bool clearAiMetadataJson = false,
    DateTime? updatedAt,
    DateTime? deletedAt,
    bool clearDeletedAt = false,
    int? syncVersion,
    List<ChecklistItem>? checklistItems,
    List<Tag>? tags,
    List<Tag>? inheritedTags,
    String? projectTitle,
    String? areaTitle,
  }) {
    return Task(
      id: id,
      title: title ?? this.title,
      notes: notes ?? this.notes,
      status: status ?? this.status,
      areaId: clearAreaId ? null : (areaId ?? this.areaId),
      projectId: clearProjectId ? null : (projectId ?? this.projectId),
      headingId: clearHeadingId ? null : (headingId ?? this.headingId),
      scheduleBucket: scheduleBucket ?? this.scheduleBucket,
      startDate: clearStartDate ? null : (startDate ?? this.startDate),
      reminderAt: clearReminderAt ? null : (reminderAt ?? this.reminderAt),
      reminderSnoozedUntil: clearReminderSnoozedUntil
          ? null
          : (reminderSnoozedUntil ?? this.reminderSnoozedUntil),
      additionalReminders: additionalReminders ?? this.additionalReminders,
      snoozeOptions: snoozeOptions ?? this.snoozeOptions,
      deadline: clearDeadline ? null : (deadline ?? this.deadline),
      estimatedMinutes: clearEstimatedMinutes
          ? null
          : (estimatedMinutes ?? this.estimatedMinutes),
      completedAt: clearCompletedAt ? null : (completedAt ?? this.completedAt),
      trashedAt: clearTrashedAt ? null : (trashedAt ?? this.trashedAt),
      loggedAt: clearLoggedAt ? null : (loggedAt ?? this.loggedAt),
      sortOrder: sortOrder ?? this.sortOrder,
      todaySortOrder: todaySortOrder ?? this.todaySortOrder,
      isRepeatingTemplate: isRepeatingTemplate ?? this.isRepeatingTemplate,
      repeatingTemplateId: clearRepeatingTemplateId
          ? null
          : (repeatingTemplateId ?? this.repeatingTemplateId),
      recurrenceRule: clearRecurrenceRule
          ? null
          : (recurrenceRule ?? this.recurrenceRule),
      recurrencePaused: recurrencePaused ?? this.recurrencePaused,
      nextOccurrenceDate: clearNextOccurrenceDate
          ? null
          : (nextOccurrenceDate ?? this.nextOccurrenceDate),
      recurrenceExceptionDate: clearRecurrenceExceptionDate
          ? null
          : (recurrenceExceptionDate ?? this.recurrenceExceptionDate),
      aiMetadataJson: clearAiMetadataJson
          ? null
          : (aiMetadataJson ?? this.aiMetadataJson),
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      deletedAt: clearDeletedAt ? null : (deletedAt ?? this.deletedAt),
      syncVersion: syncVersion ?? this.syncVersion,
      checklistItems: checklistItems ?? this.checklistItems,
      tags: tags ?? this.tags,
      inheritedTags: inheritedTags ?? this.inheritedTags,
      projectTitle: projectTitle ?? this.projectTitle,
      areaTitle: areaTitle ?? this.areaTitle,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'notes': notes,
        'status': status.name,
        'areaId': areaId,
        'projectId': projectId,
        'headingId': headingId,
        'scheduleBucket': scheduleBucket.name,
        'startDate': startDate?.toIsoString(),
        'reminderAt': reminderAt?.toUtc().toIso8601String(),
        'reminderSnoozedUntil':
            reminderSnoozedUntil?.toUtc().toIso8601String(),
        'additionalReminders':
            additionalReminders.map((e) => e.toJson()).toList(),
        'snoozeOptions': snoozeOptions.map((o) => o.toJson()).toList(),
        'deadline': deadline?.toIsoString(),
        'estimatedMinutes': estimatedMinutes,
        'completedAt': completedAt?.toUtc().toIso8601String(),
        'trashedAt': trashedAt?.toUtc().toIso8601String(),
        'loggedAt': loggedAt?.toUtc().toIso8601String(),
        'sortOrder': sortOrder,
        'todaySortOrder': todaySortOrder,
        'isRepeatingTemplate': isRepeatingTemplate,
        'repeatingTemplateId': repeatingTemplateId,
        'recurrenceRule': recurrenceRule?.toJson(),
        'recurrencePaused': recurrencePaused,
        'nextOccurrenceDate': nextOccurrenceDate?.toIsoString(),
        'recurrenceExceptionDate': recurrenceExceptionDate?.toIsoString(),
        'aiMetadataJson': aiMetadataJson,
        'createdAt': createdAt.toUtc().toIso8601String(),
        'updatedAt': updatedAt.toUtc().toIso8601String(),
        'deletedAt': deletedAt?.toUtc().toIso8601String(),
        'syncVersion': syncVersion,
        'checklistItems': checklistItems.map((c) => c.toJson()).toList(),
        'tags': tags.map((t) => t.toJson()).toList(),
        if (projectTitle != null) 'projectTitle': projectTitle,
        if (areaTitle != null) 'areaTitle': areaTitle,
      };

  factory Task.fromJson(Map<String, dynamic> json) => Task(
        id: json['id'] as String,
        title: json['title'] as String,
        notes: json['notes'] as String? ?? '',
        status: TaskStatus.fromString(json['status'] as String? ?? 'open'),
        areaId: json['areaId'] as String?,
        projectId: json['projectId'] as String?,
        headingId: json['headingId'] as String?,
        scheduleBucket: ScheduleBucket.fromString(
          json['scheduleBucket'] as String? ?? 'inbox',
        ),
        startDate: LocalDate.tryParse(json['startDate'] as String?),
        reminderAt: json['reminderAt'] != null
            ? DateTime.parse(json['reminderAt'] as String)
            : null,
        reminderSnoozedUntil: json['reminderSnoozedUntil'] != null
            ? DateTime.parse(json['reminderSnoozedUntil'] as String)
            : null,
        additionalReminders: (json['additionalReminders'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(ReminderScheduleEntry.fromJson)
            .toList(),
        snoozeOptions: (json['snoozeOptions'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(SnoozeOption.fromJson)
            .toList(),
        deadline: LocalDate.tryParse(json['deadline'] as String?),
        estimatedMinutes: (json['estimatedMinutes'] as num?)?.toInt(),
        completedAt: json['completedAt'] != null
            ? DateTime.parse(json['completedAt'] as String)
            : null,
        trashedAt: json['trashedAt'] != null
            ? DateTime.parse(json['trashedAt'] as String)
            : null,
        loggedAt: json['loggedAt'] != null
            ? DateTime.parse(json['loggedAt'] as String)
            : null,
        sortOrder: (json['sortOrder'] as num?)?.toInt() ?? 0,
        todaySortOrder: (json['todaySortOrder'] as num?)?.toInt() ?? 0,
        isRepeatingTemplate: json['isRepeatingTemplate'] as bool? ?? false,
        repeatingTemplateId: json['repeatingTemplateId'] as String?,
        recurrenceRule: json['recurrenceRule'] is Map<String, dynamic>
            ? RecurrenceRule.fromJson(
                json['recurrenceRule'] as Map<String, dynamic>,
              )
            : null,
        recurrencePaused: json['recurrencePaused'] as bool? ?? false,
        nextOccurrenceDate:
            LocalDate.tryParse(json['nextOccurrenceDate'] as String?),
        recurrenceExceptionDate:
            LocalDate.tryParse(json['recurrenceExceptionDate'] as String?),
        aiMetadataJson: json['aiMetadataJson'] as String?,
        createdAt: DateTime.parse(json['createdAt'] as String),
        updatedAt: DateTime.parse(json['updatedAt'] as String),
        deletedAt: json['deletedAt'] != null
            ? DateTime.parse(json['deletedAt'] as String)
            : null,
        syncVersion: (json['syncVersion'] as num?)?.toInt() ?? 1,
      );
}

class TodayBuckets {
  final List<Task> daytime;
  final List<Task> evening;
  final List<CalendarEvent> events;

  const TodayBuckets({
    required this.daytime,
    required this.evening,
    this.events = const [],
  });

  int get totalOpenCount =>
      daytime.where((t) => t.isOpen).length +
      evening.where((t) => t.isOpen).length;
}

class VirtualRepeatingOccurrence {
  final String templateId;
  final bool isProjectTemplate;
  final String title;
  final LocalDate appearDate;
  final LocalDate nominalDate;
  final bool hasDeadline;
  final RecurrenceRule rule;

  const VirtualRepeatingOccurrence({
    required this.templateId,
    required this.isProjectTemplate,
    required this.title,
    required this.appearDate,
    required this.nominalDate,
    required this.hasDeadline,
    required this.rule,
  });
}

class UpcomingDayBucket {
  final LocalDate date;
  final List<Task> tasks;
  final List<Task> deadlineTasks;
  final List<Project> projects;
  final List<VirtualRepeatingOccurrence> projectedRepeats;
  final List<CalendarEvent> events;

  const UpcomingDayBucket({
    required this.date,
    required this.tasks,
    required this.deadlineTasks,
    required this.projects,
    required this.projectedRepeats,
    required this.events,
  });

  bool get isEmpty =>
      tasks.isEmpty &&
      deadlineTasks.isEmpty &&
      projects.isEmpty &&
      projectedRepeats.isEmpty &&
      events.isEmpty;
}

class UpcomingMonthBucket {
  final int year;
  final int month;
  final List<Task> tasks;
  final List<Project> projects;
  final List<VirtualRepeatingOccurrence> projectedRepeats;

  const UpcomingMonthBucket({
    required this.year,
    required this.month,
    required this.tasks,
    required this.projects,
    required this.projectedRepeats,
  });

  String get key => '$year-${month.toString().padLeft(2, '0')}';
  String get labelJa => '$year年$month月';
  bool get isEmpty =>
      tasks.isEmpty && projects.isEmpty && projectedRepeats.isEmpty;
}

class UpcomingSchedule {
  final List<UpcomingDayBucket> days;
  final List<UpcomingMonthBucket> months;

  const UpcomingSchedule({required this.days, required this.months});
}

enum SearchHitKind { task, project, area, heading, tag }

class SearchHit {
  final SearchHitKind kind;
  final String id;
  final String title;
  final String subtitle;
  final String? parentProjectId;

  const SearchHit({
    required this.kind,
    required this.id,
    required this.title,
    this.subtitle = '',
    this.parentProjectId,
  });
}
