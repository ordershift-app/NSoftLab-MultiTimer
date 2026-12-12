# マルチタイマー（仮）

**忘れない。やり残さない。**
時間を知らせるだけでなく、完了まで管理する Apple Watch / iPhone アプリ。
現役看護師の経験から生まれた、仕事にも暮らしにも使えるマルチタスク管理アプリです。

NSoftLab

## できること

- 複数のタイマーを同時に動かす（無料版 3 件 / 有料版 無制限）
- 「点滴確認、30分後」と話すだけで登録。1 回で何件でも
- 時間になったら知らせ、完了するまで自動で知らせ直す
- 通知から［完了］［あとで通知］
- お気に入りをワンタップで開始、文字盤からすぐ起動

詳しくは [SPECIFICATION.md](SPECIFICATION.md)。進み具合は [PROGRESS.md](PROGRESS.md)。

## 開発のしかた

Windows ではソースの編集だけを行い、**ビルドとテストは GitHub Actions（macOS）** で行います。

1. ソースを編集する（`Shared/`、`iPhoneApp/`、`WatchApp/`、`WatchWidget/`、`Tests/`）
2. GitHub に送る（push）
3. GitHub の「Actions」タブで「Build」の結果を見る。失敗したら「build-logs」をダウンロードしてエラーを確認する

ファイルを追加・削除したら `project.yml` の変更は不要です（フォルダ単位で読み込みます）。

### Mac で動かすとき

```sh
brew install xcodegen
xcodegen generate
open MultiTimer.xcodeproj
```

Signing & Capabilities で Team を選び、iPhone を選んで実行すると、ペアリング中の Apple Watch にも入ります。

## フォルダ

```
Shared/        iPhone と Watch で共通（データ、音声の読み取り、通知、同期）
iPhoneApp/     iPhone の画面
WatchApp/      Apple Watch の画面
WatchWidget/   文字盤（コンプリケーション）
Tests/         単体テスト
project.yml    Xcode プロジェクトの設計図（XcodeGen）
```
