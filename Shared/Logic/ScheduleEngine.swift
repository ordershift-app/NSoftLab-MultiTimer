import Foundation

/// 繰り返し予定の日付計算
enum ScheduleEngine {
    static let weekdaySymbols = ["日", "月", "火", "水", "木", "金", "土"]

    /// 何年先まで次の回を探すか（毎月 31 日などで空振りが続いても止まるように）
    private static let searchDays = 366 * 2

    /// day の日が決まりに当てはまるか（時刻は見ない）
    static func matches(_ rule: RepeatRule, day: Date, calendar: Calendar) -> Bool {
        let c = calendar.dateComponents([.day, .weekday], from: day)
        guard let dayOfMonth = c.day, let weekday = c.weekday else { return false }
        switch rule {
        case .daily:
            return true
        case .weekly(let weekdays):
            return weekdays.contains(weekday)
        case .monthlyDay(let target):
            return dayOfMonth == target
        case .monthlyWeekday(let ordinal, let targetWeekday):
            guard weekday == targetWeekday else { return false }
            if ordinal == RepeatRule.lastOrdinal {
                return isLastWeekdayOfMonth(day, calendar: calendar)
            }
            return weekdayOrdinal(of: day, calendar: calendar) == ordinal
        }
    }

    /// その曜日が月の何回目か（1〜5）
    static func weekdayOrdinal(of date: Date, calendar: Calendar) -> Int {
        let day = calendar.component(.day, from: date)
        return (day - 1) / 7 + 1
    }

    /// その曜日が月の最後か
    static func isLastWeekdayOfMonth(_ date: Date, calendar: Calendar) -> Bool {
        guard let nextWeek = calendar.date(byAdding: .day, value: 7, to: date) else { return false }
        return calendar.component(.month, from: nextWeek) != calendar.component(.month, from: date)
    }

    /// after より後、through 以前の回の日時（古い順）
    static func occurrences(of schedule: Schedule, after: Date, through: Date, calendar: Calendar) -> [Date] {
        guard through > after else { return [] }
        var result: [Date] = []
        var day = calendar.startOfDay(for: max(after, schedule.start))
        let lastDay = calendar.startOfDay(for: through)
        var guardCount = 0
        while day <= lastDay && guardCount < 3700 {
            if let date = occurrence(of: schedule, on: day, calendar: calendar), date > after, date <= through {
                result.append(date)
            }
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
            guardCount += 1
        }
        return result
    }

    /// after より後の最初の回。なければ nil（終了日を過ぎたなど）
    static func nextOccurrence(of schedule: Schedule, after: Date, calendar: Calendar) -> Date? {
        var day = calendar.startOfDay(for: max(after, schedule.start))
        for _ in 0..<searchDays {
            if let date = occurrence(of: schedule, on: day, calendar: calendar), date > after {
                return date
            }
            if let end = schedule.endDate, day > calendar.startOfDay(for: end) { return nil }
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { return nil }
            day = next
        }
        return nil
    }

    /// day の日に回があればその日時
    static func occurrence(of schedule: Schedule, on day: Date, calendar: Calendar) -> Date? {
        let day = calendar.startOfDay(for: day)
        guard day >= calendar.startOfDay(for: schedule.start) else { return nil }
        if let end = schedule.endDate, day > calendar.startOfDay(for: end) { return nil }
        guard matches(schedule.rule, day: day, calendar: calendar) else { return nil }
        let time = calendar.dateComponents([.hour, .minute], from: schedule.start)
        return calendar.date(bySettingHour: time.hour ?? 0, minute: time.minute ?? 0, second: 0, of: day)
    }

    /// 「毎週 月・金」「毎月 第2金曜日」など
    static func describe(_ rule: RepeatRule) -> String {
        switch rule {
        case .daily:
            return "毎日"
        case .weekly(let weekdays):
            let names = weekdays.sorted().compactMap { (1...7).contains($0) ? weekdaySymbols[$0 - 1] : nil }
            return names.count == 7 ? "毎日" : "毎週 " + names.joined(separator: "・")
        case .monthlyDay(let day):
            return "毎月 \(day)日"
        case .monthlyWeekday(let ordinal, let weekday):
            let name = (1...7).contains(weekday) ? weekdaySymbols[weekday - 1] : "?"
            return "毎月 \(ordinalLabel(ordinal))\(name)曜日"
        }
    }

    /// 1 → "第1"、5 → "最終"
    static func ordinalLabel(_ ordinal: Int) -> String {
        ordinal == RepeatRule.lastOrdinal ? "最終" : "第\(ordinal)"
    }
}
