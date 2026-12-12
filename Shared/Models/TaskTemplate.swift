import Foundation

/// 一括登録のテンプレート（「日勤開始」「外出準備」など）。
/// 時間の間隔は利用者が決める。アプリが医学的な判断をして値を決めることはしない。
struct TaskTemplate: Identifiable, Codable, Hashable, Sendable {
    var id = UUID()
    var name: String
    var items: [TemplateItem]
}

struct TemplateItem: Identifiable, Codable, Hashable, Sendable {
    enum Timing: Codable, Hashable, Sendable {
        /// 開始から ○秒後
        case after(TimeInterval)
        /// ○時○分（過ぎていれば翌日）
        case at(hour: Int, minute: Int)
    }

    var id = UUID()
    var title: String
    var timing: Timing

    /// 「30分後」「14:00」
    var timingText: String {
        switch timing {
        case .after(let seconds):
            return seconds <= 0 ? "すぐ" : DurationFormatter.text(seconds) + "後"
        case .at(let hour, let minute):
            return String(format: "%d:%02d", hour, minute)
        }
    }
}
