---
id: FR-005
parent: "[[001-req-signature-dish]]"
type: req-item
category: functional
priority: Must
status: todo
design_doc:
  - "[[API-001-device-channel]]"
  - "[[DB-001-catalog-schema]]"
  - "[[DES-001-location]]"
  - "[[DES-002-screen]]"
  - "[[DES-003-catalog]]"
updated: 2026-12-29
---

## 内容
位置情報や店舗データが不足した場合、現在の状態と次に取れる操作を同じ画面に示す。

## 受け入れ基準
- [ ] 位置情報の拒否、測位不能、候補0件、看板メニュー未登録を個別に試す。拒否時は位置情報を許可する案内、測位不能・候補0件時は再試行操作、メニュー未登録時は確認済みの店名と未登録の表示を確認できる。
- [ ] いずれも別店舗・別の一品を正解として表示しない。
