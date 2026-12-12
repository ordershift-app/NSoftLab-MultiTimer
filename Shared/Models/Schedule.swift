import Foundation

/// 繰り返しの決まり
enum RepeatRule: Codable, Hashable, Sendable {
    /// 毎日
    case daily
    /// 毎週（weekday は Calendar と同じ 1=日曜 … 7=土曜）
    case weekly(weekdays: [Int])
    /// 毎月○日（その日がない月はとばす。例：31日）
    case monthlyDay(day: Int)
    /// 毎月 第○△曜日（ordinal は 1〜4、5 は「最終」）
    case monthlyWeekday(ordinal: Int, weekday: Int)

    /// 「最終」を表す ordinal
    static let lastOrdinal = 5
}

/// 繰り返し予定（有料版）。
///
/// 予定そのものはタスクではなく「いつタスクを作るか」の決まり。
/// 次の 1 回分（と、アプリを開いていなかった間に過ぎた分）を、ふつうのタスクとして自動で作る。
/// 作ったタスクは通常どおり通知・完了・履歴の対象になる。
struct Schedule: Identifiable, Codable, Hashable, Sendable {
    var id: UUID
    var title: String
    /// 1 回目の日付と時刻（時刻は毎回これと同じ）
    var start: Date
    var rule: RepeatRule
    /// この日まで繰り返す（その日を含む）。nil は終わりなし
    var endDate: Date?
    var createdAt: Date
    var updatedAt: Date
    /// 「繰り返しをやめる」を選んだ
    var isStopped: Bool
    /// 予定を作った端末。タスクを自動で作るのはこの端末だけ
    var origin: DeviceKind
    /// この日時までの分はタスクを作り済み
    var generatedUntil: Date

    init(
        id: UUID = UUID(),
        title: String,
        start: Date,
        rule: RepeatRule,
        endDate: Date? = nil,
        createdAt: Date,
        origin: DeviceKind = .current
    ) {
        self.id = id
        self.title = title
        self.start = start
        self.rule = rule
        self.endDate = endDate
        self.createdAt = createdAt
        self.updatedAt = createdAt
        self.isStopped = false
        self.origin = origin
        self.generatedUntil = createdAt
    }

    /// 予定の 1 回分から作るタスクの ID。予定と日時が同じなら必ず同じ ID になるので、
    /// 何度作り直しても、iPhone と Watch で同期しても、同じ回のタスクが二重にならない。
    static func occurrenceID(scheduleID: UUID, date: Date) -> UUID {
        var bytes = scheduleID.uuid
        let seconds = UInt64(bitPattern: Int64(date.timeIntervalSince1970.rounded()))
        withUnsafeMutableBytes(of: &bytes) { buffer in
            for i in 0..<8 {
                buffer[8 + i] ^= UInt8(truncatingIfNeeded: seconds >> (8 * UInt64(i)))
            }
        }
        return UUID(uuid: bytes)
    }
}
