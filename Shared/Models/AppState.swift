import Foundation

struct AppSettings: Codable, Equatable, Sendable {
    /// 自動再通知の間隔（分）
    var renotifyIntervalMinutes: Int = 5
    /// 自動再通知の回数（最初の通知を除く）
    var renotifyCount: Int = 3
    /// 「あとで通知」で延ばす時間（分）
    var snoozeMinutes: Int = 5
    /// 勤務別モード（有料版）。nil は指定なし
    var currentMode: WorkMode?
    /// テーマカラー（ボタンや残り時間の色）
    var themeColor: ThemeColor = .mono
    /// 画面の明るさ（iPhone のみ。Apple Watch は常に黒）
    var appearance: AppearanceMode = .light
}

/// ユーザーが選べるテーマカラー。標準は白黒だけのシンプルな見た目。
enum ThemeColor: String, Codable, CaseIterable, Identifiable, Sendable {
    case mono, blue, green, pink, orange

    var id: String { rawValue }

    var label: String {
        switch self {
        case .mono: return "モノクロ"
        case .blue: return "ブルー"
        case .green: return "グリーン"
        case .pink: return "ピンク"
        case .orange: return "オレンジ"
        }
    }
}

/// iPhone の画面の明るさ
enum AppearanceMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case light, dark, system

    var id: String { rawValue }

    var label: String {
        switch self {
        case .light: return "白"
        case .dark: return "黒"
        case .system: return "端末に合わせる"
        }
    }
}

extension AppSettings {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AppSettings()
        renotifyIntervalMinutes = try c.decodeIfPresent(Int.self, forKey: .renotifyIntervalMinutes) ?? d.renotifyIntervalMinutes
        renotifyCount = try c.decodeIfPresent(Int.self, forKey: .renotifyCount) ?? d.renotifyCount
        snoozeMinutes = try c.decodeIfPresent(Int.self, forKey: .snoozeMinutes) ?? d.snoozeMinutes
        currentMode = try c.decodeIfPresent(WorkMode.self, forKey: .currentMode)
        themeColor = try c.decodeIfPresent(ThemeColor.self, forKey: .themeColor) ?? d.themeColor
        appearance = try c.decodeIfPresent(AppearanceMode.self, forKey: .appearance) ?? d.appearance
    }
}

/// アプリ全体の保存データ。iPhone と Watch でこの形のまま同期する。
struct AppState: Codable, Equatable, Sendable {
    var tasks: [TaskItem] = []
    var favorites: [Favorite] = Favorite.defaults
    var favoritesUpdatedAt: Date = .distantPast
    var settings = AppSettings()
    var settingsUpdatedAt: Date = .distantPast
    var isPro: Bool = false
    var isProUpdatedAt: Date = .distantPast
    /// 繰り返し予定（有料版）
    var schedules: [Schedule] = []
}

extension AppState {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AppState()
        tasks = try c.decodeIfPresent([TaskItem].self, forKey: .tasks) ?? d.tasks
        favorites = try c.decodeIfPresent([Favorite].self, forKey: .favorites) ?? d.favorites
        favoritesUpdatedAt = try c.decodeIfPresent(Date.self, forKey: .favoritesUpdatedAt) ?? d.favoritesUpdatedAt
        settings = try c.decodeIfPresent(AppSettings.self, forKey: .settings) ?? d.settings
        settingsUpdatedAt = try c.decodeIfPresent(Date.self, forKey: .settingsUpdatedAt) ?? d.settingsUpdatedAt
        isPro = try c.decodeIfPresent(Bool.self, forKey: .isPro) ?? d.isPro
        isProUpdatedAt = try c.decodeIfPresent(Date.self, forKey: .isProUpdatedAt) ?? d.isProUpdatedAt
        schedules = try c.decodeIfPresent([Schedule].self, forKey: .schedules) ?? d.schedules
    }

    /// もう一方の端末から届いたデータを取り込む。
    /// タスクは 1 件ずつ、お気に入り・設定・プランはまとめて「更新が新しいほう」を採用する。
    mutating func merge(_ other: AppState) {
        var byID: [UUID: TaskItem] = [:]
        for task in tasks { byID[task.id] = task }
        for task in other.tasks {
            if let mine = byID[task.id], mine.updatedAt >= task.updatedAt { continue }
            byID[task.id] = task
        }
        tasks = byID.values.sorted {
            if $0.createdAt != $1.createdAt { return $0.createdAt < $1.createdAt }
            return $0.id.uuidString < $1.id.uuidString
        }

        var schedulesByID: [UUID: Schedule] = [:]
        for schedule in schedules { schedulesByID[schedule.id] = schedule }
        for schedule in other.schedules {
            if let mine = schedulesByID[schedule.id], mine.updatedAt >= schedule.updatedAt { continue }
            schedulesByID[schedule.id] = schedule
        }
        schedules = schedulesByID.values.sorted {
            if $0.createdAt != $1.createdAt { return $0.createdAt < $1.createdAt }
            return $0.id.uuidString < $1.id.uuidString
        }

        if other.favoritesUpdatedAt > favoritesUpdatedAt {
            favorites = other.favorites
            favoritesUpdatedAt = other.favoritesUpdatedAt
        }
        if other.settingsUpdatedAt > settingsUpdatedAt {
            settings = other.settings
            settingsUpdatedAt = other.settingsUpdatedAt
        }
        if other.isProUpdatedAt > isProUpdatedAt {
            isPro = other.isPro
            isProUpdatedAt = other.isProUpdatedAt
        }
    }

    /// 保存期間を過ぎた履歴（完了・取り消し済み）を消す。retentionDays が nil なら無制限。
    mutating func prune(now: Date, retentionDays: Int?) {
        guard let days = retentionDays else { return }
        let limit = now.addingTimeInterval(-Double(days) * 24 * 60 * 60)
        tasks.removeAll { !$0.isActive && ($0.completedAt ?? $0.updatedAt) < limit }
    }

    /// 同期で送る分。履歴が増えても送信量が膨らまないよう、未完了と直近 1 日の更新だけにする。
    func syncPayload(now: Date) -> AppState {
        var copy = self
        let limit = now.addingTimeInterval(-24 * 60 * 60)
        copy.tasks = tasks.filter { $0.isActive || $0.updatedAt >= limit }
        return copy
    }
}
