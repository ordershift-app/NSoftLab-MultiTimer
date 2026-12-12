import Foundation

/// 申し送り前の一覧：この勤務（または今日）にやったこと・残っていること
struct ShiftReview: Equatable, Sendable {
    /// 数えはじめた時刻（勤務の開始、勤務を始めていなければ今日の 0 時）
    var since: Date
    /// 勤務を区切りにしているか
    var isShift: Bool
    /// やりかけ・時間を過ぎた未完了（申し送りが必要かもしれないもの）
    var remaining: [TaskItem]
    /// まだ時間が来ていないタスク
    var upcoming: [TaskItem]
    /// やったこと（完了した順）
    var done: [TaskItem]
    /// 取り消したもの
    var cancelled: [TaskItem]
    /// 申し送ったもの
    var handedOver: [TaskItem] = []
    /// 気になったこと・特徴的だったこと（時刻順）
    var notes: [ShiftNote] = []

    /// 申し送りのメモに貼りつける文章
    func handoverText(now: Date, calendar: Calendar = .current) -> String {
        var lines: [String] = []
        lines.append("【\(isShift ? "勤務" : "今日")の確認】\(DurationFormatter.dayClock(since, calendar: calendar))〜\(DurationFormatter.clock(now, calendar: calendar))")
        lines.append("")
        lines.append("■ 残っていること（\(remaining.count)件）")
        if remaining.isEmpty { lines.append("なし") }
        for task in remaining {
            var line = "・\(task.title)"
            if let note = task.note, !note.isEmpty { line += "（\(note)）" }
            line += task.isOpenEnded ? " やりかけ" : " \(DurationFormatter.clock(task.dueDate, calendar: calendar))〜未完了"
            lines.append(line)
        }
        if !handedOver.isEmpty {
            lines.append("")
            lines.append("■ 申し送ったこと（\(handedOver.count)件）")
            for task in handedOver {
                var line = "・\(task.title)"
                if let note = task.note, !note.isEmpty { line += "（\(note)）" }
                lines.append(line)
            }
        }
        if !upcoming.isEmpty {
            lines.append("")
            lines.append("■ これからの予定（\(upcoming.count)件）")
            for task in upcoming {
                lines.append("・\(DurationFormatter.clock(task.dueDate, calendar: calendar)) \(task.title)")
            }
        }
        if !notes.isEmpty {
            lines.append("")
            lines.append("■ メモ（\(notes.count)件）")
            for note in notes {
                lines.append("・\(DurationFormatter.clock(note.createdAt, calendar: calendar)) \(note.text)")
            }
        }
        lines.append("")
        lines.append("■ やったこと（\(done.count)件）")
        if done.isEmpty { lines.append("なし") }
        for task in done {
            let time = task.completedAt.map { DurationFormatter.clock($0, calendar: calendar) } ?? ""
            var line = "・\(time) \(task.title)"
            if let note = task.note, !note.isEmpty { line += "（\(note)）" }
            lines.append(line)
        }
        return lines.joined(separator: "\n")
    }
}

/// 振り返り（有料版）：直近 7 日間の、遅れやすいタスクと中断の多い時間帯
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
    /// 申し送り前の一覧
    func shiftReview(at date: Date? = nil, calendar: Calendar = .current) -> ShiftReview {
        let current = date ?? Date()
        let since: Date
        let isShift: Bool
        if let shift = state.shift, current.timeIntervalSince(shift.start) < 24 * 60 * 60 {
            since = shift.start
            isShift = true
        } else {
            since = calendar.startOfDay(for: current)
            isShift = false
        }
        let live = state.tasks.filter { $0.status != .removed }
        let active = live.filter(\.isActive)
        return ShiftReview(
            since: since,
            isShift: isShift,
            remaining: active
                .filter { $0.isOpenEnded || $0.dueDate <= current }
                .sorted { ($0.isOpenEnded ? $0.createdAt : $0.dueDate) < ($1.isOpenEnded ? $1.createdAt : $1.dueDate) },
            upcoming: active
                .filter { !$0.isOpenEnded && $0.dueDate > current && $0.dueDate < current.addingTimeInterval(12 * 60 * 60) }
                .sorted { $0.dueDate < $1.dueDate },
            done: live
                .filter { $0.status == .completed && ($0.completedAt ?? .distantPast) >= since }
                .sorted { ($0.completedAt ?? .distantPast) < ($1.completedAt ?? .distantPast) },
            cancelled: live
                .filter { $0.status == .cancelled && !$0.isHandedOver && ($0.completedAt ?? .distantPast) >= since }
                .sorted { ($0.completedAt ?? .distantPast) < ($1.completedAt ?? .distantPast) },
            handedOver: live
                .filter { $0.isHandedOver && ($0.completedAt ?? .distantPast) >= since }
                .sorted { ($0.completedAt ?? .distantPast) < ($1.completedAt ?? .distantPast) },
            notes: state.notes
                .filter { !$0.deleted && $0.createdAt >= since }
                .sorted { $0.createdAt < $1.createdAt }
        )
    }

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
