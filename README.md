# First1

## Android エミュレータで開発版を起動する

エミュレータを起動し、プロジェクトのルートで次のコマンドを実行します。

```sh
flutter run --flavor development
```

開発版の表示名は `first1 (Dev)` です。開発専用のダミー台帳 `assets/development/catalog.json` を同梱し、debug と profile でのみ実行できます。

IDE ではプロジェクトのルートを開き、対象のエミュレータを選択します。

- **VS Code** では「実行とデバッグ」の先頭にある `First1 (Development)` を選び、F5 を押します。
- **Android Studio / IntelliJ** では Flutter プラグインを有効にし、実行構成から `First1 (Development)` を選んで Run を押します。

> **「台帳を読み込めません」と表示されたら**、フレーバーを確認してください。
> `flutter run` のように指定を省略すると、`pubspec.yaml` の `default-flavor: production` が適用されます。
> 本番用の `production` と受入試験用の `acceptance` はどちらも `assets/catalog.json` を読み込みます。現在は空の台帳（`stores: []`）のため、このメッセージが表示されます。

## 模擬位置で店舗表示とキャッシュを確認する

初回起動時に正確な位置情報の利用を許可します。ダミー台帳の店舗は緯度 `35.0`、経度 `139.0`、半径 30 m（`radiusM: 30`）の単独店舗 1 件です。

別のターミナルから次のコマンドで基準座標を送信します。引数は **経度 → 緯度** の順です。エミュレータの Extended Controls → Location からも送信できます。

```sh
adb emu geo fix 139.0 35.0
```

1. **初回表示** — 測位に間に合わなかった場合は、座標を再送してすぐに再試行します。キャッシュの保存後に「開発用ダミー・一番食堂」と「開発用ダミー・看板定食」が自動で表示されます。
2. **キャッシュヒット** — 同じ座標を再送してすぐにアプリを再起動します。保存済みのキャッシュを使って同じ店舗と料理が表示されます。
3. **範囲外** — `adb emu geo fix 139.0 35.001` で約 111 m 北へ移動し、詳細画面の「現在地で再確認」を押します。キャッシュが削除され、候補 0 件の「該当する店舗がありません」が表示されます。

実機では Android の開発者向けオプション「仮の現在地情報アプリを選択」で模擬位置アプリを指定し、同じ座標を送信します。`GPS_PROVIDER` または `NETWORK_PROVIDER` から水平精度が 0 m 超 20 m 以下、鮮度が 0〜5 秒の位置情報を送信してください。精度 0 や `fused` のみの出力は対象外です。

## 開発用ダミー台帳の管理

台帳の形式と有効期限を検証します。

```sh
dart run tool/validate_catalog.dart verify-dev
```

期限切れや残り 30 日未満の警告が出た場合は、次のコマンドで開発用台帳の有効期限を当日 UTC 0 時から 365 日後に更新し、再検証します。

```sh
dart run tool/validate_catalog.dart refresh-dev
```

## テストと静的解析

```sh
flutter test
flutter analyze
```
