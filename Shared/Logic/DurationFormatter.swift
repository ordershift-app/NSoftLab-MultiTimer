import Foundation

enum DurationFormatter {
    /// 1800 → "30分"、5400 → "1時間30分"、10800 → "3時間"、90 → "1分30秒"
    static func text(_ interval: TimeInterval) -> String {
        let total = max(0, Int(interval.rounded()))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        var parts: [String] = []
        if hours > 0 { parts.append("\(hours)時間") }
        if minutes > 0 { parts.append("\(minutes)分") }
        if seconds > 0 && hours == 0 { parts.append("\(seconds)秒") }
        return parts.isEmpty ? "0分" : parts.joined()
    }

    /// "12:35"
    static func clock(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%d:%02d", c.hour ?? 0, c.minute ?? 0)
    }

    /// "12/20(金) 14:00"
    static func dayClock(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.month, .day, .weekday], from: date)
        let weekday = ["日", "月", "火", "水", "木", "金", "土"][((c.weekday ?? 1) - 1) % 7]
        return "\(c.month ?? 0)/\(c.day ?? 0)(\(weekday)) \(clock(date, calendar: calendar))"
    }

    /// "2026年12月"
    static func yearMonth(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month], from: date)
        return "\(c.year ?? 0)年\(c.month ?? 0)月"
    }

    /// "12月20日(金)"
    static func monthDay(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.month, .day, .weekday], from: date)
        let weekday = ["日", "月", "火", "水", "木", "金", "土"][((c.weekday ?? 1) - 1) % 7]
        return "\(c.month ?? 0)月\(c.day ?? 0)日(\(weekday))"
    }
}
