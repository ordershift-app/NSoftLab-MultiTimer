import Foundation

/// 無料版・有料版の違い（SPECIFICATION.md の料金表と対応）
struct PlanLimits: Equatable, Sendable {
    static let freeMaxActiveTasks = 3
    static let freeMaxFavorites = 5
    static let freeMaxTemplates = 3
    static let freeHistoryRetentionDays = 7
    /// 無料版で端末に残しておく日数。有料版をやめても履歴を消さず、再開すればまた見られるように長めに残す
    static let freeStorageRetentionDays = 90

    let isPro: Bool

    /// 同時タイマー登録。nil は無制限
    var maxActiveTasks: Int? { isPro ? nil : Self.freeMaxActiveTasks }
    /// お気に入り登録。nil は無制限
    var maxFavorites: Int? { isPro ? nil : Self.freeMaxFavorites }
    /// 履歴保存（日）。nil は無制限
    var historyRetentionDays: Int? { isPro ? nil : Self.freeHistoryRetentionDays }
    /// 端末に残しておく期間（日）。nil は無制限。表示は historyRetentionDays まで
    var storageRetentionDays: Int? { isPro ? nil : Self.freeStorageRetentionDays }
    /// 勤務別モード
    var allowsWorkModes: Bool { isPro }
    /// 一括・繰り返し登録
    var allowsBulkAndRepeat: Bool { isPro }
    /// iPhone の広告（Apple Watch・通知・ロック画面には出さない。出す画面は AdPlacement で決める）
    var showsPhoneAds: Bool { !isPro }
    /// テンプレートの一括登録。無料版でも使える（同時登録の件数上限の中で）
    var allowsTemplates: Bool { true }
    /// 作れるテンプレートの数。nil は無制限
    var maxTemplates: Int? { isPro ? nil : Self.freeMaxTemplates }
    /// カレンダーの手動の取り込み・書き出し
    var allowsManualCalendarSync: Bool { true }
    /// カレンダーの自動の取り込み・書き出し（双方向の自動同期）
    var allowsCalendarAutoSync: Bool { isPro }
    /// 振り返り（よく遅れるタスク・中断の多い時間帯）
    var allowsInsights: Bool { isPro }

    // 無料版・有料版に関係ない決まり

    /// 直前の操作を取り消せる時間（秒）。暫定 10 秒
    static let undoWindow: TimeInterval = 10
    /// 通知の一時停止の最長（分）。無期限の停止はしない
    static let maxPauseMinutes = 12 * 60
}

enum TaskError: LocalizedError, Equatable {
    case activeTaskLimit(Int)
    case favoriteLimit(Int)
    case templateLimit(Int)
    case proOnly
    case pastDate
    case invalidDuration
    case nothingRecognized
    case invalidRepeat
    case noUpcomingOccurrence
    /// テンプレートを登録すると上限を超える（needed 件のうち available 件しか空きがない）
    case templateOverLimit(needed: Int, available: Int, max: Int)
    /// 同じテンプレートを少し前に登録したばかり
    case templateRecentlyStarted
    case emptyTemplate

    /// 無料版の上限・有料版の機能による失敗か（有料版の案内を出す）
    var isPlanLimit: Bool {
        switch self {
        case .activeTaskLimit, .favoriteLimit, .templateLimit, .proOnly, .templateOverLimit: return true
        default: return false
        }
    }

    var errorDescription: String? {
        switch self {
        case .activeTaskLimit(let max):
            return "無料版で同時に動かせるタスクは\(max)件までです。完了してから登録してください。"
        case .favoriteLimit(let max):
            return "無料版で登録できるお気に入りは\(max)種類までです。"
        case .templateLimit(let max):
            return "無料版で作れるテンプレートは\(max)種類までです。"
        case .proOnly:
            return "この機能は有料版で使えます。"
        case .pastDate:
            return "過ぎた時刻は登録できません。"
        case .invalidDuration:
            return "時間を指定してください。"
        case .templateOverLimit(let needed, let available, let max):
            return "このテンプレートは\(needed)件あります。無料版で同時に動かせるのは\(max)件までで、いまの空きは\(available)件です。一部だけ登録することはしていません。完了してから、もう一度お試しください。"
        case .templateRecentlyStarted:
            return "このテンプレートは少し前に登録したばかりです。もう一度登録しますか？"
        case .emptyTemplate:
            return "テンプレートにタスクがありません。"
        case .invalidRepeat:
            return "繰り返しの設定を確認してください（毎週なら曜日を 1 つ以上選んでください）。"
        case .noUpcomingOccurrence:
            return "この設定では、これから先の予定がありません。日付や終了日を確認してください。"
        case .nothingRecognized:
            return "時間が聞き取れませんでした。「点滴確認、30分後」のように話してください。"
        }
    }
}
