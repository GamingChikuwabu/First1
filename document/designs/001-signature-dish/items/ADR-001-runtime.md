---
id: ADR-001
parent: "[[001-design-signature-dish]]"
type: design-item
category: ADR
req_ids:
  - "[[FR-001-identify-restaurant]]"
  - "[[NFR-001-display-time]]"
  - "[[NFR-002-offline-recovery]]"
  - "[[NFR-003-lightweight-display]]"
  - "[[NFR-004-external-data-terms]]"
  - "[[NFR-005-location-privacy]]"
status: draft
updated: 2026-12-31
---

## 概要・目的
Android 先行・端末内照合基盤および端末ローカル 1 件キャッシュ永続方式の選定。Android 先行で既存 Flutter・Riverpod と同梱 JSON 台帳を採用し、直近に一意特定した単独店舗 1 件のローカルキャッシュには Android `Context.noBackupFilesDir` 配下の単一 JSON ファイル（既存 `MethodChannel("first1/device")` 経由の原子的書込・確実削除）を採用する。

## 設計詳細

### 実行環境・台帳配信と性能再評価基準
- 起動 500ms 以内の上限は [[FR-001-identify-restaurant]] のキャッシュヒット時（今回の測位と同一店舗確認を含む）に適用し、初回・範囲外・失効のミス時および複数候補提示には適用しない。候補選択後の 500ms 以内は別途評価する（詳細は [[DES-005-acceptance]]）。
- 受入区間と内部予算は [[DES-005-acceptance]] に従う。実機計測で OS・Flutter 起動 220ms 超が 10 回中 2 回以上ならネイティブ試作と比較、同梱台帳読込 40ms 超が 2 回以上なら索引付き SQLite を比較、ローカルキャッシュ読込 10ms 超が 2 回以上ならキャッシュ読込経路の最適化を再評価する。測位が支配的なら UI 基盤変更で改善すると仮定しない。閾値は再評価の契機であり、受入対象区間の合否は各試行 500ms 以内とする。
- 同梱方式ではストア経由で更新する。提出から公開まで 9 日超、または四半期に緊急訂正 2 件以上で静的差分配信を再評価する。即時撤回が必要な提供元は同梱・端末キャッシュ双方の対象外とする。

### 端末ローカル 1 件キャッシュの永続ストレージ選定と根拠
- **採用方式:** Android の `Context.noBackupFilesDir` 配下（`store_cache/current.json`）に直近一意特定店舗 1 件のみを JSON 形式で保存し、既存の `MethodChannel("first1/device")` に追加する 3 メソッド（`readStoreCache` / `writeStoreCache` / `deleteStoreCache`、詳細は [[API-001-device-channel]]）を Kotlin の単一スレッド専用 I/O Executor で直列実行する。新規サードパーティパッケージ（`path_provider` / `shared_preferences` / `sqflite` 等）は `pubspec.yaml` へ追加しない。
- **選定根拠:**
  - **原子的書込と未完成状態の排除（[[FR-001-identify-restaurant]]・[[FR-005-missing-information]]）:** `minSdk 26` で標準利用できる `FileChannel.open(..., CREATE, TRUNCATE_EXISTING, WRITE)`・全バイト書込・`FileChannel.force(true)`（`fsync`）・書込後バイト一致再検証・`Files.move(ATOMIC_MOVE, REPLACE_EXISTING)`・親ディレクトリ `Os.fsync`（`try/finally` で FD 解放）を組み合わせ、一時ファイル（`current.json.tmp`）から確定ファイル（`current.json`）への原子的置換をネイティブ境界で確実に完了待機できる。いずれの手順で失敗した場合も `current.json.tmp` と `current.json` の双方を `Files.deleteIfExists` で物理削除し未完成状態の残存を防ぐ。
  - **1 件限定・確実削除・軽量性（[[NFR-003-lightweight-display]]・[[NFR-005-location-privacy]]）:** 保持対象が常に最大 1 件（数百バイト〜数 KB）のため単一 JSON ファイルで十分であり、削除時は `current.json` と `current.json.tmp` の物理削除のみで旧データのページ残存や余分なネイティブバイナリ増加を伴わない。
  - **バックアップ・端末間移行からの多層除外（[[NFR-004-external-data-terms]]・[[NFR-005-location-privacy]]）:** `Context.noBackupFilesDir` は Android Auto Backup の対象外である。さらに AGP 9.3.1 / Android 12+（API 31 以上、Flutter 3.50.3 の既定 `targetSdk`）では `android:allowBackup` の既定値が `true` であり、かつ `allowBackup="false"` 単独では端末間データ移行（D2D transfer）を遮断できず、`data_extraction_rules.xml` に空タグを書くと既定で全ドメイン許可となる。そのため `AndroidManifest.xml` に `android:allowBackup="false"`・`android:fullBackupContent="@xml/backup_rules"`（`android/app/src/main/res/xml/backup_rules.xml`）・`android:dataExtractionRules="@xml/data_extraction_rules"`（`android/app/src/main/res/xml/data_extraction_rules.xml`）を明示設定し、`<full-backup-content>`・`<cloud-backup>`・`<device-transfer>` のそれぞれで有効な全 5 ドメイン（`root`・`file`・`database`・`sharedpref`・`external`、`no_backup` は無効ドメイン値のため指定しない）に対し `path="."` を `<exclude>` する（具体仕様は [[API-001-device-channel]]）。
  - **フレーバー隔離:** `production` / `acceptance` / `development` の異なる `applicationId` により OS が `noBackupFilesDir` を物理隔離し、さらにキャッシュ JSON 内の `flavor` 照合で論理隔離する。
- **不採用候補とその理由:**
  - `SharedPreferences`: `apply()` は完了待機できず、`commit()` も一時ファイル経由の `fsync`＋内容再検証の原子的制御ができない。また `shared_prefs/` は既定でバックアップ対象であり、既存の権限確認済みフラグ用 `device` プリファレンスとの責務分離も損なうため不採用。
  - `SQLite`（`sqflite` / `drift`）: 最大 1 件のキャッシュに対して WAL/SHM/Journal ファイル管理・パッケージとネイティブライブラリ追加による配布容量増・削除済みレコードのフリーリスト物理残存対策（`PRAGMA secure_delete` / `VACUUM`）が過剰なため不採用。
  - `path_provider` ＋ Dart `dart:io`: 新規プラグイン依存が増える上、Dart 標準ライブラリ単体では `Context.noBackupFilesDir` 解決および親ディレクトリ `fsync` を直接制御できず、ネイティブ境界の原子的書込保証が弱くなるため不採用。

## 実装・検証チェックリスト
- [ ] 実機計測でヒット時の起動・測位・台帳読込・キャッシュ読込・照合・描画を切り分け、採用判断を再評価する。
- [ ] `noBackupFilesDir/store_cache/current.json` の原子的書込・削除、保存失敗時の未完成ファイル非残存、およびマージ済み `AndroidManifest.xml` の `allowBackup="false"`・`fullBackupContent`・`dataExtractionRules` 反映を確認する。
