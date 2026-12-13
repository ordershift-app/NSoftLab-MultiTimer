# AI エージェント向けガイド

このリポジトリで作業する AI（Claude Code、Codex など）向けの約束ごと。

## 前提

- 開発者は Windows で作業している。**ローカルで Swift のビルド・実行はできない**。
- ビルドとテストは GitHub Actions（`.github/workflows/build.yml`、macOS）で行う。変更後は push して CI の結果で確かめる。
- 画面写真は `.github/workflows/screenshots.yml`（手動実行）。アプリを `-screenshot <画面名>` で起動すると見本データで指定画面が開く（`Shared/Services/ScreenshotMode.swift`、開発版のみ）。
- `.xcodeproj` は XcodeGen が `project.yml` から作る。リポジトリには入れない。直接編集しない。

## 書き方

- SwiftUI、iOS 17 / watchOS 10、Swift 5 モード。外部ライブラリは使わない。
- iPhone と Watch で共通の処理は `Shared/` に置く。画面ごとの処理は各アプリのフォルダに置く。
- 文字盤（`WatchWidget`）は `Shared/Models`、`Shared/Storage`、`Shared/Logic/DurationFormatter.swift` だけを読み込む。ウィジェットで使うものを増やしたら `project.yml` に足す。
- データの変更は必ず `TaskStore` を通す（保存・通知・同期・文字盤の更新をまとめて行うため）。
- 完全無料（有料版なし）。取り消しの秒数など決まった数は `PlanLimits` に集める。画面に直接数字を書かない。
- 画面の文言は日本語。医療・介護の現場の人がすぐ読める短い言葉にする。
- 時刻を扱う処理は `now` を外から渡せるようにし、テストで時刻を固定する。

## テスト

- ロジックを変えたら `Tests/` にテストを足す。
- 音声の言い方を増やしたら `VoiceParserTests` と SPECIFICATION.md の表を両方更新する。

## 文書

- 仕様の変更：SPECIFICATION.md
- 進み具合：PROGRESS.md（日付つきで追記）
- 保存データや外部送信が変わる変更：PRIVACY.md を必ず更新
