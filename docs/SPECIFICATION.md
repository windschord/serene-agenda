# Serene Agenda 仕様・アーキテクチャ設計書

Things 3（v3.26・2026年12月時点）を参考に、**Node.js / npm / WebView 完全ゼロ** の **Flutter / Dart 単一スタック** で構築した、Windows / macOS 対応の **AIネイティブ GTD デスクトップアプリ** の仕様書です。

---

## 1. Things 3（v3.26）機能パリティ表

| 領域 | Things 3（v3.26） | Serene Agenda の実装 |
| :--- | :--- | :--- |
| 階層構造 | Areas / Projects / Headings / To-Dos / Checklists / 階層タグ | 同等実装。Area・Project からのタグ継承、子タグを含む階層フィルタ対応 |
| 進捗表示 | サイドバー & ヘッダーの円形プログレスパイ | `ProgressPie` (`CustomPainter`) で完了/総数（キャンセル除外）を表示 |
| 組み込みビュー | Inbox / Today (+ This Evening) / Upcoming / Anytime / Someday / Logbook / Trash / Repeating | 同等実装。Today のプロジェクト別グループ切替対応 |
| 日付モデル | When（開始日）と Deadline（締切）の分離・日本語自然言語入力 | `LocalDate`（タイムゾーン非依存 `YYYY-MM-DD`）＋日英 `NaturalDateParser` |
| 定期スケジュール (v3.23+) | `Regularly` / `After Completion`、締切の事前表示（`daysEarlier`）、早期完了、例外移動 vs ルール更新、前倒し生成、定期PJ | `RecurrenceEngine` で完全実装 |
| リマインダー | `When` に紐づく時刻通知・スヌーズ | `flutter_local_notifications`（macOS/Windows/Linux）＋30秒ポーリング＋スヌーズ（15分/1時間/明日9:00） |
| カレンダー連携 | Apple Calendar 読み取り専用ミラー | **macOS**: Swift `EventKit` (`EKEventStore`) 直取得<br>**Windows**: Microsoft Graph API（OAuth 2.0 PKCE）＋ ICS購読URL / ローカル `.ics` / CalDAV |
| Markdownメモ | `**太字**` / `*斜体*` / `::強調::` / `- 箇条書き` | `MarkdownNoteEditor`（インライン編集＋プレビュー切替） |
| クイック操作 | Quick Find / Quick Entry / ショートカット | `Cmd/Ctrl+K` 検索、`Cmd/Ctrl+N` クイック追加＋ブレインダンプ、`Cmd/Ctrl+1..6`、`Cmd/Ctrl+S`、`Cmd/Ctrl+Shift+A` |
| AI / MCP (v3.26+) | 外部 AI 用 Local / Cloud MCP Server | **アプリ内蔵 AI-Native GTD**（Inbox整理・ブレインダンプ分解・PJ分解・日次計画・週次レビュー）＋ **ローカル MCP サーバー（stdio バイナリ & 任意HTTP）** |

---

## 2. セキュリティアーキテクチャ（なぜ Node.js 不使用か）

- **サプライチェーン攻撃面の最小化**: Electron および標準 Tauri（Vite/React）が依存する Node.js / npm エコシステム（`node_modules` / `postinstall` 任意コード実行リスク）を完全に排除。
- **WebView 不使用**: OSネイティブ AOT コンパイルバイナリ（Flutter Engine + Dart VM AOT）。
- **データベース暗号化**: `sqlite3` + `sqlcipher_flutter_libs`（**AES-256**）。起動時に `PRAGMA cipher_version;` で暗号化ライブラリの存在を検証し、`requireEncryption: true` では平文フォールバックを拒否（開発ホスト等で未ロードの場合のみ明示的ステータス表示）。
- **秘密情報分離**: 256-bit DB鍵、LLM APIキー（Claude / OpenAI / Gemini）、OAuthトークン、CalDAVパスワード、MCP Bearerトークンは **SQLite の `app_settings` には一切保存せず**、`flutter_secure_storage` 経由で macOS Keychain / Windows Credential Manager / Linux libsecret のみに保存。
- **ローカル MCP HTTP サーバーの防御**:
  - 既定 **OFF**
  - `127.0.0.1`（ループバック）限定バインド
  - `Authorization: Bearer <token>` 定数時間比較
  - 非ローカル `Origin` ヘッダ拒否（DNS Rebinding / CSRF 対策）
- **SQL 安全性**: すべてプリペアドステートメント使用。Windows/Linux の `sqlcipher_flutter_libs`（`SQLITE_DQS=0`）互換のため SQL 文字列リテラルは単一引用符 `'...'` に統一。

---

## 3. データモデル（将来同期対応設計）

全エンティティは **UUID v4 主キー**、`created_at` / `updated_at`（UTC ISO-8601）、`deleted_at`（ソフトデリート）、`sync_version`、`tombstones` テーブルを備え、将来の CRDT / 差分クラウド同期を後付けしやすい設計です。

主要テーブル: `areas`, `projects`, `headings`, `tasks`, `checklist_items`, `tags`, `task_tags`, `project_tags`, `area_tags`, `calendar_sources`, `calendar_events`, `app_settings`, `tombstones`。

---

## 4. 定期スケジュール状態遷移（Things 3.23 準拠）

1. **`Regularly`（固定スケジュール）**
   - 毎日 / 毎週（複数曜日指定可） / 毎月（日付・月末・第N曜日） / 毎年（うるう年クランプ対応）。
   - `appearDate = nominalDate - daysEarlier`。`appearDate <= today` になるとコピーを生成。`addDeadline = true` なら `deadline = nominalDate`。
   - **早期完了**: コピーだけ完了状態にし、親テンプレートの次回予定日は変えない。
   - **日付変更**: `RescheduleRepeatingDialog` で **「今回のみ変更（例外）」**（`recurrence_exception_date` を記録）か **「定期ルールを更新」**（親テンプレートの曜日/日付/次回日を書き換え）を選択。
2. **`After Completion`（完了後）**
   - 未完了コピーは常に最大1件のみ保持。完了日時 `completedAt` を基準に次回日付を計算。
3. **定期プロジェクト**
   - 見出し・タスク・チェックリスト一式を丸ごと複製して新規プロジェクトを生成。

---

## 5. OS別カレンダー同期アーキテクチャ

- **macOS (`EventKitBridge`)**:
  - `macos/Runner/MainFlutterWindow.swift` に内蔵した Swift クラスが `EKEventStore` へ直接アクセス（MethodChannel: `dev.windschord.serene_agenda/eventkit`）。
  - macOS 14+ の `requestFullAccessToEvents` と macOS 13 互換の `requestAccess(to: .event)` の両方に対応。
- **Windows（新しい Outlook for Windows 対応）**:
  - 旧 UWP「Windows メール＆カレンダー」は 2024 年末で終了しており、新しい Outlook にはローカル予定取得用の公式 OS API が存在しないため、**Microsoft Graph API（OAuth 2.0 PKCE S256 + `127.0.0.1` 一時ループバック）** を実装。
  - Microsoft アカウント不要の手段として **ICS 購読URL / ローカル `.ics`（RRULE / EXDATE 展開対応） / CalDAV (`REPORT calendar-query`)** も標準搭載。

---

## 6. AIネイティブ GTD & ローカル MCP ツール一覧

### LLM バックエンド
- **オフライン・ローカル解析**（既定・APIキー不要・通信ゼロ）
- **Anthropic Claude**（BYOK）
- **OpenAI / 互換API**（BYOK・`baseUrl` 変更可）
- **Google Gemini**（BYOK）
- **Ollama**（ローカル LLM・既定 `http://127.0.0.1:11434`）

### MCP ツール（`serene-agenda-mcp` / JSON-RPC 2.0）
`list_view`, `list_areas`, `list_projects`, `get_project_detail`, `search_tasks`, `create_task`, `update_task`, `complete_task`, `cancel_task`, `move_task`, `create_project_with_plan`, `list_calendar_events`, `get_gtd_review_summary`。
