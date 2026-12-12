import Foundation

/// 画面写真を撮るための起動オプション（開発版だけで有効）。
///
/// `-screenshot tasks` のように起動すると、見本のタスクを入れた状態で指定の画面を開く。
/// このとき保存・通知・iPhone⇔Watch 同期は行わないので、本物のデータには触れない。
/// GitHub Actions の「画面写真」ワークフローが使う。
enum ScreenshotMode {
    /// 開く画面の名前（tasks / add / detail / favorites / history / settings、Watch は home / detail / voice / favorites）
    static var screen: String? {
        #if DEBUG
        return UserDefaults.standard.string(forKey: "screenshot")
        #else
        return nil
        #endif
    }

    static var isActive: Bool { screen != nil }

    /// 保存しない入れ物。見本データを返すだけ。
    struct Storage: StateStorage {
        var state: AppState

        func load() -> AppState? { state }
        func save(_ state: AppState) {}
    }

    /// 画面イメージと同じ見本：時間切れの「巡回」、残り 4:21 の「訪室」、残り 12:35 の「点滴確認」
    static func demoState(now: Date = Date()) -> AppState {
        var state = AppState()

        func task(_ title: String, dueIn seconds: TimeInterval, createdAgo: TimeInterval) -> TaskItem {
            TaskItem(
                title: title,
                dueDate: now.addingTimeInterval(seconds),
                createdAt: now.addingTimeInterval(-createdAgo)
            )
        }

        func done(_ title: String, hoursAgo: Double, snoozes: Int = 0) -> TaskItem {
            let completed = now.addingTimeInterval(-hoursAgo * 3600)
            var item = TaskItem(
                title: title,
                dueDate: completed.addingTimeInterval(-60),
                createdAt: completed.addingTimeInterval(-30 * 60)
            )
            item.status = .completed
            item.completedAt = completed
            item.updatedAt = completed
            item.snoozeCount = snoozes
            return item
        }

        state.tasks = [
            task("巡回", dueIn: -3 * 60, createdAgo: 60 * 60),
            task("訪室", dueIn: 4 * 60 + 21, createdAgo: 39),
            task("点滴確認", dueIn: 12 * 60 + 35, createdAgo: 17 * 60 + 25),
            done("点滴確認", hoursAgo: 1.2),
            done("体位変換", hoursAgo: 2.5, snoozes: 1),
            done("訪室", hoursAgo: 3),
            done("カップ麺", hoursAgo: 26),
            done("授乳確認", hoursAgo: 30, snoozes: 2),
        ]
        // 見た目の切り替え：-screenshotTheme pink / -screenshotAppearance dark
        let defaults = UserDefaults.standard
        if let raw = defaults.string(forKey: "screenshotTheme"), let theme = ThemeColor(rawValue: raw) {
            state.settings.themeColor = theme
        }
        if let raw = defaults.string(forKey: "screenshotAppearance"), let mode = AppearanceMode(rawValue: raw) {
            state.settings.appearance = mode
        }
        return state
    }
}
