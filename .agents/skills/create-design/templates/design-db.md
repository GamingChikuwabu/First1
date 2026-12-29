---
id: {{ITEM_ID}}
parent: "[[{{NNN}}-design-{{NAME}}]]"
type: design-item
category: DB
req_ids:
  - "[[{{REQ_ITEM_FILE}}]]"
status: draft
updated: {{DATE}}
---

## 概要・対象ドメイン
{{SUMMARY}}

## ER図
```mermaid
{{ER_DIAGRAM}}
```

## テーブル / コレクション定義
### {{ENTITY_NAME}}（{{ENTITY_LOGICAL_NAME}}）
- **責務:** {{ENTITY_PURPOSE}}
- **カラム / フィールド定義:**

| カラム名 | 型 | NULL / デフォルト | 制約・説明 |
| --- | --- | --- | --- |
| {{COLUMN_NAME}} | {{COLUMN_TYPE}} | {{NULL_AND_DEFAULT}} | {{CONSTRAINTS_AND_DESC}} |

- **リレーション・参照整合性:** {{RELATIONS}}

## インデックス・アクセスパターン設計
- {{INDEX_AND_ACCESS_PATTERNS}}

## ライフサイクル・マイグレーション・セキュリティ
- **削除・保持期限（TTL）:** {{LIFECYCLE_POLICY}}
- **PII・暗号化・ログ配慮:** {{SECURITY_AND_PII_POLICY}}
- **マイグレーション・初期データ:** {{MIGRATION_AND_SEED_POLICY}}

## 実装・検証チェックリスト
- [ ] {{CHECKLIST_ITEM}}
