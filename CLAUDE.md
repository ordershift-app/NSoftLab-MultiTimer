# CLAUDE.md

このリポジトリの約束ごとは [AGENTS.md](AGENTS.md) にまとめてある。作業前に読むこと。

要点：

- Windows ではビルドできない。確認は GitHub Actions（macOS）の結果で行う
- `project.yml` が正。`.xcodeproj` は生成物
- データの変更は `TaskStore` 経由、決まった数は `PlanLimits` に集約（完全無料・有料版なし）
- 仕様は SPECIFICATION.md、進捗は PROGRESS.md、データの扱いは PRIVACY.md
