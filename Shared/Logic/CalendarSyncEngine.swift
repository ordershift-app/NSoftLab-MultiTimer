import Foundation

/// カレンダー（EventKit）の予定 1 件分。アプリに取り込むのは「名前」と「開始日時」だけ
/// （場所・メモ・参加者など、ほかの個人情報は読み取らない）。
struct CalendarEventSnapshot: Equatable, Sendable {
    /// 予定の ID（繰り返しの予定は ID と回の日時をつないだもの）
    var key: String
    var title: String
    var start: Date
    var lastModified: Date?
    var isAllDay: Bool
    /// このアプリが書き出した予定なら、元のタスクの ID（予定の URL に入れてある）
    var linkedTaskID: UUID?
}

/// タスクとカレンダーの予定のつながり
struct CalendarLink: Equatable, Sendable {
    var eventKey: String
    var syncedAt: Date
}

/// カレンダーの予定で変わった名前・日時をタスクに反映する
struct CalendarPull: Equatable, Sendable {
    var taskID: UUID
    var title: String
    var start: Date
}

/// タスクとカレンダーの予定を見比べ、何をするかを決める（実際の読み書きはしない）。
///
/// 守ること
/// - 二重に作らない：書き出した予定にはタスクの ID を入れ、タスクには予定の ID を持たせる。
///   取り込むときは、どちらかでつながっている予定・同じ名前と時刻のタスクがある予定を除く。
/// - 無限に更新し合わない：最後にそろえた日時（calendarSyncedAt）より後に変わった側だけを反映し、
///   内容が同じなら何もしない。
/// - 外部の予定は消さない：完了・取り消しをしても、予定を消す計画は作らない。
enum CalendarSyncEngine {
    struct Plan: Equatable, Sendable {
        /// 新しく予定を作るタスク
        var create: [TaskItem] = []
        /// 予定をタスクの内容に合わせる（タスク, 予定の ID）
        var push: [Push] = []
        /// タスクを予定の内容に合わせる
        var pull: [CalendarPull] = []
        /// 新しいタスクとして取り込む予定
        var importEvents: [CalendarEventSnapshot] = []
        /// つながりが切れていたのを結び直す（タスク ID → 予定の ID）
        var relink: [UUID: String] = [:]

        var isEmpty: Bool {
            create.isEmpty && push.isEmpty && pull.isEmpty && importEvents.isEmpty && relink.isEmpty
        }
    }

    struct Push: Equatable, Sendable {
        var task: TaskItem
        var eventKey: String
    }

    /// このタスクを書き出すか。タスクごとの指定があればそれを優先する。
    static func shouldExport(_ task: TaskItem, mode: CalendarExportMode, now: Date, calendar: Calendar) -> Bool {
        guard task.isActive, !task.isOpenEnded, task.importedFromCalendar != true else { return false }
        if let explicit = task.calendarExport { return explicit }
        switch mode {
        case .off:
            return false
        case .all:
            return true
        case .futureDaysOnly:
            // 端末の地域の日付で「明日の 0 時」以降
            guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) else { return false }
            return task.dueDate >= tomorrow
        }
    }

    /// 変わったとみなす差（秒）
    static let tolerance: TimeInterval = 1

    static func plan(
        tasks: [TaskItem],
        events: [CalendarEventSnapshot],
        exportEnabled: Bool,
        exportMode: CalendarExportMode,
        importEnabled: Bool,
        now: Date,
        calendar: Calendar
    ) -> Plan {
        var plan = Plan()
        let liveTasks = tasks.filter { $0.status != .removed }
        let eventsByKey = Dictionary(events.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
        var eventsByTask: [UUID: CalendarEventSnapshot] = [:]
        for event in events {
            if let id = event.linkedTaskID, eventsByTask[id] == nil { eventsByTask[id] = event }
        }

        for task in liveTasks {
            guard let key = task.calendarEventID else {
                if let event = eventsByTask[task.id] {
                    plan.relink[task.id] = event.key
                } else if exportEnabled, shouldExport(task, mode: exportMode, now: now, calendar: calendar) {
                    plan.create.append(task)
                }
                continue
            }
            // 予定が見つからない（消された・期間外）ときは作り直さない。消したのは利用者の意思かもしれないため
            guard let event = eventsByKey[key], task.isActive else { continue }

            let differs = event.title != task.title || abs(event.start.timeIntervalSince(task.dueDate)) >= tolerance
            guard differs else { continue }
            let synced = task.calendarSyncedAt ?? .distantPast
            let eventChanged = (event.lastModified ?? .distantPast) > synced.addingTimeInterval(tolerance)
            let taskChanged = task.updatedAt > synced
            if eventChanged && (!taskChanged || (event.lastModified ?? .distantPast) > task.updatedAt) {
                plan.pull.append(CalendarPull(taskID: task.id, title: event.title, start: event.start))
            } else if taskChanged {
                plan.push.append(Push(task: task, eventKey: key))
            }
        }

        if importEnabled {
            let linkedKeys = Set(liveTasks.compactMap(\.calendarEventID))
            for event in events where event.start > now && !event.isAllDay {
                // このアプリが書き出した予定は取り込まない（タスクが消えていても）
                guard event.linkedTaskID == nil else { continue }
                guard !linkedKeys.contains(event.key) else { continue }
                // 同じ名前・同じ時刻のタスクがあれば、同じものとみなす
                let duplicate = liveTasks.contains {
                    $0.title == event.title && abs($0.dueDate.timeIntervalSince(event.start)) < 60
                }
                guard !duplicate else { continue }
                plan.importEvents.append(event)
            }
        }
        return plan
    }
}
