# Serene Agenda — AIネイティブ GTD デスクトップアプリ

**Node.js / npm / WebView 完全ゼロ** の **Flutter / Dart（+ macOS Swift / Windows C++）** で構築された、Windows / macOS 対応のローカルファースト GTD タスク管理アプリです。

詳細設計は [docs/SPECIFICATION.md](docs/SPECIFICATION.md)、要求の正本は [docs/requirements/generated/index.md](docs/requirements/generated/index.md) を参照してください。

## 主な特徴

- **洗練された GTD 操作体験**: Areas / Projects（円形プログレスパイ）/ Headings / To-Dos / Checklists / 階層タグ / Inbox・Today（+ 今夜）・Upcoming・Anytime・Someday・Logbook・定期・ゴミ箱
- **高機能な定期スケジュール**: 定期的・完了後、複数曜日・月末・第N曜日、締切の事前表示（`daysEarlier`）、早期完了、例外移動 vs ルール更新、定期プロジェクト複製
- **リマインダー**: `When` に紐づく時刻通知＋スヌーズ（15分後 / 1時間後 / 明日9:00）
- **日本語・英語の自然言語入力**: `今日`, `今夜`, `明日 9時`, `来週月曜`, `3日後`, `1/15 18:00`, `tomorrow 9am` 等
- **カレンダー同期**:
  - **macOS**: 標準 Apple カレンダー（EventKit）ローカル直取得
  - **Windows**: 新しい Outlook（Microsoft Graph API + OAuth 2.0 PKCE）＋ ICS購読URL / ローカル `.ics` / CalDAV
- **AIネイティブ GTD**:
  - Inbox 自動トリアージ & ブレインダンプ分解
  - プロジェクト自動分解（見出し + タスク + チェックリスト）
  - カレンダー空き時間連動の日次計画 & 負荷警告
  - 週次レビュー診断
  - 対応エンジン: オフライン解析 / Claude / OpenAI / Gemini / Ollama
- **ローカル MCP サーバー内蔵**: Claude Desktop 等から操作可能な stdio ネイティブバイナリ（`serene-agenda-mcp`）＆任意 HTTP エンドポイント（`127.0.0.1` のみ、既定 OFF）
- **高セキュリティ**: Node.js / npm 完全不使用、SQLCipher AES-256 暗号化、OSキーチェーン鍵管理

## ディレクトリ構成

```text
serene-agenda/
├── AGENTS.md                      # 開発・SDD 運用規約
├── spec/                          # 要求正本（CUE v0.18.1: schema.cue / requirements.cue）
├── docs/
│   ├── SPECIFICATION.md           # 詳細仕様・アーキテクチャ概要
│   └── requirements/              # glossary.yaml + 生成物（requirements.yaml / generated/）
├── scripts/                       # reqctl.py / pr_checks.py
├── .github/
│   ├── workflows/                 # build.yml / codeql.yml / quality-gates.yml / pr-checks.yml / release-please.yml
│   ├── ISSUE_TEMPLATE/            # 要求提案・実機検証テンプレート
│   └── PULL_REQUEST_TEMPLATE.md   # 作業時チェック付き PR テンプレート
└── packages/
    ├── serene_agenda_core/               # 純 Dart コアエンジン（DB・定期・NLP・カレンダー・AI・MCP）
    │   └── bin/serene_agenda_mcp_server.dart
    └── serene_agenda_app/                # Flutter デスクトップアプリ（macOS Swift EventKit 内蔵）
```

## テスト・ビルド方法

### コアエンジン (`serene_agenda_core`)
```bash
cd packages/serene_agenda_core
dart pub get
dart analyze
dart test
# ネイティブ MCP 実行ファイルのコンパイル
dart compile exe bin/serene_agenda_mcp_server.dart -o build/serene-agenda-mcp
```

### デスクトップアプリ (`serene_agenda_app`)
```bash
cd packages/serene_agenda_app
flutter pub get
flutter analyze
flutter test

# macOS リリースビルド（Apple Silicon / arm64 のみ、macOS 上で実行）
flutter config --enable-macos-arm64-only
flutter build macos --release

# Windows x64 リリースビルド（x64 ホスト上で実行）
flutter build windows --release
```

Windows ARM64 リリースビルド（ARM64 ホスト上で PowerShell を使用して実行）:
Flutter は実行中 Dart SDK の ABI で出力アーキテクチャを判定するため、x64 版 SDK がキャッシュ済みの場合は `bin\cache\engine-dart-sdk.stamp`・`flutter_tools.stamp`・`flutter_tools.snapshot` を削除してから実行します。

```powershell
$env:FLUTTER_HOST_ARCH = "arm64"
flutter precache --windows
dart --version   # windows_arm64 が表示されることを確認
flutter build windows --release
```

## Claude Desktop MCP 連携例

設定 →「ローカルMCP」タブにも表示されます。

```json
{
  "mcpServers": {
    "serene-agenda": {
      "command": "/path/to/serene-agenda-mcp",
      "args": ["--db", "/path/to/serene_agenda.db"]
    }
  }
}
```

※ SQLCipher 暗号化 DB を外部 MCP バイナリから開く場合は環境変数 `SERENE_AGENDA_DB_KEY`（64文字の16進キー）を渡してください。

## ショートカットキー

| 操作 | macOS | Windows |
| :--- | :--- | :--- |
| クイック検索 | `Cmd + K` / `Cmd + F` | `Ctrl + K` / `Ctrl + F` |
| クイック追加 / ブレインダンプ | `Cmd + N` | `Ctrl + N` |
| 開始日・リマインダー設定 | `Cmd + S` | `Ctrl + S` |
| AI アシスタント開閉 | `Cmd + Shift + A` | `Ctrl + Shift + A` |
| スマートリスト切替 | `Cmd + 1..6` | `Ctrl + 1..6` |
| カードを閉じる | `Esc` | `Esc` |
