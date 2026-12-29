---
id: NFR-002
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
updated: 2026-12-29
---

## 内容
通信不良・圏外でも、確認できる情報と取得できない情報を区別する。

## 受け入れ基準
- [ ] 通信遮断時に現在の店舗と一品を確認可能な場合はその内容を表示する。
- [ ] 確認できない場合は取得不能と再試行操作を表示する。
- [ ] 別店舗の保存情報を現在の店舗として表示しない。
- [ ] 通信復旧後の再試行で正しい結果に戻る。
