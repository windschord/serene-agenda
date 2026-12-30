"""Unit tests for scripts/pr_checks.py and scripts/reqctl.py (Issue #8 / TASK-007)."""

from __future__ import annotations

import contextlib
import io
import sys
import tempfile
import unittest
from pathlib import Path

SCRIPTS_DIR = Path(__file__).resolve().parent
REPO_ROOT = SCRIPTS_DIR.parent
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

import pr_checks  # noqa: E402
import reqctl  # noqa: E402


def _make_pr_body(**overrides: str) -> str:
    answers = {
        1: "検索語 `sample` で 0 件を確認した。",
        2: "関連ドキュメントと要求文を全文検索し整合を確認した。",
        3: "失敗時はエラー終了し状態を残さない。",
        4: "テストケースを壊して失敗し復元後に通過することを確認した。",
        5: "公式ドキュメントで既定値と互換性を確認した。",
        6: "該当なし: 境界値処理を変更しない。",
        7: "該当なし: 待機処理を変更しない。",
        8: "該当なし: 認証や外部入力処理を変更しない。",
        9: "該当なし: 共有状態を変更しない。",
        10: "ローカル検証と CI 相当コマンドを順に実行し通過を確認した。",
    }
    answers.update({int(k[1:]): v for k, v in overrides.items()})
    lines = ["## 作業時チェック", ""]
    for num in range(1, 11):
        lines.append(f"{num}. **{pr_checks.LABELS[num]}:** {answers[num]}")
    return "\n".join(lines) + "\n"


def _load_yaml_text(yaml_text: str) -> tuple[reqctl.Registry, Path]:
    tmp = tempfile.TemporaryDirectory()
    root = Path(tmp.name)
    (root / "requirements.yaml").write_text(yaml_text, encoding="utf-8")
    reg = reqctl.load_registry(root)
    tmp.cleanup()
    return reg, root


class TestPrChecks(unittest.TestCase):
    def test_agents_md_requires_q10_without_procedure_flag(self) -> None:
        na_body = _make_pr_body(q10="該当なし: 文書のみの変更のため。")
        problems = pr_checks.check_answers(na_body, ["AGENTS.md"], [])
        self.assertTrue(any(p.startswith("10. 手順・規則・CI・要求文:") for p in problems), problems)

        ok_body = _make_pr_body()
        self.assertEqual(pr_checks.check_answers(ok_body, ["AGENTS.md"], []), [])

    def test_claude_md_still_requires_q10(self) -> None:
        na_body = _make_pr_body(q10="該当なし: 文書のみの変更のため。")
        problems = pr_checks.check_answers(na_body, ["CLAUDE.md"], [])
        self.assertTrue(any(p.startswith("10. 手順・規則・CI・要求文:") for p in problems), problems)

    def test_pubspec_yaml_and_lock_require_q5(self) -> None:
        na_body = _make_pr_body(q5="該当なし: 依存変更なし。")
        ok_body = _make_pr_body()
        for path in [
            "packages/serene_agenda_app/pubspec.yaml",
            "packages/serene_agenda_core/pubspec.lock",
            "pubspec.yaml",
        ]:
            with self.subTest(path=path):
                problems = pr_checks.check_answers(na_body, [path], [])
                self.assertTrue(any(p.startswith("5. 外の部品:") for p in problems), problems)
                self.assertEqual(pr_checks.check_answers(ok_body, [path], []), [])

    def test_non_dependency_file_allows_q5_na(self) -> None:
        na_body = _make_pr_body(q5="該当なし: 依存変更なし。")
        self.assertEqual(pr_checks.check_answers(na_body, ["packages/serene_agenda_core/lib/foo.dart"], []), [])

    def test_repo_labels_match(self) -> None:
        for rel in ["AGENTS.md", ".github/PULL_REQUEST_TEMPLATE.md"]:
            with self.subTest(doc=rel):
                text = (REPO_ROOT / rel).read_text(encoding="utf-8")
                self.assertEqual(pr_checks.check_labels(text), [])


class TestReqctl(unittest.TestCase):
    def test_duplicate_top_level_yaml_key_rejected_as_e_load(self) -> None:
        yaml_text = """
requirements:
  - id: REQ-0001
    title: First
    statement: 最初の要求を保持しなければならない
    type: functional
    status: draft
    priority: must
    rationale:
      why: 重複キーで先の要求が消えるのを防ぐため
requirements:
  - id: REQ-0002
    title: Second
    statement: 二番目の要求を保持しなければならない
    type: functional
    status: draft
    priority: must
    rationale:
      why: 二番目の要求を検証するため
"""
        reg, root = _load_yaml_text(yaml_text)
        self.assertTrue(reg.load_errors)
        findings = reqctl.run_validate(reg, False, root)
        self.assertTrue(any(f["code"] == "E-LOAD" and "duplicate" in f["message"].lower() for f in findings), findings)

    def test_duplicate_nested_yaml_key_rejected_as_e_load(self) -> None:
        yaml_text = """
requirements:
  - id: REQ-0001
    title: Duplicate nested
    statement: 重複したネストキーを拒否しなければならない
    type: functional
    status: draft
    status: active
    priority: must
    rationale:
      why: 入れ子キーの上書きを防ぐため
"""
        reg, root = _load_yaml_text(yaml_text)
        self.assertTrue(reg.load_errors)
        findings = reqctl.run_validate(reg, False, root)
        self.assertTrue(any(f["code"] == "E-LOAD" and "duplicate" in f["message"].lower() for f in findings), findings)

    def test_valid_unique_yaml_loads_cleanly(self) -> None:
        yaml_text = """
stories:
  - id: US-001
    as_a: ユーザー
    i_want: 要求を管理したい
    so_that: 仕様の一貫性を保てる
    status: active
requirements:
  - id: REQ-0001
    title: Valid req
    statement: システムは有効な要求を検証しなければならない
    type: functional
    status: active
    priority: must
    stories: [US-001]
    rationale:
      why: 正常系の読み込みと検証を保証するため
    verification:
      - kind: review
        ref: manual-check
"""
        reg, root = _load_yaml_text(yaml_text)
        self.assertEqual(reg.load_errors, [])
        findings = reqctl.run_validate(reg, False, root)
        errors = [f for f in findings if f["level"] == reqctl.LEVEL_ERROR]
        self.assertEqual(errors, [])

    def test_nan_and_inf_measures_value_rejected_as_e_schema(self) -> None:
        yaml_text = """
stories:
  - id: US-001
    as_a: ユーザー
    i_want: 数値制約を検査したい
    so_that: 充足不能な値を早期に排除できる
    status: active
requirements:
  - id: REQ-0001
    title: NaN measure
    statement: 数値制約のNaNを拒否しなければならない
    type: quality
    status: active
    priority: must
    stories: [US-001]
    measures:
      - subject: latency_ms
        op: "=="
        value: .nan
      - subject: latency_ms
        op: "=="
        value: 1
    rationale:
      why: 非有限値の混入を防ぐため
    verification:
      - kind: review
        ref: schema-check
  - id: REQ-0002
    title: Pos inf measure
    statement: 正の無限大を拒否しなければならない
    type: quality
    status: active
    priority: must
    stories: [US-001]
    measures:
      - subject: timeout_ms
        op: "<="
        value: .inf
    rationale:
      why: 非有限値の混入を防ぐため
    verification:
      - kind: review
        ref: schema-check
  - id: REQ-0003
    title: Neg inf measure
    statement: 負の無限大を拒否しなければならない
    type: quality
    status: active
    priority: must
    stories: [US-001]
    measures:
      - subject: margin_ms
        op: ">="
        value: -.inf
    rationale:
      why: 非有限値の混入を防ぐため
    verification:
      - kind: review
        ref: schema-check
  - id: REQ-0004
    title: Finite measures
    statement: 有限数値を許可しなければならない
    type: quality
    status: active
    priority: must
    stories: [US-001]
    measures:
      - subject: budget_ms
        op: "<="
        value: 100
      - subject: ratio
        op: "=="
        value: 1.5
    rationale:
      why: 正常な数値制約を壊さないため
    verification:
      - kind: review
        ref: schema-check
"""
        reg, root = _load_yaml_text(yaml_text)
        findings = reqctl.run_validate(reg, False, root)
        schema_targets = [f["target"] for f in findings if f["code"] == "E-SCHEMA"]
        self.assertIn("REQ-0001", schema_targets)
        self.assertIn("REQ-0002", schema_targets)
        self.assertIn("REQ-0003", schema_targets)
        self.assertNotIn("REQ-0004", schema_targets)

    def test_yaml_merge_override_allowed(self) -> None:
        yaml_text = """
terms:
  - &base
    name: 基準
    definition: 元の定義
  - <<: *base
    name: 別項目
"""
        reg, _ = _load_yaml_text(yaml_text)
        self.assertEqual(reg.load_errors, [])
        self.assertIn("基準", reg.terms)
        self.assertIn("別項目", reg.terms)
        self.assertEqual(reg.terms["別項目"]["definition"], "元の定義")

    def test_huge_integer_measures_value_does_not_overflow(self) -> None:
        huge = "1" + "0" * 400
        yaml_text = f"""
stories:
  - id: US-001
    as_a: ユーザー
    i_want: 大きな整数制約を扱いたい
    so_that: OverflowErrorで検査が止まらない
    status: active
requirements:
  - id: REQ-0001
    title: Huge int measure
    statement: 巨大な整数でも検証が完了しなければならない
    type: quality
    status: active
    priority: must
    stories: [US-001]
    measures:
      - subject: capacity
        op: "<="
        value: {huge}
    rationale:
      why: 整数は有限なのでfloat変換によるOverflowErrorを避けるため
    verification:
      - kind: review
        ref: schema-check
"""
        reg, root = _load_yaml_text(yaml_text)
        self.assertEqual(reg.load_errors, [])
        findings = reqctl.run_validate(reg, False, root)
        errors = [f for f in findings if f["level"] == reqctl.LEVEL_ERROR]
        self.assertEqual(errors, [])

    def test_done_story_with_only_retired_reqs_allowed(self) -> None:
        for retired_status in ("deprecated", "superseded"):
            with self.subTest(retired_status=retired_status):
                replacement = ""
                if retired_status == "superseded":
                    replacement = """
  - id: REQ-0002
    title: Replacement req
    statement: 置換後の新仕様の要求である
    type: functional
    status: active
    priority: should
    supersedes: [REQ-0001]
    rationale:
      why: 旧仕様からの移行先として定義するため
    verification:
      - kind: review
        ref: migration-check
"""
                yaml_text = f"""
stories:
  - id: US-001
    as_a: ユーザー
    i_want: 完了履歴を残したい
    so_that: 廃止後も経緯を追える
    status: done
requirements:
  - id: REQ-0001
    title: Retired req
    statement: 旧仕様の要求である
    type: functional
    status: {retired_status}
    priority: should
    stories: [US-001]
    rationale:
      why: 当時の完了対象として記録するため
      retired_why: 新方式へ移行済みのため
{replacement}"""
                reg, root = _load_yaml_text(yaml_text)
                findings = reqctl.run_validate(reg, False, root)
                errors = [f for f in findings if f["level"] == reqctl.LEVEL_ERROR]
                self.assertEqual(errors, [])
                human_items = reqctl.collect_human_items(reg)
                self.assertFalse(any(t == "US-001" for _, t, _ in human_items), human_items)
                index_md = reqctl.gen_index(reg)
                trace_md = reqctl.gen_traceability(reg)
                self.assertIn("REQ-0001", index_md)
                self.assertIn("US-001 | REQ-0001", trace_md)
                self.assertNotIn("(なし)", trace_md)

    def test_done_story_with_zero_reqs_still_fails_orphan(self) -> None:
        yaml_text = """
stories:
  - id: US-001
    as_a: ユーザー
    i_want: 要求なしの完了ストーリーを検出したい
    so_that: 紐付け漏れを防げる
    status: done
"""
        reg, root = _load_yaml_text(yaml_text)
        findings = reqctl.run_validate(reg, False, root)
        self.assertTrue(any(f["code"] == "E-ORPHAN-US" and f["target"] == "US-001" for f in findings), findings)
        human_items = reqctl.collect_human_items(reg)
        self.assertTrue(any(c == "要求欠落の疑い" and t == "US-001" for c, t, _ in human_items), human_items)

    def test_active_story_with_only_deprecated_req_still_fails(self) -> None:
        yaml_text = """
stories:
  - id: US-001
    as_a: ユーザー
    i_want: 有効なストーリーの空洞化を検出したい
    so_that: 未達の見落としを防げる
    status: active
requirements:
  - id: REQ-0001
    title: Deprecated req
    statement: 廃止済みの要求である
    type: functional
    status: deprecated
    priority: should
    stories: [US-001]
    rationale:
      why: 当初の要件を記録するため
      retired_why: 不要になったため
"""
        reg, root = _load_yaml_text(yaml_text)
        findings = reqctl.run_validate(reg, False, root)
        codes = {f["code"] for f in findings if f["target"] == "US-001"}
        self.assertIn("E-DEAD-STORY", codes)
        self.assertIn("E-ORPHAN-US", codes)

    def test_run_stats_handles_null_and_missing_status(self) -> None:
        yaml_text = """
requirements:
  - id: REQ-0001
    title: Null status
    statement: 明示的なnullを処理しなければならない
    type: functional
    status:
    priority: must
    rationale:
      why: 集計コマンドがTypeErrorで止まらないようにするため
  - id: REQ-0002
    title: Draft status
    statement: ドラフト要求である
    type: functional
    status: draft
    priority: must
    rationale:
      why: 比較対象となる文字列ステータスを持つため
"""
        reg, _ = _load_yaml_text(yaml_text)
        buf = io.StringIO()
        with contextlib.redirect_stdout(buf):
            rc = reqctl.run_stats(reg)
        self.assertEqual(rc, 0)
        out = buf.getvalue()
        self.assertIn("?: 1", out)
        self.assertIn("draft: 1", out)


if __name__ == "__main__":
    unittest.main()
