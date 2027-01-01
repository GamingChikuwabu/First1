---
id: DES-001
parent: "[[001-design-signature-dish]]"
type: design-item
category: DES
req_ids:
  - "[[FR-001-identify-restaurant]]"
  - "[[FR-002-select-restaurant]]"
  - "[[FR-005-missing-information]]"
  - "[[NFR-001-display-time]]"
  - "[[NFR-002-offline-recovery]]"
  - "[[NFR-005-location-privacy]]"
status: draft
updated: 2027-01-01
---

## 概要・目的
前景再測位、店舗範囲照合、および端末ローカル 1 件キャッシュのヒット／ミス／範囲外削除判定。起動のたびに権限確認後に限り Android の測位アダプターを呼び、現在の測位結果を同梱台帳および有効な端末キャッシュと照合する。Flutter⇔Android 間の境界チャネル仕様は [[API-001-device-channel]]、台帳およびローカル 1 件キャッシュのスキーマ・禁止項目は [[DB-001-catalog-schema]]、時刻・台帳版との整合削除ルールは [[DES-003-catalog]] に従う。

## 設計詳細
- **起動時の並行読込・先行測位・キャッシュ事前整合検証:** 起動および再試行の開始直後に、同梱台帳読込・端末ローカル 1 件キャッシュ読込（`readStoreCache`）・権限確認（`permission` / `serviceEnabled`）の 3 系統を並行開始する。
  - **権限 OK かつ位置サービス ON の場合（並行先行測位）:** `permission == "fine"` かつ `serviceEnabled == true` を確認した直後（外部リンク復帰による復元でない限り）、台帳読込・キャッシュ読込・事前検証の完了を待たずに即座に `locate(generation)` を先行開始する（[[DES-005-acceptance]] のヒット時 500ms 予算の並行前提を満たす）。測位と並行して台帳と時計の評価およびキャッシュの厳格検証（`status != "corrupt"`・`cacheSchemaVersion == 1`・`flavor` 一致・`catalogRevision` / `catalogBuiltAt` 一致・`store.exclusive == true`・`catalog.byId[id]` との全 13 項目完全一致・`now < store.validUntil`）を実行し、1 項目でも不整合・失効・破損・台帳破損・時計異常・全件失効があれば即座に `deleteStoreCache()` で物理削除する（`readStoreCache` が `"corrupt"` を返した場合も確実削除検証のため Dart 側から `deleteStoreCache()` を呼ぶ）。台帳破損・時計異常・全件失効・`deleteStoreCache` の `"ioError"` を検出した場合は、進行中の測位を即座に `cancel(generation)` で取り消して該当画面（`Phase.corrupt` / `Phase.clock` / `Phase.expired` / `Phase.saveFailed`）へ遷移する。
  - **権限未許可または位置サービス OFF の場合（測位 0 回と先行削除）:** `permission != "fine"` または `!serviceEnabled` の場合は `locate` を一切呼ばない（測位呼出 0 回を厳守）。その上で並行開始済みの台帳・キャッシュ読込完了を待ち、キャッシュが `"corrupt"`・失効・無効化・台帳破損・時計異常・全件失効に該当する場合は `deleteStoreCache()` の完了を待ってから画面へ遷移する（非起動中に失効・無効化していたキャッシュを次の利用に先立ち確実に削除する）。
  - **重複異常時の表示優先順位:** 権限未許可／位置サービス OFF と台帳異常・削除失敗が重複した場合は、(1) `deleteStoreCache` の `"ioError"`（失効・破損キャッシュの確実削除失敗時は安全側として `Phase.saveFailed` を最優先）、(2) 権限未許可／位置サービス OFF（`Phase.denied` / `Phase.appSettings` / `Phase.off` — 利用者が位置利用を許可・有効化していない段階では権限・設定案内を優先し、非表示の失効キャッシュのみ先行削除済みとする）、の順に優先する。精確な位置許可かつ位置サービス ON の場合は台帳破損・時計異常・全件失効を測位結果より優先して `cancel(generation)` する。いずれの経路でも有効なキャッシュを含め、今回の測位で同一店舗かつ唯一該当と確認するまで画面へ確定表示しない。
- **権限確認・前景測位（起動ごとの再測位）:** 精確な位置の用途を説明し利用者操作で前景の Fine と Coarse を同時要求する。拒否は再要求、恒久拒否・概算のみはアプリ設定、位置サービス OFF は位置設定へ案内し、精確な位置の許可を再確認するまで位置 API を呼ばない。有効キャッシュが存在しても権限拒否・測位不能時はキャッシュを使用・表示しない。
- Kotlin の `LocationManager` に対し、精確な位置の許可・サービス ON 確認後、各試行開始時に存在し有効な `GPS_PROVIDER` と `NETWORK_PROVIDER` だけを対象集合 P として固定する。既知位置読取・更新要求とも P だけを使用し、`fused`・`passive` は参照しない。P が空の場合は `unavailable`（`reason: "no_provider"`）、`SecurityException` を除く読取・登録例外は `unavailable`（`reason: "provider_error"`）、`SecurityException` は優先捕捉し `permission() == "coarse"` なら `"coarse"` / それ以外は `"denied"`、途中で provider が無効化された場合は `unavailable`（`reason: "provider_disabled"`）、測位中の権限変更は `start()` と `checkState()` の双方で `coarse`（概算のみ）または `denied`（その他非 `fine`）として終了し、再試行時に P を作り直す。P の各 provider の既知位置を読む。水平精度が有限で 0 超 20m 以下、座標が有限かつ規定範囲内、`SystemClock.elapsedRealtimeNanos()` と `Location.elapsedRealtimeNanos` の差が 0〜5 秒の fix を採用する。複数なら新しい順、同時なら精度の良い順。既知位置（非 `null`）が不適合だった場合も、およびその後に登録した provider から受け取った 30 秒間の更新 fix が不適合だった場合も、非有限値判定を比較演算より先に置く順序（`invalid_coord` → `no_accuracy` → `invalid_accuracy`［`!isFinite()`］ → `zero_accuracy`［`<= 0f`］ → `over_20m` → `future` → `stale`）で単一理由を種別フラグへ記録した上で無視し、開始から単調時計で 30 秒（`30_000_000_000L` ns、全フレーバー共通）で `timeout`（または `invalid_coord` のみ時は `unavailable`）とする。
- **複数種別の棄却が同一 30 秒間に混在した場合の決定規則:** 適合 fix 未取得で 30 秒に到達した場合、厳格優先順位 (1) `timeout_inaccurate`（`no_accuracy` / `invalid_accuracy` / `zero_accuracy` / `over_20m` が 1 回以上）→ (2) `timeout_stale`（`stale` / `future` が 1 回以上）→ (3) `invalid_response`（`invalid_coord` のみ記録、`status` は `"unavailable"`）→ (4) `timeout_no_fix`（非 `null` fix が 0 件）で `reason` を 1 つに確定する。成功・失敗・取消の全経路で `removeUpdates` する。詳細契約および裸文字列互換フォールバックは [[API-001-device-channel]] に従う。
- Flutter⇔Kotlin 境界は `MethodChannel("first1/device")` を使用し、`permission` / `requestPermission` / `serviceEnabled` / `openSettings` / `locate` / `cancel` および `readStoreCache` / `writeStoreCache` / `deleteStoreCache` の詳細契約（引数・戻り値・ステータスコード・世代管理・冪等取消・原子的書込）は [[API-001-device-channel]] に従う。新規呼出・再試行前に旧世代を取消し、Dart 側も旧応答を無視する。
- **距離算出式と範囲判定:** UTC 期限内（`now < validUntil`）の行だけで照合する。基準点は客席領域の代表中心。Haversine 式 `d = 2R asin(sqrt(clamp(a, 0, 1)))`、`a = sin²(Δ緯度/2) + cos(緯度1)cos(緯度2)sin²(Δ経度/2)`、ラジアン、`R = 6371000m`。倍精度の未丸め値を使用する。
- **キャッシュヒット高速化経路（[[FR-001-identify-restaurant]]・[[NFR-001-display-time]]）:**
  - 事前検証を通過した有効キャッシュ店舗 A が存在する場合、測位完了直後にまず店舗 A 単体の距離 `dA` を計算し、`A.exclusive == true` かつ `dA + accuracyM <= A.radiusM` かつ `now < A.validUntil` を判定する。
  - A の単独包含条件を満たす場合のみ、台帳内の他有効行（`id != A.id` かつ `now < validUntil`）について IEEE 754 丸め誤差の微小安全マージンを含めた球面緯度差の下界 `R * |store.lat - fix.lat| * (pi / 180) > store.radiusM + accuracyM + 1e-6` で遠方行を前段除外し、通過した近傍行のみ Haversine 距離を計算して `d <= store.radiusM + accuracyM` となる競合店舗を 1 件でも検出した時点で早期終了する。
  - 競合店舗が 0 件であれば **キャッシュヒット** として確定し、候補一覧の構築・ソートやキャッシュ書込を行わず、キャッシュ済み店舗 A を即座に確定表示する（通信遮断・圏外時も同一経路で再利用可能）。
  - 店舗 A が範囲外（`dA + accuracyM > A.radiusM`）または他店舗が競合した場合はキャッシュミスとし、全件照合経路へ移行する。
- **キャッシュミス時の全件照合・原子的保存・範囲外削除:**
  - 全有効行で `d <= radiusM + accuracyM` を満たす行を抽出し、該当 `buildingId` の全有効行を展開して `id` で重複排除する。
  - **単独一意特定（1 件かつ `exclusive == true` かつ `d + accuracyM <= radiusM`）:** 旧キャッシュ（別店舗 A 等）が残っていれば先に `deleteStoreCache` で物理削除を完了させ、続けて今回特定した店舗のキャッシュを `writeStoreCache` で原子的に書き込み、`"saved"` の返却と現在世代・時計・有効期限（`now < store.validUntil`）の再確認が完了してから結果を表示する。`deleteStoreCache` または `writeStoreCache` が `"ioError"` / `"invalid"` を返した場合は確定結果を表示せず、保存失敗画面（[[DES-002-screen]]）へ遷移し再試行を案内する。また `writeStoreCache` が `"saved"` を返した直後の再確認で期限切れ（`now >= store.validUntil`）または時計異常を検出した場合は、確定結果を表示せず書き込んだ直後のキャッシュを即座に `deleteStoreCache()` で物理削除（`"ioError"` 時は `Phase.saveFailed`）した上で、該当状態（`Phase.clock` / `Phase.expired`、または再評価による `Phase.empty`・候補更新）へ遷移する。
  - **候補 0 件（範囲外確認）または複数候補／非自動確定（候補 1 件以上で単独自動確定条件を満たさない場合）:** 既存キャッシュが存在すれば即座に `deleteStoreCache` で物理削除する（削除失敗時は保存／ストレージ失敗画面へ遷移）。候補 0 件は再試行案内、複数候補等は距離・階・店名・`id` の順（数値距離、文字列は Unicode 順）で候補一覧を提示する。候補の一つがキャッシュ済みであっても選択前に店舗を確定せず、利用者の手動選択結果もキャッシュへ保存しない（[[FR-002-select-restaurant]]）。
- **ライフサイクルとプライバシー・匿名診断ログ:** `inactive` は権限ダイアログを含むため維持。`hidden` / `paused` ではネイティブ測位を取消し座標と画面上の確定結果を消去する。最大 30 秒の測位待機中も電池消費とプライバシー保護のため `FLAG_KEEP_SCREEN_ON` および WakeLock は使用せず、OS の自動画面消灯時は `onStop` / `paused` で `cancel`（`removeUpdates`）を実行し、画面復帰時に最初から再測位する。外部リンク起動時だけ確定店舗 ID と台帳版を揮発メモリに退避する。`resumed` 時の復元は [[DES-002-screen]] に従い、通常の背景復帰は新規再測位・再照合を行う。`detached`・プロセス終了でメモリ状態を全破棄する。利用者の測位座標・生 `accuracyM`・生 `elapsedRealtimeNanos`・店舗 ID・建物 ID・店名・料理名・階・選択値・URL・帰属文・キャッシュ／台帳 JSON 本文・例外生文・実壁時計時刻・移動履歴・識別子（全項目は [[DB-001-catalog-schema]] の禁止項目一覧に従う）はログへ一切出力せず、永続領域には [[DB-001-catalog-schema]] で許容された直近一意特定店舗 1 件のみを保持する。開発時の切り分け用に、**`developmentDebug` ビルド限定**（Dart: `kDebugMode && appFlavor == 'development'`、Kotlin: `BuildConfig.DEBUG && BuildConfig.BUILD_TYPE == "debug" && BuildConfig.FLAVOR == "development"` ※ Flutter Gradle Plugin が `profile` buildType を `initWith(debugBuildType)` で作成し `isDebuggable = true` を継承するため `BUILD_TYPE == "debug"` を併用）かつ `First1Timing` とは別タグ **`First1Debug`** で匿名診断ログ（フェーズ遷移、`gen`、`perm`、`service`、`providers`、`fix_src`、`fix_provider`、`fix_result`、`acc_bucket`、`age_bucket`、`reason`、`elapsed_ms`、`cache`、`cache_invalid`、`candidates`、`outcome`）のみを出力する。`production`・`acceptance`・`developmentProfile` では文字列生成を含め完全に非出力とし、ログ出力例外は捕捉して測位・画面遷移に影響させない（許可・禁止項目の正本は [[DB-001-catalog-schema]]）。

```mermaid
flowchart TD
  S["起動（権限確認・台帳読込・readStoreCacheを並行開始）"] --> P1{"精確な位置許可(fine) かつ サービスON"}
  P1 -->|いいえ locate 0回| V0["並行開始済みの台帳・キャッシュ完了待機と事前検証（不整合・失効・corruptはdeleteStoreCache）"]
  V0 -->|deleteStoreCacheがioError| SF["保存失敗画面（再試行案内・結果非表示）"]
  V0 -->|deleted または 削除不要| G["権限要求 / アプリ設定 / 位置設定へ案内（キャッシュ非表示）"]
  P1 -->|はい| PAR["locate(generation)を先行開始し、並行して台帳・時計・キャッシュ事前検証"]
  PAR -->|事前検証でdeleteStoreCacheがioError| C1["cancel(generation)後に保存失敗画面"]
  PAR -->|台帳破損・時計異常・全件失効（キャッシュ削除済）| C2["cancel(generation)後に破損・時計・失効案内"]
  PAR -->|事前検証通過| P2["有効な GPS・NETWORK のみ集合Pに固定"]
  P2 -->|P空| U1["unavailable / no_provider（再試行案内・キャッシュ非表示）"]
  P2 -->|読取例外| U2["unavailable / provider_error（再試行案内・キャッシュ非表示）"]
  P2 -->|権限取消 coarse/denied| D["coarse または denied で終了（設定・権限案内・キャッシュ非表示）"]
  P2 -->|P非空| K{"Pの既知位置が座標有限・範囲内かつ精度0超20m以下かつ0〜5秒"}
  K -->|適合| H{"有効キャッシュAあり かつ dA+acc≦A.radiusM かつ 他有効店競合なし"}
  K -->|不適合| W["Pへ更新登録（棄却理由を記録・単調時計30秒timeout）"]
  W -->|適合fix取得| H
  W -->|30秒超過| T["優先順位判定: timeout_inaccurate / timeout_stale / invalid_response / timeout_no_fix"]
  W -->|取消| X["cancelled で終了（座標破棄）"]
  W -->|途中無効化| U3["unavailable / provider_disabled（再試行案内・キャッシュ非表示）"]
  W -->|読取・登録例外| U2
  W -->|権限取消| D
  H -->|はい ヒット| HIT["書込なしでキャッシュ店舗Aを即座に確定表示"]
  H -->|いいえ ミス| M["UTC有効行を全件Haversine照合・buildingId展開"]
  M -->|1件・exclusive・d+acc≦radiusM| SW["旧キャッシュあればdeleteStoreCache後にwriteStoreCache完了待機"]
  SW -->|saved かつ 世代・時計・期限OK| A["確定結果を表示"]
  SW -->|saved直後に期限切れ・時計異常| SWDEL["即時deleteStoreCache後に時計・失効・再評価へ遷移（ioErrorは保存失敗）"]
  SW -->|invalid または ioError| SF
  M -->|0件| RDEL["既存キャッシュあればdeleteStoreCache"]
  RDEL -->|deleted| R["候補なし（再試行案内）"]
  RDEL -->|ioError| SF
  M -->|その他 複数候補・非自動確定| CDEL["既存キャッシュあればdeleteStoreCache"]
  CDEL -->|deleted| C["距離・階・店名・id順で候補選択（手動選択は保存しない）"]
  CDEL -->|ioError| SF
```

## 実装・検証チェックリスト
- [ ] 初回（キャッシュなし）、同一店舗ヒット、別店舗切替（A→B）、範囲外（0 件）、境界上、上下階、同名、複数候補中にキャッシュ店舗が含まれる場合、手動選択後の再起動、古い位置、概算位置、拒否、権限取消、保存失敗（`ioError` / `invalid`）の各分岐を検証する。
- [ ] キャッシュヒット高速化経路が全件照合 `matchStores` と完全に同値（競合店舗を見逃さず、誤ヒット 0 件）であることを単体テストで検証する。
- [ ] 7 種の測位失敗理由（`no_provider` / `provider_disabled` / `provider_error` / `timeout_no_fix` / `timeout_inaccurate` / `timeout_stale` / `invalid_response`）の判定・混在時の優先順位・`checkState()` の `fine`→`coarse` 遷移を単体テストで検証する。
- [ ] 測位タイムアウトが全フレーバー共通で単調時計 30 秒（`30_000_000_000L` ns）であり、鮮度条件（`0〜5 秒`）・精度条件（`0 < accuracyM <= 20m`）・集合 `P` が維持されていることを確認する。
- [ ] `First1Debug` 匿名診断ログが `developmentDebug` のみで出力され、許可フィールドのみ・禁止項目 0 件であることを確認する。
- [ ] 拒否時の測位呼び出しが 0 回であること、および終了後のログ・端末保存領域に [[DB-001-catalog-schema]] の禁止項目一覧（座標・生 `accuracyM`・生 `elapsedRealtimeNanos`・店舗 ID・建物 ID・店名・料理名・階・選択値・URL・帰属文・キャッシュ／台帳 JSON 本文・例外生文・実壁時計時刻・移動履歴・識別子等）および旧店舗キャッシュが残らないことを検査する。
