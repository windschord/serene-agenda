package spec

// Serene Agenda 要求・ユーザーストーリー正本（CUE）。
// docs/requirements/requirements.yaml は cue export ./spec --out yaml の生成物のため手編集しない。

stories: [
	// --- 階層構造・スマートリスト・タスク管理 ---
	{
		id:      "US-001"
		as_a:    "GTDを実践するデスクトップユーザー"
		i_want:  "エリア・プロジェクト・見出し・タスク・チェックリスト・階層タグで作業を整理し、進捗を一目で把握したい"
		so_that: "責任領域ごとの全体像と次の具体的な行動を迷わず管理できる"
		status:  "active"
	},
	{
		id:      "US-002"
		as_a:    "日々のタスクを高速に捕捉・処理するユーザー"
		i_want:  "スマートリスト・クイック検索・クイック追加・Markdownメモ・バックアップを活用したい"
		so_that: "思いついた作業を逃さず記録し、必要なビューとデータへすぐ到達できる"
		status:  "active"
	},
	// --- 日付モデル・定期スケジュール・リマインダー ---
	{
		id:      "US-003"
		as_a:    "期限と実行予定を厳密に管理するユーザー"
		i_want:  "開始日と締切を別々に扱い、日本語・英語の自然言語入力とスヌーズ付きリマインダーを使いたい"
		so_that: "タイムゾーン移動で日付がずれることなく、着手タイミングを逃さず動ける"
		status:  "active"
	},
	{
		id:      "US-004"
		as_a:    "習慣や定例業務を持つユーザー"
		i_want:  "定期スケジュールと完了後基準の定期ルール、および定期プロジェクト複製を使いたい"
		so_that: "繰り返し作業を毎回手入力せず、例外移動や前倒し完了にも対応できる"
		status:  "active"
	},
	// --- OS別カレンダー同期 ---
	{
		id:      "US-005"
		as_a:    "macOSまたはWindowsで予定とタスクを併用するユーザー"
		i_want:  "既存のカレンダー予定を読み取り専用でアプリ内に表示したい"
		so_that: "空き時間を踏まえて無理のない日次計画を立てられる"
		status:  "active"
	},
	// --- AIネイティブGTD・ローカルMCPサーバー ---
	{
		id:      "US-006"
		as_a:    "GTDの整理と計画をAIに支援してほしいユーザー"
		i_want:  "オフライン既定のまま、必要に応じてBYOKやローカルLLMを選び、Inbox整理・分解・日次計画・週次レビューを実行したい"
		so_that: "プライバシーを保ちつつ認知負荷を下げて計画と振り返りを継続できる"
		status:  "active"
	},
	{
		id:      "US-007"
		as_a:    "外部AIデスクトップクライアントを利用するユーザー"
		i_want:  "安全なローカルMCPサーバー経由でタスク・プロジェクト・カレンダーを参照および操作したい"
		so_that: "普段使うAI環境から自分のタスク管理データを一貫して扱える"
		status:  "active"
	},
	// --- プラットフォーム・セキュリティ・データ構造制約 ---
	{
		id:      "US-008"
		as_a:    "サプライチェーンリスクとデータ漏洩を重視するデスクトップユーザー"
		i_want:  "Node.jsやWebViewを含まない暗号化ローカルファーストアプリとしてmacOSとWindowsで利用したい"
		so_that: "外部依存の攻撃面と情報流出リスクを抑えて安心してタスクを預けられる"
		status:  "active"
	},
	// --- 多言語UI・グローバル操作・視覚的識別とブランディング ---
	{
		id:      "US-009"
		as_a:    "複数言語環境や他アプリと並行してデスクトップで作業するユーザー"
		i_want:  "UI表示言語の切り替え、OS全体のグローバルホットキーによる即時呼び出し、色やアイコンによる視覚的な識別、および独自のアプリアイコンを利用したい"
		so_that: "使用言語や前面アプリに制約されず、視認性と一貫性のあるデスクトップ体験でタスク管理を継続できる"
		status:  "active"
	},
]

requirements: [
	// --- 階層構造・スマートリスト・タスク管理 ---
	{
		id:        "REQ-0001"
		title:     "GTD階層構造と階層タグ継承"
		statement: "タスク・プロジェクト・エリアを管理する時、システムはエリア・プロジェクト・見出し・タスク・チェックリストの階層と、親タグを含む階層タグ絞り込みおよびエリア・プロジェクトからのタグ継承を提供しなければならない"
		type:      "functional"
		status:    "active"
		priority:  "must"
		stories:   ["US-001"]
		rationale: {
			why:        "責任領域から最小実行単位までの見通しを保ち、タグ絞り込みの漏れを防ぐため"
			source:     "docs/SPECIFICATION.md（初期実装からの抽出）"
			decided_at: "2026-12-28"
		}
		terms: ["エリア", "プロジェクト", "見出し", "タスク", "チェックリスト", "階層タグ"]
		tags:  ["tasks"]
		verification: [
			{
				kind: "test"
				ref:  "packages/serene_agenda_core/test/repository_test.dart::Project progress excludes canceled tasks and supports headings and tag inheritance"
			},
			{
				kind: "test"
				ref:  "packages/serene_agenda_app/test/widget_test.dart::Sidebar navigation switches views and opens Project detail with headings"
			},
		]
	},
	{
		id:        "REQ-0002"
		title:     "プロジェクト進捗の円形プログレス表示"
		statement: "プロジェクトを表示する時、システムはキャンセル済みタスクを分母・分子から除外した完了数と総数の比率を円形プログレスパイとしてサイドバーとヘッダーに描画しなければならない"
		type:      "functional"
		status:    "active"
		priority:  "should"
		stories:   ["US-001"]
		rationale: {
			why:        "中止した作業によって達成率が歪まず、残作業に対する正確な進捗を把握するため"
			source:     "docs/SPECIFICATION.md（初期実装からの抽出）"
			decided_at: "2026-12-28"
		}
		terms: ["プロジェクト", "タスク"]
		tags:  ["tasks", "ui"]
		verification: [
			{
				kind: "test"
				ref:  "packages/serene_agenda_core/test/repository_test.dart::Project progress excludes canceled tasks and supports headings and tag inheritance"
			},
			{
				kind: "test"
				ref:  "packages/serene_agenda_app/test/widget_test.dart::Expanding TaskCard allows adding checklist item and completing task"
			},
		]
	},
	{
		id:        "REQ-0003"
		title:     "組み込みスマートリストとToday表示切替"
		statement: "一覧ビューを表示する時、システムはInbox・Today（今夜区分を含む）・Upcoming・Anytime・Someday・Logbook・Trash・Repeatingのスマートリストを提供し、Todayではプロジェクト別グループ表示へ切り替え可能にしなければならない"
		type:      "functional"
		status:    "active"
		priority:  "must"
		stories:   ["US-002"]
		rationale: {
			why:        "GTDの収集・整理・今日実行・将来保留・振り返りの各段階へ即時アクセスするため"
			source:     "docs/SPECIFICATION.md（初期実装からの抽出）"
			decided_at: "2026-12-28"
		}
		terms: ["スマートリスト", "タスク", "プロジェクト"]
		tags:  ["tasks"]
		verification: [
			{
				kind: "test"
				ref:  "packages/serene_agenda_core/test/repository_test.dart::Smart lists follow GTD semantics (Today, This Evening, Deadline, Anytime, Someday)"
			},
			{
				kind: "test"
				ref:  "packages/serene_agenda_app/test/widget_test.dart::Today view displays seeded calendar events, daytime tasks, and This Evening"
			},
		]
	},
	{
		id:        "REQ-0004"
		title:     "Markdownメモ編集とプレビュー切替"
		statement: "タスクまたはプロジェクトのメモを編集する時、システムは太字・斜体・強調（`::強調::`）・箇条書きのMarkdown書式のインライン編集とプレビュー切替を提供しなければならない"
		type:      "functional"
		status:    "active"
		priority:  "should"
		stories:   ["US-002"]
		rationale: {
			why:        "作業背景や手順の要点を視認性を保って記録し、別エディタへの移動を減らすため"
			source:     "docs/SPECIFICATION.md（初期実装からの抽出）"
			decided_at: "2026-12-28"
		}
		terms: ["タスク", "プロジェクト"]
		tags:  ["tasks", "ui"]
		verification: [
			{
				kind: "test"
				ref:  "packages/serene_agenda_app/test/markdown_note_editor_test.dart::MarkdownNoteEditor renders bold, italic, highlight, and bullets in preview"
			},
			{
				kind: "test"
				ref:  "packages/serene_agenda_app/test/markdown_note_editor_test.dart::MarkdownNoteEditor toggles between preview and edit mode and notifies onChanged"
			},
			{
				kind: "test"
				ref:  "packages/serene_agenda_app/test/markdown_note_editor_test.dart::MarkdownNoteEditor handles empty text and unclosed markers gracefully"
			},
		]
	},
	{
		id:        "REQ-0005"
		title:     "クイック検索（Quick Find）"
		statement: "ユーザーがクイック検索（`Cmd/Ctrl+K` または `Cmd/Ctrl+F`）を実行した時、システムはタスク・メモ・チェックリスト・見出し・プロジェクト・エリア・タグを横断検索して該当先へ遷移しなければならない"
		type:      "functional"
		status:    "active"
		priority:  "must"
		stories:   ["US-002"]
		rationale: {
			why:        "タスク総数が増加してもキーボード操作のみで対象項目へ到達するため"
			source:     "docs/SPECIFICATION.md（初期実装からの抽出）"
			decided_at: "2026-12-28"
		}
		terms: ["タスク", "チェックリスト", "見出し", "プロジェクト", "エリア", "階層タグ"]
		tags:  ["tasks", "ui"]
		verification: [
			{
				kind: "test"
				ref:  "packages/serene_agenda_core/test/repository_test.dart::Quick Find searches tasks, notes, checklists, headings, projects, areas, tags"
			},
			{
				kind: "test"
				ref:  "packages/serene_agenda_app/test/widget_test.dart::QuickEntryDialog creates a task and QuickFindDialog navigates to a project"
			},
		]
	},
	{
		id:        "REQ-0006"
		title:     "クイック追加とキーボードショートカット"
		statement: "ユーザーがキーボードショートカット（`Cmd/Ctrl+N`・`Cmd/Ctrl+S`・`Cmd/Ctrl+Shift+A`・`Cmd/Ctrl+1..6`・`Esc`）を入力した時、システムはクイック追加（ブレインダンプを含む）・開始日とリマインダー設定・AIアシスタント開閉・スマートリスト切替・カード閉じを実行しなければならない"
		type:      "functional"
		status:    "active"
		priority:  "must"
		stories:   ["US-002"]
		rationale: {
			why:        "マウス操作を挟まずに思考の捕捉と画面遷移を完結させるため"
			source:     "README.md / home_shell.dart（初期実装からの抽出）"
			decided_at: "2026-12-28"
		}
		terms: ["タスク", "開始日", "リマインダー", "スマートリスト"]
		tags:  ["tasks", "ui"]
		verification: [
			{
				kind: "test"
				ref:  "packages/serene_agenda_app/test/widget_test.dart::QuickEntryDialog creates a task and QuickFindDialog navigates to a project"
			},
		]
	},
	{
		id:        "REQ-0007"
		title:     "ゴミ箱・復元・完全削除とLogbook"
		statement: "タスクを削除・復元・完了した時、システムはゴミ箱への退避・復元・ゴミ箱を空にする完全削除および完了履歴のLogbook記録を実行しなければならない"
		type:      "functional"
		status:    "active"
		priority:  "must"
		stories:   ["US-002"]
		rationale: {
			why:        "誤削除からの復旧可能性と、完了済み作業の振り返り記録を両立するため"
			source:     "docs/SPECIFICATION.md（初期実装からの抽出）"
			decided_at: "2026-12-28"
		}
		terms: ["タスク", "スマートリスト"]
		tags:  ["tasks"]
		verification: [
			{
				kind: "test"
				ref:  "packages/serene_agenda_core/test/repository_test.dart::Trash, restore, emptyTrash, and logbook work properly"
			},
		]
	},
	{
		id:        "REQ-0008"
		title:     "JSONバックアップ復元とMarkdownエクスポート"
		statement: "ユーザーがバックアップまたはエクスポートを実行した時、システムは全データを往復復元可能なJSON形式で書き出し・読み込みでき、閲覧用のMarkdown形式で出力しなければならない"
		type:      "functional"
		status:    "active"
		priority:  "should"
		stories:   ["US-002"]
		rationale: {
			why:        "ローカルファースト運用におけるデータ保全と、特定アプリへのロックイン回避のため"
			source:     "ai_mcp_export_test.dart（初期実装からの抽出）"
			decided_at: "2026-12-28"
		}
		terms: ["タスク", "プロジェクト"]
		tags:  ["tasks", "export"]
		verification: [
			{
				kind: "test"
				ref:  "packages/serene_agenda_core/test/ai_mcp_export_test.dart::ExportService round-trips JSON backup and produces Markdown export"
			},
		]
	},
	// --- 日付モデル・定期スケジュール・リマインダー ---
	{
		id:        "REQ-0009"
		title:     "開始日と締切の分離および日英自然言語入力"
		statement: "ユーザーが日付・時刻を入力する時、システムは開始日と締切をタイムゾーン非依存の`YYYY-MM-DD`形式で分離保持し、日本語および英語の自然言語表現を開始日・時刻へ解析しなければならない"
		type:      "functional"
		status:    "active"
		priority:  "must"
		stories:   ["US-003"]
		rationale: {
			why:        "移動や時差による日付ずれを防ぎ、着手予定と最終期日を混同せずに計画するため"
			source:     "docs/SPECIFICATION.md（初期実装からの抽出）"
			decided_at: "2026-12-28"
		}
		terms: ["開始日", "締切", "タスク"]
		tags:  ["schedule", "nlp"]
		verification: [
			{
				kind: "test"
				ref:  "packages/serene_agenda_core/test/nlp_test.dart::Japanese relative dates and times parse accurately"
			},
			{
				kind: "test"
				ref:  "packages/serene_agenda_core/test/nlp_test.dart::English relative dates and times parse accurately"
			},
			{
				kind: "test"
				ref:  "packages/serene_agenda_app/test/widget_test.dart::WhenPopoverDialog previews Japanese natural language and returns start date and reminder"
			},
		]
	},
	{
		id:        "REQ-0010"
		title:     "定期的（Regularly）ルールと事前表示"
		statement: "定期的ルールを持つテンプレートを評価する時、システムは毎日・複数曜日指定・月末・第N曜日・うるう年補正の次回日を算出し、`appearDate = nominalDate - daysEarlier`が今日以前であればコピーを生成して、`addDeadline`が有効な場合は締切に`nominalDate`を設定しなければならない"
		type:      "functional"
		status:    "active"
		priority:  "must"
		stories:   ["US-004"]
		rationale: {
			why:        "月末や祝日近辺の定例業務を期日前に余裕を持ってTodayへ出現させるため"
			source:     "docs/SPECIFICATION.md（初期実装からの抽出）"
			decided_at: "2026-12-28"
		}
		terms: ["定期ルール", "締切", "タスク"]
		tags:  ["schedule", "recurrence"]
		verification: [
			{
				kind: "test"
				ref:  "packages/serene_agenda_core/test/recurrence_test.dart::computeNextNominalDate handles multi-weekday weekly, month-end, nth-weekday, and leap years"
			},
			{
				kind: "test"
				ref:  "packages/serene_agenda_core/test/recurrence_test.dart::daysEarlier spawns copy early with deadline set to nominal date and reminder time"
			},
		]
	},
	{
		id:        "REQ-0011"
		title:     "完了後（After Completion）定期ルール"
		statement: "完了後基準の定期ルールを持つテンプレートを処理する時、システムは未完了コピーを同時に最大1件のみ保持し、完了日時を基準に次回予定日を計算しなければならない"
		type:      "functional"
		status:    "active"
		priority:  "must"
		stories:   ["US-004"]
		rationale: {
			why:        "掃除や点検のように実施間隔を保ちたいタスクが未完了のまま増殖するのを防ぐため"
			source:     "docs/SPECIFICATION.md（初期実装からの抽出）"
			decided_at: "2026-12-28"
		}
		terms: ["定期ルール", "タスク"]
		tags:  ["schedule", "recurrence"]
		verification: [
			{
				kind: "test"
				ref:  "packages/serene_agenda_core/test/recurrence_test.dart::afterCompletion creates single copy and advances next date from completion date"
			},
		]
	},
	{
		id:        "REQ-0012"
		title:     "早期完了・例外移動・ルール更新の制御"
		statement: "定期的ルールから生成されたコピーを早期完了または日付変更する時、システムは早期完了で親テンプレートの次回予定日を変更せず、日付変更時には「今回のみ変更（例外）」と「定期ルールを更新」の選択肢を提示しなければならない"
		type:      "functional"
		status:    "active"
		priority:  "must"
		stories:   ["US-004"]
		rationale: {
			why:        "一時的な予定変更が将来の定期リズムを意図せず破壊する事態を防ぐため"
			source:     "docs/SPECIFICATION.md（初期実装からの抽出）"
			decided_at: "2026-12-28"
		}
		terms: ["定期ルール", "タスク"]
		tags:  ["schedule", "recurrence"]
		verification: [
			{
				kind: "test"
				ref:  "packages/serene_agenda_core/test/recurrence_test.dart::Rescheduling regular repeating copy supports Make Exception vs Update Rule"
			},
			{
				kind: "test"
				ref:  "packages/serene_agenda_app/test/widget_test.dart::RescheduleRepeatingDialog returns Make Exception or Update Rule"
			},
		]
	},
	{
		id:        "REQ-0013"
		title:     "定期プロジェクトの一括複製"
		statement: "定期プロジェクトの生成条件を満たした時、システムは親テンプレートの見出し・タスク・チェックリスト一式を複製して新規プロジェクトを作成しなければならない"
		type:      "functional"
		status:    "active"
		priority:  "should"
		stories:   ["US-004"]
		rationale: {
			why:        "月次決算や週次リリース手順のような複数ステップの定例作業を再構築せずに開始するため"
			source:     "docs/SPECIFICATION.md（初期実装からの抽出）"
			decided_at: "2026-12-28"
		}
		terms: ["定期ルール", "プロジェクト", "見出し", "タスク", "チェックリスト"]
		tags:  ["schedule", "recurrence"]
		verification: [
			{
				kind: "test"
				ref:  "packages/serene_agenda_core/test/recurrence_test.dart::Repeating project clones headings, tasks, and checklists"
			},
		]
	},
	{
		id:        "REQ-0014"
		title:     "30秒ポーリングのリマインダー通知とスヌーズ"
		statement: "リマインダー時刻が設定されたタスクを監視する時、システムは30秒間隔で期限到来を判定してOSローカル通知を発行し、15分後・1時間後・翌日9:00のスヌーズ設定時刻まで再通知を抑止しなければならない"
		type:      "functional"
		status:    "superseded"
		priority:  "must"
		stories:   ["US-003"]
		rationale: {
			why:         "開始時刻を逃さずに通知しつつ、今すぐ着手できない場合は意図的に再通知させるため"
			retired_why: "タスクごとの複数リマインダー時刻とカスタムスヌーズ候補・OSネイティブ通知アクションへ拡張するため REQ-0027・REQ-0028 に置換（2026-12-29 ユーザー承認済み）"
			source:      "docs/SPECIFICATION.md / notification_service.dart（初期実装からの抽出）"
			decided_at:  "2026-12-28"
		}
		terms: ["リマインダー", "開始日", "タスク"]
		tags:  ["schedule", "notifications"]
		measures: [
			{
				subject: "schedule.reminder.poll_interval"
				op:      "=="
				value:   30
				unit:    "s"
			},
		]
		verification: [
			{
				kind: "test"
				ref:  "packages/serene_agenda_core/test/repository_test.dart::Reminders respect snooze timestamps"
			},
			{
				kind:            "manual"
				ref:             "デスクトップ実機でのローカル通知表示とスヌーズアクション確認"
				method:          "device"
				last_verified:   "2026-12-29"
				verified_by:     "Toshiki Hayashi"
				verified_digest: "34932bf407e3"
			},
		]
	},
	// --- OS別カレンダー同期 ---
	{
		id:        "REQ-0015"
		title:     "macOS EventKit読み取り専用ミラー"
		statement: "macOS上でAppleカレンダー同期が要求された時、システムはSwiftのEventKitブリッジ（`dev.windschord.serene_agenda/eventkit`）経由でmacOS 14以降の`requestFullAccessToEvents`とmacOS 13互換の`requestAccess`の両方を用いて権限を取得し、カレンダーイベントを読み取り専用で同期しなければならない"
		type:      "functional"
		status:    "active"
		priority:  "must"
		stories:   ["US-005"]
		rationale: {
			why:        "macOS標準カレンダーの予定を外部クラウドへ送信せずにローカル完結で参照するため"
			source:     "docs/SPECIFICATION.md / MainFlutterWindow.swift（初期実装からの抽出）"
			decided_at: "2026-12-28"
		}
		asserts: [
			{
				key:   "calendar.provider"
				value: "eventkit"
			},
		]
		terms: ["カレンダーイベント"]
		tags:  ["calendar", "macos"]
		verification: [
			{
				kind:            "manual"
				ref:             "macOS実機でのAppleカレンダー権限許可と予定表示確認"
				method:          "device"
				last_verified:   "2026-12-29"
				verified_by:     "Toshiki Hayashi"
				verified_digest: "9aabb01b3090"
			},
		]
	},
	{
		id:        "REQ-0016"
		title:     "Windows向けMicrosoft Graph OAuth 2.0 PKCE連携"
		statement: "Windows環境で新しいOutlookカレンダーと同期する時、システムはMicrosoft Graph APIとOAuth 2.0 PKCE（S256）および`127.0.0.1`の一時ループバックサーバーを用いて認証し、カレンダーイベントを読み取り専用で取得しなければならない"
		type:      "functional"
		status:    "active"
		priority:  "must"
		stories:   ["US-005"]
		rationale: {
			why:        "新しいOutlook for Windowsにはローカル予定取得用の公式OS APIが存在せず、PKCEで安全に認証する必要があるため"
			source:     "docs/SPECIFICATION.md / microsoft_graph_provider.dart（初期実装からの抽出）"
			decided_at: "2026-12-28"
		}
		asserts: [
			{
				key:   "calendar.provider"
				value: "microsoft_graph"
			},
		]
		terms: ["カレンダーイベント"]
		tags:  ["calendar", "windows"]
		verification: [
			{
				kind: "test"
				ref:  "packages/serene_agenda_core/test/calendar_test.dart::MicrosoftGraphCalendarProvider handles PKCE, listCalendars, and calendarView pagination"
			},
		]
	},
	{
		id:        "REQ-0017"
		title:     "ICS購読・ローカルファイルおよびCalDAV連携"
		statement: "ユーザーがMicrosoftアカウントを使わずに外部カレンダーを登録した時、システムはICS購読URL・ローカル`.ics`ファイル（折り畳み・エスケープ・終日予定・`RRULE`・`EXDATE`展開に対応）およびCalDAV（`REPORT calendar-query`）からカレンダーイベントを読み取り専用で取り込まなければならない"
		type:      "functional"
		status:    "active"
		priority:  "should"
		stories:   ["US-005"]
		rationale: {
			why:        "Google・iCloud・Nextcloud等の多様なカレンダーや閉域利用をベンダーロックインなしで支援するため"
			source:     "docs/SPECIFICATION.md / calendar_test.dart（初期実装からの抽出）"
			decided_at: "2026-12-28"
		}
		asserts: [
			{
				key:   "calendar.provider"
				value: "ics_caldav"
			},
		]
		terms: ["カレンダーイベント"]
		tags:  ["calendar"]
		verification: [
			{
				kind: "test"
				ref:  "packages/serene_agenda_core/test/calendar_test.dart::IcsParser handles folding, escaping, all-day events, RRULE, and EXDATE"
			},
			{
				kind: "test"
				ref:  "packages/serene_agenda_core/test/calendar_test.dart::CalDavCalendarProvider parses REPORT calendar-data XML"
			},
		]
	},
	// --- AIネイティブGTD・ローカルMCPサーバー ---
	{
		id:        "REQ-0018"
		title:     "アプリ内蔵AI-Native GTDワークフロー"
		statement: "ユーザーがAIアシスタントを起動した時、システムはInboxトリアージ・ブレインダンプ分解・プロジェクト分解・カレンダー空き時間連動の日次計画・週次レビュー診断の各ワークフローの提案を生成し、ユーザー確認後に適用しなければならない"
		type:      "functional"
		status:    "active"
		priority:  "must"
		stories:   ["US-006"]
		rationale: {
			why:        "単なるタスク置き場にとどまらず、GTDの整理・計画・振り返りの判断負荷を下げるため"
			source:     "docs/SPECIFICATION.md / ai_mcp_export_test.dart（初期実装からの抽出）"
			decided_at: "2026-12-28"
		}
		terms: ["タスク", "プロジェクト", "カレンダーイベント"]
		tags:  ["ai"]
		verification: [
			{
				kind: "test"
				ref:  "packages/serene_agenda_core/test/ai_mcp_export_test.dart::AiGtdService offline workflows triage inbox, clarify brain dump, plan today, and breakdown project"
			},
			{
				kind: "test"
				ref:  "packages/serene_agenda_app/test/widget_test.dart::AI Assistant drawer runs Inbox triage and applies proposal"
			},
		]
	},
	{
		id:        "REQ-0019"
		title:     "オフライン既定と選択可能なLLMプロバイダー"
		statement: "AI処理を実行する時、システムは既定でAPIキー不要かつ外部通信ゼロのオフラインローカル解析を使用し、ユーザー設定時のみAnthropic Claude・OpenAI互換API・Google Gemini・ローカルOllama（既定`http://127.0.0.1:11434`）へ接続しなければならない"
		type:      "functional"
		status:    "active"
		priority:  "must"
		stories:   ["US-006"]
		rationale: {
			why:        "外部送信を強制せず、利用者のセキュリティ方針やコストに応じて処理先を選べるようにするため"
			source:     "docs/SPECIFICATION.md / ollama_provider.dart（初期実装からの抽出）"
			decided_at: "2026-12-28"
		}
		asserts: [
			{
				key:   "ai.backend"
				value: "offline_byok_ollama"
			},
		]
		tags: ["ai", "privacy"]
		verification: [
			{
				kind: "test"
				ref:  "packages/serene_agenda_core/test/ai_mcp_export_test.dart::AiGtdService offline workflows triage inbox, clarify brain dump, plan today, and breakdown project"
			},
			{
				kind: "test"
				ref:  "packages/serene_agenda_core/test/ai_mcp_export_test.dart::Claude, OpenAI, Gemini, and Ollama providers parse fenced JSON responses"
			},
		]
	},
	{
		id:        "REQ-0020"
		title:     "ローカルstdio MCPサーバー（13ツール）"
		statement: "外部AIクライアントが`serene-agenda-mcp`へstdio経由で接続した時、システムはJSON-RPC 2.0プロトコルで`list_view`・`list_areas`・`list_projects`・`get_project_detail`・`search_tasks`・`create_task`・`update_task`・`complete_task`・`cancel_task`・`move_task`・`create_project_with_plan`・`list_calendar_events`・`get_gtd_review_summary`の13ツールを提供しなければならない"
		type:      "functional"
		status:    "active"
		priority:  "must"
		stories:   ["US-007"]
		rationale: {
			why:        "ネットワークポートを開かずにデスクトップAIクライアントからローカルタスクDBを安全に操作するため"
			source:     "docs/SPECIFICATION.md / mcp_server.dart（初期実装からの抽出）"
			decided_at: "2026-12-28"
		}
		terms: ["ローカルMCPサーバー", "タスク", "エリア", "プロジェクト", "カレンダーイベント"]
		tags:  ["mcp"]
		verification: [
			{
				kind: "test"
				ref:  "packages/serene_agenda_core/test/ai_mcp_export_test.dart::SereneAgendaMcpServer handles initialize, tools/list, create_task, and list_view"
			},
		]
	},
	{
		id:        "REQ-0021"
		title:     "任意ローカルHTTP MCPサーバーの防御制御"
		statement: "ローカルHTTP MCPサーバーを利用する時、システムは既定値を無効（OFF）とし、有効化時もバインド先を`127.0.0.1`に限定し、`Authorization: Bearer`トークンの定数時間比較による検証および非ローカル`Origin`ヘッダの拒否を行わなければならない"
		type:      "functional"
		status:    "active"
		priority:  "must"
		stories:   ["US-007"]
		rationale: {
			why:        "DNS Rebinding・CSRF・LAN上の第三者からの無認証操作を防止するため"
			source:     "docs/SPECIFICATION.md / mcp_http_server.dart（初期実装からの抽出）"
			decided_at: "2026-12-28"
		}
		terms: ["ローカルMCPサーバー"]
		tags:  ["mcp", "security"]
		verification: [
			{
				kind: "test"
				ref:  "packages/serene_agenda_core/test/ai_mcp_export_test.dart::SereneAgendaMcpHttpServer binds loopback, requires Bearer token, and blocks foreign Origin"
			},
		]
	},
	// --- プラットフォーム・セキュリティ・データ構造制約 ---
	{
		id:        "REQ-0022"
		title:     "Node.js・WebView不使用とFlutter/Dart単一スタック"
		statement: "macOSおよびWindows向けアプリとビルド成果物を構成する時、システムはNode.js・npm・WebViewに依存してはならず、FlutterとDartのネイティブAOTバイナリ（macOS SwiftおよびWindows C++の最小ブリッジを含む）で動作しなければならない"
		type:      "constraint"
		status:    "active"
		priority:  "must"
		stories:   ["US-008"]
		rationale: {
			why:        "npmエコシステムのサプライチェーン攻撃面およびWebViewの攻撃面を排除するため"
			source:     "ユーザー要求（初回リクエスト） / .github/workflows/build.yml"
			decided_at: "2026-12-28"
		}
		asserts: [
			{
				key:   "platform.target_os"
				value: "macos"
			},
			{
				key:   "platform.target_os"
				value: "windows"
			},
		]
		forbids: [
			{
				key:   "runtime.dependency"
				value: "nodejs"
			},
		]
		tags: ["platform", "security"]
		verification: [
			{
				kind: "test"
				ref:  "packages/serene_agenda_core/test/security_constraints_test.dart::REQ-0022 enforces zero Node.js/npm/WebView dependencies and native macOS/Windows CI builds"
			},
		]
	},
	{
		id:        "REQ-0023"
		title:     "SQLCipher AES-256暗号化と鍵形式検証"
		statement: "データベースを開く時、システムは`PRAGMA cipher_version;`でSQLCipherの存在を確認し、`requireEncryption`が真の場合は平文フォールバックを拒否し、64文字の16進数鍵以外の暗号鍵を拒否しなければならない"
		type:      "constraint"
		status:    "active"
		priority:  "must"
		stories:   ["US-008"]
		rationale: {
			why:        "端末紛失や他プロセスによるファイル読み取り時にタスク内容が平文露出しないようにするため"
			source:     "docs/SPECIFICATION.md / serene_agenda_database.dart（初期実装からの抽出）"
			decided_at: "2026-12-28"
		}
		tags: ["security", "storage"]
		verification: [
			{
				kind: "test"
				ref:  "packages/serene_agenda_core/test/repository_test.dart::SQLCipher key validation rejects malformed keys"
			},
		]
	},
	{
		id:        "REQ-0024"
		title:     "秘密情報のOSセキュアストレージ分離"
		statement: "DB暗号化鍵・LLM APIキー・OAuthトークン・CalDAVパスワード・MCP Bearerトークンを保存する時、システムはそれらをSQLiteの`app_settings`へ書き込んではならず、OSセキュアストレージ（macOS Keychain / Windows Credential Manager / Linux libsecret）のみに保存しなければならない"
		type:      "constraint"
		status:    "active"
		priority:  "must"
		stories:   ["US-008"]
		rationale: {
			why:        "バックアップやDBファイル共有経路から認証情報や暗号鍵が流出するリスクを遮断するため"
			source:     "docs/SPECIFICATION.md / secure_secret_store.dart（初期実装からの抽出）"
			decided_at: "2026-12-28"
		}
		tags: ["security", "storage"]
		verification: [
			{
				kind: "test"
				ref:  "packages/serene_agenda_core/test/security_constraints_test.dart::REQ-0024 rejects secret keys from app_settings while allowing non-secret settings"
			},
			{
				kind: "test"
				ref:  "packages/serene_agenda_core/test/security_constraints_test.dart::REQ-0024 static audit ensures all app_settings writes use non-secret keys only"
			},
			{
				kind: "test"
				ref:  "packages/serene_agenda_app/test/secure_secret_store_test.dart::REQ-0024 OsSecureSecretStore delegates read, write, and delete to FlutterSecureStorage"
			},
			{
				kind: "test"
				ref:  "packages/serene_agenda_app/test/secure_secret_store_test.dart::REQ-0024 SereneAgendaController stores CalDAV passwords, MCP tokens, and LLM API keys only in SecureSecretStore"
			},
		]
	},
	{
		id:        "REQ-0025"
		title:     "プリペアドステートメントと単一引用符リテラル統一"
		statement: "SQLクエリを発行する時、システムはプリペアドステートメントを使用し、`sqlcipher_flutter_libs`（`SQLITE_DQS=0`）互換のためSQL文字列リテラルを単一引用符で記述しなければならない"
		type:      "constraint"
		status:    "active"
		priority:  "must"
		stories:   ["US-008"]
		rationale: {
			why:        "SQLインジェクションを防止し、Windows/Linuxビルドで引用符解釈エラーが起きないようにするため"
			source:     "docs/SPECIFICATION.md / schema.dart（初期実装からの抽出）"
			decided_at: "2026-12-28"
		}
		tags: ["security", "storage"]
		verification: [
			{
				kind: "test"
				ref:  "packages/serene_agenda_core/test/security_constraints_test.dart::REQ-0025 static audit enforces single-quoted SQL literals and prepared statements across all SQL call sites"
			},
			{
				kind: "test"
				ref:  "packages/serene_agenda_core/test/security_constraints_test.dart::REQ-0025 runtime prepared statements resist SQL injection payloads"
			},
		]
	},
	{
		id:        "REQ-0026"
		title:     "将来同期対応のスキーマ構造"
		statement: "ローカルDBスキーマを定義する時、システムは主要エンティティへUUID v4主キー・UTC ISO-8601の`created_at`と`updated_at`・ソフトデリート用`deleted_at`を備え、`areas`・`projects`・`headings`・`tasks`・`checklist_items`・`tags`の6テーブルすべてへ`sync_version`を、削除追跡用に`tombstones`テーブルを保持しなければならない"
		type:      "constraint"
		status:    "active"
		priority:  "should"
		stories:   ["US-008"]
		rationale: {
			why:        "将来のCRDTまたは差分クラウド同期を大規模なスキーマ破壊なしに導入できるようにするため"
			source:     "docs/SPECIFICATION.md / schema.dart（2026-12-28 方針A承認済み）"
			decided_at: "2026-12-28"
		}
		terms: ["エリア", "プロジェクト", "見出し", "タスク", "チェックリスト", "階層タグ"]
		tags:  ["storage", "sync"]
		verification: [
			{
				kind: "test"
				ref:  "packages/serene_agenda_core/test/repository_test.dart::Schema v2 includes sync_version on all 6 core tables and increments on updates and soft deletes"
			},
			{
				kind: "test"
				ref:  "packages/serene_agenda_core/test/repository_test.dart::Opening legacy v1 DB migrates headings, checklist_items, and tags to sync_version idempotently"
			},
		]
	},
	{
		id:         "REQ-0027"
		title:      "タスクごとの複数リマインダー・自動再通知スケジュールと30秒ポーリング"
		statement:  "リマインダーが設定されたタスクを監視する時、システムはタスクごとに指定された複数の通知時刻（基準時刻に対する相対時間および絶対時刻の両方）を30秒間隔で判定し、未完了タスクの到来時刻ごとに1回ずつOSローカル通知を発行し、スヌーズ操作時は指定されたスヌーズ先時刻まで再通知を抑止しなければならない"
		type:       "functional"
		status:     "active"
		priority:   "must"
		stories:    ["US-003"]
		supersedes: ["REQ-0014"]
		rationale: {
			why:        "タスクの緊急度や作業リズムに合わせて複数回の段階的な再通知を行いつつ、スヌーズ操作時は意図した時刻まで再通知を抑止するため"
			source:     "ユーザー要求変更承認（2026-12-29 / TASK-008 / Issue #13）"
			decided_at: "2026-12-29"
		}
		terms: ["リマインダー", "開始日", "タスク"]
		tags:  ["schedule", "notifications"]
		measures: [
			{
				subject: "schedule.reminder.poll_interval"
				op:      "=="
				value:   30
				unit:    "s"
			},
		]
		verification: [
			{
				kind: "test"
				ref:  "packages/serene_agenda_core/test/repository_test.dart::Multi-reminder schedules fire relative and absolute times and respect snooze"
			},
			{
				kind: "test"
				ref:  "packages/serene_agenda_app/test/notification_service_test.dart::checkDueReminders notifies once per scheduled reminder timestamp and respects snooze"
			},
		]
	},
	{
		id:         "REQ-0028"
		title:      "タスクごとのカスタムスヌーズ候補とOSネイティブ通知アクション"
		statement:  "タスクのリマインダー通知を発行またはスヌーズ設定を編集する時、システムはタスクごとに複数のスヌーズ候補（相対時間および絶対時刻の両方、未設定時は既定の15分後・1時間後・翌日9:00）を保持し、アプリ内UIに加えてmacOSの動的UNNotificationCategoryおよびWindowsのToastネイティブ選択入力・アクションボタンへ反映し、選択された時刻へスヌーズしなければならない"
		type:       "functional"
		status:     "active"
		priority:   "must"
		stories:    ["US-003"]
		supersedes: ["REQ-0014"]
		rationale: {
			why:        "タスク固有のスヌーズ選択肢をOSネイティブ通知およびアプリ内UIから直接選べるようにし、再通知操作の摩擦を減らすため"
			source:     "ユーザー要求変更承認（2026-12-29 / TASK-008 / Issue #13）"
			decided_at: "2026-12-29"
		}
		terms: ["リマインダー", "タスク"]
		tags:  ["schedule", "notifications", "macos", "windows"]
		verification: [
			{
				kind: "test"
				ref:  "packages/serene_agenda_core/test/repository_test.dart::Task custom snooze options persist, export/import, and copy on recurrence"
			},
			{
				kind: "test"
				ref:  "packages/serene_agenda_app/test/notification_service_test.dart::NotificationService builds native Windows selection actions and registers macOS categories"
			},
			{
				kind: "test"
				ref:  "packages/serene_agenda_app/test/reminder_snooze_widget_test.dart::WhenPopoverDialog and HomeShell support per-task multiple reminders and custom snooze options"
			},
			{
				kind:   "manual"
				ref:    "macOS・Windows実機でのタスク別カスタムスヌーズネイティブ通知アクションと複数リマインダー確認"
				method: "device"
			},
		]
	},
	// --- UI/UX改善・ラベル/プロジェクト装飾・多言語・グローバルホットキー・ブランディング ---
	{
		id:         "REQ-0029"
		title:      "Todayプロジェクト別グループ既定ONと下部操作領域の非重複配置"
		statement:  "Todayおよび下部入力欄を持つ一覧画面を表示する時、システムはTodayのプロジェクト別グループ表示を初期状態で有効（ON、手動でフラット表示へ切替可）とし、右下のフローティング追加ボタンと下部入力欄の追加ボタンおよび通知バナーの操作領域が重ならないレイアウトで描画しなければならない"
		type:       "functional"
		status:     "draft"
		priority:   "must"
		stories:    ["US-002"]
		depends_on: ["REQ-0003"]
		rationale: {
			why:        "Todayを開いた直後から案件単位の見通しを得られるようにし、ボタン同士の重なりによる誤操作や押下不能を防ぐため"
			source:     "ユーザー改善要望（2026-12-31 / Q5承認）"
			decided_at: "2026-12-31"
		}
		terms: ["スマートリスト", "プロジェクト", "タスク"]
		tags:  ["tasks", "ui"]
	},
	{
		id:         "REQ-0030"
		title:      "ラベル（階層タグ）の色設定・候補サジェスト・表示と絞り込み"
		statement:  "タスクへ階層タグ（UI表記はラベル）を設定または一覧表示する時、システムは既存の階層タグを候補としてサジェスト表示し、各階層タグへの色（HEXカラー）設定・保存・バックアップ往復に対応し、プロジェクト別グループ表示中を含むタスク行への色付きラベル表示およびスマートリスト・プロジェクト・エリア画面でのラベル絞り込みを提供しなければならない"
		type:       "functional"
		status:     "draft"
		priority:   "must"
		stories:    ["US-001", "US-002"]
		depends_on: ["REQ-0001", "REQ-0008"]
		rationale: {
			why:        "概念の重複を避けて既存の階層タグをラベルとして統一し、記憶に頼らない候補選択と色による視覚的識別・横断絞り込みを実現するため"
			source:     "ユーザー改善要望（2026-12-31 / Q1=A承認）"
			decided_at: "2026-12-31"
		}
		terms: ["タスク", "プロジェクト", "エリア", "階層タグ", "スマートリスト"]
		tags:  ["tasks", "ui"]
	},
	{
		id:         "REQ-0031"
		title:      "プロジェクトの色とアイコン設定"
		statement:  "プロジェクトを作成・編集または表示する時、システムは各プロジェクトに色（HEXカラー）とアイコン識別子を設定・保存でき、サイドバー・プロジェクト詳細・エリア詳細・Todayグループ見出し・タスク行のプロジェクト表示へ反映し、JSONバックアップ往復および定期プロジェクト複製で引き継がなければならない"
		type:       "functional"
		status:     "draft"
		priority:   "should"
		stories:    ["US-001", "US-009"]
		depends_on: ["REQ-0001", "REQ-0002", "REQ-0008", "REQ-0013"]
		rationale: {
			why:        "複数プロジェクトを並行管理する際、文字を読む前に色とアイコンで対象プロジェクトを瞬時に識別できるようにするため"
			source:     "ユーザー改善要望（2026-12-31 / Q5承認）"
			decided_at: "2026-12-31"
		}
		terms: ["プロジェクト", "エリア", "タスク", "定期ルール"]
		tags:  ["tasks", "ui"]
	},
	{
		id:         "REQ-0032"
		title:      "作成画面の5行メモ欄・チェックリスト作成およびドラッグ＆ドロップ並び替え"
		statement:  "タスク作成ダイアログまたは展開したタスクカードを操作する時、システムは作成ダイアログのメモ入力欄を初期5行以上の高さで表示し、作成ダイアログ内でのチェックリスト追加・削除・ドラッグ＆ドロップ並び替えと、保存済みタスクのチェックリストのドラッグ＆ドロップ順序変更および永続化を提供しなければならない"
		type:       "functional"
		status:     "draft"
		priority:   "must"
		stories:    ["US-001", "US-002"]
		depends_on: ["REQ-0001", "REQ-0004", "REQ-0006"]
		rationale: {
			why:        "タスク登録時点で複数行の背景メモと実行順序付きのサブステップを一度に組み立て、後から順序を直感的に入れ替えられるようにするため"
			source:     "ユーザー改善要望（2026-12-31 / Q5承認）"
			decided_at: "2026-12-31"
		}
		measures: [
			{
				subject: "ui.quick_entry.notes_min_lines"
				op:      ">="
				value:   5
				unit:    "lines"
			},
		]
		terms: ["タスク", "チェックリスト"]
		tags:  ["tasks", "ui"]
	},
	{
		id:         "REQ-0033"
		title:      "ローカル解析を含むAI実行時の視覚的フィードバックと未入力・0件案内"
		statement:  "オフラインローカル解析を含むAIアシスタントまたはAI設定画面を操作する時、システムは未入力または対象0件での実行時に理由を画面内へ明示し、プロジェクト閲覧中の分解では開いているプロジェクト情報を初期補完し、解析完了ごとに提案件数または完了ステータスを表示し、macOSのad-hoc署名環境でもKeychain例外で停止せずに動作しなければならない"
		type:       "functional"
		status:     "active"
		priority:   "must"
		stories:    ["US-006"]
		depends_on: ["REQ-0018", "REQ-0019", "REQ-0024"]
		rationale: {
			why:        "ミリ秒単位で完了するローカル解析や対象0件・未入力時に無反応に見える状態を解消し、利用者が解析結果と次の操作を確実に把握できるようにするため"
			source:     "不具合報告・修正方針承認（2026-12-31 / Q5=OK）"
			decided_at: "2026-12-31"
		}
		terms: ["タスク", "プロジェクト"]
		tags:  ["ai", "ui", "macos"]
		verification: [
			{
				kind: "test"
				ref:  "packages/serene_agenda_core/test/ai_mcp_export_test.dart::REQ-0033 clarifyBrainDump, breakdownProject, and runLocalSelfCheck handle empty or short input safely"
			},
			{
				kind: "test"
				ref:  "packages/serene_agenda_app/test/secure_secret_store_test.dart::REQ-0033 OsSecureSecretStore disables macOS data protection keychain for ad-hoc signing compatibility"
			},
			{
				kind: "test"
				ref:  "packages/serene_agenda_app/test/ai_feedback_widget_test.dart::REQ-0033 AiAssistantDrawer shows guidance on empty input or zero inbox items and preserves existing proposals"
			},
			{
				kind: "test"
				ref:  "packages/serene_agenda_app/test/ai_feedback_widget_test.dart::REQ-0033 AiAssistantDrawer prefills active project in breakdown tab and updates completion feedback on every run"
			},
			{
				kind: "test"
				ref:  "packages/serene_agenda_app/test/ai_feedback_widget_test.dart::REQ-0033 QuickEntryDialog and SettingsDialog provide inline feedback for local heuristic analysis"
			},
			{
				kind:       "acceptance"
				ref:        "macOS ad-hoc署名ビルド実機でのローカル解析実行・Keychain非停止・画面内フィードバック確認"
				observable: "AIアシスタントおよび設定画面のローカル解析を実行した際、Keychain例外（-34018等）で停止せず、未入力・0件時は理由が画面内に表示され、実行完了ごとに提案件数・実行番号・時刻が更新表示される"
				method:     "device"
			},
		]
	},
	{
		id:        "REQ-0034"
		title:     "日本語・英語の多言語UIと拡張可能なローカライズ基盤"
		statement: "アプリ画面および通知・日付表記を描画する時、システムはOSロケール自動追従（システム連動）と設定画面での明示的な言語切替（日本語`ja`および英語`en`）に対応し、UI文言をロケール別リソースへ分離して新規言語リソースの追加のみで他言語を拡張できる構造にしなければならない"
		type:      "functional"
		status:    "draft"
		priority:  "must"
		stories:   ["US-009"]
		rationale: {
			why:        "日本語・英語話者の双方に自然なUIを提供しつつ、将来の対応言語追加時に画面コード全体の書き換えを不要にするため"
			source:     "ユーザー改善要望（2026-12-31 / Q2=A+拡張性承認）"
			decided_at: "2026-12-31"
		}
		terms: ["タスク", "プロジェクト", "スマートリスト"]
		tags:  ["i18n", "ui"]
	},
	{
		id:         "REQ-0035"
		title:      "macOS・Windows対応のOSグローバルホットキーと設定変更"
		statement:  "他アプリが前面にある状態で登録済みグローバルホットキーが押下された時、システムはmacOS（Swiftネイティブブリッジ）およびWindows（Win32 C++ネイティブブリッジ）でキー入力を捕捉してアプリを前面化し、クイック追加またはクイック検索を起動でき、設定画面からグローバルホットキーの有効・無効およびキー割り当てを変更できなければならない"
		type:       "functional"
		status:     "draft"
		priority:   "should"
		stories:    ["US-002", "US-009"]
		depends_on: ["REQ-0005", "REQ-0006", "REQ-0022"]
		rationale: {
			why:        "ブラウザやエディタでの作業中に思考を中断してウィンドウを探さなくても、即座にタスク捕捉と検索を呼び出せるようにするため"
			source:     "ユーザー改善要望（2026-12-31 / Q3=A承認）"
			decided_at: "2026-12-31"
		}
		terms: ["タスク"]
		tags:  ["ui", "macos", "windows"]
	},
	{
		id:         "REQ-0036"
		title:      "Serene Agenda独自モチーフのアプリアイコン適用"
		statement:  "macOSバンドル・Windows実行ファイルおよびアプリ内ブランド表示を構成する時、システムはFlutter既定アイコンを使用せず、静穏さ（Serene）と予定・行動の整然とした進行（Agenda）を象徴する独自デザインのアプリアイコン一式（macOS `AppIcon.appiconset` 全解像度PNGおよびWindowsマルチ解像度 `app_icon.ico`）を適用しなければならない"
		type:       "quality"
		status:     "active"
		priority:   "should"
		stories:    ["US-009"]
		depends_on: ["REQ-0022"]
		rationale: {
			why:        "Dockやタスクバー・通知上でアプリ名と機能が直感的に連想でき、既存他社製品と混同されない独自の視覚的アイデンティティを確立するため"
			source:     "ユーザー改善要望（2026-12-31 / Q4=A承認）"
			decided_at: "2026-12-31"
		}
		tags: ["ui", "branding", "macos", "windows"]
		verification: [
			{
				kind: "test"
				ref:  "packages/serene_agenda_app/test/app_icon_assets_test.dart::REQ-0036 macOS AppIcon.appiconset PNGs match Contents.json dimensions and replace Flutter default hashes"
			},
			{
				kind: "test"
				ref:  "packages/serene_agenda_app/test/app_icon_assets_test.dart::REQ-0036 Windows app_icon.ico contains valid multi-resolution 16..256 entries and replaces Flutter default hash"
			},
			{
				kind:       "acceptance"
				ref:        "packages/serene_agenda_app/test/app_icon_assets_test.dart::REQ-0036 SereneBrandIcon renders custom branding asset in SereneAgendaSidebar header"
				observable: "サイドバー左上および設定ダイアログ見出しにSerene Agenda独自モチーフ（静穏な水平線と整然としたアジェンダ層）のブランドアイコンが描画され、macOS全7解像度PNGおよびWindowsマルチ解像度ICOがFlutter既定アイコンから置き換わっている"
			},
			{
				kind:       "acceptance"
				ref:        "macOS Dock・FinderおよびWindowsタスクバー・タイトルバーでの独自アプリアイコン表示確認"
				observable: "macOS実機のDock・FinderおよびWindows実機のタスクバー・タイトルバーにおいて、Flutter既定ロゴではなくSerene Agenda独自モチーフのアプリアイコンが表示される"
				method:     "device"
			},
		]
	},
]
