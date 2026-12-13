import Foundation

/// 振り返り：直近 7 日間の、遅れやすいタスクと中断の多い時間帯
struct TaskInsights: Equatable, Sendable {
    struct TitleCount: Equatable, Sendable {
        var title: String
        var count: Int
    }

    var days: Int
    /// 完了した件数
    var completed: Int
    /// 時間つきのタスクで、時間どおり（5 分以内）に完了した割合（0〜1、対象がなければ nil）
    var onTimeRate: Double?
    /// やりかけを登録してから完了するまでの平均（分）
    var averageOpenMinutes: Int?
    /// 時間を過ぎてから完了した・いまも過ぎているタスク（名前ごと、多い順）
    var lateTitles: [TitleCount]
    /// やりかけを登録した時間帯（0〜23 時）。中断が多い時間帯の目安
    var openByHour: [Int]
}

extension TaskStore {
    /// 振り返り（直近 days 日）
    func insights(days: Int = 7, at date: Date? = nil, calendar: Calendar = .current) -> TaskInsights {
        let current = date ?? Date()
        let from = current.addingTimeInterval(-Double(days) * 24 * 60 * 60)
        let recent = state.tasks.filter { $0.status != .removed && $0.createdAt >= from }
        let completed = recent.filter { $0.status == .completed }

        let timedDone = completed.filter { !$0.isOpenEnded }
        let onTime = timedDone.filter { ($0.completedAt ?? .distantFuture) <= $0.dueDate.addingTimeInterval(5 * 60) }
        let openDone = completed.filter { $0.isOpenEnded }
        let openMinutes = openDone.compactMap { task in
            task.completedAt.map { $0.timeIntervalSince(task.createdAt) / 60 }
        }

        var late: [String: Int] = [:]
        for task in recent where !task.isOpenEnded {
            let wasLate = task.status == .completed
                ? (task.completedAt ?? .distantPast) > task.dueDate.addingTimeInterval(5 * 60)
                : (task.isActive && task.dueDate.addingTimeInterval(5 * 60) < current)
            if wasLate { late[task.title, default: 0] += 1 }
        }
        var byHour = Array(repeating: 0, count: 24)
        for task in recent where task.isOpenEnded {
            byHour[calendar.component(.hour, from: task.createdAt)] += 1
        }
        return TaskInsights(
            days: days,
            completed: completed.count,
            onTimeRate: timedDone.isEmpty ? nil : Double(onTime.count) / Double(timedDone.count),
            averageOpenMinutes: openMinutes.isEmpty ? nil : Int((openMinutes.reduce(0, +) / Double(openMinutes.count)).rounded()),
            lateTitles: late
                .map { TaskInsights.TitleCount(title: $0.key, count: $0.value) }
                .sorted { $0.count != $1.count ? $0.count > $1.count : $0.title < $1.title }
                .prefix(5)
                .map { $0 },
            openByHour: byHour
        )
    }
}
