---
id: NFR-004
parent: "[[001-req-signature-dish]]"
type: req-item
category: non-functional
priority: Must
status: todo
design_doc:
  - "[[ADR-001-runtime]]"
  - "[[DB-001-catalog-schema]]"
  - "[[DES-002-screen]]"
  - "[[DES-003-catalog]]"
  - "[[DES-004-links]]"
updated: 2026-12-29
---

## 内容
外部データは提供元が認める取得・表示・保存・更新・削除条件の範囲で使う。

## 受け入れ基準
- [ ] 採用する提供元とデータ種別ごとに、利用条件の出典・確認日、表示義務、保存可否・期限、更新・削除条件を記録する。
- [ ] 表示と保存内容を記録に照合し、必要な帰属表示、期限到来時の更新・削除、利用可否を確認できないデータの除外を確認する。
