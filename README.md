# FlexiSpot Mac Controller

FlexiSpot を USB-Serial 経由で macOS のメニューバー、Dock、CLI から操作する非公式ツールです。

Web Serial API は使わないため、Chrome / Edge を開きっぱなしにせずに `Sit`、`Stand`、`Preset 1`、`Preset 2` を実行できます。メニューバー版はシリアルポートを開いたまま保持し、受信できた高さを1分ごとにCSVへ保存します。

## できること

- メニューバーから昇降デスクを操作
- よく使う操作をメニューバーに個別に表示
- Dock に置いた専用アプリから `Sit` / `Stand` / `Preset 1` / `Preset 2` を実行
- CLI からコマンドを実行
- 同じLANにあるiPadのブラウザから操作（オプション、Mac側にPython 3.9以降が必要）
- 使用するシリアルポートを保存
- 受信できた高さをCSVに定期記録
- `Sit` / `Stand` のDockアプリを30秒以内に再クリックして割り込み停止

## 動作環境

- macOS 12 以降
- Swift toolchain
- AppKit
- `iconutil`
- FlexiSpot を USB-Serial 接続できる環境

確認済みのコマンドフレームは環境依存の可能性があります。公式仕様ではありません。

## リポジトリ構成

```text
Sources/
  flexispot-command.swift   # CLI と Dock アプリの実体
  flexispot-menubar.swift   # メニューバー常駐アプリ
  generate-icons.swift      # Sit / Stand アイコン生成
Scripts/
  build-dock-apps.sh        # Dock 用 .app と CLI を生成
  build-menubar-app.sh      # メニューバー用 .app と CLI を生成
  ipad-control.py           # iPad操作用のHTTPサーバー
  ipad/                     # 操作画面のHTML、CSS、JavaScript
  desk-icon.png             # 操作画面とホーム画面のアイコン
Package.swift               # CI とローカル検証用の SwiftPM 定義
dist/                       # 生成物。git 管理外
```

`Sources/` は SwiftPM でも使われる Swift プロジェクトの標準的な配置です。`dist/` はアプリバンドル、バイナリ、生成アイコンの出力先なのでコミットしません。

## インストール

ソースからビルドして使います。

```bash
git clone https://github.com/YOUR_NAME/flexispot-mac-controller.git
cd flexispot-mac-controller
./Scripts/build-menubar-app.sh
```

初回は接続先のシリアルポートを保存します。

```bash
./dist/bin/flexispot-command --list-ports
./dist/bin/flexispot-command --save-port /dev/cu.usbserial-XXXX
```

保存先:

```text
~/.flexispot-web-controller/port
```

既存の関連ツールとの互換性を優先して、現在はこの設定ディレクトリ名を使っています。

## ビルド

通常利用する成果物を作る場合:

```bash
./Scripts/build-dock-apps.sh
./Scripts/build-menubar-app.sh
```

SwiftPM としてビルド確認する場合:

```bash
swift build
```

生成先:

```text
dist/bin/flexispot-command
dist/apps/FlexiSpot Menu.app
dist/apps/FlexiSpot Preset 1.app
dist/apps/FlexiSpot Preset 2.app
dist/apps/FlexiSpot Sit.app
dist/apps/FlexiSpot Stand.app
```

## 使い方

### メニューバー常駐アプリ

```bash
./Scripts/build-menubar-app.sh
open "dist/apps/FlexiSpot Menu.app"
```

メニューバーのデスク型アイコンから操作できます。未接続時はアイコンが薄くなります。アイコンにポインタを合わせると接続状態や直前の操作結果を確認できます。

`Menu Bar Shortcuts` で、次の4つの操作を個別にメニューバーに追加できます。チェックを外すと非表示になります。設定は次回の起動時にも引き継がれます。

- `Sit`
- `Stand`
- `Preset 1`
- `Preset 2`

その他のメニュー項目

- `Stop / Nudge Up`
- `Stop / Nudge Down`
- `Wake`
- `Reconnect`
- `Open Log`
- `Open Height Log`
- `Quit FlexiSpot`

起動中は受信データから現在高さを読み取り、1分に1回、最後に受信できた高さをCSVへ追記します。

```text
~/.flexispot-web-controller/height-log.csv
```

CSV 形式:

```csv
logged_at,sampled_at,height_cm
2026-06-08T08:10:00Z,2026-06-08T08:09:58Z,72.4
```

アプリログ:

```bash
tail -n 40 ~/.flexispot-web-controller/menubar.log
```

### iPadから操作する

Macで上記のビルドとポート保存を済ませ、次のコマンドを実行します。Pythonの標準ライブラリのみを使います。

```bash
# Mac上だけで試す場合
python3 Scripts/ipad-control.py

# iPadから使う場合（IPアドレスはMacのLAN側のIPv4アドレスに置き換える）
python3 Scripts/ipad-control.py --bind 192.168.1.20
```

どちらか一方を起動します。Macだけで試すときは `http://127.0.0.1:8765/` を開きます。iPadから使うときは、ターミナルに表示されたURLを末尾の `#` 以降も含めて同じLAN上のiPadのSafariで開きます。終了はMacで Control+C を押します。

- 「座る」「立つ」「プリセット 1」「プリセット 2」はタップで送信します。同じ位置を30秒以内に再度選ぶと、CLIは割り込み信号を送ります。DockとCLIとiPadで直前の操作を共有します。
- 「上げる」「下げる」はタップで微調整、長押しで連続送信します。指を離すかボタンの外へ移動すると、次の送信を止めます。送信済みの操作は取り消せません。
- 画面に表示されるのはコマンドの送信結果です。デスクの移動完了や停止は目視で確認してください。

LAN用のアクセスキーは通常、起動ごとに変わります。固定する場合は、英数字と `-`、`_` で構成した32文字以上のランダムなキーをリポジトリ外のファイルに保存し、`--key-file ファイル名` を指定してください。この場合はURLが表示されないので、`http://MacのIPv4アドレス:8765/#アクセスキー` を開きます。

通信は平文HTTPです。アクセスキーが含まれるURLは共有せず、信頼できるLAN内でのみ使用してください。インターネットには公開しないでください。

### Dock アプリ

```bash
./Scripts/build-dock-apps.sh
```

Finder から次のアプリを Dock にドラッグして使います。

```text
dist/apps/FlexiSpot Preset 1.app
dist/apps/FlexiSpot Preset 2.app
dist/apps/FlexiSpot Sit.app
dist/apps/FlexiSpot Stand.app
```

`FlexiSpot Sit.app` または `FlexiSpot Stand.app` をクリックしてから30秒以内に同じアプリをもう一度クリックすると、緊急停止用の割り込みコマンドを送ります。

- `Sit` の停止: `UP` を1回送信
- `Stand` の停止: `DOWN` を1回送信

Dock版ログ:

```bash
tail -n 40 ~/.flexispot-web-controller/launcher.log
```

### CLI

```bash
./dist/bin/flexispot-command --list-ports
./dist/bin/flexispot-command --save-port /dev/cu.usbserial-XXXX
./dist/bin/flexispot-command sit
./dist/bin/flexispot-command stand
./dist/bin/flexispot-command preset1
./dist/bin/flexispot-command preset2
./dist/bin/flexispot-command wake
./dist/bin/flexispot-command up
./dist/bin/flexispot-command down
```

`up` と `down` では、通常のWake送信を省略する `--no-wake` または、Wakeなしで20ミリ秒間隔で6回送る `--hold-pulse` を指定できます。割り込み信号を送信した場合、CLIは標準出力に `interrupt` と表示します。

一時的に別のポートを指定する場合:

```bash
./dist/bin/flexispot-command --port /dev/cu.usbserial-XXXX stand
```

## 開発

ローカル確認:

```bash
bash -n Scripts/*.sh
python3 -B -m unittest discover -s Tests
swift build
./Scripts/build-dock-apps.sh
./Scripts/build-menubar-app.sh
```

個別に `swiftc` で確認する場合:

```bash
swiftc Sources/flexispot-command.swift -o /tmp/flexispot-command-check
swiftc Sources/flexispot-menubar.swift -o /tmp/flexispot-menubar-check
swiftc Sources/generate-icons.swift -o /tmp/generate-icons-check
```

SwiftFormat / SwiftLint はまだ導入していません。個人開発で無理なく保守する段階では、まず `swift build` とスクリプトの構文チェックをCIで安定させる構成にしています。

## GitHub Actions

- `.github/workflows/ci.yml`
  - `push` / `pull_request` で実行
  - shell script の構文チェック
  - `swift build`
  - `Scripts/` 経由の成果物ビルド
- `.github/workflows/release.yml`
  - `v*` タグのpushで実行
  - `dist/` 相当の成果物をビルド
  - GitHub Release に `.app.zip` と CLI tarball をアップロード

## 注意

- 非公式ツールです。FlexiSpot 公式の仕様やサポートではありません。
- USB-Serial 配線や変換ケーブルの利用は自己責任です。
- 確認済みコマンドフレームは環境依存の可能性があります。
- 明示的な `STOP` フレームは未確認です。Dock・CLI・iPadでの割り込みには、SitではUp、StandではDown、プリセットではWakeを使用します。停止を保証するものではありません。
- メニューバー版、Dock版、ブラウザ版で同じシリアルポートを同時に使うことはできない場合があります。
- 生成物、署名キー、証明書、トークン、個人のローカル設定はコミットしないでください。

## ライセンス

MIT License
