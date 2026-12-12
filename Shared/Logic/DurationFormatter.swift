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
}
