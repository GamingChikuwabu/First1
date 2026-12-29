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
  - "[[NFR-005-location-privacy]]"
contract_ref: ""
status: draft
updated: 2026-12-29
---

## 概要・対象リソース
Flutter（Dart）と Android ネイティブ（Kotlin）間の境界インターフェース `MethodChannel("first1/device")` の契約を定義する。本 MVP はバックエンド HTTP API・外部サービス API 通信を持たない完全クライアント完結構成であり、OS 前景位置権限確認、Android 標準 `LocationManager` による単発前景測位・世代取消、端末設定画面遷移、および `Intent(ACTION_VIEW)` による外部 URL 起動を本チャネルに集約する。測位アルゴリズム・照合ロジックは [[DES-001-location]]、URL 正規化・運用規則は [[DES-004-links]] に従う。

## 認証・認可・共通前提
- **認証・権限:** サーバー認証はなし（同一プロセス内のローカル境界）。Android Manifest に `ACCESS_COARSE_LOCATION` と `ACCESS_FINE_LOCATION` のみを宣言し、背景位置権限および外部位置 SDK は使用しない。Dart 側で精確な位置権限（`fine`）の許可を確認するまで `locate` を呼び出さない。
- **レート制限・タイムアウト:** 外部レート制限はなし。`locate` は測位開始から単調時計（`SystemClock.elapsedRealtimeNanos()`）で 3 秒経過時に `timeout` を返却する。起動時の権限確認＋測位の内部予算は 180ms（全体 500ms、詳細は [[DES-005-acceptance]]）。
- **冪等性・リトライ:** `locate` および `cancel` は単調増加の整数 `generation` を引数に取り、新規呼出・再試行前に旧世代を `cancel` する。`cancel` は冪等（該当世代が未実行・完了済みでもエラーにせず `null` を返却）とし、Kotlin 側は全終了経路で `removeUpdates` とタイマー解除を行う。Dart 側も現在世代と一致しない遅延応答を破棄する。座標・店舗 ID・選択値・URL は例外メッセージを含めログおよび永続領域へ出力しない。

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

## 処理シーケンス
```mermaid
sequenceDiagram
  autonumber
  participant UI as Flutter UI / Riverpod
  participant CH as MethodChannel first1/device
  participant KT as Android Kotlin Adapter
  participant OS as Android LocationManager / OS

  Note over UI,KT: 起動時（台帳読込と並行）
  UI->>CH: permission()
  CH->>KT: permission()
  KT-->>UI: "fine"
  UI->>CH: serviceEnabled()
  CH->>KT: serviceEnabled()
  KT-->>UI: true

  Note over UI,OS: 世代管理付き前景測位
  UI->>CH: locate({generation: 1})
  CH->>KT: locate({generation: 1})
  KT->>OS: 集合P(GPS/NETWORK)の既知位置読取・不足時は更新登録(3sタイマー)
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

  Note over UI,OS: 確定店舗の外部リンク起動
  UI->>CH: openUrl({url})
  CH->>KT: openUrl({url})
  KT->>KT: 正規URL再検証
  KT->>OS: startActivity(ACTION_VIEW)
  KT-->>UI: "opened" / "noHandler" / "blocked" / "invalid"
```

## 実装・検証チェックリスト
- [ ] 全 7 メソッドの引数型・戻り値・ステータスコードが Dart 側・Kotlin 側で完全一致し、未知値や旧世代応答を安全に処理できることを確認する。
- [ ] `locate` の成功・`timeout`・`unavailable`・`denied`・`cancelled` 全経路で `removeUpdates` とタイマー解除が実行され、`fused` / `passive` を一切参照しないことを確認する。
- [ ] `openUrl` が事前のアプリ列挙や追加 `<queries>` なしで `ACTION_VIEW` を直接起動し、不正 URL を `invalid` として拒否することを確認する。
- [ ] チャネル入出力および例外ログに座標・店舗 ID・選択値・URL が出力されないことを検査する。
