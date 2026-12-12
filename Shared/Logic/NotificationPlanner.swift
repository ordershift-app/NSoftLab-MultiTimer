import Foundation

/// 予約する通知 1 件分。何を・いつ鳴らすかだけを持つ（OS の通知の形にするのは NotificationScheduler）。
struct PlannedNotification: Equatable, Sendable {
    enum Kind: String, Sendable {
        /// タスクの予定時刻・再通知（「完了」「あとで通知」ボタンつき）
        case task
        /// 一時停止が終わったときのまとめ
        case resumeSummary
        /// 朝の予定まとめ
        case morningSummary
    }

    var id: String
    var kind: Kind
    var fireDate: Date
    var title: String
    var body: String
    var taskID: UUID?
}

/// 通知の予定を組み立てる。アプリが起動していなくても鳴るよう、すべて前もって予約する
/// （バックグラウンド処理には頼らない）。
enum NotificationPlanner {
    /// iOS / watchOS が保持できる予約通知は 64 件まで。少し余裕を持たせる。
    static let maxPending = 60
    /// 朝のまとめを何日先まで予約するか
    static let morningSummaryDays = 7

    struct Input {
        /// この端末が鳴らすタスク（この端末で登録した未完了タスク）
        var ownTasks: [TaskItem]
        /// 両方の端末の未完了タスク（件数を数えるため）
        var allActiveTasks: [TaskItem]
        var settings: AppSettings
        /// この日時まで通知を止める
        var pauseUntil: Date?
        /// 一時停止明けのまとめをこの端末から出すか（2 台から同じ通知が出ないように）
        var sendsResumeSummary: Bool
        /// 朝のまとめをこの端末から出すか（iPhone だけが出す）
        var sendsMorningSummary: Bool
        /// 朝のまとめで数える、まだタスクになっていない繰り返し予定の回（日の始まり → 件数）
        var plannedCountByDay: [Date: Int] = [:]
        var now: Date
        var calendar: Calendar
    }

    static func plan(_ input: Input) -> [PlannedNotification] {
        var result: [PlannedNotification] = []
        let now = input.now
        let settings = input.settings
        let interval = Double(max(1, settings.renotifyIntervalMinutes) * 60)
        let repeats = max(0, settings.renotifyCount)
        let pauseUntil = input.pauseUntil.flatMap { $0 > now ? $0 : nil }

        // 1. タスクの通知と再通知
        for task in input.ownTasks where task.isActive {
            // 一時停止中に予定時刻が来たタスクは個別には鳴らさず、再開時のまとめに入れる
            // （再開した瞬間に過去の通知が一気に鳴らないように）
            if let pauseUntil, task.dueDate < pauseUntil { continue }
            for k in 0...repeats {
                let fireDate = task.dueDate.addingTimeInterval(Double(k) * interval)
                guard fireDate > now else { continue }
                result.append(PlannedNotification(
                    id: "\(task.id.uuidString)-\(k)",
                    kind: .task,
                    fireDate: fireDate,
                    title: task.title,
                    body: k == 0 ? "時間です" : "まだ完了していません（再通知 \(k)回目）",
                    taskID: task.id
                ))
            }
        }

        // 2. 一時停止明けのまとめ（未完了が残っていそうなときだけ 1 回）
        if let pauseUntil, input.sendsResumeSummary {
            let count = input.allActiveTasks.filter { $0.dueDate <= pauseUntil }.count
            if count > 0 {
                result.append(PlannedNotification(
                    id: "resume-summary",
                    kind: .resumeSummary,
                    fireDate: pauseUntil,
                    title: "通知を再開しました",
                    body: "未完了のタスクが\(count)件あります。",
                    taskID: nil
                ))
            }
        }

        // 3. 朝の予定まとめ
        if input.sendsMorningSummary, settings.morningSummaryEnabled, !settings.morningSummaryWeekdays.isEmpty {
            result += morningSummaries(input)
        }

        // 近いものから上限まで
        return Array(result.sorted { $0.fireDate < $1.fireDate }.prefix(maxPending))
    }

    /// 朝のまとめ。件数は予約した時点で分かっている内容で数える。
    /// 2 日目以降の分は、そのあとの登録・完了で変わることがあるので「○日時点」と添える
    /// （アプリが起動するたびに予約し直すので、ふだんは最新の件数になる）。
    private static func morningSummaries(_ input: Input) -> [PlannedNotification] {
        let cal = input.calendar
        let settings = input.settings
        var result: [PlannedNotification] = []
        let today = cal.startOfDay(for: input.now)
        var isFirst = true
        for offset in 0..<morningSummaryDays {
            guard let day = cal.date(byAdding: .day, value: offset, to: today),
                  settings.morningSummaryWeekdays.contains(cal.component(.weekday, from: day)),
                  let fire = cal.date(bySettingHour: settings.morningSummaryHour, minute: settings.morningSummaryMinute, second: 0, of: day),
                  fire > input.now,
                  let nextDay = cal.date(byAdding: .day, value: 1, to: day)
            else { continue }

            let todayCount = input.allActiveTasks.filter { $0.dueDate >= day && $0.dueDate < nextDay }.count
                + (input.plannedCountByDay[day] ?? 0)
            // 前の日から繰り越した未完了（今日の分は「本日の予定」に数える）
            let overdueCount = input.allActiveTasks.filter { $0.dueDate < day }.count
            var body = todayCount > 0 ? "本日の予定は\(todayCount)件です。" : "本日の予定はありません。"
            if overdueCount > 0 {
                body += "期限を過ぎた未完了タスクが\(overdueCount)件あります。"
            }
            if !isFirst {
                body += "（\(DurationFormatter.monthDay(input.now)) 時点の件数）"
            }
            isFirst = false
            result.append(PlannedNotification(
                id: "morning-\(Int(day.timeIntervalSince1970))",
                kind: .morningSummary,
                fireDate: fire,
                title: "今日の予定",
                body: body,
                taskID: nil
            ))
        }
        return result
    }
}
