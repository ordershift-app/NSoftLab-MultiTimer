import Foundation

/// 予約する通知 1 件分。何を・いつ鳴らすかだけを持つ（OS の通知の形にするのは NotificationScheduler）。
struct PlannedNotification: Equatable, Sendable {
    enum Kind: String, Sendable {
        /// タスクの予定時刻・再通知（「完了」「あとで通知」ボタンつき）
        case task
        /// やりかけ（時間なし）を思い出させる、ときどきの知らせ（「完了」ボタンつき）
        case nudge
        /// 一時停止が終わったときのまとめ
        case resumeSummary
        /// 朝の予定まとめ
        case morningSummary
        /// 勤務が終わる前の「申し送り前の確認」
        case shiftEnd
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
    /// やりかけの知らせを何回分先まで予約するか（アプリを開くたびに予約し直す）
    static let nudgeSlots = 24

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
        /// いまの勤務（やりかけの知らせは勤務の終わりで止める）
        var shift: ShiftSession? = nil
        /// 勤務が終わる前の知らせをこの端末から出すか
        var sendsShiftReminder = false
    }

    static func plan(_ input: Input) -> [PlannedNotification] {
        var result: [PlannedNotification] = []
        let now = input.now
        let settings = input.settings
        let interval = Double(max(1, settings.renotifyIntervalMinutes) * 60)
        let repeats = max(0, settings.renotifyCount)
        let pauseUntil = input.pauseUntil.flatMap { $0 > now ? $0 : nil }

        // 1. タスクの通知と再通知（やりかけは 2. で）
        for task in input.ownTasks where task.isActive && !task.isOpenEnded {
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

        // 1-2. やりかけ：間隔ごとに 1 回、いちばん古いものの名前と件数を知らせる
        result += nudges(input, pauseUntil: pauseUntil)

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

        // 2-2. 勤務が終わる前の確認
        result += shiftReminder(input)

        // 3. 朝の予定まとめ
        if input.sendsMorningSummary, settings.morningSummaryEnabled, !settings.morningSummaryWeekdays.isEmpty {
            result += morningSummaries(input)
        }

        // 近いものから上限まで
        return Array(result.sorted { $0.fireDate < $1.fireDate }.prefix(maxPending))
    }

    /// やりかけの知らせ。いちばん早く数えはじめたものから間隔ごとに 1 回ずつ。
    /// 何件あっても 1 回の知らせにまとめる（件数が増えても手首が何度も鳴らないように）。
    /// 「はじめは早めに」がオンなら 5 分後・さらに 10 分後、その後は設定の間隔。
    /// 一時停止中・知らせない時間帯は鳴らさず、勤務中なら勤務の終わりで止める。
    private static func nudges(_ input: Input, pauseUntil: Date?) -> [PlannedNotification] {
        // 持ち越したものは、次に勤務を始めるまで知らせない
        let onShift = input.shift?.isActive(at: input.now) == true
        let open = input.ownTasks.filter { $0.isActive && $0.isOpenEnded && (onShift || !$0.isCarriedOver) }
        guard let base = open.map(\.dueDate).min() else { return [] }
        let settings = input.settings
        let interval = Double(max(1, settings.nudgeIntervalMinutes) * 60)
        let steps: [TimeInterval] = settings.nudgeEscalation ? [5.0 * 60, 10.0 * 60] : []
        let stopAt: Date? = input.shift.flatMap { $0.isActive(at: input.now) ? $0.end : nil }

        // 基準の時刻から、いまより後の最初の回まで進める
        var slot = base
        var stepIndex = 0
        func advance() {
            if stepIndex < steps.count {
                slot = slot.addingTimeInterval(steps[stepIndex])
                stepIndex += 1
            } else {
                slot = slot.addingTimeInterval(interval)
            }
        }
        advance()
        if slot <= input.now, stepIndex >= steps.count {
            let passed = ceil(input.now.timeIntervalSince(slot) / interval)
            slot = slot.addingTimeInterval(max(0, passed) * interval)
        }
        while slot <= input.now { advance() }

        var result: [PlannedNotification] = []
        var count = 0
        var guardCount = 0
        while count < nudgeSlots && guardCount < nudgeSlots * 20 {
            guardCount += 1
            defer { advance() }
            if let stopAt, slot > stopAt { break }
            // 一時停止中は鳴らさない（再開のまとめに任せる）
            if let pauseUntil, slot < pauseUntil { continue }
            if isQuiet(slot, settings: settings, calendar: input.calendar) { continue }
            count += 1
            // 知らせる時点でまだ数えはじめていないもの（あとで通知の途中）は数えない
            let due = open.filter { $0.dueDate < slot }
            guard let named = due.min(by: { $0.createdAt < $1.createdAt }) else { continue }
            var title = "やりかけ：\(named.title)"
            // 名前を隠す設定のときは、ロック画面に出る通知にもメモを添えない
            if !settings.hideTaskNamesOnWatchFace, let note = named.note, !note.isEmpty { title += "（\(note)）" }
            result.append(PlannedNotification(
                id: "nudge-\(Int(slot.timeIntervalSince1970))",
                kind: .nudge,
                fireDate: slot,
                title: title,
                body: due.count > 1 ? "ほかに\(due.count - 1)件のやりかけがあります" : "終わったら「完了」を押してください",
                taskID: named.id
            ))
        }
        return result
    }

    /// 知らせない時間帯か（22時〜7時のように日をまたいでもよい）
    static func isQuiet(_ date: Date, settings: AppSettings, calendar: Calendar) -> Bool {
        guard settings.nudgeQuietHoursEnabled else { return false }
        let hour = calendar.component(.hour, from: date)
        let start = settings.nudgeQuietStartHour
        let end = settings.nudgeQuietEndHour
        if start == end { return false }
        return start < end ? (hour >= start && hour < end) : (hour >= start || hour < end)
    }

    /// 勤務が終わる前の「申し送り前の確認」
    private static func shiftReminder(_ input: Input) -> [PlannedNotification] {
        guard input.sendsShiftReminder, let shift = input.shift, shift.isActive(at: input.now),
              input.settings.shiftEndReminderMinutes > 0 else { return [] }
        let fire = shift.end.addingTimeInterval(-Double(input.settings.shiftEndReminderMinutes) * 60)
        guard fire > input.now else { return [] }
        // その時点で残っていそうなもの：やりかけ＋時間を過ぎているはずのもの
        let remaining = input.allActiveTasks.filter { $0.isOpenEnded || $0.dueDate <= shift.end }.count
        let body = remaining > 0
            ? "やりかけ・未完了が\(remaining)件あります。今日やったことと一緒に確認しましょう。"
            : "やりかけはありません。今日やったことを確認できます。"
        return [PlannedNotification(
            id: "shift-end-\(Int(shift.end.timeIntervalSince1970))",
            kind: .shiftEnd,
            fireDate: fire,
            title: "申し送り前の確認（勤務終了まであと\(input.settings.shiftEndReminderMinutes)分）",
            body: body,
            taskID: nil
        )]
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

            let timed = input.allActiveTasks.filter { !$0.isOpenEnded }
            let openCount = input.allActiveTasks.count - timed.count
            let todayCount = timed.filter { $0.dueDate >= day && $0.dueDate < nextDay }.count
                + (input.plannedCountByDay[day] ?? 0)
            // 前の日から繰り越した未完了（今日の分は「本日の予定」に数える）
            let overdueCount = timed.filter { $0.dueDate < day }.count
            var body = todayCount > 0 ? "本日の予定は\(todayCount)件です。" : "本日の予定はありません。"
            if overdueCount > 0 {
                body += "期限を過ぎた未完了タスクが\(overdueCount)件あります。"
            }
            if openCount > 0 {
                body += "やりかけが\(openCount)件あります。"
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
