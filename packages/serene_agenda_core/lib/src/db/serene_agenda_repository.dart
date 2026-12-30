import 'dart:convert';

import 'package:uuid/uuid.dart';

import '../models/area.dart';
import '../models/calendar_models.dart';
import '../models/checklist_item.dart';
import '../models/heading.dart';
import '../models/local_date.dart';
import '../models/project.dart';
import '../models/recurrence_rule.dart';
import '../models/reminder_schedule.dart';
import '../models/tag.dart';
import '../models/task.dart';
import 'serene_agenda_database.dart';

// REQ-0024: 秘密情報のOSセキュアストレージ分離
// REQ-0025: プリペアドステートメントと単一引用符リテラル統一
/// Complete local-first GTD repository on SQLite/SQLCipher.
class SereneAgendaRepository {
  final SereneAgendaDatabase db;
  final Uuid _uuid = const Uuid();

  static final RegExp _camelBoundary = RegExp(r'([a-z0-9])([A-Z])');
  static final RegExp _forbiddenSecretKeyPattern = RegExp(
    r'(^|[._-])('
    r'secret|password|passwd|passphrase|caldav_pw|'
    r'api_key|apikey|encryption_key|cipher_key|db_key|private_key|'
    r'access_token|refresh_token|bearer_token|auth_token|oauth_token|id_token|mcp_token'
    r')($|[._-])'
    r'|(^|[._-])token$',
  );

  static String _normalizeSettingKey(String key) => key
      .trim()
      .replaceAllMapped(_camelBoundary, (m) => '${m[1]}_${m[2]}')
      .toLowerCase();

  /// Returns true if [key] names a secret credential/key that must be stored
  /// in OS secure storage (`SecureSecretStore`) rather than `app_settings` (REQ-0024).
  static bool isForbiddenSecretSettingKey(String key) {
    final normalized = _normalizeSettingKey(key);
    if (normalized.isEmpty) return false;
    return _forbiddenSecretKeyPattern.hasMatch(normalized);
  }

  SereneAgendaRepository(this.db);

  String newId() => _uuid.v4();
  String _nowIso([DateTime? now]) => (now ?? DateTime.now()).toUtc().toIso8601String();

  // ---------------------------------------------------------------------------
  // Settings
  // ---------------------------------------------------------------------------

  String? getSetting(String key) {
    final rows = db.raw.select(
      'SELECT value FROM app_settings WHERE key = ?;',
      [key],
    );
    if (rows.isEmpty) return null;
    return rows.first['value'] as String;
  }

  void setSetting(String key, String value) {
    if (isForbiddenSecretSettingKey(key)) {
      throw ArgumentError.value(
        key,
        'key',
        'Secret values must be stored in OS secure storage (SecureSecretStore), not app_settings (REQ-0024).',
      );
    }
    db.raw.execute(
      'INSERT OR REPLACE INTO app_settings (key, value) VALUES (?, ?);',
      [key, value],
    );
  }

  void deleteSetting(String key) {
    db.raw.execute('DELETE FROM app_settings WHERE key = ?;', [key]);
  }

  Map<String, String> getAllSettings() {
    final rows = db.raw.select('SELECT key, value FROM app_settings;');
    return {
      for (final row in rows) row['key'] as String: row['value'] as String,
    };
  }

  // ---------------------------------------------------------------------------
  // Areas
  // ---------------------------------------------------------------------------

  List<Area> listAreas() {
    final rows = db.raw.select(
      'SELECT * FROM areas WHERE deleted_at IS NULL ORDER BY sort_order ASC, created_at ASC;',
    );
    return rows.map(_mapArea).toList();
  }

  Area? getArea(String id) {
    final rows = db.raw.select(
      'SELECT * FROM areas WHERE id = ? AND deleted_at IS NULL;',
      [id],
    );
    if (rows.isEmpty) return null;
    return _mapArea(rows.first);
  }

  Area createArea({
    required String title,
    String? id,
    int? sortOrder,
    List<String> tagIds = const [],
  }) {
    final areaId = id ?? newId();
    final now = _nowIso();
    final order = sortOrder ?? _nextSortOrder('areas');
    db.raw.execute(
      'INSERT INTO areas (id, title, sort_order, created_at, updated_at, sync_version) VALUES (?, ?, ?, ?, ?, 1);',
      [areaId, title.trim(), order, now, now],
    );
    if (tagIds.isNotEmpty) {
      setAreaTags(areaId, tagIds);
    }
    return getArea(areaId)!;
  }

  Area updateArea(String id, {String? title, int? sortOrder}) {
    final existing = getArea(id);
    if (existing == null) throw StateError('Area not found: $id');
    db.raw.execute(
      'UPDATE areas SET title = ?, sort_order = ?, updated_at = ?, sync_version = sync_version + 1 WHERE id = ?;',
      [title?.trim() ?? existing.title, sortOrder ?? existing.sortOrder, _nowIso(), id],
    );
    return getArea(id)!;
  }

  void deleteArea(String id) {
    final now = _nowIso();
    db.transaction(() {
      db.raw.execute(
        'UPDATE areas SET deleted_at = ?, updated_at = ?, sync_version = sync_version + 1 WHERE id = ?;',
        [now, now, id],
      );
      db.raw.execute(
        'UPDATE projects SET area_id = NULL, updated_at = ? WHERE area_id = ?;',
        [now, id],
      );
      db.raw.execute(
        'UPDATE tasks SET area_id = NULL, updated_at = ? WHERE area_id = ?;',
        [now, id],
      );
      _recordTombstone('area', id, now);
    });
  }

  void setAreaTags(String areaId, List<String> tagIds) {
    db.transaction(() {
      db.raw.execute('DELETE FROM area_tags WHERE area_id = ?;', [areaId]);
      for (final tagId in tagIds.toSet()) {
        db.raw.execute(
          'INSERT OR IGNORE INTO area_tags (area_id, tag_id) VALUES (?, ?);',
          [areaId, tagId],
        );
      }
    });
  }

  AreaDetail? getAreaDetail(String areaId, {LocalDate? today}) {
    final area = getArea(areaId);
    if (area == null) return null;
    final currentDay = today ?? LocalDate.today();
    final projects = listProjects(areaId: areaId);
    final taskRows = db.raw.select(
      '''
      SELECT * FROM tasks
      WHERE area_id = ? AND project_id IS NULL
        AND deleted_at IS NULL AND trashed_at IS NULL
        AND is_repeating_template = 0
        AND status = 'open'
      ORDER BY sort_order ASC, created_at ASC;
      ''',
      [areaId],
    );
    final tasks = <Task>[];
    final later = <Task>[];
    for (final t in taskRows.map(_mapTask)) {
      final isFuture = t.startDate != null && t.startDate!.isAfter(currentDay);
      if (t.scheduleBucket == ScheduleBucket.someday || isFuture) {
        later.add(t);
      } else {
        tasks.add(t);
      }
    }
    return AreaDetail(area: area, projects: projects, tasks: tasks, laterTasks: later);
  }

  // ---------------------------------------------------------------------------
  // Projects
  // ---------------------------------------------------------------------------

  List<Project> listProjects({
    String? areaId,
    bool includeCompleted = false,
    bool includeTemplates = false,
    bool includeTrashed = false,
    bool includeHibernating = true,
    LocalDate? today,
  }) {
    final where = <String>['deleted_at IS NULL'];
    final args = <Object?>[];
    if (areaId != null) {
      where.add('area_id = ?');
      args.add(areaId);
    }
    if (!includeCompleted) {
      where.add("status = 'open'");
    }
    if (!includeTemplates) {
      where.add('is_repeating_template = 0');
    }
    if (!includeTrashed) {
      where.add('trashed_at IS NULL');
    }
    final rows = db.raw.select(
      'SELECT * FROM projects WHERE ${where.join(' AND ')} ORDER BY sort_order ASC, created_at ASC;',
      args,
    );
    final currentDay = today ?? LocalDate.today();
    final list = rows.map(_mapProject).toList();
    if (!includeHibernating) {
      return list.where((p) => !p.isHibernating(currentDay)).toList();
    }
    return list;
  }

  Project? getProject(String id) {
    final rows = db.raw.select(
      'SELECT * FROM projects WHERE id = ? AND deleted_at IS NULL;',
      [id],
    );
    if (rows.isEmpty) return null;
    return _mapProject(rows.first);
  }

  Project createProject({
    required String title,
    String? id,
    String? areaId,
    String notes = '',
    ScheduleBucket scheduleBucket = ScheduleBucket.anytime,
    LocalDate? startDate,
    LocalDate? deadline,
    int? sortOrder,
    bool isRepeatingTemplate = false,
    String? repeatingTemplateId,
    RecurrenceRule? recurrenceRule,
    bool recurrencePaused = false,
    LocalDate? nextOccurrenceDate,
    List<String> tagIds = const [],
  }) {
    final projectId = id ?? newId();
    final now = _nowIso();
    final order = sortOrder ?? _nextSortOrder('projects');
    db.raw.execute(
      '''
      INSERT INTO projects (
        id, area_id, title, notes, status, schedule_bucket, start_date, deadline,
        sort_order, is_repeating_template, repeating_template_id,
        recurrence_rule_json, recurrence_paused, next_occurrence_date,
        created_at, updated_at, sync_version
      ) VALUES (?, ?, ?, ?, 'open', ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 1);
      ''',
      [
        projectId,
        areaId,
        title.trim(),
        notes,
        scheduleBucket.name,
        startDate?.toIsoString(),
        deadline?.toIsoString(),
        order,
        isRepeatingTemplate ? 1 : 0,
        repeatingTemplateId,
        recurrenceRule?.toJsonString(),
        recurrencePaused ? 1 : 0,
        nextOccurrenceDate?.toIsoString(),
        now,
        now,
      ],
    );
    if (tagIds.isNotEmpty) {
      setProjectTags(projectId, tagIds);
    }
    return getProject(projectId)!;
  }

  Project updateProject(
    String id, {
    String? title,
    String? notes,
    String? areaId,
    bool clearAreaId = false,
    TaskStatus? status,
    ScheduleBucket? scheduleBucket,
    LocalDate? startDate,
    bool clearStartDate = false,
    LocalDate? deadline,
    bool clearDeadline = false,
    int? sortOrder,
    bool? isRepeatingTemplate,
    RecurrenceRule? recurrenceRule,
    bool clearRecurrenceRule = false,
    bool? recurrencePaused,
    LocalDate? nextOccurrenceDate,
    bool clearNextOccurrenceDate = false,
    DateTime? completedAt,
    bool clearCompletedAt = false,
    DateTime? trashedAt,
    bool clearTrashedAt = false,
  }) {
    final existing = getProject(id);
    if (existing == null) throw StateError('Project not found: $id');

    final nextArea = clearAreaId ? null : (areaId ?? existing.areaId);
    final nextStart = clearStartDate ? null : (startDate ?? existing.startDate);
    final nextDeadline = clearDeadline ? null : (deadline ?? existing.deadline);
    final nextRule = clearRecurrenceRule ? null : (recurrenceRule ?? existing.recurrenceRule);
    final nextOcc = clearNextOccurrenceDate ? null : (nextOccurrenceDate ?? existing.nextOccurrenceDate);
    final nextStatus = status ?? existing.status;
    DateTime? nextCompleted = clearCompletedAt ? null : (completedAt ?? existing.completedAt);
    if (nextStatus != TaskStatus.open && nextCompleted == null && !clearCompletedAt) {
      nextCompleted = DateTime.now().toUtc();
    } else if (nextStatus == TaskStatus.open && status == TaskStatus.open) {
      nextCompleted = null;
    }
    final nextTrashed = clearTrashedAt ? null : (trashedAt ?? existing.trashedAt);

    db.raw.execute(
      '''
      UPDATE projects SET
        area_id = ?, title = ?, notes = ?, status = ?, schedule_bucket = ?,
        start_date = ?, deadline = ?, completed_at = ?, trashed_at = ?,
        sort_order = ?, is_repeating_template = ?, recurrence_rule_json = ?,
        recurrence_paused = ?, next_occurrence_date = ?,
        updated_at = ?, sync_version = sync_version + 1
      WHERE id = ?;
      ''',
      [
        nextArea,
        title?.trim() ?? existing.title,
        notes ?? existing.notes,
        nextStatus.name,
        (scheduleBucket ?? existing.scheduleBucket).name,
        nextStart?.toIsoString(),
        nextDeadline?.toIsoString(),
        nextCompleted?.toUtc().toIso8601String(),
        nextTrashed?.toUtc().toIso8601String(),
        sortOrder ?? existing.sortOrder,
        (isRepeatingTemplate ?? existing.isRepeatingTemplate) ? 1 : 0,
        nextRule?.toJsonString(),
        (recurrencePaused ?? existing.recurrencePaused) ? 1 : 0,
        nextOcc?.toIsoString(),
        _nowIso(),
        id,
      ],
    );
    return getProject(id)!;
  }

  void setProjectTags(String projectId, List<String> tagIds) {
    db.transaction(() {
      db.raw.execute('DELETE FROM project_tags WHERE project_id = ?;', [projectId]);
      for (final tagId in tagIds.toSet()) {
        db.raw.execute(
          'INSERT OR IGNORE INTO project_tags (project_id, tag_id) VALUES (?, ?);',
          [projectId, tagId],
        );
      }
    });
  }

  void deleteProjectPermanently(String id) {
    final now = _nowIso();
    db.transaction(() {
      db.raw.execute(
        'UPDATE projects SET deleted_at = ?, updated_at = ?, sync_version = sync_version + 1 WHERE id = ?;',
        [now, now, id],
      );
      _recordTombstone('project', id, now);
    });
  }

  // REQ-0002: プロジェクト進捗の円形プログレス表示
  ProjectProgress computeProjectProgress(String projectId) {
    final rows = db.raw.select(
      '''
      SELECT status, COUNT(*) as cnt FROM tasks
      WHERE project_id = ? AND deleted_at IS NULL AND trashed_at IS NULL
        AND is_repeating_template = 0
      GROUP BY status;
      ''',
      [projectId],
    );
    var completed = 0;
    var total = 0;
    for (final row in rows) {
      final status = row['status'] as String;
      final cnt = (row['cnt'] as num).toInt();
      if (status != 'canceled') {
        total += cnt;
      }
      if (status == 'completed') {
        completed += cnt;
      }
    }
    return ProjectProgress(completed: completed, total: total);
  }

  ProjectDetail? getProjectDetail(String projectId, {LocalDate? today}) {
    final project = getProject(projectId);
    if (project == null) return null;
    final currentDay = today ?? LocalDate.today();

    final headings = listHeadings(projectId);
    final allTasks = db.raw
        .select(
          '''
          SELECT * FROM tasks
          WHERE project_id = ? AND deleted_at IS NULL AND trashed_at IS NULL
            AND (is_repeating_template = 0 OR ? = 1)
          ORDER BY sort_order ASC, created_at ASC;
          ''',
          [projectId, project.isRepeatingTemplate ? 1 : 0],
        )
        .map(_mapTask)
        .toList();

    final unheaded = <Task>[];
    final byHeading = <String, List<Task>>{for (final h in headings) h.id: []};
    final later = <Task>[];
    final completed = <Task>[];

    for (final t in allTasks) {
      if (!t.isOpen) {
        completed.add(t);
        continue;
      }
      final isFuture = t.startDate != null && t.startDate!.isAfter(currentDay);
      if (!project.isRepeatingTemplate &&
          (t.scheduleBucket == ScheduleBucket.someday || isFuture)) {
        later.add(t);
        continue;
      }
      if (t.headingId != null && byHeading.containsKey(t.headingId)) {
        byHeading[t.headingId]!.add(t);
      } else {
        unheaded.add(t);
      }
    }

    final headingGroups = headings
        .where((h) => !h.archived)
        .map((h) => ProjectHeadingGroup(heading: h, tasks: byHeading[h.id] ?? const []))
        .toList();

    return ProjectDetail(
      project: project,
      unheadedTasks: unheaded,
      headingGroups: headingGroups,
      laterTasks: later,
      completedTasks: completed,
      progress: computeProjectProgress(projectId),
    );
  }

  // ---------------------------------------------------------------------------
  // Headings
  // ---------------------------------------------------------------------------

  List<Heading> listHeadings(String projectId) {
    final rows = db.raw.select(
      '''
      SELECT * FROM headings
      WHERE project_id = ? AND deleted_at IS NULL
      ORDER BY sort_order ASC, created_at ASC;
      ''',
      [projectId],
    );
    return rows.map(_mapHeading).toList();
  }

  Heading createHeading({
    required String projectId,
    required String title,
    String? id,
    int? sortOrder,
  }) {
    final headingId = id ?? newId();
    final now = _nowIso();
    final order = sortOrder ?? _nextHeadingSortOrder(projectId);
    db.raw.execute(
      '''
      INSERT INTO headings (id, project_id, title, collapsed, archived, sort_order, created_at, updated_at)
      VALUES (?, ?, ?, 0, 0, ?, ?, ?);
      ''',
      [headingId, projectId, title.trim(), order, now, now],
    );
    final row = db.raw.select('SELECT * FROM headings WHERE id = ?;', [headingId]).first;
    return _mapHeading(row);
  }

  Heading updateHeading(
    String id, {
    String? title,
    bool? collapsed,
    bool? archived,
    int? sortOrder,
  }) {
    final rows = db.raw.select('SELECT * FROM headings WHERE id = ? AND deleted_at IS NULL;', [id]);
    if (rows.isEmpty) throw StateError('Heading not found: $id');
    final existing = _mapHeading(rows.first);
    db.raw.execute(
      'UPDATE headings SET title = ?, collapsed = ?, archived = ?, sort_order = ?, updated_at = ?, sync_version = sync_version + 1 WHERE id = ?;',
      [
        title?.trim() ?? existing.title,
        (collapsed ?? existing.collapsed) ? 1 : 0,
        (archived ?? existing.archived) ? 1 : 0,
        sortOrder ?? existing.sortOrder,
        _nowIso(),
        id,
      ],
    );
    return _mapHeading(db.raw.select('SELECT * FROM headings WHERE id = ?;', [id]).first);
  }

  void deleteHeading(String id) {
    final now = _nowIso();
    db.transaction(() {
      db.raw.execute('UPDATE tasks SET heading_id = NULL, updated_at = ? WHERE heading_id = ?;', [now, id]);
      db.raw.execute('UPDATE headings SET deleted_at = ?, updated_at = ?, sync_version = sync_version + 1 WHERE id = ?;', [now, now, id]);
    });
  }

  // ---------------------------------------------------------------------------
  // Tags
  // ---------------------------------------------------------------------------

  List<Tag> listTags() {
    final rows = db.raw.select(
      'SELECT * FROM tags WHERE deleted_at IS NULL ORDER BY sort_order ASC, name ASC;',
    );
    return rows.map(_mapTag).toList();
  }

  Tag? getTag(String id) {
    final rows = db.raw.select(
      'SELECT * FROM tags WHERE id = ? AND deleted_at IS NULL;',
      [id],
    );
    if (rows.isEmpty) return null;
    return _mapTag(rows.first);
  }

  Tag? findTagByName(String name) {
    final rows = db.raw.select(
      'SELECT * FROM tags WHERE lower(name) = lower(?) AND deleted_at IS NULL LIMIT 1;',
      [name.trim()],
    );
    if (rows.isEmpty) return null;
    return _mapTag(rows.first);
  }

  Tag getOrCreateTag(String name, {String? parentId}) {
    final existing = findTagByName(name);
    if (existing != null) return existing;
    return createTag(name: name, parentId: parentId);
  }

  Tag createTag({
    required String name,
    String? id,
    String? parentId,
    String? shortcut,
    int? sortOrder,
  }) {
    final tagId = id ?? newId();
    final now = _nowIso();
    final order = sortOrder ?? _nextSortOrder('tags');
    db.raw.execute(
      '''
      INSERT INTO tags (id, name, parent_id, shortcut, sort_order, created_at, updated_at)
      VALUES (?, ?, ?, ?, ?, ?, ?);
      ''',
      [tagId, name.trim(), parentId, shortcut, order, now, now],
    );
    return getTag(tagId)!;
  }

  void deleteTag(String id) {
    final now = _nowIso();
    db.transaction(() {
      db.raw.execute('UPDATE tags SET parent_id = NULL, updated_at = ?, sync_version = sync_version + 1 WHERE parent_id = ?;', [now, id]);
      db.raw.execute('UPDATE tags SET deleted_at = ?, updated_at = ?, sync_version = sync_version + 1 WHERE id = ?;', [now, now, id]);
      db.raw.execute('DELETE FROM task_tags WHERE tag_id = ?;', [id]);
      db.raw.execute('DELETE FROM project_tags WHERE tag_id = ?;', [id]);
      db.raw.execute('DELETE FROM area_tags WHERE tag_id = ?;', [id]);
    });
  }

  /// Returns [tagId] and all descendant tag IDs for hierarchical tag filtering.
  Set<String> expandTagWithDescendants(String tagId) {
    final all = listTags();
    final result = <String>{tagId};
    var changed = true;
    while (changed) {
      changed = false;
      for (final tag in all) {
        if (tag.parentId != null && result.contains(tag.parentId) && result.add(tag.id)) {
          changed = true;
        }
      }
    }
    return result;
  }

  // REQ-0001: GTD階層構造と階層タグ継承
  List<Tag> getEffectiveTagsForTask(String taskId) {
    final task = getTask(taskId);
    if (task == null) return const [];
    return task.effectiveTags;
  }

  List<Task> filterTasksByTag(List<Task> tasks, String? tagId) {
    if (tagId == null || tagId.isEmpty) return tasks;
    final matchIds = expandTagWithDescendants(tagId);
    return tasks.where((t) => t.effectiveTags.any((tag) => matchIds.contains(tag.id))).toList();
  }

  // ---------------------------------------------------------------------------
  // Tasks & Checklists
  // ---------------------------------------------------------------------------

  Task? getTask(String id) {
    final rows = db.raw.select(
      'SELECT * FROM tasks WHERE id = ? AND deleted_at IS NULL;',
      [id],
    );
    if (rows.isEmpty) return null;
    return _mapTask(rows.first);
  }

  List<Task> listAllTasks({bool includeDeleted = false}) {
    final rows = includeDeleted
        ? db.raw.select('SELECT * FROM tasks ORDER BY created_at ASC;')
        : db.raw.select('SELECT * FROM tasks WHERE deleted_at IS NULL ORDER BY sort_order ASC, created_at ASC;');
    return rows.map(_mapTask).toList();
  }

  Task createTask({
    required String title,
    String? id,
    String notes = '',
    TaskStatus status = TaskStatus.open,
    String? areaId,
    String? projectId,
    String? headingId,
    ScheduleBucket? scheduleBucket,
    LocalDate? startDate,
    DateTime? reminderAt,
    List<ReminderScheduleEntry> additionalReminders = const [],
    List<SnoozeOption> snoozeOptions = const [],
    LocalDate? deadline,
    int? estimatedMinutes,
    int? sortOrder,
    int? todaySortOrder,
    bool isRepeatingTemplate = false,
    String? repeatingTemplateId,
    RecurrenceRule? recurrenceRule,
    bool recurrencePaused = false,
    LocalDate? nextOccurrenceDate,
    String? aiMetadataJson,
    List<String> tagIds = const [],
    List<String> checklistTitles = const [],
  }) {
    final taskId = id ?? newId();
    final now = _nowIso();
    final resolvedBucket = scheduleBucket ??
        (projectId != null || areaId != null
            ? ScheduleBucket.anytime
            : (startDate != null ? ScheduleBucket.scheduled : ScheduleBucket.inbox));
    final order = sortOrder ?? _nextSortOrder('tasks');
    final todayOrder = todaySortOrder ?? order;

    db.transaction(() {
      db.raw.execute(
        '''
        INSERT INTO tasks (
          id, title, notes, status, area_id, project_id, heading_id,
          schedule_bucket, start_date, reminder_at, additional_reminders_json,
          snooze_options_json, deadline, estimated_minutes,
          sort_order, today_sort_order, is_repeating_template,
          repeating_template_id, recurrence_rule_json, recurrence_paused,
          next_occurrence_date, ai_metadata_json, created_at, updated_at, sync_version
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 1);
        ''',
        [
          taskId,
          title.trim(),
          notes,
          status.name,
          areaId,
          projectId,
          headingId,
          resolvedBucket.name,
          startDate?.toIsoString(),
          reminderAt?.toUtc().toIso8601String(),
          ReminderScheduleEntry.encodeList(additionalReminders),
          SnoozeOption.encodeList(snoozeOptions),
          deadline?.toIsoString(),
          estimatedMinutes,
          order,
          todayOrder,
          isRepeatingTemplate ? 1 : 0,
          repeatingTemplateId,
          recurrenceRule?.toJsonString(),
          recurrencePaused ? 1 : 0,
          nextOccurrenceDate?.toIsoString(),
          aiMetadataJson,
          now,
          now,
        ],
      );
      for (final tagId in tagIds.toSet()) {
        db.raw.execute(
          'INSERT OR IGNORE INTO task_tags (task_id, tag_id) VALUES (?, ?);',
          [taskId, tagId],
        );
      }
      for (var i = 0; i < checklistTitles.length; i++) {
        final itemTitle = checklistTitles[i].trim();
        if (itemTitle.isEmpty) continue;
        db.raw.execute(
          '''
          INSERT INTO checklist_items (id, task_id, title, completed, canceled, sort_order, created_at, updated_at)
          VALUES (?, ?, ?, 0, 0, ?, ?, ?);
          ''',
          [newId(), taskId, itemTitle, i, now, now],
        );
      }
    });
    return getTask(taskId)!;
  }

  Task updateTask(
    String id, {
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
    bool clearAdditionalReminders = false,
    List<SnoozeOption>? snoozeOptions,
    bool clearSnoozeOptions = false,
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
  }) {
    final existing = getTask(id);
    if (existing == null) throw StateError('Task not found: $id');

    final nextStatus = status ?? existing.status;
    DateTime? nextCompleted = clearCompletedAt ? null : (completedAt ?? existing.completedAt);
    if (nextStatus != TaskStatus.open && nextCompleted == null && !clearCompletedAt) {
      nextCompleted = DateTime.now().toUtc();
    } else if (nextStatus == TaskStatus.open && status == TaskStatus.open) {
      nextCompleted = null;
    }

    db.raw.execute(
      '''
      UPDATE tasks SET
        title = ?, notes = ?, status = ?, area_id = ?, project_id = ?, heading_id = ?,
        schedule_bucket = ?, start_date = ?, reminder_at = ?, reminder_snoozed_until = ?,
        additional_reminders_json = ?, snooze_options_json = ?,
        deadline = ?, estimated_minutes = ?, completed_at = ?, trashed_at = ?, logged_at = ?,
        sort_order = ?, today_sort_order = ?, is_repeating_template = ?,
        repeating_template_id = ?, recurrence_rule_json = ?, recurrence_paused = ?,
        next_occurrence_date = ?, recurrence_exception_date = ?, ai_metadata_json = ?,
        updated_at = ?, sync_version = sync_version + 1
      WHERE id = ?;
      ''',
      [
        title?.trim() ?? existing.title,
        notes ?? existing.notes,
        nextStatus.name,
        clearAreaId ? null : (areaId ?? existing.areaId),
        clearProjectId ? null : (projectId ?? existing.projectId),
        clearHeadingId ? null : (headingId ?? existing.headingId),
        (scheduleBucket ?? existing.scheduleBucket).name,
        (clearStartDate ? null : (startDate ?? existing.startDate))?.toIsoString(),
        (clearReminderAt ? null : (reminderAt ?? existing.reminderAt))?.toUtc().toIso8601String(),
        (clearReminderSnoozedUntil
                ? null
                : (reminderSnoozedUntil ?? existing.reminderSnoozedUntil))
            ?.toUtc()
            .toIso8601String(),
        ReminderScheduleEntry.encodeList(
          clearAdditionalReminders ? const [] : (additionalReminders ?? existing.additionalReminders),
        ),
        SnoozeOption.encodeList(
          clearSnoozeOptions ? const [] : (snoozeOptions ?? existing.snoozeOptions),
        ),
        (clearDeadline ? null : (deadline ?? existing.deadline))?.toIsoString(),
        clearEstimatedMinutes ? null : (estimatedMinutes ?? existing.estimatedMinutes),
        nextCompleted?.toUtc().toIso8601String(),
        (clearTrashedAt ? null : (trashedAt ?? existing.trashedAt))?.toUtc().toIso8601String(),
        (clearLoggedAt ? null : (loggedAt ?? existing.loggedAt))?.toUtc().toIso8601String(),
        sortOrder ?? existing.sortOrder,
        todaySortOrder ?? existing.todaySortOrder,
        (isRepeatingTemplate ?? existing.isRepeatingTemplate) ? 1 : 0,
        clearRepeatingTemplateId ? null : (repeatingTemplateId ?? existing.repeatingTemplateId),
        (clearRecurrenceRule ? null : (recurrenceRule ?? existing.recurrenceRule))?.toJsonString(),
        (recurrencePaused ?? existing.recurrencePaused) ? 1 : 0,
        (clearNextOccurrenceDate ? null : (nextOccurrenceDate ?? existing.nextOccurrenceDate))
            ?.toIsoString(),
        (clearRecurrenceExceptionDate
                ? null
                : (recurrenceExceptionDate ?? existing.recurrenceExceptionDate))
            ?.toIsoString(),
        clearAiMetadataJson ? null : (aiMetadataJson ?? existing.aiMetadataJson),
        _nowIso(),
        id,
      ],
    );
    return getTask(id)!;
  }

  void setTaskTags(String taskId, List<String> tagIds) {
    db.transaction(() {
      db.raw.execute('DELETE FROM task_tags WHERE task_id = ?;', [taskId]);
      for (final tagId in tagIds.toSet()) {
        db.raw.execute(
          'INSERT OR IGNORE INTO task_tags (task_id, tag_id) VALUES (?, ?);',
          [taskId, tagId],
        );
      }
      db.raw.execute(
        'UPDATE tasks SET updated_at = ?, sync_version = sync_version + 1 WHERE id = ?;',
        [_nowIso(), taskId],
      );
    });
  }

  void addChecklistItem(String taskId, String title) {
    final trimmed = title.trim();
    if (trimmed.isEmpty) return;
    final now = _nowIso();
    final rows = db.raw.select(
      'SELECT COALESCE(MAX(sort_order), -1) + 1 AS next_order FROM checklist_items WHERE task_id = ?;',
      [taskId],
    );
    final nextOrder = (rows.first['next_order'] as num).toInt();
    db.raw.execute(
      '''
      INSERT INTO checklist_items (id, task_id, title, completed, canceled, sort_order, created_at, updated_at)
      VALUES (?, ?, ?, 0, 0, ?, ?, ?);
      ''',
      [newId(), taskId, trimmed, nextOrder, now, now],
    );
  }

  void updateChecklistItem(
    String itemId, {
    String? title,
    bool? completed,
    bool? canceled,
    int? sortOrder,
  }) {
    final rows = db.raw.select('SELECT * FROM checklist_items WHERE id = ? AND deleted_at IS NULL;', [itemId]);
    if (rows.isEmpty) return;
    final existing = _mapChecklistItem(rows.first);
    db.raw.execute(
      '''
      UPDATE checklist_items SET title = ?, completed = ?, canceled = ?, sort_order = ?, updated_at = ?, sync_version = sync_version + 1
      WHERE id = ?;
      ''',
      [
        title?.trim() ?? existing.title,
        (completed ?? existing.completed) ? 1 : 0,
        (canceled ?? existing.canceled) ? 1 : 0,
        sortOrder ?? existing.sortOrder,
        _nowIso(),
        itemId,
      ],
    );
  }

  void deleteChecklistItem(String itemId) {
    final now = _nowIso();
    db.raw.execute(
      'UPDATE checklist_items SET deleted_at = ?, updated_at = ?, sync_version = sync_version + 1 WHERE id = ?;',
      [now, now, itemId],
    );
  }

  void reorderTaskIds(List<String> orderedIds, {bool todayOrder = false}) {
    final col = todayOrder ? 'today_sort_order' : 'sort_order';
    final now = _nowIso();
    db.transaction(() {
      for (var i = 0; i < orderedIds.length; i++) {
        db.raw.execute(
          'UPDATE tasks SET $col = ?, updated_at = ? WHERE id = ?;',
          [i, now, orderedIds[i]],
        );
      }
    });
  }

  // REQ-0007: ゴミ箱・復元・完全削除とLogbook
  void trashTask(String taskId) {
    updateTask(taskId, trashedAt: DateTime.now().toUtc());
  }

  void restoreTask(String taskId) {
    updateTask(taskId, clearTrashedAt: true);
  }

  void emptyTrash() {
    final now = _nowIso();
    final rows = db.raw.select('SELECT id FROM tasks WHERE trashed_at IS NOT NULL AND deleted_at IS NULL;');
    db.transaction(() {
      for (final row in rows) {
        final id = row['id'] as String;
        db.raw.execute(
          'UPDATE tasks SET deleted_at = ?, updated_at = ?, sync_version = sync_version + 1 WHERE id = ?;',
          [now, now, id],
        );
        _recordTombstone('task', id, now);
      }
    });
  }

  int logCompletedTasks() {
    final now = _nowIso();
    final rows = db.raw.select(
      "SELECT id FROM tasks WHERE status != 'open' AND logged_at IS NULL AND trashed_at IS NULL AND deleted_at IS NULL AND is_repeating_template = 0;",
    );
    db.transaction(() {
      db.raw.execute(
        "UPDATE tasks SET logged_at = ?, updated_at = ? WHERE status != 'open' AND logged_at IS NULL AND trashed_at IS NULL AND deleted_at IS NULL AND is_repeating_template = 0;",
        [now, now],
      );
    });
    return rows.length;
  }

  // ---------------------------------------------------------------------------
  // Smart Lists (GTD View Semantics)
  // ---------------------------------------------------------------------------

  // REQ-0003: 組み込みスマートリストとToday表示切替
  List<Task> getInbox() {
    final rows = db.raw.select(
      '''
      SELECT * FROM tasks
      WHERE schedule_bucket = 'inbox'
        AND project_id IS NULL AND area_id IS NULL
        AND status = 'open' AND trashed_at IS NULL AND deleted_at IS NULL
        AND is_repeating_template = 0
      ORDER BY sort_order ASC, created_at ASC;
      ''',
    );
    return rows.map(_mapTask).toList();
  }

  /// Today includes:
  /// - bucket `today` / `thisEvening`
  /// - bucket `scheduled` with `start_date <= today`
  /// - ANY non-someday open task whose `deadline <= today`
  TodayBuckets getToday(LocalDate today) {
    final todayIso = today.toIsoString();
    final rows = db.raw.select(
      '''
      SELECT * FROM tasks
      WHERE status = 'open'
        AND trashed_at IS NULL
        AND deleted_at IS NULL
        AND is_repeating_template = 0
        AND (
          schedule_bucket IN ('today', 'thisEvening')
          OR (schedule_bucket = 'scheduled' AND start_date IS NOT NULL AND start_date <= ?)
          OR (start_date IS NOT NULL AND start_date <= ? AND schedule_bucket != 'someday')
          OR (deadline IS NOT NULL AND deadline <= ? AND schedule_bucket != 'someday')
        )
      ORDER BY today_sort_order ASC, sort_order ASC, created_at ASC;
      ''',
      [todayIso, todayIso, todayIso],
    );
    final daytime = <Task>[];
    final evening = <Task>[];
    for (final task in rows.map(_mapTask)) {
      if (task.scheduleBucket == ScheduleBucket.thisEvening) {
        evening.add(task);
      } else {
        daytime.add(task);
      }
    }
    final events = getEventsForDate(today);
    return TodayBuckets(daytime: daytime, evening: evening, events: events);
  }

  List<Task> getAnytime(LocalDate today) {
    final todayIso = today.toIsoString();
    final rows = db.raw.select(
      '''
      SELECT t.* FROM tasks t
      LEFT JOIN projects p ON t.project_id = p.id
      WHERE t.status = 'open'
        AND t.trashed_at IS NULL
        AND t.deleted_at IS NULL
        AND t.is_repeating_template = 0
        AND t.schedule_bucket != 'inbox'
        AND t.schedule_bucket != 'someday'
        AND (t.start_date IS NULL OR t.start_date <= ?)
        AND (p.id IS NULL OR (p.schedule_bucket != 'someday' AND (p.start_date IS NULL OR p.start_date <= ?)))
      ORDER BY t.sort_order ASC, t.created_at ASC;
      ''',
      [todayIso, todayIso],
    );
    return rows.map(_mapTask).toList();
  }

  List<Task> getSomeday() {
    final rows = db.raw.select(
      '''
      SELECT t.* FROM tasks t
      LEFT JOIN projects p ON t.project_id = p.id
      WHERE t.status = 'open'
        AND t.trashed_at IS NULL
        AND t.deleted_at IS NULL
        AND t.is_repeating_template = 0
        AND (t.schedule_bucket = 'someday' OR p.schedule_bucket = 'someday')
      ORDER BY t.sort_order ASC, t.created_at ASC;
      ''',
    );
    return rows.map(_mapTask).toList();
  }

  List<Task> getLogbook() {
    final rows = db.raw.select(
      '''
      SELECT * FROM tasks
      WHERE status != 'open'
        AND trashed_at IS NULL
        AND deleted_at IS NULL
        AND is_repeating_template = 0
      ORDER BY COALESCE(completed_at, updated_at) DESC;
      ''',
    );
    return rows.map(_mapTask).toList();
  }

  List<Task> getTrash() {
    final rows = db.raw.select(
      '''
      SELECT * FROM tasks
      WHERE trashed_at IS NOT NULL AND deleted_at IS NULL
      ORDER BY trashed_at DESC;
      ''',
    );
    return rows.map(_mapTask).toList();
  }

  List<Task> getRepeatingTaskTemplates() {
    final rows = db.raw.select(
      '''
      SELECT * FROM tasks
      WHERE is_repeating_template = 1
        AND trashed_at IS NULL AND deleted_at IS NULL
      ORDER BY next_occurrence_date ASC, created_at ASC;
      ''',
    );
    return rows.map(_mapTask).toList();
  }

  List<Project> getRepeatingProjectTemplates() {
    final rows = db.raw.select(
      '''
      SELECT * FROM projects
      WHERE is_repeating_template = 1
        AND trashed_at IS NULL AND deleted_at IS NULL
      ORDER BY next_occurrence_date ASC, created_at ASC;
      ''',
    );
    return rows.map(_mapProject).toList();
  }

  UpcomingSchedule getUpcoming(
    LocalDate today, {
    int days = 7,
    int months = 6,
    List<VirtualRepeatingOccurrence> projectedRepeats = const [],
  }) {
    final endDay = today.addDays(days);
    final openTasks = db.raw
        .select(
          '''
          SELECT * FROM tasks
          WHERE status = 'open' AND trashed_at IS NULL AND deleted_at IS NULL
            AND is_repeating_template = 0 AND schedule_bucket != 'someday'
          ORDER BY start_date ASC, sort_order ASC;
          ''',
        )
        .map(_mapTask)
        .toList();

    final openProjects = listProjects(includeHibernating: true);
    final rangeEvents = getEventsInRange(today.addDays(1), endDay);

    final dayBuckets = <UpcomingDayBucket>[];
    for (var i = 1; i <= days; i++) {
      final date = today.addDays(i);
      dayBuckets.add(
        UpcomingDayBucket(
          date: date,
          tasks: openTasks.where((t) => t.startDate == date).toList(),
          deadlineTasks: openTasks
              .where((t) => t.deadline == date && t.startDate != date)
              .toList(),
          projects: openProjects.where((p) => p.startDate == date).toList(),
          projectedRepeats: projectedRepeats
              .where((r) => r.appearDate == date)
              .toList(),
          events: rangeEvents.where((e) => e.occursOnDate(date)).toList(),
        ),
      );
    }

    final monthBuckets = <UpcomingMonthBucket>[];
    for (var m = 0; m < months; m++) {
      final ref = LocalDate(today.year, today.month, 1).addMonths(m);
      final key = ref.toYearMonthKey();
      final mTasks = openTasks
          .where(
            (t) =>
                t.startDate != null &&
                t.startDate!.isAfter(endDay) &&
                t.startDate!.toYearMonthKey() == key,
          )
          .toList();
      final mProjects = openProjects
          .where(
            (p) =>
                p.startDate != null &&
                p.startDate!.isAfter(endDay) &&
                p.startDate!.toYearMonthKey() == key,
          )
          .toList();
      final mRepeats = projectedRepeats
          .where(
            (r) =>
                r.appearDate.isAfter(endDay) &&
                r.appearDate.toYearMonthKey() == key,
          )
          .toList();
      if (mTasks.isNotEmpty || mProjects.isNotEmpty || mRepeats.isNotEmpty) {
        monthBuckets.add(
          UpcomingMonthBucket(
            year: ref.year,
            month: ref.month,
            tasks: mTasks,
            projects: mProjects,
            projectedRepeats: mRepeats,
          ),
        );
      }
    }

    return UpcomingSchedule(days: dayBuckets, months: monthBuckets);
  }

  // ---------------------------------------------------------------------------
  // Search (Quick Find)
  // ---------------------------------------------------------------------------

  // REQ-0005: クイック検索（Quick Find）
  List<SearchHit> search(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return const [];
    final pattern = '%$q%';
    final hits = <SearchHit>[];

    for (final row in db.raw.select(
      '''
      SELECT id, title FROM areas
      WHERE deleted_at IS NULL AND lower(title) LIKE ?
      ORDER BY sort_order ASC LIMIT 10;
      ''',
      [pattern],
    )) {
      hits.add(SearchHit(
        kind: SearchHitKind.area,
        id: row['id'] as String,
        title: row['title'] as String,
        subtitle: 'エリア',
      ));
    }

    for (final row in db.raw.select(
      '''
      SELECT id, title, notes FROM projects
      WHERE deleted_at IS NULL AND trashed_at IS NULL
        AND (lower(title) LIKE ? OR lower(notes) LIKE ?)
      ORDER BY sort_order ASC LIMIT 15;
      ''',
      [pattern, pattern],
    )) {
      hits.add(SearchHit(
        kind: SearchHitKind.project,
        id: row['id'] as String,
        title: row['title'] as String,
        subtitle: 'プロジェクト',
      ));
    }

    for (final row in db.raw.select(
      '''
      SELECT h.id, h.title, h.project_id, p.title AS project_title
      FROM headings h
      JOIN projects p ON h.project_id = p.id
      WHERE h.deleted_at IS NULL AND p.deleted_at IS NULL AND lower(h.title) LIKE ?
      LIMIT 10;
      ''',
      [pattern],
    )) {
      hits.add(SearchHit(
        kind: SearchHitKind.heading,
        id: row['id'] as String,
        title: row['title'] as String,
        subtitle: '見出し・${row['project_title'] as String}',
        parentProjectId: row['project_id'] as String,
      ));
    }

    for (final row in db.raw.select(
      '''
      SELECT id, name FROM tags
      WHERE deleted_at IS NULL AND lower(name) LIKE ?
      ORDER BY name ASC LIMIT 10;
      ''',
      [pattern],
    )) {
      hits.add(SearchHit(
        kind: SearchHitKind.tag,
        id: row['id'] as String,
        title: row['name'] as String,
        subtitle: 'タグ',
      ));
    }

    for (final row in db.raw.select(
      '''
      SELECT DISTINCT t.id, t.title, t.project_id, t.schedule_bucket, t.status
      FROM tasks t
      LEFT JOIN checklist_items c ON c.task_id = t.id AND c.deleted_at IS NULL
      WHERE t.deleted_at IS NULL AND t.trashed_at IS NULL
        AND (lower(t.title) LIKE ? OR lower(t.notes) LIKE ? OR lower(c.title) LIKE ?)
      ORDER BY t.status = 'open' DESC, t.updated_at DESC
      LIMIT 30;
      ''',
      [pattern, pattern, pattern],
    )) {
      final bucket = row['schedule_bucket'] as String;
      final status = row['status'] as String;
      hits.add(SearchHit(
        kind: SearchHitKind.task,
        id: row['id'] as String,
        title: row['title'] as String,
        subtitle: status == 'open' ? bucket : status,
        parentProjectId: row['project_id'] as String?,
      ));
    }

    return hits;
  }

  // ---------------------------------------------------------------------------
  // Reminders
  // ---------------------------------------------------------------------------

  // REQ-0027, REQ-0028: タスクごとの複数リマインダー時刻とカスタムスヌーズ候補
  List<Task> getPendingReminders(DateTime now) {
    final rows = db.raw.select(
      '''
      SELECT * FROM tasks
      WHERE status = 'open' AND trashed_at IS NULL AND deleted_at IS NULL
        AND is_repeating_template = 0
        AND (
          reminder_at IS NOT NULL
          OR reminder_snoozed_until IS NOT NULL
          OR additional_reminders_json IS NOT NULL
        );
      ''',
    );
    final dueEntries = <({Task task, DateTime earliestDue})>[];
    for (final row in rows) {
      final rawReminderAt = row['reminder_at'] as String?;
      final rawSnoozedUntil = row['reminder_snoozed_until'] as String?;
      final dueTimes = Task.computeDueReminderTimes(
        now: now,
        reminderAt: rawReminderAt != null ? DateTime.tryParse(rawReminderAt) : null,
        reminderSnoozedUntil:
            rawSnoozedUntil != null ? DateTime.tryParse(rawSnoozedUntil) : null,
        additionalReminders: ReminderScheduleEntry.decodeList(
          row['additional_reminders_json'] as String?,
        ),
      );
      if (dueTimes.isEmpty) continue;
      dueEntries.add((task: _mapTask(row), earliestDue: dueTimes.first));
    }
    dueEntries.sort((a, b) => a.earliestDue.compareTo(b.earliestDue));
    return dueEntries.map((e) => e.task).toList();
  }

  Task snoozeReminder(String taskId, DateTime until) {
    return updateTask(taskId, reminderSnoozedUntil: until.toUtc());
  }

  Task snoozeReminderWithOption(
    String taskId,
    SnoozeOption option, {
    DateTime? now,
  }) {
    final target = option.resolveTarget(now ?? DateTime.now());
    return snoozeReminder(taskId, target);
  }

  Task clearReminder(String taskId) {
    return updateTask(
      taskId,
      clearReminderAt: true,
      clearReminderSnoozedUntil: true,
      clearAdditionalReminders: true,
    );
  }

  // ---------------------------------------------------------------------------
  // Calendar Sources & Events
  // ---------------------------------------------------------------------------

  List<CalendarSource> listCalendarSources() {
    final rows = db.raw.select('SELECT * FROM calendar_sources ORDER BY display_name ASC;');
    return rows.map(_mapCalendarSource).toList();
  }

  CalendarSource upsertCalendarSource(CalendarSource source) {
    db.raw.execute(
      '''
      INSERT OR REPLACE INTO calendar_sources (
        id, provider, display_name, enabled, config_json,
        selected_calendar_ids_json, last_synced_at, last_error
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?);
      ''',
      [
        source.id,
        source.provider.name,
        source.displayName,
        source.enabled ? 1 : 0,
        source.configJson,
        jsonEncode(source.selectedCalendarIds),
        source.lastSyncedAt?.toUtc().toIso8601String(),
        source.lastError,
      ],
    );
    return source;
  }

  void deleteCalendarSource(String id) {
    db.raw.execute('DELETE FROM calendar_sources WHERE id = ?;', [id]);
  }

  void replaceCalendarEventsInWindow({
    required String sourceId,
    required DateTime windowStart,
    required DateTime windowEnd,
    required List<CalendarEvent> events,
  }) {
    final startIso = windowStart.toUtc().toIso8601String();
    final endIso = windowEnd.toUtc().toIso8601String();
    db.transaction(() {
      db.raw.execute(
        '''
        DELETE FROM calendar_events
        WHERE source_id = ? AND start_at < ? AND end_at > ?;
        ''',
        [sourceId, endIso, startIso],
      );
      for (final e in events) {
        db.raw.execute(
          '''
          INSERT OR REPLACE INTO calendar_events (
            id, source_id, external_id, calendar_name, color_hex,
            title, start_at, end_at, all_day, location, notes
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
          ''',
          [
            e.id,
            sourceId,
            e.externalId,
            e.calendarName,
            e.colorHex,
            e.title,
            e.startAt.toUtc().toIso8601String(),
            e.endAt.toUtc().toIso8601String(),
            e.allDay ? 1 : 0,
            e.location,
            e.notes,
          ],
        );
      }
    });
  }

  List<CalendarEvent> getEventsForDate(LocalDate date) {
    return getEventsInRange(date, date);
  }

  List<CalendarEvent> getEventsInRange(LocalDate start, LocalDate end) {
    // Broaden UTC window by +/-1 day to avoid timezone boundary clipping, then filter locally.
    final windowStart = start.addDays(-1).toUtcDateTime(0, 0, 0).toIso8601String();
    final windowEnd = end.addDays(2).toUtcDateTime(0, 0, 0).toIso8601String();
    final rows = db.raw.select(
      '''
      SELECT * FROM calendar_events
      WHERE start_at < ? AND end_at >= ?
      ORDER BY all_day DESC, start_at ASC;
      ''',
      [windowEnd, windowStart],
    );
    final events = rows.map(_mapCalendarEvent).toList();
    return events.where((e) {
      var cur = start;
      while (cur <= end) {
        if (e.occursOnDate(cur)) return true;
        cur = cur.addDays(1);
      }
      return false;
    }).toList();
  }

  // ---------------------------------------------------------------------------
  // Internal mappers & helpers
  // ---------------------------------------------------------------------------

  static const Set<String> _sortableTables = {'areas', 'projects', 'tags', 'tasks'};

  int _nextSortOrder(String table) {
    if (!_sortableTables.contains(table)) {
      throw ArgumentError.value(table, 'table', 'Unsupported table for sort_order lookup.');
    }
    final rows = db.raw.select('SELECT COALESCE(MAX(sort_order), -1) + 1 AS n FROM $table;');
    return (rows.first['n'] as num).toInt();
  }

  int _nextHeadingSortOrder(String projectId) {
    final rows = db.raw.select(
      'SELECT COALESCE(MAX(sort_order), -1) + 1 AS n FROM headings WHERE project_id = ?;',
      [projectId],
    );
    return (rows.first['n'] as num).toInt();
  }

  void _recordTombstone(String entityType, String entityId, String deletedAtIso) {
    db.raw.execute(
      'INSERT OR REPLACE INTO tombstones (entity_type, entity_id, deleted_at) VALUES (?, ?, ?);',
      [entityType, entityId, deletedAtIso],
    );
  }

  Area _mapArea(Map<String, Object?> row) {
    final id = row['id'] as String;
    final tagRows = db.raw.select(
      '''
      SELECT g.* FROM tags g
      JOIN area_tags at ON at.tag_id = g.id
      WHERE at.area_id = ? AND g.deleted_at IS NULL
      ORDER BY g.sort_order ASC, g.name ASC;
      ''',
      [id],
    );
    return Area(
      id: id,
      title: row['title'] as String,
      sortOrder: (row['sort_order'] as num).toInt(),
      createdAt: DateTime.parse(row['created_at'] as String),
      updatedAt: DateTime.parse(row['updated_at'] as String),
      deletedAt: row['deleted_at'] != null ? DateTime.parse(row['deleted_at'] as String) : null,
      syncVersion: (row['sync_version'] as num).toInt(),
      tags: tagRows.map(_mapTag).toList(),
    );
  }

  Project _mapProject(Map<String, Object?> row) {
    final id = row['id'] as String;
    final tagRows = db.raw.select(
      '''
      SELECT g.* FROM tags g
      JOIN project_tags pt ON pt.tag_id = g.id
      WHERE pt.project_id = ? AND g.deleted_at IS NULL
      ORDER BY g.sort_order ASC, g.name ASC;
      ''',
      [id],
    );
    return Project(
      id: id,
      areaId: row['area_id'] as String?,
      title: row['title'] as String,
      notes: row['notes'] as String? ?? '',
      status: TaskStatus.fromString(row['status'] as String),
      scheduleBucket: ScheduleBucket.fromString(row['schedule_bucket'] as String),
      startDate: LocalDate.tryParse(row['start_date'] as String?),
      deadline: LocalDate.tryParse(row['deadline'] as String?),
      completedAt: row['completed_at'] != null ? DateTime.parse(row['completed_at'] as String) : null,
      trashedAt: row['trashed_at'] != null ? DateTime.parse(row['trashed_at'] as String) : null,
      sortOrder: (row['sort_order'] as num).toInt(),
      isRepeatingTemplate: (row['is_repeating_template'] as num) == 1,
      repeatingTemplateId: row['repeating_template_id'] as String?,
      recurrenceRule: RecurrenceRule.tryFromJsonString(row['recurrence_rule_json'] as String?),
      recurrencePaused: (row['recurrence_paused'] as num) == 1,
      nextOccurrenceDate: LocalDate.tryParse(row['next_occurrence_date'] as String?),
      createdAt: DateTime.parse(row['created_at'] as String),
      updatedAt: DateTime.parse(row['updated_at'] as String),
      deletedAt: row['deleted_at'] != null ? DateTime.parse(row['deleted_at'] as String) : null,
      syncVersion: (row['sync_version'] as num).toInt(),
      progress: computeProjectProgress(id),
      tags: tagRows.map(_mapTag).toList(),
    );
  }

  Heading _mapHeading(Map<String, Object?> row) => Heading(
        id: row['id'] as String,
        projectId: row['project_id'] as String,
        title: row['title'] as String,
        collapsed: (row['collapsed'] as num) == 1,
        archived: (row['archived'] as num) == 1,
        sortOrder: (row['sort_order'] as num).toInt(),
        createdAt: DateTime.parse(row['created_at'] as String),
        updatedAt: DateTime.parse(row['updated_at'] as String),
        deletedAt: row['deleted_at'] != null ? DateTime.parse(row['deleted_at'] as String) : null,
        syncVersion: (row['sync_version'] as num?)?.toInt() ?? 1,
      );

  Tag _mapTag(Map<String, Object?> row) => Tag(
        id: row['id'] as String,
        name: row['name'] as String,
        parentId: row['parent_id'] as String?,
        shortcut: row['shortcut'] as String?,
        sortOrder: (row['sort_order'] as num).toInt(),
        createdAt: DateTime.parse(row['created_at'] as String),
        updatedAt: DateTime.parse(row['updated_at'] as String),
        deletedAt: row['deleted_at'] != null ? DateTime.parse(row['deleted_at'] as String) : null,
        syncVersion: (row['sync_version'] as num?)?.toInt() ?? 1,
      );

  ChecklistItem _mapChecklistItem(Map<String, Object?> row) => ChecklistItem(
        id: row['id'] as String,
        taskId: row['task_id'] as String,
        title: row['title'] as String,
        completed: (row['completed'] as num) == 1,
        canceled: (row['canceled'] as num) == 1,
        sortOrder: (row['sort_order'] as num).toInt(),
        createdAt: DateTime.parse(row['created_at'] as String),
        updatedAt: DateTime.parse(row['updated_at'] as String),
        deletedAt: row['deleted_at'] != null ? DateTime.parse(row['deleted_at'] as String) : null,
        syncVersion: (row['sync_version'] as num?)?.toInt() ?? 1,
      );

  Task _mapTask(Map<String, Object?> row) {
    final id = row['id'] as String;
    final projectId = row['project_id'] as String?;
    final areaId = row['area_id'] as String?;

    final checklist = db.raw
        .select(
          'SELECT * FROM checklist_items WHERE task_id = ? AND deleted_at IS NULL ORDER BY sort_order ASC, created_at ASC;',
          [id],
        )
        .map(_mapChecklistItem)
        .toList();

    final directTags = db.raw
        .select(
          '''
          SELECT g.* FROM tags g
          JOIN task_tags tt ON tt.tag_id = g.id
          WHERE tt.task_id = ? AND g.deleted_at IS NULL
          ORDER BY g.sort_order ASC, g.name ASC;
          ''',
          [id],
        )
        .map(_mapTag)
        .toList();

    final inheritedTags = <Tag>[];
    String? projectTitle;
    String? resolvedAreaId = areaId;
    if (projectId != null) {
      final pRows = db.raw.select(
        'SELECT title, area_id FROM projects WHERE id = ? AND deleted_at IS NULL;',
        [projectId],
      );
      if (pRows.isNotEmpty) {
        projectTitle = pRows.first['title'] as String;
        resolvedAreaId ??= pRows.first['area_id'] as String?;
      }
      inheritedTags.addAll(
        db.raw
            .select(
              '''
              SELECT g.* FROM tags g
              JOIN project_tags pt ON pt.tag_id = g.id
              WHERE pt.project_id = ? AND g.deleted_at IS NULL;
              ''',
              [projectId],
            )
            .map(_mapTag),
      );
    }

    String? areaTitle;
    if (resolvedAreaId != null) {
      final aRows = db.raw.select(
        'SELECT title FROM areas WHERE id = ? AND deleted_at IS NULL;',
        [resolvedAreaId],
      );
      if (aRows.isNotEmpty) {
        areaTitle = aRows.first['title'] as String;
      }
      inheritedTags.addAll(
        db.raw
            .select(
              '''
              SELECT g.* FROM tags g
              JOIN area_tags at ON at.tag_id = g.id
              WHERE at.area_id = ? AND g.deleted_at IS NULL;
              ''',
              [resolvedAreaId],
            )
            .map(_mapTag),
      );
    }

    return Task(
      id: id,
      title: row['title'] as String,
      notes: row['notes'] as String? ?? '',
      status: TaskStatus.fromString(row['status'] as String),
      areaId: areaId,
      projectId: projectId,
      headingId: row['heading_id'] as String?,
      scheduleBucket: ScheduleBucket.fromString(row['schedule_bucket'] as String),
      startDate: LocalDate.tryParse(row['start_date'] as String?),
      reminderAt: row['reminder_at'] != null ? DateTime.parse(row['reminder_at'] as String) : null,
      reminderSnoozedUntil: row['reminder_snoozed_until'] != null
          ? DateTime.parse(row['reminder_snoozed_until'] as String)
          : null,
      additionalReminders: ReminderScheduleEntry.decodeList(
        row['additional_reminders_json'] as String?,
      ),
      snoozeOptions: SnoozeOption.decodeList(
        row['snooze_options_json'] as String?,
      ),
      deadline: LocalDate.tryParse(row['deadline'] as String?),
      estimatedMinutes: (row['estimated_minutes'] as num?)?.toInt(),
      completedAt: row['completed_at'] != null ? DateTime.parse(row['completed_at'] as String) : null,
      trashedAt: row['trashed_at'] != null ? DateTime.parse(row['trashed_at'] as String) : null,
      loggedAt: row['logged_at'] != null ? DateTime.parse(row['logged_at'] as String) : null,
      sortOrder: (row['sort_order'] as num).toInt(),
      todaySortOrder: (row['today_sort_order'] as num).toInt(),
      isRepeatingTemplate: (row['is_repeating_template'] as num) == 1,
      repeatingTemplateId: row['repeating_template_id'] as String?,
      recurrenceRule: RecurrenceRule.tryFromJsonString(row['recurrence_rule_json'] as String?),
      recurrencePaused: (row['recurrence_paused'] as num) == 1,
      nextOccurrenceDate: LocalDate.tryParse(row['next_occurrence_date'] as String?),
      recurrenceExceptionDate: LocalDate.tryParse(row['recurrence_exception_date'] as String?),
      aiMetadataJson: row['ai_metadata_json'] as String?,
      createdAt: DateTime.parse(row['created_at'] as String),
      updatedAt: DateTime.parse(row['updated_at'] as String),
      deletedAt: row['deleted_at'] != null ? DateTime.parse(row['deleted_at'] as String) : null,
      syncVersion: (row['sync_version'] as num).toInt(),
      checklistItems: checklist,
      tags: directTags,
      inheritedTags: inheritedTags,
      projectTitle: projectTitle,
      areaTitle: areaTitle,
    );
  }

  CalendarSource _mapCalendarSource(Map<String, Object?> row) {
    final idsRaw = row['selected_calendar_ids_json'] as String? ?? '[]';
    final selectedIds = (jsonDecode(idsRaw) as List<dynamic>).cast<String>();
    return CalendarSource(
      id: row['id'] as String,
      provider: CalendarProviderType.fromString(row['provider'] as String),
      displayName: row['display_name'] as String,
      enabled: (row['enabled'] as num) == 1,
      configJson: row['config_json'] as String?,
      selectedCalendarIds: selectedIds,
      lastSyncedAt: row['last_synced_at'] != null ? DateTime.parse(row['last_synced_at'] as String) : null,
      lastError: row['last_error'] as String?,
    );
  }

  CalendarEvent _mapCalendarEvent(Map<String, Object?> row) => CalendarEvent(
        id: row['id'] as String,
        sourceId: row['source_id'] as String,
        externalId: row['external_id'] as String,
        calendarName: row['calendar_name'] as String? ?? '',
        colorHex: row['color_hex'] as String?,
        title: row['title'] as String,
        startAt: DateTime.parse(row['start_at'] as String),
        endAt: DateTime.parse(row['end_at'] as String),
        allDay: (row['all_day'] as num) == 1,
        location: row['location'] as String?,
        notes: row['notes'] as String?,
      );
}
