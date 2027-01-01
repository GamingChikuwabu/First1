---
name: impl-flutter-coding
description: FlutterとRiverpod（3系想定）で実装・リファクタリングを行う際のコーディング制約を提供するスキル。Widget（View）、ViewModel（Notifier / AsyncNotifier）、Repository、Service、UseCaseの新規作成や修正、アーキテクチャ設計を求められたときに使用する。
---

## 目的

Flutterで実装する際のアーキテクチャ・状態管理・コメント規約を定義し、保守性・拡張性・テスト容易性の高いコードを維持する。

## アーキテクチャ（Feature-first + MVVM）

機能単位（Feature-first）でディレクトリを分割し、公式推奨のMVVMをベースに責務を分離する。

```text
lib/
├── core/                  # アプリ共通の定数、テーマ、ルーティング、汎用Widget
└── features/
    └── <feature_name>/    # 機能単位（Feature-first）
        ├── data/          # Service（API/DB等の生データ取得）とRepository（データソース統合・キャッシュ）
        ├── domain/        # Entity、UseCase（条件を満たす場合のみ配置）
        └── presentation/  # View（Widget）とViewModel（Riverpod Notifier / AsyncNotifier）
```

- **View（Widget）:** 表示とイベント通知のみに専念する。データ変換・ソート・API呼び出しなどのロジックは一切持たせず、肥大化した `build()` は小さな `const` Widget に分割する。
- **ViewModel（Notifier / AsyncNotifier）:** UI状態（State）の保持とUIロジックを担当する。UIなしの単体テストを容易にするため、`BuildContext` や `package:flutter/material.dart` への依存を持たせない。
- **Data層（Repository / Service）:** Serviceが単一のデータソース（HTTPクライアントやローカルDBなど）との通信を担い、Repositoryがそれをラップして信頼できる唯一の情報源（Single Source of Truth）となる。Repository同士は互いに依存させない。
- **Domain / UseCase層（オプション）:** ボイラープレートの肥大化を防ぐため、全機能に機械的に作成しない。以下のいずれかに該当する場合のみ切り出す。
  1. 複数のRepositoryからデータを結合・調整する必要があるとき
  2. ビジネスロジックが複雑で見通しが悪くなるとき
  3. 複数のViewModel間で同じロジックを再利用したいとき

## 状態管理（Riverpod）

- **Notifier / AsyncNotifier に統一する:** 新規コードでは `StateProvider` や `StateNotifierProvider`（3.xでは `legacy.dart` に移動）を使用せず、`Notifier` / `AsyncNotifier` を使用する。
- **`ref` を厳密に使い分ける:**
  - 描画・依存の購読: `ref.watch`
  - イベントハンドラ・メソッド内での単発参照: `ref.read`
  - ダイアログ表示・SnackBar・画面遷移などの副作用: `ref.listen`
- **`await` 後の `ref.mounted` チェック:** Notifier内の非同期処理（`await`）の後に状態を更新・参照する場合は、破棄後の更新エラーを防ぐため必ず `if (!ref.mounted) return;` を入れる。
- **リビルドを局所化する:** 大きな状態の一部のみを利用するWidgetでは `ref.watch(provider.select((s) => s.field))` を使用する。`family` の引数にはプリミティブ型か値等価性（`==` / `hashCode`）を持つオブジェクト（RecordやEntity）を渡す。

## コメント規約（Effective Dart準拠）

- **公開API・クラス・メソッドには `///` を使用する:** `/* ... */` や通常の `//` ではなく `///` を使い、`@override` や `@riverpod` などのアノテーションの上に配置する。
- **1文目の要約を独立した段落にする:** 先頭は簡潔な1文の要約で始め、補足が必要な場合は空行を1行挟んでから詳細段落を書く。
- **`@param` / `@return` は使用しない:** 引数・戻り値・例外は角括弧 `[識別子]` を使って自然な文章で説明する。

```dart
/// 指定された [userId] に紐づくプロフィールを取得する。
///
/// 通信に失敗した場合は [NetworkException] をスローする。
Future<User> fetchUser(String userId) async { ... }
```

- **実装コメント（`//`）は「Why（なぜ）」のみを書く:** 「変数に1を足す」などコードを読めばわかる内容（What）は禁止し、API仕様の制約やワークアラウンドなど「なぜその実装なのか」を記述する。
- **型やシグネチャとの重複を避ける:** メソッド名・引数型・周囲の文脈から明らかな情報は繰り返さない。

## 関数設計と可読性

### 1関数の責務と分割の目安

1つのメソッドは単一の責務に保ち、**30〜50行**を超える場合（特に複数の非同期処理や状態分岐が連続する場合）は、処理のフェーズごとにプライベートメソッドへ分割する。
公開メソッドは「処理全体の流れ（目次）」として一目で追える粒度を維持し、詳細な実装はプライベートメソッドに逃がす。

### 空行による処理のグルーピング

初期化・非同期待機・ガード句・分岐・状態更新など、**意味のまとまりごとに空行を1行挟む**。異なる役割のコードを隙間なく詰め込まない。

```dart
// Good: フェーズごとに空行で区切り、視認性を確保する
Future<void> refresh() async {
  final generation = await _resetState();
  if (_isStale(generation)) return;

  final catalog = await _loadCatalog();
  if (_isStale(generation)) return;

  state = StoreState.ready(catalog);
}
```



早期リターンとガード句の共通化

深い if のネストを避け、異常系や中断条件は早期リターンで抜ける。

if (!ref.mounted || generation != \_generation) return; のように同一のガード条件が3回以上出現する場合は、意図が伝わるヘルパーメソッド（例: \_isStale(generation)）に切り出す。

## ファイル分割の目安
1画面のファイルが 250〜300行 を超える場合、または状態別のView（Detail / Empty / Error等）が複雑化した場合は、presentation/widgets/ 配下にファイル分割する。汎用的なボタンや見出しパーツは core/widgets/ へ切り出す。

## 実装時のセルフチェック

コード出力前に以下を満たしているか確認する。

- View内にビジネスロジックやデータ変換が混入していないか
- ViewModelに `BuildContext` や `Material` の依存がないか
- 不要なUseCaseや、Repository間の相互依存が作られていないか
- `await` 後に `if (!ref.mounted) return;` が抜け漏れていないか
- 公開APIが `///` で、実装コメントが「Why」のみになっているか

- 1つの関数が肥大化（目安30〜50行超）しておらず、フェーズごとにプライベートメソッドへ分割されているか

- 処理のまとまりごとに空行が入り、縦に詰め込みすぎていないか
- 同じガード条件が何度も繰り返されている場合、ヘルパーメソッドに切り出されているか