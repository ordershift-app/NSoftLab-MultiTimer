import Foundation

/// 勤務。始めた時刻と終わる予定の時刻を持つ。
/// 終わる前の「申し送り前の確認」の知らせと、今日やったことの一覧の区切りに使う。
struct ShiftSession: Codable, Hashable, Sendable {
    var start: Date
    var end: Date
    /// 「勤務を終える」を押した時刻
    var endedAt: Date?
    /// 勤務を始めた端末（終わる前の知らせはこの端末だけが出す）
    var origin: DeviceKind = .current

    /// 勤務中か。終わる予定から 2 時間たったら、押し忘れでも終わったものとみなす
    func isActive(at now: Date) -> Bool {
        endedAt == nil && now >= start && now < end.addingTimeInterval(2 * 60 * 60)
    }
}
