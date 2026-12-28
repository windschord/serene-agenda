import 'area.dart';
import 'heading.dart';
import 'local_date.dart';
import 'recurrence_rule.dart';
import 'tag.dart';
import 'task.dart';

class ProjectProgress {
  final int completed;
  final int total;

  const ProjectProgress({required this.completed, required this.total});

  double get ratio => total <= 0 ? 0.0 : (completed / total).clamp(0.0, 1.0);
}

/// Goal-oriented container holding tasks and optional section headings (Things 3 Project).
class Project {
  final String id;
  final String? areaId;
  final String title;
  final String notes;
  final TaskStatus status;
  final ScheduleBucket scheduleBucket;
  final LocalDate? startDate;
  final LocalDate? deadline;
  final DateTime? completedAt;
  final DateTime? trashedAt;
  final int sortOrder;
  final bool isRepeatingTemplate;
  final String? repeatingTemplateId;
  final RecurrenceRule? recurrenceRule;
  final bool recurrencePaused;
  final LocalDate? nextOccurrenceDate;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? deletedAt;
  final int syncVersion;

  // Hydrated fields
  final ProjectProgress progress;
  final List<Tag> tags;

  const Project({
    required this.id,
    this.areaId,
    required this.title,
    this.notes = '',
    this.status = TaskStatus.open,
    this.scheduleBucket = ScheduleBucket.anytime,
    this.startDate,
    this.deadline,
    this.completedAt,
    this.trashedAt,
    this.sortOrder = 0,
    this.isRepeatingTemplate = false,
    this.repeatingTemplateId,
    this.recurrenceRule,
    this.recurrencePaused = false,
    this.nextOccurrenceDate,
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
    this.syncVersion = 1,
    this.progress = const ProjectProgress(completed: 0, total: 0),
    this.tags = const [],
  });

  bool get isCompleted => status == TaskStatus.completed;
  bool get isCanceled => status == TaskStatus.canceled;
  bool get isOpen => status == TaskStatus.open;

  bool isHibernating(LocalDate today) {
    if (scheduleBucket == ScheduleBucket.someday) return true;
    if (startDate != null && startDate!.isAfter(today)) return true;
    return false;
  }

  Project copyWith({
    String? areaId,
    bool clearAreaId = false,
    String? title,
    String? notes,
    TaskStatus? status,
    ScheduleBucket? scheduleBucket,
    LocalDate? startDate,
    bool clearStartDate = false,
    LocalDate? deadline,
    bool clearDeadline = false,
    DateTime? completedAt,
    bool clearCompletedAt = false,
    DateTime? trashedAt,
    bool clearTrashedAt = false,
    int? sortOrder,
    bool? isRepeatingTemplate,
    String? repeatingTemplateId,
    bool clearRepeatingTemplateId = false,
    RecurrenceRule? recurrenceRule,
    bool clearRecurrenceRule = false,
    bool? recurrencePaused,
    LocalDate? nextOccurrenceDate,
    bool clearNextOccurrenceDate = false,
    DateTime? updatedAt,
    DateTime? deletedAt,
    bool clearDeletedAt = false,
    int? syncVersion,
    ProjectProgress? progress,
    List<Tag>? tags,
  }) {
    return Project(
      id: id,
      areaId: clearAreaId ? null : (areaId ?? this.areaId),
      title: title ?? this.title,
      notes: notes ?? this.notes,
      status: status ?? this.status,
      scheduleBucket: scheduleBucket ?? this.scheduleBucket,
      startDate: clearStartDate ? null : (startDate ?? this.startDate),
      deadline: clearDeadline ? null : (deadline ?? this.deadline),
      completedAt: clearCompletedAt ? null : (completedAt ?? this.completedAt),
      trashedAt: clearTrashedAt ? null : (trashedAt ?? this.trashedAt),
      sortOrder: sortOrder ?? this.sortOrder,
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
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      deletedAt: clearDeletedAt ? null : (deletedAt ?? this.deletedAt),
      syncVersion: syncVersion ?? this.syncVersion,
      progress: progress ?? this.progress,
      tags: tags ?? this.tags,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'areaId': areaId,
        'title': title,
        'notes': notes,
        'status': status.name,
        'scheduleBucket': scheduleBucket.name,
        'startDate': startDate?.toIsoString(),
        'deadline': deadline?.toIsoString(),
        'completedAt': completedAt?.toUtc().toIso8601String(),
        'trashedAt': trashedAt?.toUtc().toIso8601String(),
        'sortOrder': sortOrder,
        'isRepeatingTemplate': isRepeatingTemplate,
        'repeatingTemplateId': repeatingTemplateId,
        'recurrenceRule': recurrenceRule?.toJson(),
        'recurrencePaused': recurrencePaused,
        'nextOccurrenceDate': nextOccurrenceDate?.toIsoString(),
        'createdAt': createdAt.toUtc().toIso8601String(),
        'updatedAt': updatedAt.toUtc().toIso8601String(),
        'deletedAt': deletedAt?.toUtc().toIso8601String(),
        'syncVersion': syncVersion,
        'progress': {
          'completed': progress.completed,
          'total': progress.total,
        },
        'tags': tags.map((t) => t.toJson()).toList(),
      };

  factory Project.fromJson(Map<String, dynamic> json) => Project(
        id: json['id'] as String,
        areaId: json['areaId'] as String?,
        title: json['title'] as String,
        notes: json['notes'] as String? ?? '',
        status: TaskStatus.fromString(json['status'] as String? ?? 'open'),
        scheduleBucket: ScheduleBucket.fromString(
          json['scheduleBucket'] as String? ?? 'anytime',
        ),
        startDate: LocalDate.tryParse(json['startDate'] as String?),
        deadline: LocalDate.tryParse(json['deadline'] as String?),
        completedAt: json['completedAt'] != null
            ? DateTime.parse(json['completedAt'] as String)
            : null,
        trashedAt: json['trashedAt'] != null
            ? DateTime.parse(json['trashedAt'] as String)
            : null,
        sortOrder: (json['sortOrder'] as num?)?.toInt() ?? 0,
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
        createdAt: DateTime.parse(json['createdAt'] as String),
        updatedAt: DateTime.parse(json['updatedAt'] as String),
        deletedAt: json['deletedAt'] != null
            ? DateTime.parse(json['deletedAt'] as String)
            : null,
        syncVersion: (json['syncVersion'] as num?)?.toInt() ?? 1,
      );
}

class ProjectHeadingGroup {
  final Heading heading;
  final List<Task> tasks;

  const ProjectHeadingGroup({required this.heading, required this.tasks});
}

class ProjectDetail {
  final Project project;
  final List<Task> unheadedTasks;
  final List<ProjectHeadingGroup> headingGroups;
  final List<Task> laterTasks;
  final List<Task> completedTasks;
  final ProjectProgress progress;

  const ProjectDetail({
    required this.project,
    required this.unheadedTasks,
    required this.headingGroups,
    required this.laterTasks,
    required this.completedTasks,
    required this.progress,
  });
}

class AreaDetail {
  final Area area;
  final List<Project> projects;
  final List<Task> tasks;
  final List<Task> laterTasks;

  const AreaDetail({
    required this.area,
    required this.projects,
    required this.tasks,
    required this.laterTasks,
  });
}
