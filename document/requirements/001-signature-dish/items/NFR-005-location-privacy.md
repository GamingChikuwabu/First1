---
id: NFR-005
parent: "[[001-req-signature-dish]]"
type: req-item
category: non-functional
priority: Must
status: todo
design_doc:
  - "[[ADR-001-runtime]]"
  - "[[API-001-device-channel]]"
  - "[[DB-001-catalog-schema]]"
  - "[[DES-001-location]]"
  - "[[DES-003-catalog]]"
updated: 2026-12-29
---

## 内容
利用者の位置情報は許可を得て店舗特定に用いる。

## 受け入れ基準
- [ ] 位置情報を拒否した状態で位置取得が行われず、拒否時の案内が表示される。
- [ ] 店舗を特定した後、利用者にひも付く移動履歴が保存されていないことを確認する。
