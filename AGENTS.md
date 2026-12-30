# AGENTS.md — Serene Agenda 開発・SDD 運用規約

このリポジトリは、Windows / macOS 対応のローカルファースト・AIネイティブ GTD デスクトップアプリ **Serene Agenda** です。

## 1. 絶対制約

- **Node.js / npm / WebView 完全不使用**: Flutter / Dart 単一スタック（+ macOS Swift / Windows C++）のみで構築する。リポジトリ内のどこにも `package.json`、`package-lock.json`、`node_modules` を置かない（`.github/workflows/build.yml` のセキュリティ検査で失敗する）。
- **外部タスク管理アプリ名・バージョン参照の不記載**: 特定の外部タスク管理アプリ名やそのバージョン番号を「参考」「準拠」「パリティ」等として、コード・コメント・テスト名・ドキュメント・PR 本文・リポジトリ説明に記載しない。Serene Agenda 自身の GTD 仕様として記述する。
- **秘密情報の分離**: DB 暗号化鍵、LLM API キー、OAuth トークン、CalDAV パスワード、MCP Bearer トークンは SQLite の `app_settings` に保存せず、OS のセキュアストレージ（Keychain / Credential Manager / libsecret）のみに保存する。

## 2. SDD ワークフロー規約

本リポジトリは `.agents/skills/` に配置した `sdd-documentation`（v1.2.0）および `requirement-management`（v1.5.0）に従って運用する。

- **1フェーズ1応答の原則**: 1つのサブスキル工程（要求管理 / タスク計画 / 実装 / トラブル分析）が完了するごとに結果を報告し、ユーザーの承認を得てから次の工程へ進む。
- **テンプレート・リファレンスの遅延読み込み**: 事前に一括で読まず、使用する直前に必要な1ファイルのみ読む。
- **進捗の可視化**: 各サブスキル実行時は `[<スキル名>] ステップ X/Y: ...` の形式で進捗を示す。
- **永続化対象**: リポジトリに永続化するのは `spec/`（CUE 正本）および `docs/requirements/`（`glossary.yaml`・生成物 `requirements.yaml`・`generated/`）のみ。設計書（`docs/sdd/design/` 等）は作成せず、実装時の設計ノートは PR 本文へ記載する。
- **現在の正本方式**: **CUE 正本モード**（`spec/schema.cue` および `spec/requirements.cue` が唯一の正本。`docs/requirements/requirements.yaml` と `docs/requirements/generated/` は生成物のため手編集しない。`cue` は CI と同じ `v0.18.1` を使用する）。
- **タスク管理**: デフォルトは GitHub Issues（`label:sdd:task`）。ユーザーが明示的に希望した場合のみ `docs/sdd/tasks/` を使用する。
- **不具合・テスト失敗時**: `sdd-troubleshooting` に従い、推測に基づく修正を禁止し、根本原因の特定と仕様照合を経て承認後に修正する。
- **承認必須ゲート**: 要求の変更・廃止・置換、`conflicts_with` の許容判断、`priority` の変更、品質ゲートの変更、ブランチ保護の変更、`human-review` の最終承認、リリース用 PR のマージはユーザー承認を得る。

### 実行環境マッピング（Antigravity / ローカルツール）

| スキル内の記述 | この環境での対応 |
| --- | --- |
| `CLAUDE.md` | 本ファイル `AGENTS.md` |
| `mcp__github__*` | `gh` CLI（必要に応じて `gh api` REST フォールバック） |
| `Agent tool`（並列調査・作業） | `invoke_subagent`（本リモート環境では `workspace: inherit` のみ） |
| `cue`（`v0.18.1`） | `cue`（未登録の場合は `~/.local/bin/cue`） |
| `reqctl.py` / `pr_checks.py` 実行 | PyYAML が入った Python を使用（例: `/usr/bin/python3 scripts/reqctl.py validate --check-tests`） |

### コードベース調査（`graphify`）

- 既存コードを広く調べる際は `graphify`（`graphifyy==0.9.132`）が利用可能なら活用し、利用不可（通信制限等）の場合は理由を1行で伝えて `rg` / ファイル閲覧へ切り替える。
- `graphify-out/` は `.git/info/exclude` に記載し、絶対にコミットしない。
- `graphify install`、`graphify claude install`、`graphify hook install`、および `--code-only` なしの `graphify extract` はユーザー承認なしに実行しない。

## 3. コマンド早見表

```bash
# 要求正本（CUE v0.18.1）の検証・YAML書き出し・トレース・生成
cue vet -c ./spec/...
cue export ./spec --out yaml > docs/requirements/requirements.yaml
/usr/bin/python3 scripts/reqctl.py validate --check-tests
/usr/bin/python3 scripts/reqctl.py generate
/usr/bin/python3 scripts/reqctl.py trace
/usr/bin/python3 scripts/reqctl.py human-review --check --allow-unconfirmed
/usr/bin/python3 scripts/reqctl.py stats

# SDD 運用スクリプト単体テスト
/usr/bin/python3 -m unittest discover -s scripts -p 'test_*.py' -v

# コアエンジン
(cd packages/serene_agenda_core && dart analyze && dart test)

# デスクトップアプリ
(cd packages/serene_agenda_app && flutter analyze && flutter test)
```

## 4. ブランチ保護・リリース運用

### `main` ブランチ保護（GitHub Ruleset `dafault`）

- PR 必須（一人運用のため必須承認数 `0`、会話の未解決スレッド解消必須）、最新 `main` 追従必須（`strict_required_status_checks_policy: true`）、force push 禁止・削除禁止、CodeQL（`high_or_higher` / `errors`）必須。
- 必須ステータスチェック（10 件）: `stage1-spec`, `stage2-regenerate`, `stage3-trace`, `stage4-acceptance`, `release-freeze`, `pr-checks`, `test`, `build-macos`, `build-windows`, `human-review-gate`。
- `stage5-formal`（`spec/model/` 未使用のため省略）と `human-review-nightly` は必須チェックに含めない。

### 自動リリース（`release-please`）

- `.github/workflows/release-please.yml`・`release-please-config.json`・`.release-please-manifest.json`・`version.txt` を使用し、`release-type: "simple"`（`bump-minor-pre-major: true`・`initial-version: "0.1.0"`）で管理する。
- `extra-files`（`type: "generic"`）により、`packages/serene_agenda_core/pubspec.yaml` と `packages/serene_agenda_app/pubspec.yaml` の `# x-release-please-version` 行を同期する。
- 認証は `GITHUB_TOKEN` を使用する（リポジトリ設定 `Allow GitHub Actions to create and approve pull requests` を有効化済み）。
- `GITHUB_TOKEN` が作成・更新したリリース用 PR（`release-please--*`）では CI が承認待ちになるため、マージ直前に人が画面の「Approve workflows to run」を押す（または遅れていれば `gh pr update-branch <PR番号>` で取り込む）。
- **リリース用 PR のマージはリリースの承認**であり、必ず人が行う（AI はユーザーの明示的な指示がある場合のみ実行する）。タグ作成直前に `human-review --check` が再実行されるため、未確認・期限切れ・要再確認がある間はタグと GitHub Release は作成されない。

## 作業時チェック

コードか文書かを問わず、プルリクを作るときとレビューを頼む前に、次の問いへ答える。答えはプルリク本文の「作業時チェック」に、番号と見出しをそろえて1つずつ書く。空欄があると CI（`pr-checks`）が落ちる。

毎回（1と2は必ず確かめる。3と4は、文書だけの変更のように動きが変わらないときだけ「該当なし: 理由」）:

1. **同じ場所:** 入れた決まりや直した不具合と同じことが要る場所を、差分の外まで検索して当たったか（別の入口、別のプロトコル、起動時と再起動後、元に戻す側、ひな形）。
2. **書いてあること:** 変えた動き・やめた言葉・足した名前で全文検索し、要求文・README・コメント・画面の文言を今の動きに合わせたか。実装が守っていないことを「守る」と書いていないか。
3. **失敗したとき:** 途中の失敗・期限切れ・2回目の実行・再起動で何が残るか。「読めない」「つながらない」を「無い」「壊れた」「成功」として扱っていないか。待つ・見送る・印を残すなら、いつ終わるか。
4. **壊して落ちるか:** この変更で足した動きを1つわざと壊し、テストか検査が落ちるのを見たか。

当てはまるときだけ（当てはまらなければ「該当なし: 理由」）:

5. **外の部品:** 既定値・上限・動きを、使う版の公式資料か実物で確かめたか。選んだ版より後に、関わる修正が出ていないか。
6. **値の端:** 空・0・最大・型違い・制御文字・変換した後の値を試したか。
7. **待つ・ためる:** 段階ごとと合計の両方に期限と上限があり、1つの相手が全体を使い切れないか。遅いだけの正常な相手まで切らないか。
8. **認証・秘密・入力:** 足した機能を呼べる入口を全部挙げ、それぞれに認証があるか。漏れたとき、古い物に差し替えられたとき、相手が送信元を替えたときにも守れるか。
9. **同時に触るデータ:** 確かめてから使うまでの間にほかの処理が変えられる値を挙げ、守り方を書いたか。
10. **手順・規則・CI・要求文:** 書いた順に最初から最後まで実行したか（導入直後、旧版からの移行、再実行も）。取り消せない操作は検査の後か。今ある決まりと矛盾しないか。合否を決める数値があるか。

答え方:

- 「はい」「確認済み」ではなく、確かめたことを書く（検索した語と件数、壊した箇所と落ちたテスト名など）。答えの中で番号を使うときは、字下げするか「-」にする。依存の定義を変えたら5、ワークフロー・手順書・要求文を変えたら10は「該当なし」にできない。
- レビューの指摘を直したら、その差分でもう一度1〜4に答え、指摘への返信に書く（CI では確かめられない）。
- レビューを頼むときは、答えのうち1つを選んで実際に確かめてもらう。
- 直していない弱点は、公開リポジトリの本文に書かず、持ち主に直接伝える。
- API やコマンドでプルリクを作るとひな形が入らないので、本文に自分で「## 作業時チェック」の欄を入れる。
