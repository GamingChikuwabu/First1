---
id: DES-003
parent: "[[001-design-signature-dish]]"
type: design-item
category: DES
req_ids:
  - "[[NFR-005-location-privacy]]"
  - "[[NFR-004-external-data-terms]]"
  - "[[NFR-002-offline-recovery]]"
  - "[[FR-001-identify-restaurant]]"
  - "[[FR-005-missing-information]]"
  - "[[NFR-001-display-time]]"
status: draft
updated: 2026-12-29
---

## 概要・目的
同梱台帳のビルド検証・掲載運用・時刻評価。編集用正解表から、端末で再配布・保存できる項目だけを検証して書き出し、端末側での UTC 有効期限と時計異常を判定する。JSON スキーマ・全フィールド制約・アクセスパターンの正本は [[DB-001-catalog-schema]] に記載する。

## 設計詳細
- 公開台帳 `assets/catalog.json` のキー集合・型・クロス行制約・サンプル JSON は [[DB-001-catalog-schema]] に従い、未知キー・重複キーを拒否する。
- builtAtは配布用CIが台帳生成開始時に同期済みUTC時計から一度だけ採番する秒精度日時。生成器は同じ値をビルド記録とassets/catalog.jsonに渡す。出荷時は署名対象の台帳から再読し、記録との完全一致、実在するYYYY-MM-DDThh:mm:ssZ、全行でbuiltAt < validUntilを検証し、違反なら出荷を止める。端末は同梱値を読み、欠落・形式不正・期限との矛盾は台帳破損として扱う。schemaVersionは整数1、revisionは正整数かつ前回配布版超、storesは非空配列。id/name/buildingId/floorはtrim済み非空文字列、idは一意。単独店も実在建物ごとの固有buildingIdを払い出し、共有ダミー値は禁止。建物・階・店名の組が重複する場合は区画名をfloorに含める。exclusiveはbool、同建物に複数店がある時は全店false。
- lat/lonは客席中心の有限数（±90/±180以内）、radiusMは有限の正数。中心・端席・隣店舗で各10fixを採り、端席を含む半径で隣店の誤確定がないことを確認する。包含条件を満たせない地点はexclusive=falseとし候補選択で扱う。独立に一意と確認した受入店舗の失敗を候補扱いで合格にしない。
- dishはnullまたはtrim済み非空文字列、URLはnullまたは [[DES-004-links]] の正規形式。attributionは必須の非空文字列配列（帰属不要なら空配列）。validUntilは実在するUTC日時 YYYY-MM-DDThh:mm:ssZ、境界時刻は失効。構造・参照違反はビルド拒否、実行時も1行の破損で台帳全体を無効にする。正常な行の自然失効は行単位で除外する。
- 仮地域・青葉街区の仮店舗・料理はtest/fixtures/専用。編集者は店舗回答、看板、提供終了日、座標、確認日を private/catalog/stores.json に記録。別の承認者が回答・現地と照合し、private/catalog/terms.json の提供元×項目ごとの出典・確認日・許可範囲・帰属・保存期限・削除条件を確認する。tool/validate_catalog.dart は承認ID・項目値・帰属文・期限を突合し、未承認・仮ID・fixture由来・期限切れを本番生成時に拒否する。編集用ファイルは配布しない。
- 毎週変更・リンクを確認。承認期限を分散し、行ごとに21日以内に再承認・提出。失効は最終確認＋30日、提供終了、表示許諾期限の最短。終了・誤掲載は当日に確認して修正版を提出し、審査・インストール完了まで別途追跡する。未更新端末は通信状態にかかわらず古い情報を保持し得る。
- 判定時刻はUTC。端末UTCがbuiltAt未満なら時計設定を案内し、builtAtと等しい時点から評価できる。行は now < validUntil の間だけ有効。初回判定で壁時計と単調時計の組をメモリに取り、以後の壁時計が単調経過から求めた予測より2秒超遅れた場合も時計設定を案内する。利用時刻・最大UTCを永続化しない。既存のmaxSeenUtcキーは初回読込前に破棄し、欠損・破損・未来値のいずれも判定に使わない。時計設定からの復帰または明示的な「日時を再確認」でメモリ基準を破棄し、端末UTCとbuiltAtだけで新規判定する。未来時計で全件失効した場合も同じ操作を提供する。正しいUTCへ戻しbuiltAt以上で有効行があれば、データ消去なしに表示を回復する。初回オフラインの時計の正しさは保証できないため、厳密な期限保証・当日撤回・端末からの削除を求める素材、条件不明の素材は同梱しない。全件失効・復帰は [[DES-002-screen]] に従う。

```mermaid
flowchart LR
  E["編集・現地10fix実測 (private/catalog/stores.json)"] --> A["別承認者が権利照合 (terms.json)"]
  A --> V["CI: builtAt一回採番・tool/validate_catalog.dart"]
  V -->|違反あり| X["ビルド・出荷停止"]
  V -->|署名対象再読一致| B["assets/catalog.json 同梱配布"]
  B --> R["端末読込: 既存maxSeenUtc破棄・スキーマ検証"]
  R --> T["UTC判定: builtAt≦now・壁時計遅れ≦2秒・validUntil未満"]
```

## 実装・検証チェックリスト
- [ ] 配布物と条件台帳を照合し、未承認・期限切れ・要削除素材の除外、帰属表示、旧版での失効処理を確認する。
