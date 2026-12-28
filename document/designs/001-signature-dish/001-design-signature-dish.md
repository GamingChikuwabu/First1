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
updated: 2026-12-28
---

# 着席した店舗の看板メニュー 設計書

## 1. 全体アーキテクチャ
- 対応要件: [[001-req-signature-dish]]
- システム構成・データの流れ

```mermaid
flowchart LR
  A[店舗確認・承認] --> B[同梱台帳]
  B --> D[端末内照合]
  C[許可済み前景測位] --> D
  D --> E[単一画面]
  E -->|タップ| F[投稿・地図]
```

## 2. 採用技術スタックと根拠
- **フロントエンド:** Flutter・Riverpod・material_ui（根拠: 既存Androidアプリで画面と状態を一元管理）
- **バックエンド:** 編集時検証とリリース配布（根拠: 起動時の通信待ちを排除）
- **データ・キャッシュ:** 版管理した同梱JSON（根拠: 初訪問・圏外でも台帳を参照可能）
- **外部連携:** Android前景測位、Instagram個別投稿と地図の外部URL

## 3. ディレクトリ・契約方針
実装時は lib/ に画面・測位・台帳読込を分け、assets/catalog.json を公開用台帳とする。編集用正解表と確認証跡は配布物から除外する。台帳契約は [[DES-003-catalog]]、実行環境の選定理由は [[ADR-001-runtime]] に記載。

- AndroidはminSdk 26、標準LocationManagerとKotlin MethodChannel first1/deviceを採用する。ManifestにACCESS_COARSE_LOCATIONとACCESS_FINE_LOCATIONを宣言。URL起動はACTION_VIEWで直接行う。外部SDK追加・背景権限は不要。契約は [[DES-001-location]] と [[DES-004-links]]。
- lib/location、lib/catalog、lib/screen、lib/linksに責務を分け、pubspec.yamlのflutter.assetsにassets/catalog.jsonだけを登録する。生成・検証元は [[DES-003-catalog]] に従う。

## 4. 設計リスク・未解決事項
> [!warning] リスク・要確認事項
> - 地域・店舗・料理は仮データ。公開前に現地承認が必要。初訪問の冷起動と測位を含む500ms達成は未実測。合否は [[DES-005-acceptance]] の実機試験で判定する。

## 5. 設計・ADR一覧
![[001-design-progress.base]]