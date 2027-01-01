---
id: DES-005
parent: "[[001-design-signature-dish]]"
type: design-item
category: DES
req_ids:
  - "[[FR-001-identify-restaurant]]"
  - "[[FR-002-select-restaurant]]"
  - "[[FR-005-missing-information]]"
  - "[[NFR-001-display-time]]"
  - "[[NFR-002-offline-recovery]]"
  - "[[NFR-003-lightweight-display]]"
  - "[[NFR-004-external-data-terms]]"
  - "[[NFR-005-location-privacy]]"
status: draft
updated: 2027-01-01
---

## 概要・目的
実機性能・キャッシュ挙動・誤表示防止・端末領域プライバシーおよび配布容量の受入試験計画。性能・容量の実測結果は未取得であり、以下に合格判定基準と計測条件を定める。

## 設計詳細

### 対象端末・表示品質・事前条件
- Pixel 6a / Android 14 と Pixel 8 / Android 15 の縦画面、文字サイズ 100%・130%、OS 明暗両設定でダーク単一画面の可読性と冷起動白フレーム 0 件を確認する。
- 性能試験は文字 100%、標準表示、実機 `acceptance` release AOT ビルドで実施し、単独店舗 2 地点以上（A・B 切替試験を含む）と複合施設 1 地点以上を用いる。店舗別の正解表（店名・看板メニュー 1 品・リンク）を先に固定し、OS ビルド番号と台帳 `revision` を記録する。
- 通信条件は「通常 Wi-Fi（画像・動画ドメインは試験用ネットワークで遮断し通信記録で確認）」と「機内モード＋Wi-Fi/Bluetooth/スキャン OFF＋位置サービス ON（圏外）」の 2 条件を別々に実施する。模擬位置は使用しない。
- 各試行前に `force-stop` し、ART コンパイルと OS ページキャッシュは標準状態で固定してプロセス冷起動を計測する。Fine と Coarse 権限は `adb shell pm grant` で付与する（権限拒否試験を除く）。

### 性能受入試験（500ms 適用区間と内部予算）
- **区間 1: キャッシュヒット時の起動→表示（500ms 以内・[[NFR-001-display-time]]）:**
  - 前提: 単独店舗 A で初回起動を完走して有効キャッシュを作成した直後の端末を `force-stop` し、同じ店舗 A の客席内で冷起動する（今回の測位および同一店舗・唯一該当確認の時間を含む）。
  - 既知位置条件: 各端末 × 場所 × 通信条件で、「有効既知位置あり（自然に残った鮮度 0〜5 秒・精度 0 超 20m 以下の fix）」および「[[DES-001-location]] の非空集合 P（有効な `GPS_PROVIDER`・`NETWORK_PROVIDER` のみ）の全読取が成功しかつすべて `null`（なし）」の各 10 回を実施する。なし条件では毎回位置サービス OFF→ON（必要なら再起動）を行い、試験端末の他アプリの測位を停止した上で本番と同じ分岐で実際の `null` を確認する。古い・粗い既知位置は別区分で記録し「なし」に算入しない。`fused`・`passive` だけに fix があっても判定を変えず、対象 0 件・例外・途中無効化は失敗理由を保存し「なし」の標本へ算入しない。意図した状態を作れない試行は原因・総試行数を残し、必要数不足は検証未完了とする。
  - 計測・合否: 240fps 固定で指と画面を同時撮影し、起動操作の接触が初めて映ったフレーム `s` から、A の実店名と正解一品の両方を判読できる最初のフレーム `e` までの上界 `(e − s + 1) × 1000 / 240 ms` が全試行 500ms 以下であることを合格条件とする。スプラッシュ、読み込み表示（「店舗を確認中」）、空欄、仮の一品、店名だけの表示、誤答、タイムアウトは完了に含めない。
  - ヒット時の内部予算（クリティカルパス 500ms）: OS・Flutter 起動 **220ms** ＋ 並行開始する処理（権限確認＋`permission == "fine"`・`serviceEnabled == true` 確認直後に台帳・キャッシュ完了を待たず先行開始する測位 **180ms** ／ 同梱台帳読込 **40ms** ／ ローカルキャッシュ読込 **10ms**、最大 **180ms**）＋ ヒット同一店舗確認・他店競合チェック **30ms** ＋ 可読描画 **70ms** ＝ **500ms**。
  - 実測は未実施。既知位置なし区分で 500ms を超えた場合は不合格として原因を切り分け、現要件のまま改善後に再試験するか、既知位置なし条件の扱いをオーナーに諮る（明示承認前は対象除外も出荷合格も認めない）。
- **区間 2: 複数候補からの選択→表示（500ms 以内・[[NFR-001-display-time]]・[[FR-002-select-restaurant]]）:**
  - 複合施設で候補一覧がタップ受付有効となった後、1 店を選択したフレームから同一画面で選んだ実店名と正解一品の両方を判読できるフレームまでの上界が 500ms 以下であることを確認する（候補提示までの時間と候補を読む思考時間は除外）。
  - 内部予算: 状態更新・有効性再確認 **50ms** ＋ 可読描画 **450ms** ＝ **500ms**（手動選択時はキャッシュ書込を行わない）。

### 非 500ms 上限経路の完走・誤表示ゼロ受入試験（[[FR-001-identify-restaurant]]・[[FR-002-select-restaurant]]・[[FR-005-missing-information]]・[[NFR-002-offline-recovery]]）
- **初回・キャッシュなし完走（ミス時）:** アプリデータ消去後の単独店舗 A（先読み・キャッシュなし。測位・算出・保存に 500ms を超える条件を含む）で起動し、測位→店舗算出→A の原子的キャッシュ保存完了を順に待った後、検索・選択・スクロールなしで A の店名と正解一品が同時に読めることを確認する（所要時間は参考値として記録し、起動 500ms 上限は適用しない）。
- **別店舗切替（A→B）と旧店舗一瞬非表示:** A のキャッシュを保持した端末を単独店舗 B へ移動して起動し、A 削除→B キャッシュ作成完了→B 表示の順に完了すること、および 240fps 録画の全フレームで起動から B 表示まで A の確定結果が 1 フレームも映らないことを確認する。
- **失効・台帳更新と旧版一品一瞬非表示:** 旧キャッシュを期限到来または版不一致で失効させた上で、`revision` を増加し A の正解一品を旧版と異なる内容・有効期限へ更新した台帳へ差し替えて A にて起動する。再測位・算出・新キャッシュ保存後に新しい一品が読め、240fps 録画の全フレームで旧版の一品が 1 フレームも映らないことを確認する。
- **複数候補・手動選択非キャッシュ:** 複合施設で起動し、候補の一つがキャッシュ済みであっても選択前に確定せず候補一覧（同名店舗は階・建物 ID で区別可能）を提示すること、手動選択後に同じ地点で再起動しても前回手動選択店の確定表示を挟まず再び候補選択でき、別候補選択時に店名・一品・リンクが今回の選択に一致することを確認する。
- **異常系・圏外・保存失敗の回復試験:**
  - A のキャッシュを保持した端末で、許可拒否（測位 API 呼出 0 回・許可案内）・測位不能（30 秒タイムアウト／プロバイダ無効・再試行操作）・候補 0 件（範囲外・再試行操作）を個別に実施し、どの時点でも A の確定結果が 1 フレームも映らないことを確認する。
  - **30 秒タイムアウト試験の端末設定・録画条件:** 本アプリは `FLAG_KEEP_SCREEN_ON` / WakeLock を使用しないため、Android 既定の 30 秒自動画面消灯が `locate` 満了より先に発火し `onStop` → `cancelled` で中断しないよう、30 秒タイムアウト確認時は端末の画面消灯（スリープ）設定を **1 分以上（30 秒超）** とし、**バッテリーセーバーを OFF** にした状態で実施する。また 30 秒超にわたる 240fps 録画では連続撮影時間と空き容量を事前確保し、必要な区間（起動→待機→タイムアウト表示→再試行操作）を 1 試行ごとに録画・保存する。
  - 圏外条件（機内モード＋Wi-Fi/Bluetooth/スキャン OFF＋位置サービス ON）で以下を個別に確認する（全経路で以前の店舗の確定結果・旧版一品が 1 フレームも映らないことを 240fps 録画で確認）:
    - ヒット時: A のキャッシュが有効で今回も A の範囲内で唯一該当し有効な一品を確認できる場合、A の店名と一品を正常表示すること。
    - 初回: GPS 測位不能条件（屋内等で適合 fix を得られない状態）では `Phase.unavailable`（「現在地を取得できません」＋理由コードに応じた補足文言＋「再試行」、詳細は [[DES-002-screen]]）が表示されること。一方、圏外でも `GPS_PROVIDER` で適合 fix を取得できた場合は同梱台帳により正常特定・原子的キャッシュ保存後に表示できること。
    - 範囲外: `Phase.empty`（「該当する店舗がありません」＋「再試行」）が表示され、旧キャッシュが削除されること。
    - 失効: 単独店舗失効時は `Phase.empty`＋「再試行」、全件失効時は `Phase.expired`（「掲載情報の有効期限が切れました」＋「日時を再確認」）が表示され、旧キャッシュが削除されること。
    - 測位不能: `Phase.unavailable`（「現在地を取得できません」＋理由コードに応じた補足文言＋「再試行」、例: `timeout_no_fix` / `timeout_inaccurate` / `timeout_stale` / `no_provider` / `provider_disabled` / `provider_error` / `invalid_response` のうち実際に発生した理由と一致し、通信を示唆する誤認表現を含まないこと）が表示されること。
    - 圏外復旧後: 圏外から復旧後に別店舗で再試行すると、今回の測位に対応する正しい結果へ戻ること。
  - 初回および A→B 店舗切替時にキャッシュ保存失敗（空き容量逼迫または I/O 失敗注入の計装・障害試験）を発生させ、同一画面に「店舗情報を保存できませんでした」と「再試行」ボタンが表示され、不完全な保存内容（`.tmp` や壊れた `current.json`）も旧店舗 A も残らず、次回起動でヒット扱いにならず、保存復旧後の再試行で今回の店舗が表示されることを確認する。

### 端末保存領域・バックアップ除外・ログのプライバシー検査（[[NFR-004-external-data-terms]]・[[NFR-005-location-privacy]]）
- **ビルド種別ごとの検査役割分担:** 非 root 実機の非デバッグ `release` ビルドでは OS 仕様により `adb shell run-as` によるアプリ内部領域直接検査が不可であるため、内部領域検査（`adb shell run-as` による `no_backup/store_cache/`・`shared_prefs/` のファイル一覧および内容検証）とキャッシュ I/O 障害注入試験は計装テスト（`androidTest`）または debug ビルド（`acceptanceDebug` / `developmentDebug`）で実施する。`acceptance` release AOT ビルドでは 240fps 外部録画・`logcat`（`First1Timing` および PII 0 件検査）・マージ後 `AndroidManifest.xml`（`apkanalyzer` / `aapt2` 検査）・`bundletool get-size total`・配布アーカイブ混入検査を実施する。
- 上記の検査手段により、以下を全項目確認する。
  - **単独店舗 A 一意特定後:** `<noBackupFilesDir>/store_cache/` 配下に `current.json` 1 ファイルのみが存在し（`current.json.tmp` は 0 件）、JSON が [[DB-001-catalog-schema]] の 5 ルートキー・13 店舗キーに厳格一致し、利用者の測位座標・測位／来店／保存時刻・候補一覧・手動選択履歴・利用者識別子・保存禁止／未確認項目が 0 件であること、帰属文 `attribution` が保持・表示されていること。
  - **A→B 移動後:** `current.json` が B の 1 件のみに置換され、A のデータが一切残存しないこと。
  - **削除条件の網羅確認:** 範囲外確認（候補 0 件）・複数候補表示・手動選択後・期限到来・台帳更新による店舗無効化／削除・非起動中の失効後の次起動・時計異常・保存失敗後の各時点で、`store_cache/` 配下の `current.json` および `current.json.tmp` が 0 件であること。
  - **`SharedPreferences` 検査:** `FlutterSharedPreferences` を含む全プリファレンスに店舗情報・`maxSeenUtc`・座標・利用時刻が存在しないこと（権限確認済みフラグのみ許可）。
  - **マニフェスト・バックアップ除外検査:** ビルド済みマージ後 `AndroidManifest.xml` に `android:allowBackup="false"`・`android:fullBackupContent="@xml/backup_rules"`・`android:dataExtractionRules="@xml/data_extraction_rules"` が設定され、両 XML の `<full-backup-content>`・`<cloud-backup>`・`<device-transfer>` それぞれで有効な全 5 ドメイン（`root`・`file`・`database`・`sharedpref`・`external`、`path="."`）が明示除外されていること。
  - **ログ検査:** 通常ログ・例外ログ・`acceptance` 計測ログ（`First1Timing`）に [[DB-001-catalog-schema]] の禁止項目一覧（座標・生 `accuracyM`・生 `elapsedRealtimeNanos`・店舗 ID・建物 ID・店名・料理名・階・選択値・URL・帰属文・キャッシュ／台帳 JSON 本文・例外生文・実壁時計時刻・移動履歴・識別子等）が 0 件であること。加えて `First1Debug` タグ／プレフィックスが **`production`（`productionDebug` / `productionRelease`）・`acceptance`（`acceptanceDebug` / `acceptanceRelease`）・`developmentProfile` で 0 行** であること、および `developmentDebug` の `First1Debug` 出力に [[DB-001-catalog-schema]] の禁止項目が **0 件** であることを確認する。

### 計測フレーバー・配布容量・フレーバー責務分離
- 試験専用 release AOT フレーバー（`acceptance`、`applicationIdSuffix = ".acceptance"`、表示名 `first1 (Acceptance)`）で OS 起動トレースと匿名フェーズ経過時間（`catalog_us`・`cache_read_us`・`permission_us`・`locate_ms`・`match_us`・`cache_write_us`・`cache_delete_us`・`frame_us`）・既知位置区分（`known-fix`）・キャッシュ結果区分（`cache_outcome=hit|miss`）だけを USB 経由で収集する。本番（`production`）は計測出力を除く。外部 240fps 録画が合否の正本とする。
- 配布署名 AAB と端末 spec で `bundletool get-size total` を実行し、ダウンロード容量と新規インストール容量を端末・版別に記録する（容量上限は設けない）。
- フレーバー責務の分離（詳細は [[DES-003-catalog]]）: `acceptance` は本番と同一の承認済み台帳 `assets/catalog.json` のみを同梱し、開発用ダミー台帳（`assets/development/catalog.json`）は一切同梱しない。3 フレーバーのキャッシュは異なる `applicationId` と JSON 内 `flavor` 照合により相互隔離される。開発動作確認専用フレーバー（`development`、`debug` / `profile` のみ・`release` 無効化・`First1Timing` なし・`First1Debug` は `developmentDebug` のみ・模擬位置前提）は本受入試験には使用せず、実機性能・容量受入試験の「模擬位置なし・実店舗正解表固定」の前提を維持する。

## 実装・検証チェックリスト
- [ ] 試験記録に条件、試行番号、ヒット時 500ms・選択後 500ms の各区間時間・正誤・最大値、初回ミス完走・旧店舗／旧版一品一瞬非表示（240fps 確認）・保存失敗回復・圏外挙動の結果、および配布容量を添付し、失敗を含めて判定する。
- [ ] 端末保存領域・`SharedPreferences`・マージ済み `AndroidManifest.xml`・`logcat` のプライバシー検査記録（1 件限定・禁止項目 0 件・各削除トリガー後 0 件・バックアップ／D2D 除外・ログ PII 0 件・`First1Debug` が `acceptance`/`production`/`developmentProfile` で 0 行・`developmentDebug` で禁止項目 0 件）を添付する。
- [ ] 受入試験に使用する `acceptance` リリース成果物に `assets/development/`・`private/catalog/`・`test/fixtures/` が含まれず、本番と同一の検証済み `assets/catalog.json` が同梱されていることを確認する。
