import 'dart:convert';

import '../db/serene_agenda_repository.dart';
import '../models/area.dart';
import '../models/local_date.dart';
import '../models/project.dart';
import '../models/tag.dart';
import '../models/task.dart';

// REQ-0008: JSONバックアップ復元とMarkdownエクスポート
/// Full JSON backup/restore and human-readable GTD Markdown export.
class ExportService {
  static const int backupFormatVersion = 1;

  final SereneAgendaRepository repo;

  const ExportService(this.repo);

  String exportJson() {
    final payload = {
      'formatVersion': backupFormatVersion,
      'exportedAt': DateTime.now().toUtc().toIso8601String(),
      'areas': repo.listAreas().map((a) => a.toJson()).toList(),
      'tags': repo.listTags().map((t) => t.toJson()).toList(),
      'projects': repo
          .listProjects(includeCompleted: true, includeTemplates: true, includeTrashed: true)
          .map((p) => p.toJson())
          .toList(),
      'headings': repo.db.raw
          .select('SELECT * FROM headings WHERE deleted_at IS NULL ORDER BY sort_order ASC;')
          .map(
            (r) => {
              'id': r['id'],
              'projectId': r['project_id'],
              'title': r['title'],
              'collapsed': (r['collapsed'] as num) == 1,
              'archived': (r['archived'] as num) == 1,
              'sortOrder': r['sort_order'],
              'syncVersion': r['sync_version'],
            },
          )
          .toList(),
      'tasks': repo.listAllTasks().map((t) => t.toJson()).toList(),
    };
    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  /// Restores entities from a JSON backup created by [exportJson].
  /// Existing records with matching IDs are skipped to keep imports idempotent.
  int importJson(String jsonString) {
    final map = jsonDecode(jsonString) as Map<String, dynamic>;
    var imported = 0;

    final tags = (map['tags'] as List<dynamic>? ?? const []).cast<Map<String, dynamic>>();
    for (final tJson in tags) {
      final t = Tag.fromJson(tJson);
      if (repo.getTag(t.id) == null) {
        repo.createTag(id: t.id, name: t.name, parentId: t.parentId, shortcut: t.shortcut, sortOrder: t.sortOrder);
        imported++;
      }
    }

    final areas = (map['areas'] as List<dynamic>? ?? const []).cast<Map<String, dynamic>>();
    for (final aJson in areas) {
      final a = Area.fromJson(aJson);
      if (repo.getArea(a.id) == null) {
        repo.createArea(id: a.id, title: a.title, sortOrder: a.sortOrder);
        imported++;
      }
    }

    final projects = (map['projects'] as List<dynamic>? ?? const []).cast<Map<String, dynamic>>();
    for (final pJson in projects) {
      final p = Project.fromJson(pJson);
      if (repo.getProject(p.id) == null) {
        repo.createProject(
          id: p.id,
          areaId: p.areaId,
          title: p.title,
          notes: p.notes,
          scheduleBucket: p.scheduleBucket,
          startDate: p.startDate,
          deadline: p.deadline,
          sortOrder: p.sortOrder,
          isRepeatingTemplate: p.isRepeatingTemplate,
          repeatingTemplateId: p.repeatingTemplateId,
          recurrenceRule: p.recurrenceRule,
          recurrencePaused: p.recurrencePaused,
          nextOccurrenceDate: p.nextOccurrenceDate,
        );
        imported++;
      }
    }

    final headings = (map['headings'] as List<dynamic>? ?? const []).cast<Map<String, dynamic>>();
    for (final hJson in headings) {
      final id = hJson['id'] as String;
      final exists = repo.db.raw.select('SELECT 1 FROM headings WHERE id = ?;', [id]);
      if (exists.isEmpty && repo.getProject(hJson['projectId'] as String) != null) {
        repo.createHeading(
          id: id,
          projectId: hJson['projectId'] as String,
          title: hJson['title'] as String,
          sortOrder: (hJson['sortOrder'] as num?)?.toInt() ?? 0,
        );
        imported++;
      }
    }

    final tasks = (map['tasks'] as List<dynamic>? ?? const []).cast<Map<String, dynamic>>();
    for (final tJson in tasks) {
      final t = Task.fromJson(tJson);
      if (repo.getTask(t.id) == null) {
        final checklists = (tJson['checklistItems'] as List<dynamic>? ?? const [])
            .cast<Map<String, dynamic>>()
            .map((c) => c['title'] as String)
            .toList();
        final taskTags = (tJson['tags'] as List<dynamic>? ?? const [])
            .cast<Map<String, dynamic>>()
            .map((tg) => tg['id'] as String)
            .where((id) => repo.getTag(id) != null)
            .toList();
        repo.createTask(
          id: t.id,
          title: t.title,
          notes: t.notes,
          status: t.status,
          areaId: t.areaId,
          projectId: t.projectId,
          headingId: t.headingId,
          scheduleBucket: t.scheduleBucket,
          startDate: t.startDate,
          reminderAt: t.reminderAt,
          additionalReminders: t.additionalReminders,
          snoozeOptions: t.snoozeOptions,
          deadline: t.deadline,
          estimatedMinutes: t.estimatedMinutes,
          sortOrder: t.sortOrder,
          todaySortOrder: t.todaySortOrder,
          isRepeatingTemplate: t.isRepeatingTemplate,
          repeatingTemplateId: t.repeatingTemplateId,
          recurrenceRule: t.recurrenceRule,
          recurrencePaused: t.recurrencePaused,
          nextOccurrenceDate: t.nextOccurrenceDate,
          tagIds: taskTags,
          checklistTitles: checklists,
        );
        imported++;
      }
    }

    return imported;
  }

  String exportMarkdown({LocalDate? today}) {
    final d = today ?? LocalDate.today();
    final buf = StringBuffer()
      ..writeln('# Serene Agenda エクスポート (${d.toIsoString()})')
      ..writeln();

    void writeTask(Task t) {
      final mark = t.isCompleted
          ? 'x'
          : (t.isCanceled ? '-' : ' ');
      final extras = <String>[];
      if (t.startDate != null) extras.add('開始: ${t.startDate}');
      if (t.deadline != null) extras.add('締切: ${t.deadline}');
      if (t.tags.isNotEmpty) extras.add(t.tags.map((g) => '#${g.name}').join(' '));
      final suffix = extras.isEmpty ? '' : ' *(${extras.join(', ')})*';
      buf.writeln('- [$mark] ${t.title}$suffix');
      if (t.notes.trim().isNotEmpty) {
        for (final line in t.notes.trim().split('\n')) {
          buf.writeln('  > $line');
        }
      }
      for (final c in t.checklistItems) {
        final cm = c.completed ? 'x' : ' ';
        buf.writeln('  - [$cm] ${c.title}');
      }
    }

    final inbox = repo.getInbox();
    if (inbox.isNotEmpty) {
      buf.writeln('## Inbox');
      for (final t in inbox) {
        writeTask(t);
      }
      buf.writeln();
    }

    for (final area in repo.listAreas()) {
      buf.writeln('## エリア: ${area.title}');
      final detail = repo.getAreaDetail(area.id, today: d);
      if (detail != null) {
        for (final t in detail.tasks) {
          writeTask(t);
        }
        for (final p in detail.projects) {
          buf.writeln('### プロジェクト: ${p.title} (${p.progress.completed}/${p.progress.total})');
          final pd = repo.getProjectDetail(p.id, today: d);
          if (pd != null) {
            for (final t in pd.unheadedTasks) {
              writeTask(t);
            }
            for (final g in pd.headingGroups) {
              buf.writeln('#### ${g.heading.title}');
              for (final t in g.tasks) {
                writeTask(t);
              }
            }
          }
        }
      }
      buf.writeln();
    }

    final orphanProjects = repo.listProjects().where((p) => p.areaId == null).toList();
    if (orphanProjects.isNotEmpty) {
      buf.writeln('## その他のプロジェクト');
      for (final p in orphanProjects) {
        buf.writeln('### ${p.title}');
        final pd = repo.getProjectDetail(p.id, today: d);
        if (pd != null) {
          for (final t in pd.unheadedTasks) {
            writeTask(t);
          }
          for (final g in pd.headingGroups) {
            buf.writeln('#### ${g.heading.title}');
            for (final t in g.tasks) {
              writeTask(t);
            }
          }
        }
      }
      buf.writeln();
    }

    final repeating = repo.getRepeatingTaskTemplates();
    if (repeating.isNotEmpty) {
      buf.writeln('## 定期タスクテンプレート');
      for (final t in repeating) {
        buf.writeln('- ${t.title} — ${t.recurrenceRule?.describeJa() ?? ''}');
      }
    }

    return buf.toString();
  }
}
