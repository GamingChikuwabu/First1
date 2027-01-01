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
updated: 2027-01-01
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
  C["許可済み前景測位 (first1/device)"] --> D["端末内照合・キャッシュ判定 (Flutter/Riverpod)"]
  S --> D
  LC["端末ローカル1件キャッシュ (noBackupFilesDir/store_cache/current.json)"] <-->|"原子的読込・書込・削除 (first1/device)"| D
  D --> E["単一ダーク画面"]
  E -->|タップ / ACTION_VIEW| F["Instagram投稿・Google地図"]
```

## 2. 採用技術スタックと根拠
- **フロントエンド:** Flutter・Riverpod・material_ui（根拠: 既存Androidアプリで単一ダーク画面と状態を一元管理）
- **バックエンド:** バックエンドなし（完全クライアント完結）／編集時検証とストア経由のリリース配布（根拠: 起動時の通信待ちを排除し、圏外動作とヒット時 500ms 以内表示を両立する）
- **データ・キャッシュ:** 本番・受入は版管理した同梱 JSON `assets/catalog.json`、開発動作確認専用フレーバー（`development`）のみ flavor 条件付きアセット `assets/development/catalog.json` へ分離する。加えて、直近に一意特定した単独店舗 1 件のみを保持する端末ローカルキャッシュとして、Android 内部領域 `Context.noBackupFilesDir` 配下の単一 JSON ファイル（`store_cache/current.json`）を既存 `MethodChannel("first1/device")` 経由の原子的書込・削除で管理する（根拠: 新規サードパーティパッケージを追加せず軽量性を保ちつつ、ヒット時 500ms 表示・圏外再利用・バックアップ／端末間移行除外・未完成状態の排除・1 件限定と移動履歴非保存を満たす。選定比較は [[ADR-001-runtime]] を参照）
- **外部連携:** Android 標準 `LocationManager` による前景測位および内部領域キャッシュ I/O（`MethodChannel "first1/device"`）、Instagram 個別投稿と Google Maps の外部 URL 起動（`ACTION_VIEW`）

## 3. API・インターフェース共通方針
- **バックエンド HTTP API・外部サービス API 連携:** 該当なし（理由: 起動時の通信待ちを排除し圏外動作とヒット時 500ms 以内表示を両立するため、完全クライアント完結・同梱台帳＋端末 1 件キャッシュ構成を採用する。Instagram 個別投稿および Google Maps は `ACTION_VIEW` による外部 URL 起動のみで API 通信を行わない）。
- **クライアント⇔ネイティブ境界インターフェース:** あり。Flutter（Dart）と Android ネイティブ（Kotlin）間の境界契約として単一の `MethodChannel("first1/device")` を設け、権限確認・権限要求・位置サービス確認・設定画面起動・世代管理付き前景測位・測位取消・外部 URL 起動の 7 メソッドに加え、端末ローカル 1 件キャッシュの読込・原子的書込・確実削除の 3 メソッド（計 10 メソッド）を定義する。詳細仕様は [[API-001-device-channel]] を参照。
- **共通方針:**
  - **権限・プライバシー・永続領域保護前提:** Manifest に `ACCESS_COARSE_LOCATION` と `ACCESS_FINE_LOCATION` のみを宣言し、背景位置権限・外部位置 SDK および通信権限（`INTERNET` / `ACCESS_NETWORK_STATE`）は追加しない。精確な位置権限（`fine`）が確認できるまで測位 API を呼ばず、座標・生 `accuracyM`・生 `elapsedRealtimeNanos`・店舗 ID・建物 ID・店名・料理名・階・選択値・URL・帰属文・キャッシュ／台帳 JSON 本文・例外生文・実壁時計時刻・移動履歴・識別子（全項目は [[DB-001-catalog-schema]] の禁止項目一覧に従う）はログへ出力しない（匿名診断ログの許可範囲は下記 `First1Debug` を参照）。ローカルキャッシュは `Context.noBackupFilesDir` 配下へ限定し、`AndroidManifest.xml` に `android:allowBackup="false"`・`android:fullBackupContent="@xml/backup_rules"`（`android/app/src/main/res/xml/backup_rules.xml`）・`android:dataExtractionRules="@xml/data_extraction_rules"`（`android/app/src/main/res/xml/data_extraction_rules.xml`、`<cloud-backup>` と `<device-transfer>` の双方で有効な全 5 ドメイン `root`・`file`・`database`・`sharedpref`・`external` の `path="."` を `<exclude>` 指定）を明示設定する。
  - **ログ分離・診断方針（`First1Timing` / `First1Debug`）:** 既存の受入性能計測ログ `First1Timing` は `acceptance` フレーバー専用として維持する。開発時の測位・照合・キャッシュ切り分け用に匿名診断コンソールログ `First1Debug` を設け、**`developmentDebug` ビルドのみ**有効化する（Dart: `kDebugMode && appFlavor == 'development'`、Kotlin: `BuildConfig.DEBUG && BuildConfig.BUILD_TYPE == "debug" && BuildConfig.FLAVOR == "development"` ※ Flutter Gradle Plugin が `profile` buildType を `initWith(debugBuildType)` で作成し `isDebuggable = true` を継承するため、`BuildConfig.DEBUG` 単独では `developmentProfile` を除外できない。よって `BUILD_TYPE == "debug"` を併用する）。`production`（`productionDebug` / `productionRelease`）・`acceptance`（`acceptanceDebug` / `acceptanceRelease`）・`developmentProfile` では一切出力せず、ガード偽時は文字列生成・フォーマット処理を行わない。許可項目はフェーズ遷移・`generation`・権限/サービス状態・有効プロバイダ種別・採用/棄却理由コード・精度/鮮度バケット・失敗理由コード・相対経過 ms・キャッシュ状態コード・候補件数・結果種別に限定する（許可・禁止項目の正本は [[DB-001-catalog-schema]]、契約は [[API-001-device-channel]] を参照）。
  - **エラー・ステータス契約:** 失敗時は明示的なステータスコード（測位系 `denied` / `coarse` / `off` / `timeout` / `cancelled` / `unavailable` および `timeout`・`unavailable` の詳細 `reason` コード `no_provider` / `provider_disabled` / `provider_error` / `timeout_no_fix` / `timeout_inaccurate` / `timeout_stale` / `invalid_response`、URL 起動系 `noHandler` / `blocked` / `invalid`、キャッシュ系 `ok` / `empty` / `corrupt` / `saved` / `deleted` / `invalid` / `ioError`）を返し、画面側の回復導線へ 1 対 1 で対応づける。
  - **タイムアウト・冪等性・取消・直列化:** 測位は単調時計 30 秒タイムアウト（`30_000_000_000L` ns、`production` / `acceptance` / `development` 全フレーバー共通）。単調増加の `generation` 番号で新規呼出前に旧世代を冪等 `cancel` し、全終了経路で `removeUpdates` を実行、Dart 側も旧世代応答を無視する。キャッシュ I/O 3 メソッドは Kotlin 側の単一スレッド専用 I/O Executor で直列実行し、`deleteStoreCache` は `store_cache/` 未存在時もディレクトリ作成・`Os.fsync` なしで冪等に `"deleted"` を返し、`writeStoreCache` は一時ファイル→`fsync`→再読込検証→原子的置換→親ディレクトリ `fsync`（失敗時は一時ファイルと置換先正本の双方を削除）により未完成状態の残存を防ぐ。
  - **`contracts/` 連携方針:** 外部 HTTP API を持たないため `contracts/openapi.yaml` は作成しない（`contract_ref: ""`）。設計フェーズでは [[API-001-device-channel]] を境界契約の正本（SSOT）とし、実装フェーズで Dart / Kotlin 双方のチャネル実装へ直接転記する。

## 4. データモデル・DB全体方針
- **サーバー DB・端末ローカル RDB（SQLite 等）:** 該当なし（理由: バックエンドを持たず、端末側で永続保持するのは直近に一意特定した単独店舗 1 件のみであり、SQLite の WAL/SHM 運用・依存追加・ページ残存対策は過剰なため。選定根拠は [[ADR-001-runtime]] を参照）。
- **構造化データストア（同梱台帳・編集元データ・開発用ダミー台帳）および端末ローカル 1 件キャッシュ:** あり。厳格なスキーマ・版管理・クロス行整合制約・有効期限管理を持つ公開用同梱 JSON 台帳（`assets/catalog.json`）、配布除外の編集用正解表・利用条件台帳（`private/catalog/stores.json` / `private/catalog/terms.json`）、開発動作確認専用フレーバー（`development`）向けの単独店舗ダミー台帳（`assets/development/catalog.json`）に加え、直近に一意特定した単独店舗 1 件のみを保持する **端末ローカル 1 件キャッシュ（`<noBackupFilesDir>/store_cache/current.json`）** を定義する。詳細定義は [[DB-001-catalog-schema]]、フレーバー分離・ビルド検証・現地調査・UTC 評価とキャッシュ失効削除運用は [[DES-003-catalog]] を参照。
- **全体 ER 図:**

```mermaid
erDiagram
  EDITORIAL_STORE }o--o{ TERMS_RECORD : "verifies_terms"
  EDITORIAL_STORE ||--o| STORE : "generates"
  CATALOG ||--|{ STORE : "contains"
  STORE ||--o| LOCAL_STORE_CACHE : "caches_single_exclusive"
```

- **命名規約・整合性:** JSON フィールドは `lowerCamelCase`、日時は実在する UTC 秒精度 `YYYY-MM-DDThh:mm:ssZ`。台帳は `schemaVersion`（`1` 固定）・単調増加の `revision`・CI 採番の `builtAt` で版管理し、未知キー・重複キー・型違反・1 行破損は台帳全体を無効化する一方、正常行の自然失効（`now >= validUntil`）は行単位で除外する。ローカル 1 件キャッシュは `cacheSchemaVersion`（`1` 固定）・`flavor`・`catalogRevision`・`catalogBuiltAt`・単独店舗 `store`（`exclusive == true` 固定、公開店舗 13 キー完全一致）の 5 キー厳格構造とし、1 項目でも不整合・破損・期限切れがあれば使用せず即時削除する。
- **マイグレーション・シード・将来拡張:** 本番台帳更新はストア経由のアプリ更新で全体差し替えとし、台帳 `revision` / `builtAt` や店舗内容が変化した端末では次回起動時の事前検証で旧ローカルキャッシュを自動削除して新台帳から再作成する。自動テスト用フィクスチャ（`test/fixtures/catalog.json`）はテスト専用、開発用ダミー台帳（`assets/development/catalog.json`）は `development` フレーバー専用に隔離し、`pubspec.yaml` の flavor 条件付きアセット定義・Gradle での `developmentRelease` 無効化・`tool/validate_catalog.dart` およびリリース APK/AAB 検査により本番・受入配布物への混入を多層で遮断する。ローカルキャッシュは 3 フレーバーの異なる `applicationId` による OS サンドボックス分離と JSON 内 `flavor` 照合の二層で隔離する。実機計測で台帳読込 40ms 超が 10 回中 2 回以上となった場合は [[ADR-001-runtime]] に従い索引付き SQLite を比較評価する。
- **保持期限・削除・PII 保護方針:** 各店舗行の有効期限（`validUntil`）は最終確認＋30 日・提供終了・表示許諾期限の最短値とし、21 日以内に再承認する。端末ローカルキャッシュには店舗の識別・範囲照合・店名と一品表示・外部リンク・有効性／利用条件確認に必要な店舗 1 件の情報のみを保存し、利用者の測位座標、測位・来店時刻の履歴、保存時刻、候補一覧、手動選択履歴、`maxSeenUtc`、利用者識別子は一切保存・ログ出力しない。範囲外確認時・別店舗切替時（旧 1 件を先行削除後に新 1 件のみ原子的保存）・期限到来（非起動中の失効を含む）・店舗情報無効化・提供元削除条件該当・時計異常・破損時は使用せず確実に物理削除する。既存の `maxSeenUtc` キーも初回読込前に破棄する。

## 5. ディレクトリ・契約方針
実装時は feature-first 構成（`lib/features/store/` 配下の `data`・`domain`・`presentation` および `lib/core/`）で画面・測位・台帳読込・ローカルキャッシュ（`LocalStoreCache`・`StoreCacheRepository`）・外部リンクを分け、`assets/catalog.json` を本番・受入用の公開台帳、`assets/development/catalog.json` を開発専用ダミー台帳とする。編集用正解表と確認証跡（`private/catalog/`）および自動テスト用仮データ（`test/fixtures/`）は全フレーバーの配布物から除外する。台帳およびローカル 1 件キャッシュのデータモデルは [[DB-001-catalog-schema]]、フレーバー分離・生成・検証・運用契約は [[DES-003-catalog]]、実行環境と永続方式の選定理由は [[ADR-001-runtime]] に記載する。

- Android は `minSdk 26`、標準 `LocationManager` と Kotlin `MethodChannel("first1/device")` を採用する。Manifest に `ACCESS_COARSE_LOCATION` と `ACCESS_FINE_LOCATION` を宣言し、`<application>` へ `android:allowBackup="false"`・`android:fullBackupContent="@xml/backup_rules"`（`android/app/src/main/res/xml/backup_rules.xml`）・`android:dataExtractionRules="@xml/data_extraction_rules"`（`android/app/src/main/res/xml/data_extraction_rules.xml`、有効な全 5 ドメイン `root`・`file`・`database`・`sharedpref`・`external` を `path="."` で除外）を明示設定する。URL 起動は `ACTION_VIEW` で直接行い、ローカル 1 件キャッシュは `Context.noBackupFilesDir` 配下（`store_cache/current.json`）で Kotlin 単一スレッド I/O Executor が原子的書込・削除を行う。外部 SDK 追加・新規キャッシュプラグイン追加・背景権限・アプリ内モック測位および切替 UI は追加しない。境界契約は [[API-001-device-channel]]、測位・照合・キャッシュ判定・外部リンク設計は [[DES-001-location]] と [[DES-004-links]] を参照。
- `android/app/build.gradle.kts` の `flavorDimensions += "distribution"` に `production`（本番配布、`applicationId = "com.example.first1"`、表示名 `first1`）・`acceptance`（受入試験、`applicationIdSuffix = ".acceptance"`、表示名 `first1 (Acceptance)`）・`development`（開発動作確認、`applicationIdSuffix = ".development"`、表示名 `first1 (Dev)`、`release` バリアント無効化）の 3 フレーバーを定義する。各フレーバーは `applicationId` 分離とキャッシュ内 `flavor` 照合によりローカルキャッシュも相互隔離される。フレーバー別の受入試験境界は [[DES-005-acceptance]] を参照。
- `pubspec.yaml` は `flutter.default-flavor: production` を維持し、`flutter.assets` の flavor 条件付き登録により `assets/catalog.json` を `flavors: [production, acceptance]`、`assets/development/catalog.json` を `flavors: [development]` にのみ割り当てる。`lib/features/store/data/catalog_asset_service.dart` が `appFlavor` に応じて読み込みパスを分岐し、検証・生成境界は [[DB-001-catalog-schema]] と [[DES-003-catalog]] に従う。

## 6. 設計リスク・未解決事項
> [!warning] リスク・要確認事項
> - 開発用ダミー店舗（`assets/development/catalog.json`）および自動テスト用仮データ（`test/fixtures/catalog.json`）は本番・受入から分離されているが、公開前に実店舗での現地確認・承認および `private/catalog/` からの本番 `assets/catalog.json` 生成が必要。
> - キャッシュヒット時（今回の測位・同一店舗確認を含む）の冷起動 500ms 達成は未実測（初回・範囲外・失効のミス時と複数候補提示には起動 500ms 上限を適用しない）。合否および既知位置なし条件での再検討要否は [[DES-005-acceptance]] の実機試験で判定する（要件改定の明示承認なしに対象除外・出荷合格とはしない）。
> - 端末ストレージ逼迫・I/O 障害時の保存失敗および異常終了時の未完成一時ファイル掃討は、実装フェーズで単体テスト・計装テスト・実機障害注入試験により必ず検証する必要がある。
> - 同梱方式では未更新端末が古い情報を保持し得るため、提出〜公開期間や緊急訂正頻度に応じて [[ADR-001-runtime]] の基準で静的差分配信を再評価する。

## 7. 設計・ADR一覧
![[001-design-progress.base]]
