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
    /// やりかけ（時間なし）を知らせる間隔（分）
    var nudgeIntervalMinutes = 20
    /// はじめは早めに知らせる（5分後・さらに10分後、その後は上の間隔）
    var nudgeEscalation = false
    /// 夜間など、やりかけを知らせない時間帯
    var nudgeQuietHoursEnabled = false
    var nudgeQuietStartHour = 22
    var nudgeQuietEndHour = 7
    /// 勤務が終わる何分前に「申し送り前の確認」を知らせるか（0 で知らせない）
    var shiftEndReminderMinutes = 30
    /// iPhone のロック画面・ダイナミックアイランドに、やりかけを出し続ける
    var liveActivityEnabled = true
    /// 職種（追加画面の「よく使う項目」を切り替える）
    var occupation: Occupation = .nurse
    /// 文字盤でタスク名を隠す（「次のタスク」とだけ出す）
    var hideTaskNamesOnWatchFace = false

    /// 朝の予定まとめ通知
    var morningSummaryEnabled = false
    var morningSummaryHour = 7
    var morningSummaryMinute = 0
    /// 通知する曜日（1=日曜 … 7=土曜）
    var morningSummaryWeekdays: [Int] = [1, 2, 3, 4, 5, 6, 7]

    /// カレンダーへの書き出し（初期値は連携しない）
    var calendarExportMode: CalendarExportMode = .off
    /// 書き出し先のカレンダー（EventKit の calendarIdentifier）。nil は既定のカレンダー
    var calendarExportCalendarID: String?
    /// 取り込むカレンダー。空なら取り込まない
    var calendarImportCalendarIDs: [String] = []
    /// 自動で取り込み・書き出しをする（有料版）
    var calendarAutoSync = false
}

/// カレンダーへの書き出し条件
enum CalendarExportMode: String, Codable, CaseIterable, Identifiable, Sendable {
    /// カレンダーと連携しない
    case off
    /// 翌日以降の予定だけ（当日中の細かいタイマーでカレンダーが埋まらないように）
    case futureDaysOnly
    /// すべて
    case all

    var id: String { rawValue }

    var label: String {
        switch self {
        case .off: return "連携しない"
        case .futureDaysOnly: return "翌日以降の予定のみ"
        case .all: return "すべての予定"
        }
    }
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
        nudgeIntervalMinutes = try c.decodeIfPresent(Int.self, forKey: .nudgeIntervalMinutes) ?? d.nudgeIntervalMinutes
        nudgeEscalation = try c.decodeIfPresent(Bool.self, forKey: .nudgeEscalation) ?? d.nudgeEscalation
        nudgeQuietHoursEnabled = try c.decodeIfPresent(Bool.self, forKey: .nudgeQuietHoursEnabled) ?? d.nudgeQuietHoursEnabled
        nudgeQuietStartHour = try c.decodeIfPresent(Int.self, forKey: .nudgeQuietStartHour) ?? d.nudgeQuietStartHour
        nudgeQuietEndHour = try c.decodeIfPresent(Int.self, forKey: .nudgeQuietEndHour) ?? d.nudgeQuietEndHour
        shiftEndReminderMinutes = try c.decodeIfPresent(Int.self, forKey: .shiftEndReminderMinutes) ?? d.shiftEndReminderMinutes
        liveActivityEnabled = try c.decodeIfPresent(Bool.self, forKey: .liveActivityEnabled) ?? d.liveActivityEnabled
        occupation = (try? c.decodeIfPresent(Occupation.self, forKey: .occupation)) ?? d.occupation
        hideTaskNamesOnWatchFace = try c.decodeIfPresent(Bool.self, forKey: .hideTaskNamesOnWatchFace) ?? d.hideTaskNamesOnWatchFace
        morningSummaryEnabled = try c.decodeIfPresent(Bool.self, forKey: .morningSummaryEnabled) ?? d.morningSummaryEnabled
        morningSummaryHour = try c.decodeIfPresent(Int.self, forKey: .morningSummaryHour) ?? d.morningSummaryHour
        morningSummaryMinute = try c.decodeIfPresent(Int.self, forKey: .morningSummaryMinute) ?? d.morningSummaryMinute
        morningSummaryWeekdays = try c.decodeIfPresent([Int].self, forKey: .morningSummaryWeekdays) ?? d.morningSummaryWeekdays
        calendarExportMode = try c.decodeIfPresent(CalendarExportMode.self, forKey: .calendarExportMode) ?? d.calendarExportMode
        calendarExportCalendarID = try c.decodeIfPresent(String.self, forKey: .calendarExportCalendarID)
        calendarImportCalendarIDs = try c.decodeIfPresent([String].self, forKey: .calendarImportCalendarIDs) ?? d.calendarImportCalendarIDs
        calendarAutoSync = try c.decodeIfPresent(Bool.self, forKey: .calendarAutoSync) ?? d.calendarAutoSync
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
    /// 通知の一時停止。この日時まで通知しない（nil は停止していない）
    var pauseUntil: Date?
    /// 一時停止した端末（再開時のまとめ通知はこの端末だけが出す）
    var pauseOrigin: DeviceKind?
    var pauseUpdatedAt: Date = .distantPast
    /// 一括登録のテンプレート
    var templates: [TaskTemplate] = []
    var templatesUpdatedAt: Date = .distantPast
    /// いまの勤務（または直近の勤務）
    var shift: ShiftSession?
    var shiftUpdatedAt: Date = .distantPast
    /// 勤務中のメモ（気になったこと・特徴的だったこと）
    var notes: [ShiftNote] = []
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
        pauseUntil = try c.decodeIfPresent(Date.self, forKey: .pauseUntil)
        pauseOrigin = try c.decodeIfPresent(DeviceKind.self, forKey: .pauseOrigin)
        pauseUpdatedAt = try c.decodeIfPresent(Date.self, forKey: .pauseUpdatedAt) ?? d.pauseUpdatedAt
        templates = try c.decodeIfPresent([TaskTemplate].self, forKey: .templates) ?? d.templates
        templatesUpdatedAt = try c.decodeIfPresent(Date.self, forKey: .templatesUpdatedAt) ?? d.templatesUpdatedAt
        shift = try c.decodeIfPresent(ShiftSession.self, forKey: .shift)
        shiftUpdatedAt = try c.decodeIfPresent(Date.self, forKey: .shiftUpdatedAt) ?? d.shiftUpdatedAt
        notes = try c.decodeIfPresent([ShiftNote].self, forKey: .notes) ?? d.notes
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

        var notesByID: [UUID: ShiftNote] = [:]
        for note in notes { notesByID[note.id] = note }
        for note in other.notes {
            if let mine = notesByID[note.id], mine.updatedAt >= note.updatedAt { continue }
            notesByID[note.id] = note
        }
        notes = notesByID.values.sorted {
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
        if other.pauseUpdatedAt > pauseUpdatedAt {
            pauseUntil = other.pauseUntil
            pauseOrigin = other.pauseOrigin
            pauseUpdatedAt = other.pauseUpdatedAt
        }
        if other.shiftUpdatedAt > shiftUpdatedAt {
            shift = other.shift
            shiftUpdatedAt = other.shiftUpdatedAt
        }
        if other.templatesUpdatedAt > templatesUpdatedAt {
            templates = other.templates
            templatesUpdatedAt = other.templatesUpdatedAt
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
        notes.removeAll { $0.createdAt < limit }
    }

    /// 元に戻すで消したタスクの印を 1 日たったら消す（無料・有料に関係なく）
    mutating func pruneRemoved(now: Date) {
        let limit = now.addingTimeInterval(-24 * 60 * 60)
        tasks.removeAll { $0.status == .removed && $0.updatedAt < limit }
        notes.removeAll { $0.deleted && $0.updatedAt < limit }
    }

    /// 同期で送る分。履歴が増えても送信量が膨らまないよう、未完了と直近 1 日の更新だけにする。
    func syncPayload(now: Date) -> AppState {
        var copy = self
        let limit = now.addingTimeInterval(-24 * 60 * 60)
        copy.tasks = tasks.filter { $0.isActive || $0.updatedAt >= limit }
        copy.notes = notes.filter { $0.updatedAt >= limit }
        return copy
    }
}
