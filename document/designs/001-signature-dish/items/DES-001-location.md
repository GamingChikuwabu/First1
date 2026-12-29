---
id: DES-001
parent: "[[001-design-signature-dish]]"
type: design-item
category: DES
req_ids:
  - "[[FR-001-identify-restaurant]]"
  - "[[FR-002-select-restaurant]]"
  - "[[NFR-005-location-privacy]]"
  - "[[FR-005-missing-information]]"
  - "[[NFR-001-display-time]]"
status: draft
updated: 2026-12-29
---

## 概要・目的
前景測位と店舗判定。権限確認後に限り Android の測位アダプターを呼ぶ。現在の測位結果を端末内で台帳と照合する。Flutter⇔Android 間の境界チャネル仕様は [[API-001-device-channel]]、照合対象スキーマは [[DB-001-catalog-schema]] に従う。

## 設計詳細
- 起動時に台帳読込と権限確認を並行する。精確な位置の用途を説明し利用者操作で前景のFineとCoarseを同時要求する。拒否は再要求、恒久拒否・概算のみはアプリ設定、位置サービスOFFは位置設定へ案内する。精確な位置の許可を再確認するまで位置APIを呼ばない。
- KotlinのLocationManagerに対し、精確な位置の許可・サービスON確認後、各試行開始時に存在し有効なGPS_PROVIDERとNETWORK_PROVIDERだけを対象集合Pとして固定する。既知位置読取・更新要求ともPだけを使用し、fused・passiveは参照しない。Pが空、読取例外、途中でproviderが無効化された場合はunavailable（権限取消はdenied）として終了し、再試行時にPを作り直す。Pの各providerの既知位置を読む。水平精度が有限で0超20m以下、SystemClock.elapsedRealtimeNanos() と Location.elapsedRealtimeNanos の差が0〜5秒のfixを採用する。複数なら新しい順、同時なら精度の良い順。不適合なら登録したproviderから更新を待ち、粗いfixは無視し、開始から単調時計で3秒でtimeout。成功・失敗・取消の全経路でremoveUpdatesする。
- Flutter⇔Kotlin 境界は `MethodChannel("first1/device")` を使用し、`permission` / `requestPermission` / `serviceEnabled` / `openSettings` / `locate` / `cancel` の詳細契約（引数・戻り値・ステータスコード・世代管理・冪等取消）は [[API-001-device-channel]] に従う。新規呼出・再試行前に旧世代を取消し、Dart側も旧応答を無視する。
- UTC期限内の行だけで照合する。基準点は客席領域の代表中心。Haversine式 d=2R asin(sqrt(clamp(a,0,1)))、a=sin²(Δ緯度/2)+cos(緯度1)cos(緯度2)sin²(Δ経度/2)、ラジアン、R=6371000m。倍精度の未丸め値でd≦radiusM+accuracyMの行を抽出し、該当buildingIdの全有効行を展開してidで重複排除する。1件かつexclusiveかつd+accuracyM≦radiusMのみ自動確定。0件は再試行、他は距離・階・店名・idの順（数値距離、文字列はUnicode順）で選択する。
- inactiveは権限ダイアログを含むため維持。hidden/pausedではネイティブ測位を取消し座標を消去。外部リンク起動時だけ確定店舗IDをメモリに退避する。resumed時の復元は [[DES-002-screen]] に従い、通常の背景復帰は新規照合。detached・プロセス終了で全破棄。座標・店舗ID・選択は例外文も含めログや永続領域へ出力しない。

```mermaid
flowchart TD
  S["起動（台帳読込と権限確認を並行）"] --> P1{"精確な位置許可かつサービスON"}
  P1 -->|いいえ| G["権限要求 / アプリ設定 / 位置設定へ案内"]
  P1 -->|はい| P2["有効な GPS・NETWORK のみ集合Pに固定"]
  P2 -->|P空・読取例外| U["unavailable で終了（再試行案内）"]
  P2 -->|権限取消| D["denied で終了（権限・設定案内）"]
  P2 -->|P非空| K{"Pの既知位置が精度0超20m以下かつ0〜5秒"}
  K -->|適合| M["UTC有効行をHaversine照合・buildingId展開"]
  K -->|不適合| W["Pへ更新登録（粗いfix無視・単調時計3秒timeout）"]
  W -->|適合fix取得| M
  W -->|3秒超過| T["timeout で終了（再試行案内）"]
  W -->|取消| X["cancelled で終了（座標破棄）"]
  W -->|途中無効化・読取例外| U
  W -->|権限取消| D
  M -->|0件| R["候補なし（再試行）"]
  M -->|1件・exclusive・d+acc≦radiusM| A["自動確定"]
  M -->|その他| C["距離・階・店名・id順で候補選択"]
```

## 実装・検証チェックリスト
- [ ] 単独店舗、境界上、上下階、同名、古い位置、概算位置、拒否、権限取消で分岐を検証する。
- [ ] 拒否時の測位呼び出しが0回であることと、終了後のログ・端末保存領域を検査する。
