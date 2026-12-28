---
id: NFR-003
parent: "[[001-req-signature-dish]]"
type: req-item
category: non-functional
priority: Must
status: todo
design_doc:
  - "[[ADR-001-runtime]]"
  - "[[DES-002-screen]]"
  - "[[DES-005-acceptance]]"
updated: 2026-12-28
---

## 内容
店舗確認に必要な表示と配布物を軽量に保つ。 容量の数値上限は未確定。

## 受け入れ基準
- [ ] 画像・動画の取得を止めても店名・一品と候補の表示が[[NFR-001-display-time]] の性能基準を満たす。
- [ ] 検証した配布物のダウンロード容量とインストール後の容量を端末別に記録する。
