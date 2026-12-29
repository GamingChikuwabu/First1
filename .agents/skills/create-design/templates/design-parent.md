---
id: {{NNN}}-design-{{NAME}}
type: design
req_doc: "[[{{NNN}}-req-{{NAME}}]]"
status: draft
phase: mvp
tags:
  - design
related: []
created: {{DATE}}
updated: {{DATE}}
---

# {{TITLE}} 設計書

## 1. 全体アーキテクチャ
- 対応要件: [[{{NNN}}-req-{{NAME}}]]
- システム構成・データの流れ

```mermaid
{{ARCHITECTURE_DIAGRAM}}
```

## 2. 採用技術スタックと根拠
- **フロントエンド:** {{FRONTEND_STACK}}（根拠: {{FRONTEND_REASON}}）
- **バックエンド:** {{BACKEND_STACK}}（根拠: {{BACKEND_REASON}}）
- **データ・キャッシュ:** {{DATA_STACK}}（根拠: {{DATA_REASON}}）
- **外部連携:** {{EXTERNAL_APIS}}

## 3. API・インターフェース共通方針
{{API_COMMON_POLICY}}

## 4. データモデル・DB全体方針
{{DATA_MODEL_POLICY}}

## 5. ディレクトリ・契約方針
{{REPO_AND_CONTRACT_POLICY}}

## 6. 設計リスク・未解決事項
> [!warning] リスク・要確認事項
> - {{RISKS_AND_OPEN_POINTS}}

## 7. 設計・ADR一覧
![[{{NNN}}-design-progress.base]]