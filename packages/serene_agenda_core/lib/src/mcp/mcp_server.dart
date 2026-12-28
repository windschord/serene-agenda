import 'dart:convert';

import '../ai/ai_gtd_service.dart';
import '../db/serene_agenda_repository.dart';
import '../models/local_date.dart';
import '../models/task.dart';
import '../recurrence/recurrence_engine.dart';

// REQ-0020: ローカルstdio MCPサーバー（13ツール）
/// Pure-Dart MCP (Model Context Protocol) JSON-RPC 2.0 request handler.
///
/// Transport-agnostic: used by both the standalone stdio CLI executable
/// (`bin/serene_agenda_mcp_server.dart`) and the opt-in localhost HTTP server.
class SereneAgendaMcpServer {
  static const String protocolVersion = '2024-11-05';
  static const String serverName = 'serene-agenda-mcp';
  static const String serverVersion = '0.1.0';

  final SereneAgendaRepository repo;
  final RecurrenceEngine recurrence;
  final AiGtdService aiService;

  SereneAgendaMcpServer({
    required this.repo,
    RecurrenceEngine? recurrence,
    AiGtdService? aiService,
  })  : recurrence = recurrence ?? RecurrenceEngine(repo),
        aiService = aiService ?? AiGtdService(repo: repo);

  /// Processes a decoded JSON-RPC 2.0 message.
  /// Returns null for notifications (requests without `id`).
  Future<Map<String, dynamic>?> handleMessage(Map<String, dynamic> message) async {
    final id = message['id'];
    final method = message['method'] as String?;
    final params = (message['params'] as Map<String, dynamic>?) ?? const {};

    if (method == null) {
      if (id == null) return null;
      return _error(id, -32600, 'Invalid Request: missing method');
    }

    // Notifications require no response.
    if (method.startsWith('notifications/')) {
      return null;
    }

    try {
      switch (method) {
        case 'initialize':
          return _ok(id, {
            'protocolVersion': protocolVersion,
            'capabilities': {
              'tools': {},
              'resources': {},
            },
            'serverInfo': {
              'name': serverName,
              'version': serverVersion,
            },
          });

        case 'ping':
          return _ok(id, {});

        case 'tools/list':
          return _ok(id, {'tools': _toolDefinitions});

        case 'tools/call':
          final name = params['name'] as String?;
          final arguments = (params['arguments'] as Map<String, dynamic>?) ?? const {};
          if (name == null) {
            return _error(id, -32602, 'Missing tool name');
          }
          final result = await _callTool(name, arguments);
          return _ok(id, {
            'content': [
              {'type': 'text', 'text': jsonEncode(result)},
            ],
          });

        case 'resources/list':
          return _ok(id, {
            'resources': [
              {
                'uri': 'serene-agenda://views/today',
                'name': 'Today Tasks & Events',
                'mimeType': 'application/json',
              },
              {
                'uri': 'serene-agenda://views/inbox',
                'name': 'Inbox Tasks',
                'mimeType': 'application/json',
              },
            ],
          });

        case 'resources/read':
          final uri = params['uri'] as String?;
          final today = LocalDate.today();
          if (uri == 'serene-agenda://views/today') {
            final buckets = repo.getToday(today);
            return _ok(id, {
              'contents': [
                {
                  'uri': uri,
                  'mimeType': 'application/json',
                  'text': jsonEncode({
                    'daytime': buckets.daytime.map((t) => t.toJson()).toList(),
                    'evening': buckets.evening.map((t) => t.toJson()).toList(),
                    'events': buckets.events.map((e) => e.toJson()).toList(),
                  }),
                },
              ],
            });
          } else if (uri == 'serene-agenda://views/inbox') {
            return _ok(id, {
              'contents': [
                {
                  'uri': uri,
                  'mimeType': 'application/json',
                  'text': jsonEncode(repo.getInbox().map((t) => t.toJson()).toList()),
                },
              ],
            });
          }
          return _error(id, -32002, 'Resource not found: $uri');

        default:
          if (id == null) return null;
          return _error(id, -32601, 'Method not found: $method');
      }
    } catch (e) {
      if (id == null) return null;
      return _error(id, -32000, e.toString());
    }
  }

  Future<Object> _callTool(String name, Map<String, dynamic> args) async {
    final today = LocalDate.today();
    switch (name) {
      case 'list_view':
        final view = (args['view'] as String? ?? 'today').toLowerCase();
        switch (view) {
          case 'inbox':
            return repo.getInbox().map((t) => t.toJson()).toList();
          case 'today':
            final b = repo.getToday(today);
            return {
              'daytime': b.daytime.map((t) => t.toJson()).toList(),
              'evening': b.evening.map((t) => t.toJson()).toList(),
              'events': b.events.map((e) => e.toJson()).toList(),
            };
          case 'anytime':
            return repo.getAnytime(today).map((t) => t.toJson()).toList();
          case 'someday':
            return repo.getSomeday().map((t) => t.toJson()).toList();
          case 'logbook':
            return repo.getLogbook().map((t) => t.toJson()).toList();
          case 'repeating':
            return {
              'tasks': repo.getRepeatingTaskTemplates().map((t) => t.toJson()).toList(),
              'projects': repo.getRepeatingProjectTemplates().map((p) => p.toJson()).toList(),
            };
          case 'upcoming':
            final projected = recurrence.projectUpcomingOccurrences(
              from: today.addDays(1),
              to: today.addDays(30),
            );
            final up = repo.getUpcoming(today, days: 7, months: 3, projectedRepeats: projected);
            return {
              'days': up.days
                  .map(
                    (d) => {
                      'date': d.date.toIsoString(),
                      'tasks': d.tasks.map((t) => t.toJson()).toList(),
                      'deadlineTasks': d.deadlineTasks.map((t) => t.toJson()).toList(),
                      'events': d.events.map((e) => e.toJson()).toList(),
                    },
                  )
                  .toList(),
            };
          default:
            throw ArgumentError('Unknown view: $view');
        }

      case 'list_areas':
        return repo.listAreas().map((a) => a.toJson()).toList();

      case 'list_projects':
        return repo.listProjects(includeCompleted: args['includeCompleted'] as bool? ?? false).map((p) => p.toJson()).toList();

      case 'get_project_detail':
        final projectId = args['projectId'] as String;
        final detail = repo.getProjectDetail(projectId, today: today);
        if (detail == null) throw StateError('Project not found: $projectId');
        return {
          'project': detail.project.toJson(),
          'progress': {'completed': detail.progress.completed, 'total': detail.progress.total},
          'unheadedTasks': detail.unheadedTasks.map((t) => t.toJson()).toList(),
          'headings': detail.headingGroups
              .map((g) => {'heading': g.heading.toJson(), 'tasks': g.tasks.map((t) => t.toJson()).toList()})
              .toList(),
          'laterTasks': detail.laterTasks.map((t) => t.toJson()).toList(),
        };

      case 'search_tasks':
        final q = args['query'] as String? ?? '';
        return repo
            .search(q)
            .map(
              (h) => {
                'kind': h.kind.name,
                'id': h.id,
                'title': h.title,
                'subtitle': h.subtitle,
                if (h.parentProjectId != null) 'parentProjectId': h.parentProjectId,
              },
            )
            .toList();

      case 'create_task':
        final title = args['title'] as String;
        final bucketRaw = args['bucket'] as String?;
        final tagNames = (args['tags'] as List<dynamic>? ?? const []).cast<String>();
        final tagIds = tagNames.map((n) => repo.getOrCreateTag(n).id).toList();
        final task = repo.createTask(
          title: title,
          notes: args['notes'] as String? ?? '',
          areaId: args['areaId'] as String?,
          projectId: args['projectId'] as String?,
          headingId: args['headingId'] as String?,
          scheduleBucket: bucketRaw != null ? ScheduleBucket.fromString(bucketRaw) : null,
          startDate: LocalDate.tryParse(args['startDate'] as String?),
          deadline: LocalDate.tryParse(args['deadline'] as String?),
          estimatedMinutes: (args['estimatedMinutes'] as num?)?.toInt(),
          tagIds: tagIds,
          checklistTitles: (args['checklist'] as List<dynamic>? ?? const []).cast<String>(),
        );
        return task.toJson();

      case 'update_task':
        final id = args['taskId'] as String;
        final bucketRaw = args['bucket'] as String?;
        final updated = repo.updateTask(
          id,
          title: args['title'] as String?,
          notes: args['notes'] as String?,
          scheduleBucket: bucketRaw != null ? ScheduleBucket.fromString(bucketRaw) : null,
          startDate: LocalDate.tryParse(args['startDate'] as String?),
          deadline: LocalDate.tryParse(args['deadline'] as String?),
          estimatedMinutes: (args['estimatedMinutes'] as num?)?.toInt(),
        );
        return updated.toJson();

      case 'complete_task':
        final id = args['taskId'] as String;
        return recurrence.completeTaskWithRecurrence(id, DateTime.now()).toJson();

      case 'cancel_task':
        final id = args['taskId'] as String;
        return repo.updateTask(id, status: TaskStatus.canceled).toJson();

      case 'move_task':
        final id = args['taskId'] as String;
        final bucketRaw = args['bucket'] as String?;
        return repo
            .updateTask(
              id,
              areaId: args['areaId'] as String?,
              clearAreaId: args['clearAreaId'] == true,
              projectId: args['projectId'] as String?,
              clearProjectId: args['clearProjectId'] == true,
              headingId: args['headingId'] as String?,
              clearHeadingId: args['clearHeadingId'] == true,
              scheduleBucket: bucketRaw != null ? ScheduleBucket.fromString(bucketRaw) : null,
            )
            .toJson();

      case 'create_project_with_plan':
        final title = args['title'] as String;
        final project = repo.createProject(
          title: title,
          areaId: args['areaId'] as String?,
          notes: args['notes'] as String? ?? '',
          deadline: LocalDate.tryParse(args['deadline'] as String?),
        );
        final headings = (args['headings'] as List<dynamic>? ?? const []).cast<Map<String, dynamic>>();
        for (final h in headings) {
          final createdH = repo.createHeading(
            projectId: project.id,
            title: h['title'] as String? ?? 'セクション',
          );
          final tasks = (h['tasks'] as List<dynamic>? ?? const []).cast<Map<String, dynamic>>();
          for (final t in tasks) {
            repo.createTask(
              title: t['title'] as String? ?? 'タスク',
              projectId: project.id,
              headingId: createdH.id,
              scheduleBucket: ScheduleBucket.anytime,
              estimatedMinutes: (t['estimatedMinutes'] as num?)?.toInt(),
              checklistTitles: (t['checklist'] as List<dynamic>? ?? const []).cast<String>(),
            );
          }
        }
        return repo.getProjectDetail(project.id, today: today)!.project.toJson();

      case 'list_calendar_events':
        final start = LocalDate.tryParse(args['startDate'] as String?) ?? today;
        final end = LocalDate.tryParse(args['endDate'] as String?) ?? start.addDays(7);
        return repo.getEventsInRange(start, end).map((e) => e.toJson()).toList();

      case 'get_gtd_review_summary':
        final plan = await aiService.planToday(today);
        final review = await aiService.runWeeklyReview(today);
        return {
          'todayPlan': {
            'busyMinutes': plan.busyMinutes,
            'availableMinutes': plan.availableMinutes,
            'plannedTaskMinutes': plan.plannedTaskMinutes,
            'isOverloaded': plan.isOverloaded,
            'summary': plan.narrativeSummary,
          },
          'weeklyReview': {
            'inboxCount': review.inboxCount,
            'overdueCount': review.overdueCount,
            'staleProjectCount': review.staleProjectCount,
            'agingAnytimeCount': review.agingAnytimeCount,
            'summary': review.narrativeSummary,
          },
        };

      default:
        throw ArgumentError('Unknown tool: $name');
    }
  }

  Map<String, dynamic> _ok(Object? id, Map<String, dynamic> result) => {
        'jsonrpc': '2.0',
        'id': id,
        'result': result,
      };

  Map<String, dynamic> _error(Object? id, int code, String message) => {
        'jsonrpc': '2.0',
        'id': id,
        'error': {'code': code, 'message': message},
      };

  static const List<Map<String, dynamic>> _toolDefinitions = [
    {
      'name': 'list_view',
      'description': 'List tasks/events in a GTD smart view (inbox, today, upcoming, anytime, someday, logbook, repeating).',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'view': {
            'type': 'string',
            'enum': ['inbox', 'today', 'upcoming', 'anytime', 'someday', 'logbook', 'repeating'],
          },
        },
        'required': ['view'],
      },
    },
    {
      'name': 'list_areas',
      'description': 'List all GTD Areas.',
      'inputSchema': {'type': 'object', 'properties': {}},
    },
    {
      'name': 'list_projects',
      'description': 'List Projects with progress ratios.',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'includeCompleted': {'type': 'boolean'},
        },
      },
    },
    {
      'name': 'get_project_detail',
      'description': 'Get a Project with its headings, open tasks, later tasks, and completion progress.',
      'inputSchema': {
        'type': 'object',
        'properties': {'projectId': {'type': 'string'}},
        'required': ['projectId'],
      },
    },
    {
      'name': 'search_tasks',
      'description': 'Full-text search across tasks, notes, checklists, projects, headings, areas, and tags.',
      'inputSchema': {
        'type': 'object',
        'properties': {'query': {'type': 'string'}},
        'required': ['query'],
      },
    },
    {
      'name': 'create_task',
      'description': 'Create a new task with optional schedule, deadline, project, heading, checklist, and tags.',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'title': {'type': 'string'},
          'notes': {'type': 'string'},
          'areaId': {'type': 'string'},
          'projectId': {'type': 'string'},
          'headingId': {'type': 'string'},
          'bucket': {'type': 'string'},
          'startDate': {'type': 'string'},
          'deadline': {'type': 'string'},
          'estimatedMinutes': {'type': 'integer'},
          'checklist': {'type': 'array', 'items': {'type': 'string'}},
          'tags': {'type': 'array', 'items': {'type': 'string'}},
        },
        'required': ['title'],
      },
    },
    {
      'name': 'update_task',
      'description': 'Update task properties.',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'taskId': {'type': 'string'},
          'title': {'type': 'string'},
          'notes': {'type': 'string'},
          'bucket': {'type': 'string'},
          'startDate': {'type': 'string'},
          'deadline': {'type': 'string'},
          'estimatedMinutes': {'type': 'integer'},
        },
        'required': ['taskId'],
      },
    },
    {
      'name': 'complete_task',
      'description': 'Mark a task complete (respecting after-completion repeating rules).',
      'inputSchema': {
        'type': 'object',
        'properties': {'taskId': {'type': 'string'}},
        'required': ['taskId'],
      },
    },
    {
      'name': 'cancel_task',
      'description': 'Mark a task as canceled.',
      'inputSchema': {
        'type': 'object',
        'properties': {'taskId': {'type': 'string'}},
        'required': ['taskId'],
      },
    },
    {
      'name': 'move_task',
      'description': 'Move a task to another Area, Project, Heading, or smart bucket.',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'taskId': {'type': 'string'},
          'areaId': {'type': 'string'},
          'projectId': {'type': 'string'},
          'headingId': {'type': 'string'},
          'bucket': {'type': 'string'},
        },
        'required': ['taskId'],
      },
    },
    {
      'name': 'create_project_with_plan',
      'description': 'Create a full Project including headings, tasks, and checklists.',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'title': {'type': 'string'},
          'areaId': {'type': 'string'},
          'notes': {'type': 'string'},
          'deadline': {'type': 'string'},
          'headings': {'type': 'array', 'items': {'type': 'object'}},
        },
        'required': ['title'],
      },
    },
    {
      'name': 'list_calendar_events',
      'description': 'List locally cached calendar events in a date range (YYYY-MM-DD).',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'startDate': {'type': 'string'},
          'endDate': {'type': 'string'},
        },
      },
    },
    {
      'name': 'get_gtd_review_summary',
      'description': 'Return today capacity analysis and weekly GTD review metrics.',
      'inputSchema': {'type': 'object', 'properties': {}},
    },
  ];
}
