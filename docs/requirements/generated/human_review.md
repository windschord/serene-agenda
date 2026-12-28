# 人の判断が要る箇所（自動生成 / 手で編集しないこと）

要求の欠落と検証不能は機械で確定できないため、ここに挙げた項目を人が確認・承認する。

| 分類 | 対象 | 内容 |
|------|------|------|
| 検証手段の確認 | REQ-0004 | review(MarkdownNoteEditorのインライン編集・プレビュー切替確認) 形だけでなく、要求を確かめる手段になっているか |
| 未確認 | REQ-0014 | manual(デスクトップ実機でのローカル通知表示とスヌーズアクション確認, device) 未確認 |
| 未確認 | REQ-0015 | manual(macOS実機でのAppleカレンダー権限許可と予定表示確認, device) 未確認 |
| 検証手段の確認 | REQ-0022 | review(CIのSecurity auditステップ（package.json / package-lock.json / node_modulesの不在検査）) 形だけでなく、要求を確かめる手段になっているか |
| 検証手段の確認 | REQ-0024 | review(secure_secret_store.dartとapp_settings書き込み箇所の監査) 形だけでなく、要求を確かめる手段になっているか |
| 検証手段の確認 | REQ-0025 | review(schema.dartおよびserene_agenda_repository.dartのSQL監査) 形だけでなく、要求を確かめる手段になっているか |
| 検証手段の確認 | REQ-0026 | review(packages/serene_agenda_core/lib/src/db/schema.dartの構造確認) 形だけでなく、要求を確かめる手段になっているか |
