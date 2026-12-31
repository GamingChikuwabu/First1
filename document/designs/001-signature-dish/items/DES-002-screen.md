---
id: DES-002
parent: "[[001-design-signature-dish]]"
type: design-item
category: DES
req_ids:
  - "[[FR-001-identify-restaurant]]"
  - "[[FR-002-select-restaurant]]"
  - "[[FR-003-dark-single-screen]]"
  - "[[FR-004-external-links]]"
  - "[[FR-005-missing-information]]"
  - "[[NFR-001-display-time]]"
  - "[[NFR-002-offline-recovery]]"
  - "[[NFR-003-lightweight-display]]"
  - "[[NFR-004-external-data-terms]]"
  - "[[NFR-005-location-privacy]]"
status: draft
updated: 2026-12-31
---

## 概要・目的
ダーク UI 単一画面の表示、状態遷移、キャッシュ保存完了待機・保存失敗時の再試行導線、および旧結果・旧版一品の一瞬非表示保証。Riverpod（`StoreViewModel`）が起動から結果・異常回復までの状態を保持し、同じ `Scaffold` の本文だけを切り替える。

## 設計詳細
- **ダーク単一画面と白フレーム排除:** Android の `values` / `values-night` の `LaunchTheme`・`NormalTheme`、`drawable/` と `drawable-v21/` の `launch_background`、`values-v31` / `values-night-v31` の `windowSplashScreenBackground` を `#121212` に固定する。Flutter の最初の `Scaffold` も同色とし、OS 明暗両設定で冷起動録画に白フレームがないことを検査する。
- **確定結果・候補一覧のレイアウト:** `SafeArea` 内で店名と一品を最上段に白文字（`#FFFFFF`）で折り返す。候補は識別子（`buildingId`）と階まで省略せず、距離順の遅延描画リスト（`ListView.builder`）で全件をスクロール可能にする。店名・一品・候補に画像・広告・動画は使わない。一品未登録でも同じ詳細画面で店名と「看板メニューは未登録」を示し、別の一品で補わない。リンクの下に `attribution` 各文を 8dp の余白、`#FFFFFF` で全文表示する。候補段階にも表示義務がある文は候補ボタン直下に出す。
- **旧店舗・旧版一品の一瞬非表示保証（[[FR-001-identify-restaurant]]・[[FR-005-missing-information]]・[[NFR-002-offline-recovery]]）:**
  - 初期状態（`StoreViewModel.build()`）、`refresh()` 開始時、および `background()` 遷移時は必ず `store = null`・`candidates = const []` として即座に `Phase.loading`（「店舗を確認中」）へ切り替える。
  - 端末ローカルキャッシュから読み込んだ店舗情報は、今回の測位で同一店舗かつ唯一該当と確認するまで `StoreState.store` へ一切反映しない。
  - これにより、許可拒否・位置サービス OFF・測位不能・候補 0 件・範囲外・失効・時計異常・圏外・保存失敗・別店舗切替（A→B）・失効後の台帳更新（旧版一品→新版一品）・複数候補提示（候補の一つがキャッシュ済みの場合を含む）のいずれの経路でも、起動から画面遷移および再試行完了を通じて以前の店舗の確定結果や失効した旧版の一品が一瞬（1 フレーム）も表示されないことを構造的に保証する。
- **初回・ミス時の保存完了待機と保存失敗時の状態・文言・再試行導線（[[FR-001-identify-restaurant]]・[[FR-005-missing-information]]）:**
  - キャッシュミス時に店舗を一意特定した場合、画面は「店舗を確認中」（`Phase.loading`）のまま維持し、旧キャッシュ削除（切替時）および `writeStoreCache` による原子的保存の `"saved"` 応答を待ってから `Phase.detail` へ遷移して店名と一品を表示する。
  - `writeStoreCache` またはキャッシュ削除（`deleteStoreCache`）が失敗（`"ioError"` / `"invalid"`）した場合は確定結果を表示せず、同一画面上で保存失敗状態（`Phase.saveFailed`）へ遷移し、見出し「店舗情報を保存できませんでした」、補足「端末の空き容量を確認して再試行してください」、および操作ボタン「再試行」を提示する。
  - 「再試行」タップ時はメモリ上の旧結果をそのまま書込・表示せず `refresh()` を先頭から実行し、権限確認・再測位・台帳と時計の有効性確認・店舗算出・キャッシュ保存を改めて完走して成功後にのみ結果を表示する。
- **複数候補と手動選択（[[FR-002-select-restaurant]]・[[NFR-001-display-time]]）:**
  - 複数候補時は候補の一つがキャッシュ済みであっても選択前に確定せず（既存キャッシュは事前削除済み）、見出し「着席中の店舗を選択」と候補一覧（`Phase.candidates`）を表示する。
  - 候補タップ（`select(id)`）時は時計・有効期限を再確認した上でキャッシュへ書き込まずに同一画面で `Phase.detail` へ切り替え、選択操作から 500ms 以内に店名・一品・リンク・帰属を表示する。再起動時は前回手動選択店の確定表示を挟まず再び候補を選べる。
- **各状態の見出し・回復導線（現行実装のボタン文言・操作名と完全一致）:**
  - 取得中・キャッシュ保存待機中（`Phase.loading`）: 「店舗を確認中」
  - 権限未許可・一時拒否（`Phase.denied`）: 「着席中の店舗を調べるため、正確な現在地を使用します」＋ボタン「位置情報を許可」
  - 恒久拒否・概算のみ（`Phase.appSettings`）: 「アプリの設定で正確な位置情報を許可してください」＋ボタン「アプリ設定を開く」
  - 位置サービス OFF（`Phase.off`）: 「端末の位置情報がオフです」＋ボタン「位置設定を開く」
  - 測位不能（`Phase.unavailable`）: 「現在地を取得できません」＋ボタン「再試行」
  - 候補 0 件・範囲外（`Phase.empty`）: 「該当する店舗がありません」＋ボタン「再試行」
  - 保存失敗（`Phase.saveFailed`）: 「店舗情報を保存できませんでした」＋補足「端末の空き容量を確認して再試行してください」＋ボタン「再試行」
  - 台帳破損（`Phase.corrupt`）: 「台帳を読み込めません」＋補足「アプリの更新を確認してください」
  - 全件失効（`Phase.expired`）: 「掲載情報の有効期限が切れました」＋補足「アプリの更新を確認してください」＋補足「端末の設定で日時を確認してください」＋ボタン「日時を再確認」
  - 時計異常（`Phase.clock`）: 「端末の日時を確認してください」＋補足「端末の設定で日時を確認してください」＋ボタン「日時を再確認」（[[DES-003-catalog]] の手順で保持した時刻基準を解除する）
  - 確定結果（`Phase.detail`）: 店名・一品（欠落時は「看板メニューは未登録」）・外部リンクボタン（「Instagram投稿」／未登録時は「投稿は未登録」、「地図」／未登録時は「地図は未登録」）・帰属文・ボタン「現在地で再確認」
- **外部リンク復帰と表示中失効監視:** 外部リンクからの同一プロセス復帰時は権限・位置サービス・時計・台帳版・行の有効性を確認し、「直前に確認した店舗」として揮発メモリ退避 ID から再描画する（再判定は「現在地で再確認」で実行）。通常復帰、復元対象なし、権限取消、台帳版不一致、失効時には保持 ID を破棄し、失効・無効化キャッシュも削除した上で権限確認から再開する。表示中は最短失効時刻の監視タイマーおよび `select(id)` / `open(type)` 時の再評価で有効期限と時計を確認する。表示中店舗の失効・全件失効・時計巻き戻しを検出した場合は、失効店舗や旧版一品が一瞬も残らないよう即座に `store = null`・`candidates = const []` の `Phase.loading` へ切り替えて非同期で `deleteStoreCache()` を実行する（`"ioError"` 時は `Phase.saveFailed`、`"deleted"` 時は全件失効 `Phase.expired`・時計異常 `Phase.clock`・確定店舗単独失効時は `refresh()` で再測位へ遷移）。候補一覧表示中（`Phase.candidates`）に候補が減っても利用者選択済みの表示は維持する一方、競合店舗の失効により残存候補が単独自動確定条件へ昇格した場合でも、古い `_fix` のまま直接 `Phase.detail` へ遷移せず必ず `refresh()`（または `writeStoreCache` 完了待機）を経由して保存完了後にのみ確定表示する。背景遷移でタイマーを解除し、復帰時に再計算する。

```mermaid
stateDiagram-v2
  [*] --> Permission
  Permission --> Locating: 許可・サービスON（先行測位と事前検証を並行）
  Permission --> SaveFailed: 起動時キャッシュ削除失敗（ioError）
  Locating --> Result: ヒット（書込なし即表示）
  Locating --> Saving: ミス・単独一意特定
  Saving --> Result: saved（世代・時計・期限再確認OK）
  Saving --> SaveFailed: invalid・ioError（書込後失効の削除失敗含む）
  Saving --> Update: saved直後の時計異常・全件失効（即時削除済）
  Saving --> Permission: saved直後の単独失効（即時削除後に再確認）
  SaveFailed --> Permission: 再試行
  Locating --> Candidates: 複数候補・非自動確定（既存キャッシュ削除済）
  Candidates --> Result: タップ（キャッシュ非保存・500ms以内）
  Candidates --> Permission: 競合失効で単独昇格時はrefresh経由
  Result --> Permission: 現在地で再確認・表示中単独失効（即時消去・削除済）
  Result --> Update: 表示中全件失効・時計異常（即時消去・削除済）
  Result --> SaveFailed: 表示中失効キャッシュ削除失敗（ioError）
  Result --> External: リンク起動
  External --> Result: 同一プロセス復元可能
  External --> Permission: 復元不能・権限取消・失効
  Locating --> Recovery: 測位失敗（timeout・unavailable、キャッシュ非表示）
  Locating --> Recovery: 候補0件（範囲外キャッシュ削除済）
  Locating --> SaveFailed: 事前検証・範囲外キャッシュ削除失敗（ioError）
  Recovery --> Permission: 再試行
  Locating --> Update: 台帳破損・全件失効・時計異常（cancel・キャッシュ削除済）
  Update --> Permission: 日時を再確認
```

## 実装・検証チェックリスト
- [ ] 単独初回（保存完了待機）、同一店舗ヒット、別店舗切替（A→B）、失効・台帳更新後の新版表示、複数候補選択、手動選択後再起動、および失敗系（許可拒否・測位不能・候補 0 件・台帳破損・全件失効・時計異常・保存失敗・圏外）のすべてを確認し、起動から遷移完了まで前回の店や旧版の一品が一瞬も残らないことを確認する。
- [ ] 保存失敗状態（`Phase.saveFailed`）で「店舗情報を保存できませんでした」「端末の空き容量を確認して再試行してください」「再試行」ボタンがダーク単一画面に表示され、再試行成功後に今回の店舗が表示されることを確認する。
- [ ] OS 明暗両設定での冷起動録画に白フレームがないことを確認する。
