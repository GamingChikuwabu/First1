---
id: NFR-002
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
  - "[[DES-002-screen]]"
  - "[[DES-003-catalog]]"
  - "[[DES-005-acceptance]]"
updated: 2026-12-31
---

## 内容
圏外・通信不良でも、今回の測位で確認できた店舗についてのみ結果を示す。再試行時も現在地とキャッシュの有効性を確認する。

## 受け入れ基準
- [ ] 通信を遮断し、今回も保存済み店舗の範囲内で一意に特定でき、有効な一品を確認できる場合、その店名と一品を表示する。
- [ ] 圏外での初回・範囲外・失効・測位不能をそれぞれ試す。必要な情報を確認できない場合は取得不能と再試行操作を示し、起動から画面遷移を通じて以前の店舗の確定結果を一瞬も表示しない。
- [ ] 圏外から復旧後、別店舗で再試行すると、今回の測位に対応する正しい結果に戻る。
