// REQ-0025, REQ-0026: SQL安全性と将来同期対応スキーマ構造
/// SQLite / SQLCipher schema definitions for Serene Agenda.
///
/// All SQL string literals strictly use single quotes for compatibility with
/// `sqlcipher_flutter_libs` (`SQLITE_DQS=0` on Windows/Linux).
class SereneAgendaSchema {
  static const int currentVersion = 3;

  static const List<String> createStatements = [
    '''
    CREATE TABLE IF NOT EXISTS schema_meta (
      key TEXT PRIMARY KEY,
      value TEXT NOT NULL
    );
    ''',
    '''
    CREATE TABLE IF NOT EXISTS areas (
      id TEXT PRIMARY KEY,
      title TEXT NOT NULL,
      sort_order INTEGER NOT NULL DEFAULT 0,
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL,
      deleted_at TEXT,
      sync_version INTEGER NOT NULL DEFAULT 1
    );
    ''',
    '''
    CREATE TABLE IF NOT EXISTS projects (
      id TEXT PRIMARY KEY,
      area_id TEXT REFERENCES areas(id) ON DELETE SET NULL,
      title TEXT NOT NULL,
      notes TEXT NOT NULL DEFAULT '',
      status TEXT NOT NULL DEFAULT 'open',
      schedule_bucket TEXT NOT NULL DEFAULT 'anytime',
      start_date TEXT,
      deadline TEXT,
      completed_at TEXT,
      trashed_at TEXT,
      sort_order INTEGER NOT NULL DEFAULT 0,
      is_repeating_template INTEGER NOT NULL DEFAULT 0,
      repeating_template_id TEXT,
      recurrence_rule_json TEXT,
      recurrence_paused INTEGER NOT NULL DEFAULT 0,
      next_occurrence_date TEXT,
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL,
      deleted_at TEXT,
      sync_version INTEGER NOT NULL DEFAULT 1
    );
    ''',
    '''
    CREATE TABLE IF NOT EXISTS headings (
      id TEXT PRIMARY KEY,
      project_id TEXT NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
      title TEXT NOT NULL,
      collapsed INTEGER NOT NULL DEFAULT 0,
      archived INTEGER NOT NULL DEFAULT 0,
      sort_order INTEGER NOT NULL DEFAULT 0,
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL,
      deleted_at TEXT,
      sync_version INTEGER NOT NULL DEFAULT 1
    );
    ''',
    '''
    CREATE TABLE IF NOT EXISTS tasks (
      id TEXT PRIMARY KEY,
      title TEXT NOT NULL,
      notes TEXT NOT NULL DEFAULT '',
      status TEXT NOT NULL DEFAULT 'open',
      area_id TEXT REFERENCES areas(id) ON DELETE SET NULL,
      project_id TEXT REFERENCES projects(id) ON DELETE SET NULL,
      heading_id TEXT REFERENCES headings(id) ON DELETE SET NULL,
      schedule_bucket TEXT NOT NULL DEFAULT 'inbox',
      start_date TEXT,
      reminder_at TEXT,
      reminder_snoozed_until TEXT,
      additional_reminders_json TEXT,
      snooze_options_json TEXT,
      deadline TEXT,
      estimated_minutes INTEGER,
      completed_at TEXT,
      trashed_at TEXT,
      logged_at TEXT,
      sort_order INTEGER NOT NULL DEFAULT 0,
      today_sort_order INTEGER NOT NULL DEFAULT 0,
      is_repeating_template INTEGER NOT NULL DEFAULT 0,
      repeating_template_id TEXT,
      recurrence_rule_json TEXT,
      recurrence_paused INTEGER NOT NULL DEFAULT 0,
      next_occurrence_date TEXT,
      recurrence_exception_date TEXT,
      ai_metadata_json TEXT,
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL,
      deleted_at TEXT,
      sync_version INTEGER NOT NULL DEFAULT 1
    );
    ''',
    '''
    CREATE TABLE IF NOT EXISTS checklist_items (
      id TEXT PRIMARY KEY,
      task_id TEXT NOT NULL REFERENCES tasks(id) ON DELETE CASCADE,
      title TEXT NOT NULL,
      completed INTEGER NOT NULL DEFAULT 0,
      canceled INTEGER NOT NULL DEFAULT 0,
      sort_order INTEGER NOT NULL DEFAULT 0,
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL,
      deleted_at TEXT,
      sync_version INTEGER NOT NULL DEFAULT 1
    );
    ''',
    '''
    CREATE TABLE IF NOT EXISTS tags (
      id TEXT PRIMARY KEY,
      name TEXT NOT NULL,
      parent_id TEXT REFERENCES tags(id) ON DELETE SET NULL,
      shortcut TEXT,
      sort_order INTEGER NOT NULL DEFAULT 0,
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL,
      deleted_at TEXT,
      sync_version INTEGER NOT NULL DEFAULT 1
    );
    ''',
    '''
    CREATE TABLE IF NOT EXISTS task_tags (
      task_id TEXT NOT NULL REFERENCES tasks(id) ON DELETE CASCADE,
      tag_id TEXT NOT NULL REFERENCES tags(id) ON DELETE CASCADE,
      PRIMARY KEY (task_id, tag_id)
    );
    ''',
    '''
    CREATE TABLE IF NOT EXISTS project_tags (
      project_id TEXT NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
      tag_id TEXT NOT NULL REFERENCES tags(id) ON DELETE CASCADE,
      PRIMARY KEY (project_id, tag_id)
    );
    ''',
    '''
    CREATE TABLE IF NOT EXISTS area_tags (
      area_id TEXT NOT NULL REFERENCES areas(id) ON DELETE CASCADE,
      tag_id TEXT NOT NULL REFERENCES tags(id) ON DELETE CASCADE,
      PRIMARY KEY (area_id, tag_id)
    );
    ''',
    '''
    CREATE TABLE IF NOT EXISTS calendar_sources (
      id TEXT PRIMARY KEY,
      provider TEXT NOT NULL,
      display_name TEXT NOT NULL,
      enabled INTEGER NOT NULL DEFAULT 1,
      config_json TEXT,
      selected_calendar_ids_json TEXT NOT NULL DEFAULT '[]',
      last_synced_at TEXT,
      last_error TEXT
    );
    ''',
    '''
    CREATE TABLE IF NOT EXISTS calendar_events (
      id TEXT PRIMARY KEY,
      source_id TEXT NOT NULL REFERENCES calendar_sources(id) ON DELETE CASCADE,
      external_id TEXT NOT NULL,
      calendar_name TEXT NOT NULL DEFAULT '',
      color_hex TEXT,
      title TEXT NOT NULL,
      start_at TEXT NOT NULL,
      end_at TEXT NOT NULL,
      all_day INTEGER NOT NULL DEFAULT 0,
      location TEXT,
      notes TEXT
    );
    ''',
    '''
    CREATE TABLE IF NOT EXISTS app_settings (
      key TEXT PRIMARY KEY,
      value TEXT NOT NULL
    );
    ''',
    '''
    CREATE TABLE IF NOT EXISTS tombstones (
      entity_type TEXT NOT NULL,
      entity_id TEXT NOT NULL,
      deleted_at TEXT NOT NULL,
      PRIMARY KEY (entity_type, entity_id)
    );
    ''',
    'CREATE INDEX IF NOT EXISTS idx_tasks_bucket ON tasks(schedule_bucket, status, deleted_at);',
    'CREATE INDEX IF NOT EXISTS idx_tasks_project ON tasks(project_id, heading_id, sort_order);',
    'CREATE INDEX IF NOT EXISTS idx_tasks_area ON tasks(area_id, sort_order);',
    'CREATE INDEX IF NOT EXISTS idx_tasks_start_date ON tasks(start_date, status);',
    'CREATE INDEX IF NOT EXISTS idx_tasks_deadline ON tasks(deadline, status);',
    'CREATE INDEX IF NOT EXISTS idx_tasks_template ON tasks(repeating_template_id);',
    'CREATE INDEX IF NOT EXISTS idx_projects_area ON projects(area_id, sort_order);',
    'CREATE INDEX IF NOT EXISTS idx_calendar_events_range ON calendar_events(source_id, start_at, end_at);',
  ];
}
