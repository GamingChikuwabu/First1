---
id: DES-003
parent: "[[001-design-signature-dish]]"
type: design-item
category: DES
req_ids:
  - "[[FR-001-identify-restaurant]]"
  - "[[FR-005-missing-information]]"
  - "[[NFR-001-display-time]]"
  - "[[NFR-002-offline-recovery]]"
  - "[[NFR-004-external-data-terms]]"
  - "[[NFR-005-location-privacy]]"
status: draft
updated: 2027-01-01
---

## 概要・目的
同梱台帳のビルド検証・フレーバー分離・掲載運用・時刻評価、および端末ローカル 1 件キャッシュとの整合・失効削除ルール。本番・受入では編集用正解表から端末で再配布・保存（同梱台帳および端末 1 件キャッシュ）できる項目だけを検証して書き出し、開発動作確認専用フレーバー（`development`）には単独店舗ダミー台帳を物理分離して同梱する。端末側での UTC 有効期限・時計異常・ローカルキャッシュ失効削除の判定は全フレーバーで共通とする。JSON スキーマ・全フィールド制約・ローカルキャッシュスキーマ・開発用ダミー台帳の初期値仕様・アクセスパターンの正本は [[DB-001-catalog-schema]] に記載する。

## 設計詳細

### 本番・受入台帳（`assets/catalog.json`）の生成・掲載運用・UTC 評価とキャッシュ整合
- 公開台帳 `assets/catalog.json` のキー集合・型・クロス行制約・サンプル JSON は [[DB-001-catalog-schema]] に従い、未知キー・重複キーを拒否する。
- `builtAt` は配布用 CI が台帳生成開始時に同期済み UTC 時計から一度だけ採番する秒精度日時。生成器は同じ値をビルド記録（`private/catalog/build.json`）と `assets/catalog.json` に渡す。出荷時は署名対象の台帳から再読し、記録との完全一致、実在する `YYYY-MM-DDThh:mm:ssZ`、全行で `builtAt < validUntil` を検証し、違反なら出荷を止める。端末は同梱値を読み、欠落・形式不正・期限との矛盾は台帳破損として扱う。`schemaVersion` は整数 `1`、`revision` は正整数かつ前回配布版超、`stores` は非空配列。`id` / `name` / `buildingId` / `floor` は trim 済み非空文字列、`id` は一意。単独店も実在建物ごとの固有 `buildingId` を払い出し、共有ダミー値は禁止。建物・階・店名の組が重複する場合は区画名を `floor` に含める。`exclusive` は bool、同建物に複数店がある時は全店 `false`。
- `lat` / `lon` は客席中心の有限数（±90 / ±180 以内）、`radiusM` は有限の正数。中心・端席・隣店舗で各 10 fix を採り、端席を含む半径で隣店の誤確定がないことを確認する。包含条件を満たせない地点は `exclusive = false` とし候補選択で扱う。独立に一意と確認した受入店舗の失敗を候補扱いで合格にしない。
- `dish` は `null` または trim 済み非空文字列、URL は `null` または [[DES-004-links]] の正規形式。`attribution` は必須の非空文字列配列（帰属不要なら空配列）。`validUntil` は実在する UTC 日時 `YYYY-MM-DDThh:mm:ssZ`、境界時刻は失効。構造・参照違反はビルド拒否、実行時も 1 行の破損で台帳全体を無効にする。正常な行の自然失効は行単位で除外する。
- 仮地域・青葉街区の自動テスト用仮データは `test/fixtures/catalog.json` 専用、開発動作確認用ダミーデータは `assets/development/catalog.json` 専用として本番から隔離する。編集者は店舗回答、看板、提供終了日、座標、確認日を `private/catalog/stores.json` に記録。別の承認者が回答・現地と照合し、`private/catalog/terms.json` の提供元 × 項目ごとの出典・確認日・許可範囲（`redistributionAllowed`、同梱台帳および端末 1 件キャッシュ双方の保存可否を確認する `deviceStorageAllowed`、即時撤回要否 `immediateRemovalRequired`）・帰属・保存期限・削除条件を確認する。`tool/validate_catalog.dart` は承認 ID・項目値・帰属文・期限を突合し、未承認・空配列・仮 ID（`id` および `buildingId` の双方で `^(dev|demo|fixture|test|mock)([-_]|$)`、大文字小文字無視）・仮名称（`values` 全体で `仮店舗|仮料理|青葉街区|開発用ダミー`）・fixture 由来・期限切れ・端末保存不可または条件不明を本番生成・検証時に拒否する。編集用ファイルは配布しない。
- 毎週変更・リンクを確認。承認期限を分散し、行ごとに 21 日以内に再承認・提出。失効は最終確認＋30 日、提供終了、表示許諾期限の最短。終了・誤掲載・提供元削除条件該当は当日に確認して修正版（`revision` 単調増加・該当行削除または修正）を提出し、審査・インストール完了まで別途追跡する。未更新端末は通信状態にかかわらず古い情報を保持し得る。
- **UTC 時計評価とローカル 1 件キャッシュの整合・確実削除ルール:**
  - 判定時刻は UTC。端末 UTC が `builtAt` 未満なら時計設定を案内し、`builtAt` と等しい時点から評価できる。行およびローカルキャッシュは `now < validUntil` の間だけ有効。初回判定で壁時計と単調時計の組をメモリに取り、以後の壁時計が単調経過から求めた予測より 2 秒超遅れた場合も時計設定を案内する。利用時刻・最大 UTC・保存時刻を永続化しない。既存の `maxSeenUtc` キーは初回読込前に破棄し、欠損・破損・未来値のいずれも判定に使わない。
  - **ローカルキャッシュ整合と先行削除（[[NFR-004-external-data-terms]]・[[NFR-005-location-privacy]]）:** 起動時・再試行・時計再確認時の事前検証、前景表示中の失効監視タイマー・リンク操作・候補選択時の再評価、および `writeStoreCache` 完了直後の再確認において、以下のいずれかに該当する場合はキャッシュを使用せず即座に確定表示を消去（`store = null` / `Phase.loading`）した上で `deleteStoreCache()` で物理削除する（`"ioError"` 時は `Phase.saveFailed`、非起動中に期限到来・アプリ更新で無効化されていた場合も次の利用に先立ち削除される）。
    - 同梱台帳の読込・厳格検証に失敗した（台帳破損）。
    - 端末時計異常（`now < catalog.builtAt` または壁時計の単調時計比 2 秒超巻き戻し）を検出した（時刻の正しさを検証できないためキャッシュを再利用せず削除）。
    - 未来時計を含む理由で台帳全行が失効した（`now >= validUntil` が全行に該当）。
    - キャッシュの JSON 破損・サイズ超過・`cacheSchemaVersion != 1`・`flavor != currentFlavor`・`store.exclusive != true` を検出した。
    - キャッシュの `catalogRevision != catalog.revision` または `catalogBuiltAt != catalog.builtAt` である（アプリ更新で台帳が差し替わった旧版キャッシュ）。
    - キャッシュの `store.id` が現台帳 `catalog.byId` に存在しない（店舗削除・提供元削除条件による除外）、または 13 項目いずれかが現台帳行と一致しない（一品更新・URL 変更・期限短縮・`exclusive` 変更による無効化）。
    - キャッシュの `now >= store.validUntil`（または `catalogBuiltAt >= store.validUntil`）である（期限到来）。
  - 時計設定からの復帰または明示的な「日時を再確認」でメモリ基準を破棄し、端末 UTC と `builtAt` だけで新規判定する。未来時計で全件失効した場合も同じ操作を提供する。正しい UTC へ戻し `builtAt` 以上で有効行があれば、データ消去なしに再測位・再算出・キャッシュ再作成を経て表示を回復する。初回オフラインの時計の正しさは保証できないため、厳密な期限保証・当日撤回・端末からの強制削除を求める素材、条件不明の素材は同梱および端末キャッシュの対象外とする。全件失効・復帰は [[DES-002-screen]] に従う。

### 開発専用フレーバー定義とアセット・読み込み・キャッシュ分離方式
- `android/app/build.gradle.kts` の既存 `flavorDimensions += "distribution"` に 3 フレーバーを定義し、責務と識別設定を分離する。表示名は各フレーバーの `manifestPlaceholders["appName"]` と `AndroidManifest.xml` の `android:label="${appName}"` で切り替え、端末ランチャー上で誤認を防ぐ（採用根拠: 本リポジトリの AGP 9.3.1 では `buildFeatures.resValues` がデフォルト `false` であり `resValue` 方式は明示有効化漏れによる AAPT2 リンク失敗リスクと生成リソース増加を伴うため、`buildFeatures.resValues` 不要で既存 `AndroidManifest.xml` の `${applicationName}` と同じ仕組みの `manifestPlaceholders` を採用する）。
  - `production`（本番配布）: `applicationId = "com.example.first1"`（サフィックスなし）、表示名 `first1`、同梱台帳は `assets/catalog.json` のみ、キャッシュ `flavor = "production"`、計測ログなし、全ビルド種別（`debug` / `profile` / `release`、ストア配布は `release`）。
  - `acceptance`（受入性能試験）: `applicationIdSuffix = ".acceptance"`、表示名 `first1 (Acceptance)`、同梱台帳は本番と同一の `assets/catalog.json` のみ、キャッシュ `flavor = "acceptance"`、受入計測ログあり（`appFlavor == 'acceptance'` / `BuildConfig.FLAVOR == "acceptance"`、詳細は [[DES-005-acceptance]]）、全ビルド種別（受入試験は実機 `release` AOT）。
  - `development`（開発・動作確認専用）: `applicationIdSuffix = ".development"`（本番・受入と同一端末へ並列インストール可能）、表示名 `first1 (Dev)`、同梱台帳は `assets/development/catalog.json` のみ、キャッシュ `flavor = "development"`、受入計測ログ（`First1Timing`）なし、匿名診断ログ（`First1Debug`）は `developmentDebug` のみ有効（`developmentProfile` は非出力）、`debug` / `profile` のみ許可し `developmentRelease` バリアントは AGP `androidComponents.beforeVariants`（`withFlavor("distribution" to "development").withBuildType("release")`）で `enable = false` として無効化する。
- **キャッシュのフレーバー間隔離:** 3 フレーバーは異なる `applicationId` を持つため Android OS が `/data/data/<applicationId>/no_backup/store_cache/` を物理隔離し、さらに `current.json` 内の `flavor` フィールドと実行時 `appFlavor`（未指定は `"production"`）を照合して不一致時は即時削除する二層隔離を行う。これにより `development` のダミー店舗キャッシュが `production` / `acceptance` 側へ混入・再利用される経路を構造的に遮断する。
- 同梱分離方式として **Flutter 標準の `pubspec.yaml` flavor 条件付きアセット登録**を採用する。`flutter.default-flavor: production` を維持したまま、`flutter.assets` に `path: assets/catalog.json`（`flavors: [production, acceptance]`）と `path: assets/development/catalog.json`（`flavors: [development]`）を排他登録する。`private/catalog/` および `test/fixtures/` は登録しない。Flutter のアセットバンドル生成処理（`matchesFlavor`）により、`production`・`acceptance` ビルドおよびフレーバー未指定（`null`）時は `assets/development/catalog.json` が `flutter_assets/` へ物理コピーされず `AssetManifest.bin` にも収録されない。
- アプリ側の読み込み分離は `lib/features/store/data/catalog_asset_service.dart` が Flutter 標準のコンパイル時定数 `appFlavor`（`package:flutter/services.dart`）を参照して行う。`appFlavor == 'development'` の場合のみ `'assets/development/catalog.json'` を読み込み、それ以外（`'production'` / `'acceptance'` / `null`）は常に `'assets/catalog.json'` を `rootBundle.loadString(..., cache: false)` で読み込むフェイルクローズ設計とする。単体テストからパス解決を検証できるよう、`CatalogAssetService` にはフレーバーを差し替え可能な解決ロジックを持たせる。`CatalogRepository`・`Catalog.parse`・`CatalogClock`・`StoreCacheRepository`・`matchStores`・`StoreViewModel`・`StoreScreen` は本番と完全同一経路を通る。
- 不採用方式の根拠: Gradle の Android `assets/` ソースセットや `resValue` へ JSON を置く方式は `rootBundle` と経路が分断され [[API-001-device-channel]] への追加メソッドが必要になる。また `--dart-define` 等でパスのみ切り替える方式は `pubspec.yaml` から本番 APK/AAB へのダミーファイル物理同梱を防げないため不採用とする。

### `tool/validate_catalog.dart` と Gradle 検証タスクの境界・混入防止検査
- 本番・受入向けコマンド（`generate PREVIOUS_REVISION NEW_REVISION` / `verify PREVIOUS_REVISION`）の厳格な検証契約（`private/catalog/` 突合、CI `builtAt` 照合、`revision > previous`、`origin == 'fieldVerified'`、編集者 ≠ 承認者、`redistributionAllowed == true`・`deviceStorageAllowed == true`・`immediateRemovalRequired == false`、空配列・期限切れ・仮データ拒否）は一切緩和せず維持し、仮 ID 拒否パターンは `id` および `buildingId` の双方で `^(dev|demo|fixture|test|mock)([-_]|$)`（大文字小文字無視）、仮名称拒否パターンは `values` 全体で `仮店舗|仮料理|青葉街区|開発用ダミー` とする。
- 開発用ダミー台帳向けコマンド `verify-dev` を `tool/validate_catalog.dart` に追加する。`verify-dev` は `assets/development/catalog.json` のみを対象とし、`private/catalog/` や `PREVIOUS_CATALOG_REVISION` に依存せず以下を検証する。
  - `Catalog.parse` による [[DB-001-catalog-schema]] 共通スキーマ検証および [[DES-004-links]] の URL 正規形式適合。
  - `stores.length == 1` かつ単独行が `exclusive == true` であること。
  - `id` および `buildingId` が `dev-` プレフィックスであること（仮データであることの明示識別かつ本番拒否パターン `^(dev|demo|fixture|test|mock)([-_]|$)` に確実に該当させる）。
  - 実行時点の UTC 時刻で `builtAt <= nowUtc < validUntil` を満たし、かつ有効期間の上限として `validUntil - builtAt <= 365日`（`Duration(days: 365)` 以内）を満たすこと（失効時または 365 日超過の実質無期限値・長期固定値検出時は非 0 で終了、残存 30 日未満の場合は標準エラーへ更新推奨警告を出力）。
- 有効期限更新用の補助コマンド `refresh-dev` を `tool/validate_catalog.dart` に追加する。明示実行時にのみ `assets/development/catalog.json` の `builtAt` を実行当日 UTC `00:00:00Z`、`validUntil` を `builtAt + 365日` の UTC `00:00:00Z`、`revision` を +1 で再生成し、直後に `verify-dev` で整合を確認する（通常ビルドでの自動書き換えは行わず Git 差分汚染を防ぐ）。
- Gradle タスク境界（`android/app/build.gradle.kts`）:
  - `verifyCatalog`（`tool/validate_catalog.dart verify`）は `productionRelease` / `acceptanceRelease` のコンパイルタスク（`compileFlutterBuildProductionRelease` / `compileFlutterBuildAcceptanceRelease`）の前提タスクとして紐づける（`developmentRelease` は `beforeVariants` で無効化済みのためリリースビルド自体が成立しない）。
  - `verifyDevelopmentCatalog`（`tool/validate_catalog.dart verify-dev`）を新設し、`compileFlutterBuildDevelopmentDebug` および `compileFlutterBuildDevelopmentProfile` の前提タスクに紐づけることで、`flutter run --flavor development` 実行時にスキーマ破損や期限切れ・365 日超過をビルド前検知する。
  - 本番・受入配布物への混入防止検査: `productionRelease` / `acceptanceRelease` について、AAB（`bundle*Release`、`SingleArtifact.BUNDLE` の単一 `.aab` 内 `base/assets/flutter_assets/`）および APK（`assemble*Release`、`SingleArtifact.APK` の出力ディレクトリまたは `BuiltArtifactsLoader` から取得した `.apk` が 1 件以上存在することを前提検証した上で、全 `.apk` 内 `assets/flutter_assets/`）のビルド後 Zip 検査を実行する。検査では (1) `assets/catalog.json` が存在し検証済み `assets/catalog.json` とバイト完全一致すること、(2) 全エントリに `assets/development/`（`assets/development/catalog.json`）・`private/catalog/`・`test/fixtures/` に一致するパスが 0 件であること、(3) `flutter_assets/assets/` 配下（AAB は `base/assets/flutter_assets/assets/`、APK は `assets/flutter_assets/assets/`）に格納されるファイルが `assets/catalog.json` のみであること（検査対象を `flutter_assets/assets/` 配下に限定し、Flutter が `flutter_assets/` 直下へ自動生成する `FontManifest.json` や `AssetManifest.bin` 等との誤検知を防ぐ）、を機械検証し違反時（APK 0 件を含む）はビルドを失敗させる。

### 開発フレーバーでの模擬位置による動作確認手順
- 動作確認は単独店舗 1 件（`dev-solo-1`, `exclusive: true`, 基準座標 `lat: 35.0`, `lon: 139.0`, `radiusM: 30`、仕様は [[DB-001-catalog-schema]]）による [[FR-001-identify-restaurant]] の初回キャッシュ作成・再起動ヒット・範囲外削除を対象とする。アプリ側へのモック測位ロジック・座標入力 UI・切替 UI は追加せず、[[DES-001-location]]・[[API-001-device-channel]] の実経路をそのまま通す。
- エミュレータ確認手順: `flutter run --flavor development` でインストール・起動し、精確な位置権限を許可した上で Android Emulator の Extended Controls（Location）または `adb emu geo fix 139.0 35.0`（引数順は経度→緯度）で基準座標を送信する。`GPS_PROVIDER` 経由で精度 `0 < accuracyM <= 20m`・鮮度 0〜5 秒の fix が渡ると、`d + accuracyM <= 30m` により初回はキャッシュ保存完了後に `開発用ダミー・一番食堂` と `開発用ダミー・看板定食` が自動確定表示され、同一座標での再起動ではキャッシュヒット経路で表示される。
- 実機確認手順: Android 開発者向けオプションの「仮の現在地情報アプリを選択」から模擬位置アプリを指定し、基準座標（緯度 `35.0`, 経度 `139.0`、水平精度 `0 超 20m 以下`、`GPS_PROVIDER` / `NETWORK_PROVIDER`、鮮度 0〜5 秒。`accuracy = 0` や `fused` のみ出力する設定は [[DES-001-location]] の適合条件により棄却されるため避ける）を送信した状態でアプリを起動または「現在地で再確認」を実行する。
- 範囲外削除の確認（任意）: 基準座標から十分離れた位置（例: 緯度 `35.001`, 経度 `139.0`、約 111m 離隔）を模擬位置として送信し、詳細画面の「現在地で再確認」またはアプリ再起動を実行すると、`development` フレーバーのローカルキャッシュが削除され候補 0 件案内（「該当する店舗がありません」）へ遷移することを確認できる。
- 匿名診断ログの確認（`developmentDebug` のみ）: `flutter run --flavor development`（Debug ビルド）実行時に `First1Debug` タグ／プレフィックスでフェーズ遷移・`gen`・`perm`・`service`・`providers`・`fix_src`・`fix_provider`・`fix_result`・`acc_bucket`・`age_bucket`・`reason`・`elapsed_ms`・`cache`・`cache_invalid`・`candidates`・`outcome` が確認でき、`developmentProfile` では 0 行となる（許可・禁止フィールドの正本は [[DB-001-catalog-schema]]、ガード条件は [[API-001-device-channel]] を参照）。

```mermaid
flowchart LR
  E["編集・現地10fix実測 (private/catalog/stores.json)"] --> A["別承認者が権利照合 (terms.json: deviceStorageAllowed含む)"]
  A --> V["CI: builtAt一回採番・tool/validate_catalog.dart"]
  V -->|違反あり| X["ビルド・出荷停止"]
  V -->|verifyCatalog + AAB/APK混入検査合格| B["assets/catalog.json (production/acceptanceのみ)"]
  D1["開発用ダミー台帳 (assets/development/catalog.json)"] --> D2["verifyDevelopmentCatalog (verify-dev)"]
  D2 -->|違反・期限切れ| X2["開発ビルド停止 (refresh-devで更新)"]
  D2 -->|合格・developmentRelease無効| B2["development専用同梱 (debug/profile)"]
  B --> S["CatalogAssetService (appFlavor分岐)"]
  B2 --> S
  S --> R["端末読込: 既存maxSeenUtc破棄・台帳厳格検証"]
  R --> T["UTC判定: builtAt≦now・壁時計遅れ≦2秒・validUntil未満"]
  T --> CV["ローカル1件キャッシュ整合検証 (flavor・revision・builtAt・13項目一致・期限)"]
  CV -->|不整合・失効・時計異常・台帳破損| CD["deleteStoreCacheで即時物理削除"]
  CV -->|有効| OK["再測位後のヒット判定へ引渡し"]
```

## 実装・検証チェックリスト
- [ ] 配布物と条件台帳を照合し、未承認・端末保存不可・期限切れ・要削除素材の除外、帰属表示、および旧版台帳更新・失効・時計異常時のローカルキャッシュ先行削除を確認する。
- [ ] `production` / `acceptance` のリリース APK（1 件以上存在することを前提検証）・AAB に対し、`assets/catalog.json` のバイト一致、`assets/development/`・`private/catalog/`・`test/fixtures/` の 0 件混入、および `flutter_assets/assets/` 配下が `assets/catalog.json` のみであることをビルド後検査およびアーカイブ一覧（`unzip -l` / `jar tf`）で確認する。
- [ ] `developmentRelease` バリアントが無効化されてビルドできないこと、および `developmentDebug` / `developmentProfile` 実行時に `verifyDevelopmentCatalog` が動作し 365 日超過や失効を拒否することを確認する。
- [ ] `CatalogAssetService` が `development` のみ `assets/development/catalog.json`、それ以外（`production` / `acceptance` / `null`）は `assets/catalog.json` を選択すること、およびローカルキャッシュの `flavor` 不一致時に即時削除されることを単体テストで検証する。
- [ ] `developmentDebug` で `First1Debug` 匿名診断ログが出力され禁止項目が 0 件であること、および `developmentProfile`・`production`・`acceptance` で `First1Debug` が 0 行であることを確認する。
- [ ] `development` フレーバーをエミュレータまたは実機で起動し、模擬位置 `(35.0, 139.0)`（水平精度 `0 超 20m 以下`、`GPS_PROVIDER` / `NETWORK_PROVIDER`、鮮度 0〜5 秒）で初回キャッシュ作成・再起動ヒット・範囲外 `(35.001, 139.0)` でのキャッシュ削除を確認する。
