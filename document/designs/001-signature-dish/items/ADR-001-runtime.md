---
id: ADR-001
parent: "[[001-design-signature-dish]]"
type: design-item
category: ADR
req_ids:
  - "[[NFR-001-display-time]]"
  - "[[NFR-002-offline-recovery]]"
  - "[[NFR-003-lightweight-display]]"
  - "[[NFR-005-location-privacy]]"
  - "[[NFR-004-external-data-terms]]"
status: draft
updated: 2026-12-28
---

## 概要・目的
Android先行と端末内照合。Android先行、既存Flutter・Riverpodと同梱JSONを採用する。

## 設計詳細
- 受入3区間と内部予算は [[DES-005-acceptance]] に従う。起動220ms超が10回中2回以上ならネイティブ試作と比較、台帳読込40ms超が2回以上なら索引付きSQLiteを比較する。測位が支配的ならUI基盤変更で改善すると仮定しない。閾値は再評価の契機であり、受入は各試行500ms以内。
- 同梱方式ではストア経由で更新する。提出から公開まで9日超、または四半期に緊急訂正2件以上で静的差分配信を再評価。即時撤回が必要な提供元は同梱対象外。

## 実装・検証チェックリスト
- [ ] 実機計測で起動・測位・台帳処理・描画を切り分け、採用判断を再評価する。