import Foundation

/// 音声（または文字）で入力された 1 件分の認識結果
struct ParsedTask: Equatable, Sendable {
    enum Spec: Equatable, Sendable {
        /// 今から ○秒後
        case after(TimeInterval)
        /// ○時○分（24 時間表記）
        case at(hour: Int, minute: Int)
    }

    var title: String
    var spec: Spec
    var dueDate: Date

    /// 「30分後」「12:35」など、画面に出す認識結果
    var specText: String {
        switch spec {
        case .after(let interval):
            return DurationFormatter.text(interval) + "後"
        case .at(let hour, let minute):
            return String(format: "%d:%02d", hour, minute)
        }
    }
}

/// 「点滴確認、30分後」「12時35分に巡回」「訪室5分後、授乳確認3時間後」のような日本語を
/// タスク名と時間の組に分ける。1 回の入力に複数のタスクを含めてよい（音声一括登録）。
enum VoiceParser {
    static let defaultTitle = "タスク"

    private enum Kind { case hours, clock, minutes, seconds }

    // 並び順に意味がある：「3時間」を時刻と取り違えないよう、時間指定を先に試す
    private static let patterns: [(Kind, NSRegularExpression)] = [
        (.hours, regex(#"(\d{1,3})\s*時間\s*(?:(半)|(\d{1,2})\s*分)?\s*(?:後)?"#)),
        (.clock, regex(#"(午前|午後)?\s*(\d{1,2})\s*(?:時(?!間)|:)\s*(?:(半)|(\d{1,2})\s*分?)?"#)),
        (.minutes, regex(#"(\d{1,4})\s*分\s*(?:(\d{1,2})\s*秒)?\s*(?:後)?"#)),
        (.seconds, regex(#"(\d{1,5})\s*秒\s*(?:後)?"#)),
    ]

    private static func regex(_ pattern: String) -> NSRegularExpression {
        // パターンは固定文字列なので失敗しない
        try! NSRegularExpression(pattern: pattern)
    }

    static func parse(_ input: String, now: Date = Date(), calendar: Calendar = .current) -> [ParsedTask] {
        let text = normalize(input)
        let ns = text as NSString

        // 1. 時間を表す部分を左から順に探す
        var tokens: [(range: NSRange, spec: ParsedTask.Spec)] = []
        var index = 0
        while index < ns.length {
            let searchRange = NSRange(location: index, length: ns.length - index)
            var found: (range: NSRange, spec: ParsedTask.Spec)?
            for (kind, re) in patterns {
                guard let match = re.firstMatch(in: text, options: [.anchored], range: searchRange),
                      match.range.length > 0,
                      let spec = makeSpec(kind: kind, match: match, in: ns, now: now, calendar: calendar)
                else { continue }
                found = (match.range, spec)
                break
            }
            if let found {
                tokens.append(found)
                index = found.range.location + found.range.length
            } else {
                index += 1
            }
        }
        guard !tokens.isEmpty else { return [] }

        // 2. 時間と時間のあいだの文字をタスク名の候補にする
        var parts: [[String]] = []
        var cursor = 0
        for (i, token) in tokens.enumerated() {
            let segment = ns.substring(with: NSRange(location: cursor, length: token.range.location - cursor))
            parts.append(components(segment, followsTime: i > 0))
            cursor = token.range.location + token.range.length
        }
        parts.append(components(ns.substring(from: cursor), followsTime: true))

        // 3. 時間の直前の言葉をタスク名にする。直前になければ直後の言葉を使う（「12時35分に巡回」）
        var results: [ParsedTask] = []
        for (i, token) in tokens.enumerated() {
            var title = defaultTitle
            if let last = parts[i].last {
                title = last
                parts[i].removeLast()
            } else if let first = parts[i + 1].first {
                title = first
                parts[i + 1].removeFirst()
            }
            results.append(ParsedTask(
                title: title,
                spec: token.spec,
                dueDate: dueDate(for: token.spec, now: now, calendar: calendar)
            ))
        }
        return results
    }

    /// 認識結果から実際の予定時刻を出す。時刻指定がすでに過ぎていれば翌日にする。
    static func dueDate(for spec: ParsedTask.Spec, now: Date, calendar: Calendar = .current) -> Date {
        switch spec {
        case .after(let interval):
            return now.addingTimeInterval(interval)
        case .at(let hour, let minute):
            let today = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: now) ?? now
            if today > now { return today }
            return calendar.date(byAdding: .day, value: 1, to: today) ?? today
        }
    }

    // MARK: - 内部処理

    private static func makeSpec(
        kind: Kind,
        match m: NSTextCheckingResult,
        in ns: NSString,
        now: Date,
        calendar: Calendar
    ) -> ParsedTask.Spec? {
        func int(_ i: Int) -> Int? {
            let r = m.range(at: i)
            guard r.location != NSNotFound else { return nil }
            return Int(ns.substring(with: r))
        }
        func has(_ i: Int) -> Bool { m.range(at: i).location != NSNotFound }

        switch kind {
        case .hours:
            guard let hours = int(1) else { return nil }
            var seconds = hours * 3600
            if has(2) {
                seconds += 1800
            } else if let minutes = int(3) {
                guard minutes < 60 else { return nil }
                seconds += minutes * 60
            }
            return seconds > 0 ? .after(TimeInterval(seconds)) : nil

        case .minutes:
            guard let minutes = int(1) else { return nil }
            let seconds = minutes * 60 + (int(2) ?? 0)
            return seconds > 0 ? .after(TimeInterval(seconds)) : nil

        case .seconds:
            guard let seconds = int(1), seconds > 0 else { return nil }
            return .after(TimeInterval(seconds))

        case .clock:
            let meridiem = has(1) ? ns.substring(with: m.range(at: 1)) : nil
            guard var hour = int(2) else { return nil }
            let minute = has(3) ? 30 : (int(4) ?? 0)
            guard hour <= 24, minute < 60 else { return nil }
            if hour == 24 { hour = 0 }
            if meridiem == "午後", hour < 12 {
                hour += 12
            } else if meridiem == "午前", hour == 12 {
                hour = 0
            } else if meridiem == nil, (1...11).contains(hour) {
                // 「3時」と言われ、午前3時はもう過ぎていて午後3時はこれからなら、午後3時とみなす
                let am = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: now) ?? now
                let pm = calendar.date(bySettingHour: hour + 12, minute: minute, second: 0, of: now) ?? now
                if am <= now && pm > now { hour += 12 }
            }
            return .at(hour: hour, minute: minute)
        }
    }

    /// 全角数字・全角コロン・全角スペースを半角にする（カタカナは変えない）
    static func normalize(_ input: String) -> String {
        var out = String.UnicodeScalarView()
        for scalar in input.unicodeScalars {
            switch scalar.value {
            case 0xFF10...0xFF19:
                out.append(Unicode.Scalar(scalar.value - 0xFF10 + 0x30)!)
            case 0xFF1A:
                out.append(":")
            case 0x3000:
                out.append(" ")
            default:
                out.append(scalar)
            }
        }
        return String(out)
    }

    /// 区切り（、。改行「そして」など）で分け、助詞を落とした言葉の並びにする
    private static func components(_ segment: String, followsTime: Bool) -> [String] {
        var s = segment.trimmingCharacters(in: .whitespaces)
        // 「12時35分に巡回」の「に」
        if followsTime, s.hasPrefix("に") { s.removeFirst() }
        for word in ["それから", "そして"] {
            s = s.replacingOccurrences(of: word, with: "、")
        }
        let separators = CharacterSet(charactersIn: "、，,。．.\n")
        return s.components(separatedBy: separators)
            .map(cleanTitle)
            .filter { !$0.isEmpty }
    }

    static func cleanTitle(_ raw: String) -> String {
        var t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        for particle in ["を", "は", "が", "に"] where t.count > 1 && t.hasSuffix(particle) {
            t.removeLast()
            break
        }
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
