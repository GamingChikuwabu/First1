---
id: DB-001
parent: "[[001-design-signature-dish]]"
type: design-item
category: DB
req_ids:
  - "[[FR-001-identify-restaurant]]"
  - "[[FR-002-select-restaurant]]"
  - "[[FR-004-external-links]]"
  - "[[FR-005-missing-information]]"
  - "[[NFR-001-display-time]]"
  - "[[NFR-002-offline-recovery]]"
  - "[[NFR-004-external-data-terms]]"
  - "[[NFR-005-location-privacy]]"
status: draft
updated: 2026-12-30
---

## 概要・対象ドメイン
本 MVP はサーバー DB および端末ローカル永続 RDB/KVS（SQLite / SharedPreferences 等への利用者データ保存）を持たない一方、厳格なスキーマ・版管理・クロス行整合制約・有効期限管理を持つ構造化データストアとして **公開用同梱 JSON 台帳（`assets/catalog.json`）** を採用する。本ノートでは公開台帳、配布除外の編集用正解表・条件台帳（`private/catalog/stores.json`, `private/catalog/terms.json`）、および開発動作確認専用フレーバー（`development`）でのみ同梱する **開発用ダミー台帳（`assets/development/catalog.json`）** のデータモデル・制約・アクセスパターン・ライフサイクルを定義する。フレーバー分離・ビルド時検証境界・CI での `builtAt` 採番検証・現地 10 fix 実測・UTC 時計評価手順は [[DES-003-catalog]]、URL 正規形式は [[DES-004-links]] に従う。

## ER図
```mermaid
erDiagram
  EDITORIAL_STORE }o--o{ TERMS_RECORD : "verifies_terms"
  EDITORIAL_STORE ||--o| STORE : "builds_public_row"
  CATALOG ||--|{ STORE : "contains"

  CATALOG {
    int schemaVersion "固定値1"
    int revision "正整数・単調増加"
    string builtAt "UTC秒精度ISO8601"
  }

  STORE {
    string id PK "一意・trim済非空"
    string name "店名・trim済非空"
    string buildingId "実在建物固有ID"
    string floor "階・重複時は区画名併記"
    double lat "緯度 -90..90"
    double lon "経度 -180..180"
    double radiusM "有限正数メートル"
    bool exclusive "同建物複数店時は全店false"
    string dish "nullable・看板メニュー1品"
    string postUrl "nullable・正規InstagramURL"
    string mapUrl "nullable・正規GoogleMapsURL"
    string validUntil "UTC秒精度ISO8601"
    string_array attribution "必須・帰属文配列"
  }

  EDITORIAL_STORE {
    string storeId PK "承認対象店舗ID"
    string approvalId "承認者確認ID"
    string confirmedAt "確認日"
    string dishEndDate "提供終了日"
  }

  TERMS_RECORD {
    string providerItemKey PK "提供元x項目キー"
    string sourceUrl "利用条件出典"
    string checkedAt "確認日"
    string licenseExpiry "表示許諾期限"
  }
```

## テーブル / コレクション定義

### catalog（公開同梱台帳ルート: `assets/catalog.json`）
- **責務:** `pubspec.yaml` の `flutter.assets` で `flavors: [production, acceptance]` にのみ登録する公開用読み取り専用台帳のルートオブジェクト。版管理・生成時刻・店舗一覧を保持する（開発用ダミー台帳 `assets/development/catalog.json` も同一のルート 4 キー構造に準拠する）。
- **カラム / フィールド定義:**

| カラム名 | 型 | NULL / デフォルト | 制約・説明 |
| --- | --- | --- | --- |
| `schemaVersion` | integer | NOT NULL / なし | 整数 `1` 固定（ビルド・実行時共通）。不一致は台帳破損扱い |
| `revision` | integer | NOT NULL / なし | 正整数（`>= 1`、ビルド・実行時共通）。前回配布版より厳密に大きい値の検証はビルド・出荷時専用 |
| `builtAt` | string | NOT NULL / なし | 実在する UTC 日時 `YYYY-MM-DDThh:mm:ssZ` かつ全行で `builtAt < validUntil`（ビルド・実行時共通）。CI 採番値・ビルド記録との完全一致検証はビルド・出荷時専用 |
| `stores` | `array<Store>` | NOT NULL / なし | 非空配列（1 件以上、ビルド・実行時共通）。要素は `Store` スキーマに完全一致 |

- **ルート制約・リレーション:**
  - 上記 4 キー集合を必須とし、未知キー・重複キーをビルド時・実行時ともに拒否する。
  - `stores` と 1 対多（1 件以上）の包含関係を持ち、1 行でも構造・型・参照違反があれば台帳全体を無効（破損）とする。

### stores（公開店舗エントリ: `catalog.stores[]`）
- **責務:** 端末内 Haversine 照合、候補表示・識別、看板メニュー表示、外部リンク起動、帰属表示および有効期限判定に必要な最小限の公開項目のみを保持する。
- **カラム / フィールド定義:**

| カラム名 | 型 | NULL / デフォルト | 制約・説明 |
| --- | --- | --- | --- |
| `id` | string | NOT NULL / なし | PK 相当。trim 済み非空文字列、台帳内で一意（ビルド・実行時共通）。仮 ID・fixture 由来禁止および承認 ID 突合はビルド・出荷時専用 |
| `name` | string | NOT NULL / なし | trim 済み非空文字列。確認済みの店舗名 |
| `buildingId` | string | NOT NULL / なし | trim 済み非空文字列。単独店も実在建物ごとの固有 ID を払い出し、共有ダミー値禁止 |
| `floor` | string | NOT NULL / なし | trim 済み非空文字列。同一建物・階・店名が重複する場合は区画名を `floor` に含める |
| `lat` | number (double) | NOT NULL / なし | 有限数、`[-90, 90]`。客席領域の代表中心緯度 |
| `lon` | number (double) | NOT NULL / なし | 有限数、`[-180, 180]`。客席領域の代表中心経度 |
| `radiusM` | number (double) | NOT NULL / なし | 有限の正数（`> 0`）。端席を含み隣店の誤確定がない実測半径（メートル） |
| `exclusive` | boolean | NOT NULL / なし | 単独自動確定の許可フラグ。同一 `buildingId` に複数店が存在する場合は全店 `false` |
| `dish` | string | NULL 可 / `null` | `null` または trim 済み非空文字列（看板メニュー 1 品） |
| `postUrl` | string | NULL 可 / `null` | `null` または [[DES-004-links]] の正規形式（`https://www.instagram.com/p/.../` または `/reel/.../`） |
| `mapUrl` | string | NULL 可 / `null` | `null` または [[DES-004-links]] の正規形式（`https://www.google.com/maps/search/?api=1&query=...&query_place_id=...`） |
| `validUntil` | string | NOT NULL / なし | 実在する UTC 日時 `YYYY-MM-DDThh:mm:ssZ`。`builtAt < validUntil`、端末評価は `now < validUntil`（境界時刻は失効） |
| `attribution` | `array<string>` | NOT NULL / なし | 必須配列（帰属不要時は `[]`）。各要素は非空文字列 |

- **公開契約サンプル JSON（キー集合・型参照用、仮データ自体は `test/fixtures/` 専用）:**
```json
{
  "schemaVersion": 1,
  "revision": 1,
  "builtAt": "2026-12-28T00:00:00Z",
  "stores": [
    {
      "id": "demo-a",
      "name": "仮店舗・青葉食堂",
      "buildingId": "demo-building-a",
      "floor": "1階",
      "lat": 35.0,
      "lon": 139.0,
      "radiusM": 18,
      "exclusive": false,
      "dish": "仮料理・焼き野菜定食",
      "postUrl": null,
      "mapUrl": null,
      "validUntil": "2027-01-01T00:00:00Z",
      "attribution": []
    }
  ]
}
```
- **リレーション・参照整合性:**
  - 全 13 キー集合を必須とし、未知キー・重複キーをビルド時および実行時に拒否する。
  - 論理グルーピングキー `buildingId` により同一建物内の店舗集合を参照する（照合時の展開キー）。同一 `buildingId` に属する行が 2 件以上の場合は全行 `exclusive == false` を強制する。
  - `(buildingId, floor, name)` の組が重複しないことをビルド時および実行時に検証する。
  - **検証フェーズの境界:**
    - **ビルド・出荷時専用検証:** `revision` の前回配布版超、CI 採番値・ビルド記録と `builtAt` の完全一致、`private/catalog/stores.json`・`terms.json` の承認 ID・帰属・期限突合、仮 ID・`test/fixtures/` および `assets/development/` 由来データの混入防止、現地 10 fix 実測に基づく `radiusM`・`exclusive` 妥当性。
    - **ビルド時・実行時共通検証:** ルート 4 キー・店舗 13 キーの過不足／未知キー／重複キー、`schemaVersion == 1`、`revision >= 1`、`builtAt`・`validUntil` の実在 UTC 形式と `builtAt < validUntil`、`stores` 非空、各フィールドの型・有限値・範囲・URL 正規形式、`id` 一意、同一 `buildingId` 複数店時の全店 `exclusive == false`、`(buildingId, floor, name)` 重複なし。
  - 構造・スキーマ違反は 1 行でも台帳全体を破損扱いとする一方、スキーマ正常な行の自然失効（`now >= validUntil`）は行単位で照合対象から除外する。

### 編集用・権利管理データ（配布除外: `private/catalog/`）
- **責務:** 本番台帳の生成元および外部データ利用条件（[[NFR-004-external-data-terms]]）の監査証跡。アプリ配布物（AAB/APK）には一切含めない。なお、ER 図内の `EDITORIAL_STORE` / `TERMS_RECORD` の属性名はビルド時検証に関わる主要項目の概念表現であり、実際の管理項目は以下のとおりとする。
- **構成:**
  - `private/catalog/stores.json`: 店舗回答、看板、提供終了日、座標、確認日、承認 ID を記録する編集用正解表。
  - `private/catalog/terms.json`: 提供元 × 項目ごとの出典、確認日、許可範囲、帰属文、保存期限、削除条件を記録する条件台帳。
- **リレーション・参照整合性:**
  - `tool/validate_catalog.dart` が `stores.json` と `terms.json` を突合し、承認 ID・項目値・帰属文・有効期限を検証した上で、再配布・端末保存可能な項目のみを `assets/catalog.json` へ書き出す。未承認・仮 ID（`id` および `buildingId` の双方で `^(dev|demo|fixture|test|mock)([-_]|$)`、大文字小文字無視）・仮名称（`values` 全体で `仮店舗|仮料理|青葉街区|開発用ダミー`）・fixture 由来・期限切れ・利用条件不明の行は本番生成時に拒否する。

### 開発用ダミー台帳（`development` フレーバー専用: `assets/development/catalog.json`）
- **責務:** 本番実店舗データ未確定の段階でも、`development` フレーバー（`debug` / `profile` のみ）で [[FR-001-identify-restaurant]] の単独店舗自動確定表示（`exclusive: true`）をエミュレータ・実機の模擬位置で動作確認するためのダミー台帳。`pubspec.yaml` の `flavors: [development]` により `production` / `acceptance` 配布物から物理分離する（自動テスト用 `test/fixtures/catalog.json` とは別ファイルとして独立維持する）。
- **スキーマ適合および固有仕様:**

| 項目 | 初期値・規定値 | 制約・選定根拠 |
| --- | --- | --- |
| `schemaVersion` / `revision` | `1` / `1`（更新時単調増加） | 公開台帳と同一のルート 4 キー構造に完全適合 |
| `builtAt` / `validUntil` | `2026-12-30T00:00:00Z` / `2027-12-30T00:00:00Z` | `builtAt + 365日`（UTC `00:00:00Z`）の 1 年有限期間（下記「有効期限方針」参照） |
| `stores` 件数・`exclusive` | 単独 1 件のみ・`exclusive: true` | オーナー確定方針（単独店舗の自動確定表示のみ確認）に一致 |
| `id` / `buildingId` | `"dev-solo-1"` / `"dev-building-solo-1"` | 双方 `dev-` プレフィックスで `test/fixtures/` と区別しつつ本番仮 ID 拒否パターン（上記定義）に該当 |
| `name` / `floor` / `dish` | `"開発用ダミー・一番食堂"` / `"1階"` / `"開発用ダミー・看板定食"` | 実店舗との誤認防止および本番禁止語句検査対象 |
| `lat` / `lon` / `radiusM` | `35.0` / `139.0` / `30` | 模擬位置入力が容易で、適合精度上限 20m でも `d + accuracyM <= 30` で確実に自動確定 |
| `postUrl` / `mapUrl` | [[DES-004-links]] 正規形式ダミー URL | Dart `normalizeLink`・Kotlin `canonicalLink` 通過と `ACTION_VIEW` 引渡し確認用（実店舗 URL ではない） |
| `attribution` | `["開発用ダミーデータ"]` | 詳細画面での帰属文表示を確認する非空文字列配列 |

- **開発用ダミー台帳の初期データ仕様（`assets/development/catalog.json`）:**
```json
{
  "schemaVersion": 1,
  "revision": 1,
  "builtAt": "2026-12-30T00:00:00Z",
  "stores": [
    {
      "id": "dev-solo-1",
      "name": "開発用ダミー・一番食堂",
      "buildingId": "dev-building-solo-1",
      "floor": "1階",
      "lat": 35.0,
      "lon": 139.0,
      "radiusM": 30,
      "exclusive": true,
      "dish": "開発用ダミー・看板定食",
      "postUrl": "https://www.instagram.com/p/dev_solo_1/",
      "mapUrl": "https://www.google.com/maps/search/?api=1&query=Dev%20Solo%20Shokudo&query_place_id=ChIJDevSoloDummy001",
      "validUntil": "2027-12-30T00:00:00Z",
      "attribution": [
        "開発用ダミーデータ"
      ]
    }
  ]
}
```
- **有効期限方針（`DB-001` 本番運用規約との整合）:**
  - 本番台帳（`assets/catalog.json`）の「最終確認＋30 日・21 日以内再承認」は実店舗情報の鮮度および [[NFR-004-external-data-terms]] の外部データ利用条件を守るための規約であり、外部権利元を持たない架空の開発用ダミーデータには適用しない。
  - 一方で、`2099-12-31T23:59:59Z` のような実質無期限の固定値は採用しない（万一の誤混入時に自然失効の安全弁が機能せず、期限検証経路の実運用性も失われるため）。また、通常ビルドのたびに Git 追跡下の JSON を自動書き換えする方式もワーキングツリー汚染と再現性低下を招くため不採用とする。
  - したがって、`assets/development/catalog.json` は **1 年（厳密に 365 日）単位の有限期限**（初期値 `builtAt: "2026-12-30T00:00:00Z"`、`validUntil: "2027-12-30T00:00:00Z"`）を採用し、開発ビルド時に `tool/validate_catalog.dart verify-dev` が `builtAt <= 端末UTC < validUntil` および上限 `validUntil - builtAt <= 365日`（`Duration(days: 365)` 以内）を機械検証する（失効時または 365 日超過時はビルドエラー、残存 30 日未満で警告）。失効前後の更新は明示コマンド `tool/validate_catalog.dart refresh-dev` で `builtAt` を実行当日 UTC `00:00:00Z`、`validUntil` を `builtAt + 365日` の UTC `00:00:00Z`、`revision` を +1 で再生成してコミットする（詳細: [[DES-003-catalog]]）。
  - 自動テスト用 `test/fixtures/catalog.json` は固定時刻テストの再現性を保つため現行のまま独立維持し、開発用ダミー台帳と共用しない。

## インデックス・アクセスパターン設計
- **起動時一括読込・検証（[[NFR-001-display-time]] 予算 40ms）:** アプリ起動時に権限確認と並行してフレーバー対応の同梱台帳（本番・受入は `assets/catalog.json`、開発は `assets/development/catalog.json`）を一括読込・厳格パースし、不変のインメモリ構造と `id` 索引マップ・`buildingId` グルーピングマップを構築する。実機計測で台帳読込 40ms 超が 10 回中 2 回以上となった場合は [[ADR-001-runtime]] に従い索引付き SQLite への移行を比較評価する。
- **現在地照合・候補展開（[[NFR-001-display-time]] 予算 30ms）:** 端末 UTC で `now < validUntil` の有効行のみを走査し、倍精度未丸めの Haversine 距離で `d <= radiusM + accuracyM` を満たす行を抽出。該当 `buildingId` の全有効行をマップから展開し `id` で重複排除した上で、距離（数値）・階・店名・`id`（文字列 Unicode 順）にソートする（[[DES-001-location]]）。
- **外部リンク復帰時の単一店舗参照:** メモリ退避した確定店舗 `id` と現在台帳の `revision` を用い、`id` 索引マップから O(1) で行を取得し有効期限を再確認する（[[DES-002-screen]]）。
- **表示中の失効監視:** 有効な候補・確定店舗のうち最短の `validUntil` を算出し、前景表示中の再評価タイマーに設定する。

## ライフサイクル・マイグレーション・セキュリティ
- **削除・保持期限（TTL）:**
  - 本番・受入台帳（`assets/catalog.json`）の各店舗行の `validUntil` は「最終確認日＋30 日」「提供終了日」「表示許諾期限」の最短値とし、承認期限を分散して行ごとに 21 日以内に再承認・ストア提出を行う。
  - 開発用ダミー台帳（`assets/development/catalog.json`）は外部権利元を持たない架空データのため 30 日・21 日再承認の対象外とし、1 年（365 日）単位の有限期限＋`verify-dev` 検知＋`refresh-dev` 更新で管理する。
  - 終了・誤掲載は当日に確認して修正版を提出し、審査・インストール完了まで追跡する。厳密な期限保証・当日撤回・端末からの強制削除を求める素材や利用条件不明の素材は同梱対象外とする。
  - 端末上で利用者の移動履歴・座標・確定店舗 ID・選択値・利用時刻を永続化しない（メモリ保持のみ、`detached` / プロセス終了で全破棄）。
- **PII・暗号化・ログ配慮:**
  - `assets/catalog.json` および `assets/development/catalog.json` には公開可能な店舗・看板メニュー情報（開発用は架空ダミー情報）のみを含め、個人情報（PII）や利用者識別子を一切格納しない。
  - 既存の `maxSeenUtc` 永続キーが存在する場合は初回読込前に破棄し、欠損・破損・未来値のいずれも判定に使わない（[[DES-003-catalog]]）。
  - 例外文を含め、ログおよび端末永続領域へ座標・店舗 ID・選択値を出力しない。
- **マイグレーション・初期データ:**
  - スキーマ破壊的変更時は `schemaVersion` をインクリメントし、通常更新時は `revision` を単調増加させてアプリ更新（ストア配布）で `assets/catalog.json` 全体を原子的に差し替える。
  - 自動テスト用仮データ（`test/fixtures/catalog.json`）はテスト専用、開発用ダミー台帳（`assets/development/catalog.json`）は `pubspec.yaml` の `flavors: [development]` 専用として隔離し、`tool/validate_catalog.dart` およびリリース APK/AAB アセット検査により本番・受入配布物への混入を防止する。

## 実装・検証チェックリスト
- [ ] `assets/catalog.json` および `assets/development/catalog.json` に対し、キー過不足・重複キー・型違反・`builtAt >= validUntil`・同一 `buildingId` 複数店での `exclusive: true`・`(buildingId, floor, name)` 重複がビルド時および実行時パーサーで確実に拒否されることを単体テストで検証する。
- [ ] `pubspec.yaml` の `flutter.assets` で `assets/catalog.json` が `production` / `acceptance`、`assets/development/catalog.json` が `development` にのみ条件付き登録され、`production` / `acceptance` の APK・AAB に `assets/development/`・`private/catalog/`・`test/fixtures/` が一切含まれないことを確認する。
- [ ] `assets/development/catalog.json` が `Catalog.parse`・[[DES-004-links]] の URL 正規検証・`tool/validate_catalog.dart verify-dev`（`validUntil - builtAt <= 365日` の上限検証を含む）を通過し、かつ `id` および `buildingId` の `^(dev|demo|fixture|test|mock)([-_]|$)` パターンと `values` 全体の `開発用ダミー` 語句が本番 `generate` / `verify` で拒否されることを確認する。
- [ ] 既存 `maxSeenUtc` キーの初回読込前破棄と、アプリ終了後の端末永続領域・ログに座標・店舗 ID・選択値・利用時刻が残らないことを確認する。
- [ ] 実機計測で台帳読込 40ms・照合 30ms の内部予算を確認し、超過時は [[ADR-001-runtime]] の基準に従い SQLite 比較を検討する。
