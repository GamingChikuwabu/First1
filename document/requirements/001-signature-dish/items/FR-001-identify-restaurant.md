---
id: FR-001
parent: "[[001-req-signature-dish]]"
type: req-item
category: functional
priority: Must
status: todo
design_doc:
  - "[[API-001-device-channel]]"
  - "[[DB-001-catalog-schema]]"
  - "[[DES-001-location]]"
  - "[[DES-003-catalog]]"
updated: 2026-12-29
---

## 内容
現在地から着席中の店舗を一意に特定できる場合、自動でその店の看板メニューを示す。

## 受け入れ基準
- [ ] 初訪問の単独店舗で起動する。検索・選択・スクロールを行わず、実際の店舗名と事前に正解として確認した看板メニュー名1品が同時に読める。
