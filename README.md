# TaskSave（タスクセーブ）

**あなたに代わって、覚えておく。**
いましていることを自分の記憶の代わりに預けておく、物忘れ防止の Apple Watch / iPhone アプリ。
現役看護師の経験から生まれ、看護・介護・保育から一般の仕事・暮らしまで使えます。

- 料金：完全無料（有料版・よその会社の広告なし。iPhone の一部の画面に N Soft Lab の案内だけ）
- App Store 掲載名（予定）：TaskSave - タスク管理・リマインダー
- サブタイトル（予定）：いましていることを忘れない
- 製品サイト（予定）：https://tasksave.nsoftlab.jp

Developed by N Soft Lab

> 開発用の名前・識別子（リポジトリ名、Xcode のプロジェクト名 `MultiTimer`、Bundle ID `com.nsoftlab.multitimer`、App Group、保存場所）は、既存のデータと設定を守るため変えていない。画面に出る名前は `Shared/Models/Brand.swift` にまとめている。

## できること

- 複数のタイマーを同時に動かす（上限なし）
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
