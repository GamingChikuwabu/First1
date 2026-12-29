---
id: DES-004
parent: "[[001-design-signature-dish]]"
type: design-item
category: DES
req_ids:
  - "[[FR-004-external-links]]"
  - "[[NFR-004-external-data-terms]]"
status: draft
updated: 2026-12-29
---

## 概要・目的
確定店舗の外部リンク。確定中の店舗IDから、その店舗について確認した個別投稿と地図を開く。ネイティブ起動インターフェースの詳細は [[API-001-device-channel]]、台帳上の URL 項目定義は [[DB-001-catalog-schema]] に従う。

## 設計詳細
- 編集時にURIとして解析し、https・標準ポート・userinfoなしを必須とする。ホストを小文字化しfragmentとutm_*を除去。Instagramはwww.instagram.comのみ、パスは ^/(p|reel)/[A-Za-z0-9_-]+/$ 、残るクエリは不可。地図はwww.google.com/maps/search/のみ、api=1、非空のquery（店舗名と住所）、非空のquery_place_id（確認済み店舗のPlace ID）を各1個だけ要求し、この順でUTF-8パーセント符号化して保存。短縮URL、他ホスト、重複・未知引数は拒否。現在地を付加しない。
- 確定店舗IDから正規URLを取得し、[[API-001-device-channel]] の `first1/device#openUrl({url:string})` が再検証して ACTION_VIEW を直接実行する。事前のアプリ列挙は行わず追加queries不要。戻り値 opened はOS引渡し完了。noHandlerは「開けるアプリがありません」、blockedは「端末の設定で開けません」、invalidは「リンク情報が無効です」。nullは投稿／地図未登録。不正な配布行は [[DES-003-catalog]] の破損処理を優先する。
- 圏外でも引渡し成功後の読み込みは外部アプリが担当する。復帰は [[DES-002-screen]] の同一セッション復元。毎週と公開前に未ログイン状態で投稿の公開性と店舗一致、地図のピンを確認。削除・非公開・ログイン必須・誤店舗はその日の訂正版でnullにする。

## 実装・検証チェックリスト
- [ ] 両リンクのある2店舗を順に選び、投稿・地図の一致、欠落、圏外、外部アプリからの復帰を確認する。
