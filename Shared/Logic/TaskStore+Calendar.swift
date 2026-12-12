import Foundation

/// カレンダーの 1 日に並べるもの
struct CalendarItem: Identifiable, Hashable {
    enum Kind: Hashable {
        /// 登録済みのタスク（未完了・完了・取り消し）
        case task(TaskItem)
        /// 繰り返し予定のうち、まだタスクになっていない先の回
        case planned(Schedule)
    }

    let date: Date
    let title: String
    let kind: Kind

    var id: String {
        switch kind {
        case .task(let task): return "task-\(task.id.uuidString)"
        case .planned(let schedule): return "plan-\(schedule.id.uuidString)-\(Int(date.timeIntervalSince1970))"
        }
    }

    /// 繰り返し予定から来たもの
    var isRepeating: Bool {
        switch kind {
        case .task(let task): return task.scheduleID != nil
        case .planned: return true
        }
    }
}

extension TaskStore {
    /// その日の予定とタスク（時刻順）
    func calendarItems(on day: Date, calendar: Calendar = .current) -> [CalendarItem] {
        let start = calendar.startOfDay(for: day)
        guard let end = calendar.date(byAdding: .day, value: 1, to: start) else { return [] }

        // やりかけ（時間なし）は日時がないのでカレンダーには出さない
        var items = state.tasks.filter { $0.status != .removed && !$0.isOpenEnded }
            .filter { $0.dueDate >= start && $0.dueDate < end }
            .map { CalendarItem(date: $0.dueDate, title: $0.title, kind: .task($0)) }

        for schedule in activeSchedules {
            guard let date = ScheduleEngine.occurrence(of: schedule, on: start, calendar: calendar),
                  date > schedule.generatedUntil else { continue }
            items.append(CalendarItem(date: date, title: schedule.title, kind: .planned(schedule)))
        }
        return items.sorted { $0.date < $1.date }
    }

    /// その日に何かあるか（カレンダーの点）
    func hasCalendarItems(on day: Date, calendar: Calendar = .current) -> Bool {
        !calendarItems(on: day, calendar: calendar).isEmpty
    }
}
