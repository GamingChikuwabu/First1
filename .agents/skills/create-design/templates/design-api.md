---
id: {{ITEM_ID}}
parent: "[[{{NNN}}-design-{{NAME}}]]"
type: design-item
category: API
req_ids:
  - "[[{{REQ_ITEM_FILE}}]]"
contract_ref: "{{CONTRACT_REF}}"
status: draft
updated: {{DATE}}
---

## 概要・対象リソース
{{SUMMARY}}

## 認証・認可・共通前提
- **認証・権限:** {{AUTH_POLICY}}
- **レート制限・タイムアウト:** {{RATE_LIMIT_AND_TIMEOUT}}
- **冪等性・リトライ:** {{IDEMPOTENCY_POLICY}}

## エンドポイント / インターフェース一覧
| Method / IF | Path / 名称 | 概要 | 認証 |
| --- | --- | --- | --- |
| {{METHOD}} | `{{PATH}}` | {{ENDPOINT_SUMMARY}} | {{AUTH_REQUIRED}} |

## エンドポイント詳細
### {{ENDPOINT_TITLE}}
- **対象:** `{{METHOD}} {{PATH}}`
- **リクエスト（Path / Query / Header / Body）:**
{{REQUEST_SPEC}}
- **レスポンス（成功時）:**
{{RESPONSE_SPEC}}
- **異常系・エラー仕様:**
{{ERROR_SPEC}}

## 処理シーケンス
{{SEQUENCE_SECTION}}

## 実装・検証チェックリスト
- [ ] {{CHECKLIST_ITEM}}
