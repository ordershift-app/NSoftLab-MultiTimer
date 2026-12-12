import Foundation

/// 勤務別モード（有料版）。お気に入りをモードごとに出し分ける。
enum WorkMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case day
    case evening
    case night
    case off

    var id: String { rawValue }

    var label: String {
        switch self {
        case .day: return "日勤"
        case .evening: return "準夜勤"
        case .night: return "夜勤"
        case .off: return "休日・暮らし"
        }
    }
}

/// ワンタップで開始できるお気に入り
struct Favorite: Identifiable, Codable, Hashable, Sendable {
    var id: UUID
    var title: String
    /// 秒
    var duration: TimeInterval
    /// nil のときはすべてのモードで表示
    var mode: WorkMode?

    init(id: UUID = UUID(), title: String, duration: TimeInterval, mode: WorkMode? = nil) {
        self.id = id
        self.title = title
        self.duration = duration
        self.mode = mode
    }

    /// 初回起動時のお気に入り（無料版の上限 5 件に収まる数）
    static let defaults: [Favorite] = [
        Favorite(title: "点滴確認", duration: 30 * 60),
        Favorite(title: "訪室", duration: 5 * 60),
        Favorite(title: "カップ麺", duration: 3 * 60),
        Favorite(title: "授乳確認", duration: 3 * 60 * 60),
    ]
}
