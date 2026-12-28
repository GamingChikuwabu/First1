---
id: DES-002
parent: "[[001-design-signature-dish]]"
type: design-item
category: DES
req_ids:
  - "[[FR-002-select-restaurant]]"
  - "[[FR-003-dark-single-screen]]"
  - "[[FR-005-missing-information]]"
  - "[[NFR-002-offline-recovery]]"
  - "[[FR-004-external-links]]"
  - "[[NFR-004-external-data-terms]]"
  - "[[NFR-003-lightweight-display]]"
  - "[[NFR-001-display-time]]"
status: draft
updated: 2026-12-28
---

## 概要・目的
単一画面の表示と復帰。Riverpod が起動から結果までの状態を保持し、同じ Scaffold の本文だけを切り替える。

## 設計詳細
- Androidのvalues/values-nightのLaunchTheme・NormalTheme、drawable/とdrawable-v21/のlaunch_background、values-v31/values-night-v31のwindowSplashScreenBackgroundを#121212に固定。Flutterの最初のScaffoldも同色とし、OS明暗両設定で冷起動録画に白フレームがないことを検査する。
- SafeArea内で店名と一品を最上段に白文字で折り返す。候補は識別子と階まで省略せず、距離順の遅延描画リストで全件をスクロール可能にする。店名・一品・候補に画像・広告・動画は使わない。一品未登録でも同じ詳細画面で、リンクの下にattribution各文を8dpの余白、#FFFFFFで全文表示する。候補段階にも表示義務がある文は候補ボタン直下に出す。
- 取得中は「店舗を確認中」。拒否・概算・サービスOFFの回復先は [[DES-001-location]] に従う。測位不能と候補0件は個別に再試行、破損は「台帳を読み込めません」、全件失効は「掲載情報の有効期限が切れました」とアプリ更新案内。全件失効時と時計異常時は日時設定と「日時を再確認」も提示し、[[DES-003-catalog]] の手順で保持した時刻基準を解除する。一品欠落は確認済みの店名と「看板メニューは未登録」。
- 外部リンクからの同一プロセス復帰時は権限・時計・台帳版・行の有効性を確認し「直前に確認した店舗」としてIDから再描画する。現在地の再判定は「現在地で再確認」で実行。通常復帰、復元対象なし、権限取消、失効時には保持IDを破棄して権限確認から再開。表示中は最短失効時刻で候補を再評価し、候補が減っても利用者選択を維持する（失効した選択は解除）。背景でタイマー解除、復帰時に再計算。
```mermaid
stateDiagram-v2
  [*] --> Permission
  Permission --> Locating: 許可
  Locating --> Candidates: 要選択
  Locating --> Result: 一意
  Candidates --> Result: タップ
  Result --> Locating: 再確認
  Result --> External: リンク
  External --> Result: 復元可能
  External --> Permission: 復元不能
  Locating --> Recovery: 測位失敗・候補なし
  Recovery --> Permission: 再試行
  Locating --> Update: 台帳破損・全件失効
```

## 実装・検証チェックリスト
- [ ] 候補選択と失敗4種を確認し、通信遮断・復旧後の再試行で前回の店が残らないことを確認する。