import Foundation

/// 勤務中に気になったこと・特徴的だったことの時刻つきメモ。
/// 申し送り前の一覧に、やったこととあわせて出す。
struct ShiftNote: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var text: String
    var createdAt: Date
    var updatedAt: Date
    /// 消したメモ（同期のために 1 日だけ印を残す）
    var deleted = false
    var origin: DeviceKind = .current

    init(text: String, createdAt: Date) {
        self.text = text
        self.createdAt = createdAt
        self.updatedAt = createdAt
    }
}
