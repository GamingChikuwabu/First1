---
name: create-design
description: 要件定義を分析し、テンプレートと参照規約に従って技術選定・アーキテクチャ・API定義・DB設計を含むObsidian Bases対応の設計書一式を作成する。
---

## 目的
要件定義書（`document/requirements/`）を確認し、目的（What）を達成するための具体的な設計（How）と技術選定の根拠を、後続の実装・検証Botがそのまま使える形式で作成する。

## 参照ドキュメント（必読）
設計作業およびファイル生成の前に、本スキル配下の以下2ファイルを必ず読み、記載されたルールに従うこと。

- 共通規約（責務境界・Wikiリンク・記法・分割・セルフチェック）: `references/common-rules.md`
- API定義・DB設計ガイドライン（適用判定・必須記載項目・分割・`contracts/`連携）: `references/api-db-guidelines.md`

## 参照テンプレート
ファイル生成時は、必ず本スキル配下の対応テンプレートを参照し、`{{...}}` のプレースホルダーを置換して作成すること。

- 親ドキュメント: `templates/design-parent.md`
- 個別設計・ADRノート: `templates/design-item.md`
- API定義ノート（API定義が必要な場合）: `templates/design-api.md`
- DB設計ノート（DB・データモデル設計が必要な場合）: `templates/design-db.md`
- 進捗管理 Base: `templates/design-progress.base`

## 実行手順
1. **要件定義と設計対象の分析**:
   - 対象の `document/requirements/{{NNN}}-{{NAME}}/` 配下の親ドキュメントと `items/` 内の全要件ノート（`FR-xxx` / `NFR-xxx`）を確認する。
   - 技術スタック候補に加えて、**API・境界インターフェース** と **DB・永続データモデル** の要否および対象領域を抽出する（判定基準は `references/api-db-guidelines.md` を参照）。
2. **技術選定・API/DB方針・要件漏れの確認（ゲート）**:
   - フロントエンド、バックエンド、データ保存、外部連携の候補と選定根拠をユーザーに提示し、合意を得る。
   - あわせて **API方針**（通信方式・認証/エラー共通方針、または通信なし）と **DB・データ方針**（データストア・主要エンティティ・保持/PII方針、または永続DBなし）の合意を得る。
   - 要件定義側の未確定事項（Open Questions）や設計上必要な境界条件・漏れがあれば、ファイル生成前にユーザーへ質問する。
3. **設計書一式の生成**:
   - 合意が得られたら、`references/common-rules.md`・`references/api-db-guidelines.md` および対応テンプレートに従ってファイル一式を生成する。
   - API または DB が不要な構成では、親ドキュメントの該当セクションに「該当なし（理由）」と明記し、空の `API-xxx` / `DB-xxx` ファイルは作成しない。
4. **要件側との双方向リンク更新・セルフチェック**:
   - 対応する要件ノート（`items/FR-xxx.md` 等）の `design_doc` プロパティに、作成した設計ノートへの Wikiリンクを反映する（複数ある場合は YAML 配列）。
   - `references/common-rules.md` の「5. 完了前セルフチェックリスト」をすべて満たすことを確認して完了する。

## 成果物構成
対象の要件と同じ連番・名前を使い、`document/designs/{{NNN}}-{{NAME}}/` 配下に以下の構成で生成する。命名・分割・更新の詳細ルールは `references/common-rules.md` を参照すること。

```text
document/designs/
└── {{NNN}}-{{NAME}}/
    ├── {{NNN}}-design-{{NAME}}.md      # 親ドキュメント（templates/design-parent.md）
    ├── {{NNN}}-design-progress.base     # 進捗管理 Base（templates/design-progress.base）
    └── items/
        ├── DES-001-<slug>.md            # 個別設計（templates/design-item.md, category: DES）
        ├── ADR-001-<slug>.md            # 技術決定（templates/design-item.md, category: ADR）
        ├── API-001-<slug>.md            # API定義（templates/design-api.md, category: API / 必要時）
        └── DB-001-<slug>.md             # DB設計（templates/design-db.md, category: DB / 必要時）
```
