---
id: API-001
parent: "[[001-design-signature-dish]]"
type: design-item
category: API
req_ids:
  - "[[FR-001-identify-restaurant]]"
  - "[[FR-004-external-links]]"
  - "[[FR-005-missing-information]]"
  - "[[NFR-001-display-time]]"
  - "[[NFR-002-offline-recovery]]"
  - "[[NFR-004-external-data-terms]]"
  - "[[NFR-005-location-privacy]]"
contract_ref: ""
status: draft
updated: 2026-12-31
---

## 概要・対象リソース
Flutter（Dart）と Android ネイティブ（Kotlin）間の境界インターフェース `MethodChannel("first1/device")` の契約を定義する。本 MVP はバックエンド HTTP API・外部サービス API 通信を持たない完全クライアント完結構成であり、OS 前景位置権限確認、Android 標準 `LocationManager` による単発前景測位・世代取消、端末設定画面遷移、および `Intent(ACTION_VIEW)` による外部 URL 起動の 7 メソッドに加え、直近に一意特定した単独店舗 1 件のみを保持する端末ローカルキャッシュの読込・原子的書込・確実削除の 3 メソッド（計 10 メソッド）を本チャネルに集約する。測位・キャッシュ判定アルゴリズムは [[DES-001-location]]、キャッシュデータスキーマと禁止項目は [[DB-001-catalog-schema]]、永続方式選定とバックアップ除外根拠は [[ADR-001-runtime]]、URL 正規化・運用規則は [[DES-004-links]] に従う。

## 認証・認可・共通前提
- **認証・権限・永続領域保護:** サーバー認証はなし（同一プロセス内のローカル境界）。Android Manifest に `ACCESS_COARSE_LOCATION` と `ACCESS_FINE_LOCATION` のみを宣言し、背景位置権限および外部位置 SDK は使用しない。Dart 側で精確な位置権限（`fine`）の許可を確認するまで `locate` を呼び出さない。ローカルキャッシュの配置先はアプリ内部プライベート領域の `Context.noBackupFilesDir` 配下（`store_cache/current.json`、一時ファイル `store_cache/current.json.tmp`）のみとし、外部ストレージおよび `SharedPreferences` へは一切書き込まない。AGP 9.3.1 / Android 12+（API 31 以上）の既定挙動（`allowBackup` 既定 `true`、`allowBackup="false"` 単独では端末間データ移行 D2D を抑止できず、かつ `data_extraction_rules.xml` の空要素は既定で全ドメイン許可となる）を踏まえ、`android/app/src/main/AndroidManifest.xml` の `<application>` に `android:allowBackup="false"`、`android:fullBackupContent="@xml/backup_rules"`、`android:dataExtractionRules="@xml/data_extraction_rules"` を明示設定する。配置 XML は以下 2 ファイルとし、有効な全 5 ドメイン（`root`・`file`・`database`・`sharedpref`・`external`、※ `no_backup` は Android の `<exclude domain>` で無効値のため指定しない）に対し `path="."` を明示除外する。
  - `android/app/src/main/res/xml/backup_rules.xml`（API 26〜30 向け）: `<full-backup-content>` 内に `<exclude domain="root" path="."/>`・`<exclude domain="file" path="."/>`・`<exclude domain="database" path="."/>`・`<exclude domain="sharedpref" path="."/>`・`<exclude domain="external" path="."/>` の 5 要素を記載。
  - `android/app/src/main/res/xml/data_extraction_rules.xml`（API 31+ 向け）: `<data-extraction-rules>` 内の `<cloud-backup>` と `<device-transfer>` の双方に上記と同一の 5 要素（`root`・`file`・`database`・`sharedpref`・`external` に対する `path="."`）を明示記載。
- **レート制限・タイムアウト・I/O Executor ライフサイクル:** 外部レート制限はなし。`locate` は測位開始から単調時計（`SystemClock.elapsedRealtimeNanos()`）で 3 秒経過時に `timeout` を返却する。ヒット時の起動内部予算は権限確認＋測位 180ms（並行開始する台帳読込 40ms・キャッシュ読込 10ms と重複実行、全体クリティカルパス 500ms、詳細は [[DES-005-acceptance]]）。キャッシュ I/O 3 メソッドは UI スレッドを阻害しないよう Kotlin 側の単一スレッド専用 I/O Executor（`Executors.newSingleThreadExecutor()`）で直列実行し、結果のみメインスレッドへ返却する。Executor はプロセス／Application 単位で共有するか、`MainActivity.onDestroy()` / `cleanUpFlutterEngine()` では `shutdown()` のみを呼んで進行中の原子的書込（`FileChannel.force` / `Files.move`）を中断する `shutdownNow()` は呼び出さない。また FlutterEngine デタッチ後（`cleanUpFlutterEngine` 後・Activity 破棄後）はチャネル応答フラグでガードし、`MethodChannel.Result` へのデタッチ後送信や二重送信による例外を安全に抑止する。
- **冪等性・リトライ・プライバシー:** `locate` および `cancel` は単調増加の整数 `generation` を引数に取り、新規呼出・再試行前に旧世代を `cancel` する。`cancel` と `deleteStoreCache` は冪等（対象が存在しない場合も正常終了）とし、Kotlin 側は測位の全終了経路で `removeUpdates` とタイマー解除を行う。Dart 側も現在世代と一致しない遅延応答を破棄する。座標・店舗 ID・選択値・URL・キャッシュ JSON 本文は例外メッセージを含めログ（`logcat`）へ一切出力しない。また、アプリ起動時に既存の `FlutterSharedPreferences` 内 `maxSeenUtc` / `flutter.maxSeenUtc` キーを破棄する。

## エンドポイント / インターフェース一覧
| Method / IF | Path / 名称 | 概要 | 認証 |
| --- | --- | --- | --- |
| MethodChannel | `first1/device#permission` | 現在の前景位置権限状態を取得 | 不要（OS 状態照会） |
| MethodChannel | `first1/device#requestPermission` | 前景 Fine/Coarse 位置権限を同時要求 | 不要（利用者操作起動） |
| MethodChannel | `first1/device#serviceEnabled` | 端末の位置情報サービス有効状態を取得 | 不要（OS 状態照会） |
| MethodChannel | `first1/device#openSettings` | アプリ詳細設定または端末位置設定を開く | 不要（利用者操作起動） |
| MethodChannel | `first1/device#locate` | 世代指定で前景単発測位を実行 | 要（`fine` 許可・位置サービス ON） |
| MethodChannel | `first1/device#cancel` | 指定世代の測位登録とタイマーを解除 | 不要（冪等） |
| MethodChannel | `first1/device#openUrl` | 正規化済み外部 URL を再検証し `ACTION_VIEW` 起動 | 不要（利用者操作起動） |
| MethodChannel | `first1/device#readStoreCache` | 内部領域の単独店舗キャッシュ JSON を読込・残存一時ファイル掃討 | 不要（アプリ内部領域） |
| MethodChannel | `first1/device#writeStoreCache` | 単独店舗キャッシュ JSON を一時ファイル経由で原子的書込 | 不要（アプリ内部領域） |
| MethodChannel | `first1/device#deleteStoreCache` | 確定キャッシュおよび一時ファイルを確実に物理削除 | 不要（冪等・アプリ内部領域） |

## エンドポイント詳細

### permission（現在権限状態の確認）
- **対象:** `MethodChannel first1/device#permission`
- **リクエスト（Path / Query / Header / Body）:**
  - 引数なし（`null`）
- **レスポンス（成功時）:**
  - 文字列列挙値を返却する。
  - `fine`: 精確な前景位置権限が許可済み
  - `coarse`: 概算位置のみ許可（精確な位置は未許可）
  - `denied`: 未許可または一時拒否（再要求可能）
  - `blocked`: 恒久拒否（「今後表示しない」等でアプリ設定遷移が必要）
```json
"fine"
```
- **異常系・エラー仕様:**
  - 未登録チャネルや予期しないプラットフォーム例外時は Dart 側で `denied` と同様に測位へ進まず権限案内へフォールバックし、例外文に PII を含めない。

### requestPermission（前景位置権限の同時要求）
- **対象:** `MethodChannel first1/device#requestPermission`
- **リクエスト（Path / Query / Header / Body）:**
  - 引数なし（`null`）。利用者へ精確な位置の用途を説明した後の明示操作からのみ呼び出す。
  - Kotlin 側で前景の `ACCESS_FINE_LOCATION` と `ACCESS_COARSE_LOCATION` を同時要求する。
- **レスポンス（成功時）:**
  - `permission` と同一の文字列列挙値（`fine` / `coarse` / `denied` / `blocked`）を返却する。
```json
"fine"
```
- **異常系・エラー仕様:**
  - `denied`: 再要求案内を表示する。
  - `blocked` / `coarse`: アプリ設定（`openSettings({target: "app"})`）へ案内する。
  - 権限ダイアログ表示中のライフサイクル `inactive` は測位取消の対象外とする（[[DES-001-location]]）。

### serviceEnabled（位置情報サービス状態の確認）
- **対象:** `MethodChannel first1/device#serviceEnabled`
- **リクエスト（Path / Query / Header / Body）:**
  - 引数なし（`null`）
- **レスポンス（成功時）:**
  - 端末の位置情報サービスが有効なら `true`、無効なら `false`（`bool`）。
```json
true
```
- **異常系・エラー仕様:**
  - `false` の場合は位置設定（`openSettings({target: "location"})`）へ案内し、`locate` を呼ばない。

### openSettings（OS 設定画面の起動）
- **対象:** `MethodChannel first1/device#openSettings`
- **リクエスト（Path / Query / Header / Body）:**

| フィールド | 型 | 必須 | 制約・説明 |
| --- | --- | --- | --- |
| `target` | string | 必須 | `"app"`（アプリ詳細設定）または `"location"`（端末の位置情報設定） |

```json
{"target": "app"}
```
- **レスポンス（成功時）:**
  - 設定画面の起動成否を `bool`（`true` = 起動成功、`false` = 起動不可）で返却する。
```json
true
```
- **異常系・エラー仕様:**
  - `target` が不正値または設定 Intent の解決に失敗した場合は `false` を返却し、Dart 側で手動設定の案内を表示する。

### locate（世代管理付き前景単発測位）
- **対象:** `MethodChannel first1/device#locate`
- **リクエスト（Path / Query / Header / Body）:**

| フィールド | 型 | 必須 | 制約・説明 |
| --- | --- | --- | --- |
| `generation` | int | 必須 | 正の整数。Dart 側で測位開始・再試行ごとに単調増加で採番 |

```json
{"generation": 1}
```
- **レスポンス（成功時）:**
  - 採用条件（水平精度が有限で `0 < accuracyM <= 20`、かつ `SystemClock.elapsedRealtimeNanos() - Location.elapsedRealtimeNanos` が 0〜5 秒）を満たす fix をマップ形式で返却する。

| フィールド | 型 | 必須 | 制約・説明 |
| --- | --- | --- | --- |
| `lat` | double | 必須 | 有限の緯度（`-90.0`〜`90.0`、未丸め倍精度） |
| `lon` | double | 必須 | 有限の経度（`-180.0`〜`180.0`、未丸め倍精度） |
| `accuracyM` | double | 必須 | 有限の水平精度メートル（`0 < accuracyM <= 20`） |
| `elapsedRealtimeNanos` | int | 必須 | `Location.elapsedRealtimeNanos`（単調時計ナノ秒） |

```json
{"lat": 35.0, "lon": 139.0, "accuracyM": 8.5, "elapsedRealtimeNanos": 123456789012345}
```
- **異常系・エラー仕様:**
  - 失敗時は以下の文字列ステータスコードを返却し、成功・失敗・取消の全経路で `LocationManager.removeUpdates` とタイマー解除を完了する。

| ステータスコード | 発生条件 | クライアント側の回復挙動 |
| --- | --- | --- |
| `denied` | 精確な位置権限の未許可・実行中の権限取消 | 権限要求またはアプリ設定へ案内 |
| `coarse` | 概算位置のみ許可された状態 | アプリ設定（`target: "app"`）へ案内 |
| `off` | 位置情報サービスが無効 | 位置設定（`target: "location"`）へ案内 |
| `timeout` | 開始から単調時計 3 秒以内に適合 fix 未取得 | 測位不能表示と再試行ボタン提示 |
| `cancelled` | `cancel` 呼び出しまたは背景遷移による中断 | 座標を破棄し現状態に追従（旧世代応答は無視） |
| `unavailable` | 有効プロバイダ集合 `P`（`GPS_PROVIDER` / `NETWORK_PROVIDER`）が空、読取例外、または途中無効化 | 測位不能表示と再試行ボタン提示（再試行時に `P` を再構築） |

### cancel（測位の世代取消）
- **対象:** `MethodChannel first1/device#cancel`
- **リクエスト（Path / Query / Header / Body）:**

| フィールド | 型 | 必須 | 制約・説明 |
| --- | --- | --- | --- |
| `generation` | int | 必須 | 取消対象の測位世代番号 |

```json
{"generation": 1}
```
- **レスポンス（成功時）:**
  - 常に `null` を返却する（冪等）。該当世代が実行中であれば `LocationManager.removeUpdates` と 3 秒タイマーを解除し、待機中の `locate` を `cancelled` で終了する。
- **異常系・エラー仕様:**
  - 該当世代が存在しない、または既に完了済みの場合も例外にせず `null` を返却する。

### openUrl（外部 URL の再検証および OS 引渡し）
- **対象:** `MethodChannel first1/device#openUrl`
- **リクエスト（Path / Query / Header / Body）:**

| フィールド | 型 | 必須 | 制約・説明 |
| --- | --- | --- | --- |
| `url` | string | 必須 | [[DES-004-links]] の正規形式を満たす HTTPS URL（Instagram 個別投稿または Google Maps 検索） |

```json
{"url": "https://www.instagram.com/p/AbCdEf12345/"}
```
- **レスポンス（成功時）:**
  - 文字列ステータスコード `"opened"` を返却する（事前のアプリ列挙・追加 `<queries>` なしで `Intent(ACTION_VIEW)` を直接実行し OS へ引渡し完了）。
```json
"opened"
```
- **異常系・エラー仕様:**
  - Kotlin 側で実行直前に URL 正規形式を再検証し、失敗種別に応じたステータスコードを返却する。

| ステータスコード | 発生条件 | クライアント側の回復挙動 |
| --- | --- | --- |
| `noHandler` | 対象 URL を処理できる外部アプリが存在しない | 「開けるアプリがありません」を表示 |
| `blocked` | OS・端末設定やセキュリティポリシーにより起動不可 | 「端末の設定で開けません」を表示 |
| `invalid` | 再検証で [[DES-004-links]] の正規形式（スキーム・標準ポート・`userinfo`/`fragment` なし・ホスト・パス・クエリ規則）に違反 | 「リンク情報が無効です」を表示（配布行不正時は [[DES-003-catalog]] の破損処理を優先） |

### readStoreCache（端末ローカル 1 件キャッシュの読込・一時ファイル掃討）
- **対象:** `MethodChannel first1/device#readStoreCache`
- **リクエスト（Path / Query / Header / Body）:**
  - 引数なし（`null`）
- **レスポンス（成功時）:**
  - Kotlin 側で `<noBackupFilesDir>/store_cache/current.json.tmp` が残存していれば未完成一時ファイルとして即座に削除した上で、`current.json` の状態と厳格 UTF-8 デコード済み JSON 本文をマップ形式で返却する。デコードには標準の暗黙置換（`U+FFFD`）を避けるため `Charsets.UTF_8.newDecoder().onMalformedInput(CodingErrorAction.REPORT).onUnmappableCharacter(CodingErrorAction.REPORT)` を使用し、`CharacterCodingException` を `"corrupt"` として検知する。

| フィールド | 型 | 必須 | 制約・説明 |
| --- | --- | --- | --- |
| `status` | string | 必須 | `"ok"`（正常読込）、`"empty"`（ファイル未存在）、`"corrupt"`（サイズ超過・読取失敗・厳格 UTF-8 不正で削除試行済み） |
| `payload` | string | 任意（`null` 可） | `status == "ok"` 時のみ非空 JSON 文字列（[[DB-001-catalog-schema]] の `local_store_cache` 構造）。それ以外は `null` |

```json
{"status": "empty", "payload": null}
```
- **異常系・エラー仕様:**
  - `status == "corrupt"` を受け取った場合、または読込結果の Dart 側検証（スキーマ・`flavor`・台帳版・内容一致・有効期限）で 1 つでも不一致があった場合は、確実削除を保証するため Dart 側から必ず `deleteStoreCache` を呼び出して `"deleted"` を確認する（`"ioError"` 時は `Phase.saveFailed` へ遷移）。

| ステータスコード | 発生条件 | クライアント側の回復挙動 |
| --- | --- | --- |
| `empty` | `current.json` が存在しない（初回起動・削除後） | キャッシュなし（ミス経路）として進行 |
| `corrupt` | ファイルサイズが 0 または 65,536 バイト超過、厳格 UTF-8 デコード例外（`CharacterCodingException`）、または I/O 読取例外（Kotlin 側で `current.json` と `.tmp` の削除を試行） | 確実削除検証のため Dart 側で `deleteStoreCache()` を呼び出し、`"deleted"` 確認後にキャッシュミスとして進行（`"ioError"` 時は `Phase.saveFailed` へ遷移） |

### writeStoreCache（端末ローカル 1 件キャッシュの原子的書込）
- **対象:** `MethodChannel first1/device#writeStoreCache`
- **リクエスト（Path / Query / Header / Body）:**

| フィールド | 型 | 必須 | 制約・説明 |
| --- | --- | --- | --- |
| `payload` | string | 必須 | Dart 側で全必須項目・禁止項目排除・`exclusive == true` を検証済みの UTF-8 JSON 文字列（1〜65,536 バイト） |

```json
{"payload": "{\"cacheSchemaVersion\":1,\"flavor\":\"production\",\"catalogRevision\":1,\"catalogBuiltAt\":\"2026-12-28T00:00:00Z\",\"store\":{\"id\":\"demo-a\",\"name\":\"仮店舗・青葉食堂\",\"buildingId\":\"demo-building-a\",\"floor\":\"1階\",\"lat\":35.0,\"lon\":139.0,\"radiusM\":18.0,\"exclusive\":true,\"dish\":\"仮料理・焼き野菜定食\",\"postUrl\":null,\"mapUrl\":null,\"validUntil\":\"2027-01-01T00:00:00Z\",\"attribution\":[]}}"}
```
- **レスポンス（成功時）:**
  - 以下の全手順 (1)〜(5) が完了した場合のみ文字列ステータスコード `"saved"` を返却する:
    1. `store_cache/` 作成（既存なら再利用）と残存 `current.json.tmp` 削除。
    2. `FileChannel.open(tmpPath, StandardOpenOption.CREATE, StandardOpenOption.TRUNCATE_EXISTING, StandardOpenOption.WRITE)` で `current.json.tmp` を開き、UTF-8 全バイトの書込完了（`ByteBuffer.hasRemaining() == false`）を確認した上で `FileChannel.force(true)`（`fsync`）してクローズ。
    3. `current.json.tmp` を再読込し、書込元 UTF-8 バイト列と完全一致することを検証。
    4. `Files.move(tmpPath, currentPath, StandardCopyOption.ATOMIC_MOVE, StandardCopyOption.REPLACE_EXISTING)` による同一ディレクトリ内原子的置換を実行（`AtomicMoveNotSupportedException` 時のみ `StandardCopyOption.REPLACE_EXISTING` へフォールバックし、移動後に `current.json` のバイト一致を再検証）。
    5. 親ディレクトリ `store_cache/` に対し `Os.open(dir.absolutePath, OsConstants.O_RDONLY, 0)` → `Os.fsync(fd)` → `try/finally { Os.close(fd) }` でディレクトリエントリを永続化。
```json
"saved"
```
- **異常系・エラー仕様:**
  - 手順 (1)〜(5) のいずれで失敗した場合も、`current.json.tmp` に加えて **`current.json` も `Files.deleteIfExists` で物理削除**し（可能なら親ディレクトリ `store_cache/` の `Os.fsync` も試行、FD は `try/finally` で確実に解放）、未完成ファイルも不完全な置換先正本も残さずに失敗ステータスを返却する（`writeStoreCache` は新規作成または旧キャッシュ削除後にのみ呼ばれるため、失敗時の `current.json` 削除で有効データを失うことはなく、手順 (4) フォールバックや手順 (5) `Os.fsync` 失敗時にも未完成キャッシュが次回起動でヒット扱いにならない）。

| ステータスコード | 発生条件 | クライアント側の回復挙動 |
| --- | --- | --- |
| `invalid` | `payload` 欠落・空文字・UTF-8 バイト長が 65,536 バイト超過 | 確定結果を表示せず保存失敗画面（[[DES-002-screen]]）と再試行操作を提示 |
| `ioError` | 空き容量不足（`ENOSPC`）、書込・`fsync`・再読込一致検証・原子的置換・親ディレクトリ `Os.fsync` 失敗、またはチャネル例外（`.tmp` と `current.json` 双方を削除試行済み） | 未完成内容をヒット扱いせず保存失敗画面（[[DES-002-screen]]）と再試行操作を提示 |

### deleteStoreCache（端末ローカル 1 件キャッシュの確実削除）
- **対象:** `MethodChannel first1/device#deleteStoreCache`
- **リクエスト（Path / Query / Header / Body）:**
  - 引数なし（`null`）
- **レスポンス（成功時）:**
  - `store_cache/` ディレクトリが存在しない場合は両ファイルも存在しないため、ディレクトリ作成や `Os.fsync` を行わずに冪等に `"deleted"` を返却する。
  - `store_cache/` ディレクトリが存在する場合のみ、`current.json.tmp` と `current.json` の双方を `Files.deleteIfExists` で物理削除し、`Os.open(dir.absolutePath, OsConstants.O_RDONLY, 0)` → `Os.fsync(fd)` → `try/finally { Os.close(fd) }` を実行した上で両ファイルの非存在を確認して `"deleted"` を返却する（ファイルが元々存在しない場合も冪等に `"deleted"`）。
```json
"deleted"
```
- **異常系・エラー仕様:**
  - ディレクトリが存在する状態で削除例外、親ディレクトリ `Os.fsync` 失敗、または削除後のファイル残存が発生した場合は `"ioError"` を返却する。

| ステータスコード | 発生条件 | クライアント側の回復挙動 |
| --- | --- | --- |
| `ioError` | ファイル削除例外、既存ディレクトリに対する親ディレクトリ `Os.fsync` 失敗、または削除後のファイル残存 | キャッシュの確実削除が完了していないため確定結果へ進まず保存／ストレージ失敗画面（[[DES-002-screen]]）と再試行操作を提示 |

## 処理シーケンス
```mermaid
sequenceDiagram
  autonumber
  participant UI as Flutter UI / Riverpod
  participant CH as MethodChannel first1/device
  participant KT as Android Kotlin Adapter
  participant OS as Android LocationManager / FS / OS

  Note over UI,OS: 起動直後（台帳読込・キャッシュ読込を非同期開始しつつ、権限・位置サービスを確認）
  UI->>UI: CatalogAssetService.load() を非同期開始
  UI->>CH: readStoreCache() を非同期開始
  CH->>KT: readStoreCache() [Single-Thread IO]
  UI->>CH: permission() / serviceEnabled()
  CH->>KT: permission() / serviceEnabled()
  KT-->>UI: "fine" / true (または denied / coarse / blocked / false)

  alt 権限未許可 または 位置サービスOFF（locateは一切呼ばず0回）
    KT->>OS: 残存.tmp削除・current.json厳格UTF-8読込
    KT-->>UI: {status: "ok" | "empty" | "corrupt", payload}
    UI->>UI: 非同期開始済みの台帳・キャッシュ完了を待機し事前検証
    opt キャッシュcorrupt・失効・無効化・台帳異常・時計異常
      UI->>CH: deleteStoreCache()
      CH->>KT: deleteStoreCache()
      KT->>OS: dir存在時のみ両ファイル削除・Os.fsync
      KT-->>UI: "deleted" / "ioError"
    end
    UI->>UI: ioErrorなら保存失敗画面、それ以外は権限・設定案内（キャッシュ非表示）
  else 精確な位置許可(fine) かつ 位置サービスON
    Note over UI,OS: 台帳・キャッシュ完了を待たず前景測位を先行開始（500ms予算の並行化）
    par 世代管理付き前景測位（先行開始）
      UI->>CH: locate({generation: 1})
      CH->>KT: locate({generation: 1})
      KT->>OS: 集合P(GPS/NETWORK)の既知位置読取・不足時は更新登録(3sタイマー)
    and 台帳・キャッシュ完了受信と事前検証（並行実行）
      KT->>OS: 残存.tmp削除・current.json厳格UTF-8読込
      KT-->>UI: {status: "ok" | "empty" | "corrupt", payload}
      UI->>UI: 台帳検証・時計評価・キャッシュ整合検証
      opt キャッシュcorrupt・失効・版不一致・台帳破損・時計異常・全件失効
        UI->>CH: deleteStoreCache()
        CH->>KT: deleteStoreCache()
        KT->>OS: dir存在時のみ両ファイル削除・Os.fsync
        KT-->>UI: "deleted" / "ioError"
      end
      opt 台帳破損・時計異常・全件失効・削除失敗(ioError)
        UI->>CH: cancel({generation: 1})
        CH->>KT: cancel({generation: 1})
        KT->>OS: removeUpdates() とタイマー解除
        KT-->>UI: cancel -> null / locate -> "cancelled"
        UI->>UI: 破損・時計・全件失効・保存失敗画面へ遷移
      end
    end

    alt 適合fix取得
      OS-->>KT: Location(精度0超20m以下, 経過0〜5秒)
      KT->>OS: removeUpdates()
      KT-->>UI: {lat, lon, accuracyM, elapsedRealtimeNanos}
    else 背景遷移・再試行による取消
      UI->>CH: cancel({generation: 1})
      CH->>KT: cancel({generation: 1})
      KT->>OS: removeUpdates() とタイマー解除
      KT-->>UI: cancel -> null / locate -> "cancelled"
    else 3秒超過・不能
      KT->>OS: removeUpdates()
      KT-->>UI: "timeout" / "unavailable"
    end

    Note over UI,OS: ヒット／ミス別のキャッシュ確定処理
    alt ヒット（有効キャッシュAが今回測位で唯一該当）
      UI->>UI: 書込なしでキャッシュ店舗Aを即座に表示
    else ミス・単独一意特定（初回または別店舗B）
      opt 旧キャッシュ存在時（AからBへ切替）
        UI->>CH: deleteStoreCache()
        CH->>KT: deleteStoreCache()
        KT->>OS: 旧A物理削除・親dir Os.fsync
        KT-->>UI: "deleted" / "ioError"
      end
      UI->>CH: writeStoreCache({payload})
      CH->>KT: writeStoreCache({payload}) [Single-Thread IO]
      KT->>OS: .tmp書込・fsync・再読込一致検証・ATOMIC_MOVE・親dir Os.fsync（失敗時は.tmpとcurrent.json双方削除）
      KT-->>UI: "saved" / "invalid" / "ioError"
      UI->>UI: "saved"後に世代・時計・期限を再確認し結果表示（期限切れ・時計異常は即時deleteStoreCache、失敗時は保存失敗画面）
    else ミス・範囲外(0件)または複数候補
      opt 既存キャッシュ存在時
        UI->>CH: deleteStoreCache()
        CH->>KT: deleteStoreCache()
        KT->>OS: 既存キャッシュ物理削除・親dir Os.fsync
        KT-->>UI: "deleted" / "ioError"
      end
      UI->>UI: 0件案内または候補一覧を表示（手動選択は保存しない、ioError時は保存失敗画面）
    end
  end

  Note over UI,OS: 確定店舗の外部リンク起動
  UI->>CH: openUrl({url})
  CH->>KT: openUrl({url})
  KT->>KT: 正規URL再検証
  KT->>OS: startActivity(ACTION_VIEW)
  KT-->>UI: "opened" / "noHandler" / "blocked" / "invalid"
```

## 実装・検証チェックリスト
- [ ] 全 10 メソッドの引数型・戻り値・ステータスコードが Dart 側・Kotlin 側で完全一致し、未知値や旧世代応答を安全に処理できることを確認する。
- [ ] `locate` の成功・`timeout`・`unavailable`・`denied`・`cancelled` 全経路で `removeUpdates` とタイマー解除が実行され、`fused` / `passive` を一切参照しないことを確認する。
- [ ] `writeStoreCache` が単一スレッド I/O Executor 上で `CREATE, TRUNCATE_EXISTING, WRITE` による全バイト書込→`FileChannel.force(true)`→再読込バイト一致検証→`ATOMIC_MOVE`→親ディレクトリ `Os.fsync`（`try/finally` で FD 解放）を実行し、いずれの手順で失敗した場合も `.tmp` と `current.json` の双方を削除して `"ioError"` を返すことを確認する。
- [ ] `readStoreCache` が残存 `.tmp` を掃討し厳格 UTF-8 デコーダ（`CodingErrorAction.REPORT`）で不正バイト列を `"corrupt"` として検知すること、および `deleteStoreCache` が `store_cache/` 未存在時にディレクトリ作成や `Os.fsync` を行わず冪等に `"deleted"` を返すことを確認する。
- [ ] 単一スレッド I/O Executor が `onDestroy` / `cleanUpFlutterEngine` で `shutdown()` のみ行い `shutdownNow()` を呼ばないこと、およびデタッチ後の `MethodChannel.Result` 送信が安全に抑止されることを確認する。
- [ ] `AndroidManifest.xml` に `android:allowBackup="false"`・`android:fullBackupContent="@xml/backup_rules"`・`android:dataExtractionRules="@xml/data_extraction_rules"` が設定され、両 XML で有効な全 5 ドメイン（`root`, `file`, `database`, `sharedpref`, `external` に対し `path="."`）が明示除外され、キャッシュが `Context.noBackupFilesDir` 配下のみに保存されることを確認する。
- [ ] `openUrl` が事前のアプリ列挙や追加 `<queries>` なしで `ACTION_VIEW` を直接起動し、不正 URL を `invalid` として拒否することを確認する。
- [ ] チャネル入出力および例外ログに座標・店舗 ID・選択値・URL・キャッシュ JSON 本文が出力されないことを検査する。
