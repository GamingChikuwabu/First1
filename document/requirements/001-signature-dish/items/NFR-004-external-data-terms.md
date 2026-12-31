---
id: NFR-004
parent: "[[001-req-signature-dish]]"
type: req-item
category: non-functional
priority: Must
status: todo
design_doc:
  - "[[ADR-001-runtime]]"
  - "[[API-001-device-channel]]"
  - "[[DB-001-catalog-schema]]"
  - "[[DES-002-screen]]"
  - "[[DES-003-catalog]]"
  - "[[DES-004-links]]"
  - "[[DES-005-acceptance]]"
updated: 2026-12-31
---

## 内容
外部データは提供元が認める取得・表示・端末保存・更新・削除条件の範囲で使う。キャッシュ対象は [[NFR-005-location-privacy]] の許容範囲にも従う。

## 受け入れ基準
- [ ] 採用する提供元とデータ項目ごとに、規約の出典・確認日、表示義務、端末保存可否・期限、更新・削除条件を記録する。
- [ ] 保存禁止または保存可否が未確認の項目が端末キャッシュに含まれず、表示時に必要な帰属表示がある。必要な項目を保存できないときはキャッシュ作成完了と扱わない。
- [ ] 提供元の期限到来・利用許諾終了・削除要求の各条件で、対象データが規約に従って削除され、失効後の表示・再利用がない。
