---
id: DES-004
parent: "[[001-design-signature-dish]]"
type: design-item
category: DES
req_ids:
  - "[[FR-004-external-links]]"
  - "[[NFR-004-external-data-terms]]"
status: draft
updated: 2026-12-31
---

## 概要・目的
確定店舗の外部リンク。確定中の店舗 ID（キャッシュヒット・初回自動確定・候補手動選択のいずれで確定した場合も同一経路）から、その店舗について確認した個別投稿と地図を開く。ネイティブ起動インターフェースの詳細は [[API-001-device-channel]]、台帳およびローカルキャッシュ上の URL 項目定義は [[DB-001-catalog-schema]] に従う。

## 設計詳細
- 編集時に URI として解析し、https・標準ポート・userinfo なしを必須とする。ホストを小文字化し fragment と utm_* を除去。Instagram は `www.instagram.com` のみ、パスは `^/(p|reel)/[A-Za-z0-9_-]+/$`、残るクエリは不可。地図は `www.google.com/maps/search/` のみ、`api=1`、非空の `query`（店舗名と住所）、非空の `query_place_id`（確認済み店舗の Place ID）を各 1 個だけ要求し、この順で UTF-8 パーセント符号化して保存。短縮 URL、他ホスト、重複・未知引数は拒否。現在地を付加しない。
- ローカルキャッシュに保持された URL も読込時に同梱台帳の正規行と完全一致および正規形式を再検証し、不整合があればキャッシュを破棄する（[[DB-001-catalog-schema]]・[[DES-003-catalog]]）。確定店舗 ID から正規 URL を取得し、[[API-001-device-channel]] の `first1/device#openUrl({url:string})` が再検証して `ACTION_VIEW` を直接実行する。事前のアプリ列挙は行わず追加 `<queries>` 不要。戻り値 `opened` は OS 引渡し完了。`noHandler` は「開けるアプリがありません」、`blocked` は「端末の設定で開けません」、`invalid` は「リンク情報が無効です」。`null` は投稿／地図未登録。不正な配布行は [[DES-003-catalog]] の破損処理を優先する。
- 圏外でも引渡し成功後の読み込みは外部アプリが担当する。復帰は [[DES-002-screen]] の同一セッション復元。毎週と公開前に未ログイン状態で投稿の公開性と店舗一致、地図のピンを確認。削除・非公開・ログイン必須・誤店舗はその日の訂正版で `null` にする（次起動時に旧キャッシュも版不一致で自動削除される）。

## 実装・検証チェックリスト
- [ ] 両リンクのある 2 店舗を順に選び、投稿・地図の一致、欠落、圏外、外部アプリからの復帰を確認する。
