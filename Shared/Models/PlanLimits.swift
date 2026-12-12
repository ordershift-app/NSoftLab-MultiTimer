import Foundation

/// 無料版・有料版の違い（SPECIFICATION.md の料金表と対応）
struct PlanLimits: Equatable, Sendable {
    static let freeMaxActiveTasks = 3
    static let freeMaxFavorites = 5
    static let freeHistoryRetentionDays = 7

    let isPro: Bool

    /// 同時タイマー登録。nil は無制限
    var maxActiveTasks: Int? { isPro ? nil : Self.freeMaxActiveTasks }
    /// お気に入り登録。nil は無制限
    var maxFavorites: Int? { isPro ? nil : Self.freeMaxFavorites }
    /// 履歴保存（日）。nil は無制限
    var historyRetentionDays: Int? { isPro ? nil : Self.freeHistoryRetentionDays }
    /// 勤務別モード
    var allowsWorkModes: Bool { isPro }
    /// 一括・繰り返し登録
    var allowsBulkAndRepeat: Bool { isPro }
    /// iPhone の広告（Apple Watch は常に広告なし）
    var showsPhoneAds: Bool { !isPro }
}

enum TaskError: LocalizedError, Equatable {
    case activeTaskLimit(Int)
    case favoriteLimit(Int)
    case proOnly
    case pastDate
    case invalidDuration
    case nothingRecognized
    case invalidRepeat
    case noUpcomingOccurrence

    var errorDescription: String? {
        switch self {
        case .activeTaskLimit(let max):
            return "無料版で同時に動かせるタスクは\(max)件までです。完了してから登録してください。"
        case .favoriteLimit(let max):
            return "無料版で登録できるお気に入りは\(max)種類までです。"
        case .proOnly:
            return "この機能は有料版で使えます。"
        case .pastDate:
            return "過ぎた時刻は登録できません。"
        case .invalidDuration:
            return "時間を指定してください。"
        case .invalidRepeat:
            return "繰り返しの設定を確認してください（毎週なら曜日を 1 つ以上選んでください）。"
        case .noUpcomingOccurrence:
            return "この設定では、これから先の予定がありません。日付や終了日を確認してください。"
        case .nothingRecognized:
            return "時間が聞き取れませんでした。「点滴確認、30分後」のように話してください。"
        }
    }
}
