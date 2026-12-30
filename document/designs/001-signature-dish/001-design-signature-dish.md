---
id: 001-design-signature-dish
type: design
req_doc: "[[001-req-signature-dish]]"
status: draft
phase: mvp
tags:
  - design
related: []
created: 2026-12-28
updated: 2026-12-30
---

# 着席した店舗の看板メニュー 設計書

## 1. 全体アーキテクチャ
- 対応要件: [[001-req-signature-dish]]
- システム構成・データの流れ

```mermaid
flowchart LR
  A["店舗確認・承認 (private/catalog)"] -->|生成・verifyCatalog| B["本番・受入台帳 (assets/catalog.json)"]
  A2["開発ダミー台帳 (assets/development/catalog.json)"] -->|verify-dev| B2["development専用同梱 (debug/profile)"]
  B --> S["フレーバー別台帳読込 (CatalogAssetService)"]
  B2 --> S
  S --> D["端末内照合 (Flutter/Riverpod)"]
  C["許可済み前景測位 (first1/device)"] --> D
  D --> E["単一ダーク画面"]
  E -->|タップ / ACTION_VIEW| F["Instagram投稿・Google地図"]
```

## 2. 採用技術スタックと根拠
- **フロントエンド:** Flutter・Riverpod・material_ui（根拠: 既存Androidアプリで単一ダーク画面と状態を一元管理）
- **バックエンド:** バックエンドなし（完全クライアント完結）／編集時検証とストア経由のリリース配布（根拠: 起動時の通信待ちを排除し、初訪問・圏外でも 500ms 以内表示を狙う）
- **データ・キャッシュ:** 本番・受入は版管理した同梱 JSON `assets/catalog.json`、開発動作確認専用フレーバー（`development`）のみ flavor 条件付きアセット `assets/development/catalog.json` へ分離（根拠: 初訪問・圏外でも台帳を参照可能、利用者データ・履歴は永続保存せず、本番・受入配布物への仮データ混入を構造的に防ぐ）
- **外部連携:** Android 標準 `LocationManager` による前景測位（`MethodChannel "first1/device"`）、Instagram 個別投稿と Google Maps の外部 URL 起動（`ACTION_VIEW`）

## 3. API・インターフェース共通方針
- **バックエンド HTTP API・外部サービス API 連携:** 該当なし（理由: 起動時の通信待ちを排除し圏外動作と 500ms 以内表示を両立するため、完全クライアント完結・同梱台帳照合を採用する。Instagram 個別投稿および Google Maps は `ACTION_VIEW` による外部 URL 起動のみで API 通信を行わない）。
- **クライアント⇔ネイティブ境界インターフェース:** あり。Flutter（Dart）と Android ネイティブ（Kotlin）間の境界契約として単一の `MethodChannel("first1/device")` を設け、権限確認・権限要求・位置サービス確認・設定画面起動・世代管理付き前景測位・測位取消・外部 URL 起動の 7 メソッドを定義する。詳細仕様は [[API-001-device-channel]] を参照。
- **共通方針:**
  - **権限・プライバシー前提:** Manifest に `ACCESS_COARSE_LOCATION` と `ACCESS_FINE_LOCATION` のみを宣言し、背景位置権限・外部位置 SDK は導入しない。精確な位置権限（`fine`）が確認できるまで測位 API を呼ばず、座標・店舗 ID・選択値・URL は例外文を含めログや永続領域へ出力しない。
  - **エラー・ステータス契約:** 失敗時は明示的なステータスコード（測位系 `denied` / `coarse` / `off` / `timeout` / `cancelled` / `unavailable`、URL 起動系 `noHandler` / `blocked` / `invalid`）を返し、画面側の回復導線へ 1 対 1 で対応づける。
  - **タイムアウト・冪等性・取消:** 測位は単調時計 3 秒タイムアウト。単調増加の `generation` 番号で新規呼出前に旧世代を冪等 `cancel` し、全終了経路で `removeUpdates` を実行、Dart 側も旧世代応答を無視する。
  - **`contracts/` 連携方針:** 外部 HTTP API を持たないため `contracts/openapi.yaml` は作成しない（`contract_ref: ""`）。設計フェーズでは [[API-001-device-channel]] を境界契約の正本（SSOT）とし、実装フェーズで Dart / Kotlin 双方のチャネル実装へ直接転記する。

## 4. データモデル・DB全体方針
- **サーバー DB・端末ローカル永続 RDB/KVS:** 該当なし（理由: ユーザー情報・移動履歴・店舗キャッシュ・利用時刻・`maxSeenUtc` を端末永続領域に保存しないステートレス照合方針とし、[[NFR-005-location-privacy]] と [[NFR-002-offline-recovery]] を満たすため）。
- **構造化データストア（同梱台帳・編集元データ・開発用ダミー台帳）:** あり。厳格なスキーマ・版管理・クロス行整合制約・有効期限管理を持つ公開用同梱 JSON 台帳（`assets/catalog.json`）を採用し、配布除外の編集用正解表・利用条件台帳（`private/catalog/stores.json` / `private/catalog/terms.json`）からビルド時検証を経て生成する。また、開発動作確認専用フレーバー（`development`）向けに同一スキーマ（ルート 4 キー・店舗 13 キー）に適合する単独店舗ダミー台帳（`assets/development/catalog.json`）を分離配置する。詳細定義は [[DB-001-catalog-schema]]、フレーバー分離・ビルド検証・現地調査・UTC 評価運用は [[DES-003-catalog]] を参照。
- **全体 ER 図:**

```mermaid
erDiagram
  EDITORIAL_STORE }o--o{ TERMS_RECORD : "verifies_terms"
  EDITORIAL_STORE ||--o| STORE : "generates"
  CATALOG ||--|{ STORE : "contains"
```

- **命名規約・整合性:** JSON フィールドは `lowerCamelCase`、日時は実在する UTC 秒精度 `YYYY-MM-DDThh:mm:ssZ`。`schemaVersion`（`1` 固定）・単調増加の `revision`・CI 採番の `builtAt` で版管理し、未知キー・重複キー・型違反・1 行破損は台帳全体を無効化する一方、正常行の自然失効（`now >= validUntil`）は行単位で除外する。
- **マイグレーション・シード・将来拡張:** 本番台帳更新はストア経由のアプリ更新で全体差し替えとする。自動テスト用フィクスチャ（`test/fixtures/catalog.json`）はテスト専用、開発用ダミー台帳（`assets/development/catalog.json`）は `development` フレーバー専用に隔離し、`pubspec.yaml` の flavor 条件付きアセット定義・Gradle での `developmentRelease` 無効化・`tool/validate_catalog.dart` およびリリース APK/AAB 検査により本番・受入配布物への混入を多層で遮断する。実機計測で台帳読込 40ms 超が 10 回中 2 回以上となった場合は [[ADR-001-runtime]] に従い索引付き SQLite を比較評価する。
- **保持期限・PII 保護方針:** 各店舗行の有効期限（`validUntil`）は最終確認＋30 日・提供終了・表示許諾期限の最短値とし、21 日以内に再承認する。利用者の位置・店舗 ID・選択履歴・利用時刻は永続保存せず、既存の `maxSeenUtc` キーも初回読込前に破棄する。

## 5. ディレクトリ・契約方針
実装時は feature-first 構成（`lib/features/store/` 配下の `data`・`domain`・`presentation` および `lib/core/`）で画面・測位・台帳読込・外部リンクを分け、`assets/catalog.json` を本番・受入用の公開台帳、`assets/development/catalog.json` を開発専用ダミー台帳とする。編集用正解表と確認証跡（`private/catalog/`）および自動テスト用仮データ（`test/fixtures/`）は全フレーバーの配布物から除外する。台帳データモデルは [[DB-001-catalog-schema]]、フレーバー分離・生成・検証・運用契約は [[DES-003-catalog]]、実行環境の選定理由は [[ADR-001-runtime]] に記載する。

- Android は `minSdk 26`、標準 `LocationManager` と Kotlin `MethodChannel("first1/device")` を採用する。Manifest に `ACCESS_COARSE_LOCATION` と `ACCESS_FINE_LOCATION` を宣言。URL 起動は `ACTION_VIEW` で直接行う。外部 SDK 追加・背景権限・アプリ内モック測位および切替 UI は追加しない。境界契約は [[API-001-device-channel]]、測位・照合・外部リンク設計は [[DES-001-location]] と [[DES-004-links]] を参照。
- `android/app/build.gradle.kts` の `flavorDimensions += "distribution"` に `production`（本番配布、`applicationId = "com.example.first1"`、表示名 `first1`）・`acceptance`（受入試験、`applicationIdSuffix = ".acceptance"`、表示名 `first1 (Acceptance)`）・`development`（開発動作確認、`applicationIdSuffix = ".development"`、表示名 `first1 (Dev)`、`release` バリアント無効化）の 3 フレーバーを定義する。フレーバー別の受入試験境界は [[DES-005-acceptance]] を参照。
- `pubspec.yaml` は `flutter.default-flavor: production` を維持し、`flutter.assets` の flavor 条件付き登録により `assets/catalog.json` を `flavors: [production, acceptance]`、`assets/development/catalog.json` を `flavors: [development]` にのみ割り当てる。`lib/features/store/data/catalog_asset_service.dart` が `appFlavor` に応じて読み込みパスを分岐し、検証・生成境界は [[DB-001-catalog-schema]] と [[DES-003-catalog]] に従う。

## 6. 設計リスク・未解決事項
> [!warning] リスク・要確認事項
> - 開発用ダミー店舗（`assets/development/catalog.json`）および自動テスト用仮データ（`test/fixtures/catalog.json`）は本番・受入から分離されているが、公開前に実店舗での現地確認・承認および `private/catalog/` からの本番 `assets/catalog.json` 生成が必要。
> - 初訪問の冷起動と新規測位を含む 500ms 達成は未実測。合否および既知位置なし条件での再検討要否は [[DES-005-acceptance]] の実機試験で判定する（要件改定の明示承認なしに対象除外・出荷合格とはしない）。
> - 同梱方式では未更新端末が古い情報を保持し得るため、提出〜公開期間や緊急訂正頻度に応じて [[ADR-001-runtime]] の基準で静的差分配信を再評価する。

## 7. 設計・ADR一覧
![[001-design-progress.base]]
