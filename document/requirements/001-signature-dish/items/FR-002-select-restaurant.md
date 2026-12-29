---
id: FR-002
parent: "[[001-req-signature-dish]]"
type: req-item
category: functional
priority: Must
status: todo
design_doc:
  - "[[DB-001-catalog-schema]]"
  - "[[DES-001-location]]"
  - "[[DES-002-screen]]"
updated: 2026-12-29
---

## 内容
複合施設や上下階の店舗など、現在地だけでは判別できない場合、同じ画面で利用者が選ぶ。

## 受け入れ基準
- [ ] 同じ位置が複数店舗に該当する地点で起動する。着席中の店舗を含む候補の名前が読め、同名の候補には階などの識別情報がある。
- [ ] 候補を1回選択すると、同じ画面で選んだ店舗名とその看板メニュー1品が読める。
