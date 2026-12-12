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

        // 時間を決めない「やりかけ」
        var openTask = task("記録", dueIn: -8 * 60, createdAgo: 8 * 60)
        openTask.openEnded = true
        openTask.note = "経過表まで"
        // 4 時間前に始めた勤務（あと 4 時間で終わる）
        state.shift = ShiftSession(start: now.addingTimeInterval(-4 * 3600), end: now.addingTimeInterval(4 * 3600))
        state.notes = [
            ShiftNote(text: "15時に38.2℃、医師に報告済み", createdAt: now.addingTimeInterval(-3 * 3600)),
            ShiftNote(text: "夕食は半量。家族の面会は19時予定", createdAt: now.addingTimeInterval(-50 * 60)),
        ]

        state.tasks = [
            openTask,
            task("巡回", dueIn: -3 * 60, createdAgo: 60 * 60),
            task("訪室", dueIn: 4 * 60 + 21, createdAgo: 39),
            task("点滴確認", dueIn: 12 * 60 + 35, createdAgo: 17 * 60 + 25),
            done("点滴確認", hoursAgo: 1.2),
            done("体位変換", hoursAgo: 2.5, snoozes: 1),
            done("訪室", hoursAgo: 3),
            done("カップ麺", hoursAgo: 26),
            done("授乳確認", hoursAgo: 30, snoozes: 2),
        ]
        // 繰り返し予定の見本：毎週金曜の物品請求、毎月第2金曜の勉強会
        let calendar = Calendar.current
        func at(_ daysFromNow: Int, _ hour: Int, _ minute: Int) -> Date {
            let day = calendar.date(byAdding: .day, value: daysFromNow, to: now) ?? now
            return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day) ?? day
        }
        var supply = Schedule(title: "物品請求", start: at(0, 10, 0), rule: .weekly(weekdays: [6]), createdAt: now)
        supply.generatedUntil = now
        var study = Schedule(title: "勉強会", start: at(0, 17, 30), rule: .monthlyWeekday(ordinal: 2, weekday: 6), createdAt: now)
        study.generatedUntil = now
        state.schedules = [supply, study]
        if screen == "calendar" || screen == "scheduleAdd" {
            state.isPro = true
        }
        state.favorites = [
            Favorite(title: "点滴確認", duration: 30 * 60),
            Favorite(title: "訪室", duration: 5 * 60),
            Favorite(title: "体位変換", duration: 2 * 60 * 60),
            Favorite(title: "血糖測定", duration: 60 * 60),
        ]
        state.templates = [
            TaskTemplate(name: "日勤開始", items: [
                TemplateItem(title: "業務確認", timing: .after(0)),
                TemplateItem(title: "巡回", timing: .after(30 * 60)),
                TemplateItem(title: "物品確認", timing: .after(60 * 60)),
                TemplateItem(title: "記録確認", timing: .after(120 * 60)),
                TemplateItem(title: "申し送り準備", timing: .at(hour: 16, minute: 0)),
            ]),
            TaskTemplate(name: "外出準備", items: [
                TemplateItem(title: "洗濯物の取り込み", timing: .after(0)),
                TemplateItem(title: "持ち物確認", timing: .after(10 * 60)),
                TemplateItem(title: "戸締まり確認", timing: .after(15 * 60)),
            ]),
        ]
        if screen == "paused" {
            // 一時停止中の表示
            state.pauseUntil = now.addingTimeInterval(25 * 60)
            state.pauseOrigin = .current
        }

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
