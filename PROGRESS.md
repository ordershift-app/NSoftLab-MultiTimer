# 開発進捗

| 工程 | 状態 | メモ |
|---|---|---|
| 基本コンセプト | 完了 | 忘れない。やり残さない。 |
| 機能・料金仕様 | 確定 | [SPECIFICATION.md](SPECIFICATION.md) |
| プライバシー設計 | 確定 | [PRIVACY.md](PRIVACY.md) |
| 画面・操作設計 | 基本設計完了 | |
| プログラム作成 | **作り直し完了（2026-12-12）** | 仕様表の全機能を実装。下記参照 |
| 追加機能の実装 | **実装済み・自動テスト通過** | 実機での操作確認はまだ |
| GitHub でのビルド環境 | **稼働中・ビルド成功** | `ordershift-app/NSoftLab-MultiTimer`（非公開）、Xcode 16.4 |
| Apple Watch 実機テスト | 未実施 | Mac と Apple Developer アカウントが必要 |
| 広告・アプリ内課金 | 未実装 | 広告枠と開発用スイッチのみ |
| App Store 公開 | 未実施 | |

## 2026-12-12 の作業

初期コードが手元になかったため、仕様表と画面イメージをもとに一から作成した。

- 共通部分：タスク管理（`TaskStore`）、無料版・有料版の上限、音声の読み取り、通知と自動再通知、iPhone⇔Watch 同期、保存
- Watch：ホーム、未完了通知画面、音声一括登録、お気に入り、文字盤
- iPhone：タスク一覧、登録（時間・時刻・音声／繰り返し）、お気に入り（勤務モード・まとめて開始）、履歴、設定、広告枠
- テスト：音声の読み取り 15 件、タスク管理 20 件ほど
- GitHub Actions：XcodeGen でプロジェクト生成 → iPhone（Watch 同梱）をビルドしてテスト → Watch 単体をビルド

Windows では Swift のビルドができないため、GitHub Actions（macOS・Xcode 16.4）で確認した。
最初の実行で iPhone アプリ（Watch 同梱）のビルド、テスト 38 件、Watch 単体のビルドがすべて通った。

## 次にやること

1. Mac で実機（iPhone＋Apple Watch）に入れて操作性を確かめる（[TEST_PLAN.md](TEST_PLAN.md)）
2. 正式名称・アイコン
3. StoreKit 2 でアプリ内課金、広告 SDK
