import Foundation

/// 決まった数の取り決め。TaskSave は完全無料（2026-12-13 に有料版をやめた）ので、
/// 登録できる数や使える機能の上限はない。
enum PlanLimits {
    /// 直前の操作を取り消せる時間（秒）。暫定 10 秒
    static let undoWindow: TimeInterval = 10
    /// 通知の一時停止の最長（分）。無期限の停止はしない
    static let maxPauseMinutes = 12 * 60
}

enum TaskError: LocalizedError, Equatable {
    case pastDate
    case invalidDuration
    case nothingRecognized
    case invalidRepeat
    case noUpcomingOccurrence
    /// 同じテンプレートを少し前に登録したばかり
    case templateRecentlyStarted
    case emptyTemplate

    var errorDescription: String? {
        switch self {
        case .pastDate:
            return "過ぎた時刻は登録できません。"
        case .invalidDuration:
            return "時間を指定してください。"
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
