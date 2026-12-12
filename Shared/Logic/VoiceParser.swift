import Foundation

/// 音声（または文字）で入力された 1 件分の認識結果
struct ParsedTask: Equatable, Sendable {
    enum Spec: Equatable, Sendable {
        /// 今から ○秒後
        case after(TimeInterval)
        /// ○時○分（24 時間表記）。今日、過ぎていれば明日
        case at(hour: Int, minute: Int)
        /// 日付まで決まった日時（「明日の午前10時」「12月25日の午後2時」）
        case on(Date)
        /// 時間を決めない「やりかけ」（「点滴確認」とだけ言ったとき）
        case open
    }

    var title: String
    var spec: Spec
    var dueDate: Date
    /// 年・午前午後・時刻などを推測で補った。登録前に利用者に確かめてもらう
    var needsConfirmation = false
    /// 何を推測したか（「時刻の指定がないため 9:00 にしました」など）
    var note: String?

    /// 「30分後」「12:35」など、画面に出す認識結果
    var specText: String {
        switch spec {
        case .after(let interval):
            return DurationFormatter.text(interval) + "後"
        case .at(let hour, let minute):
            return String(format: "%d:%02d", hour, minute)
        case .on(let date):
            return DurationFormatter.dayClock(date)
        case .open:
            return "やりかけ（時間なし）"
        }
    }
}

/// 「点滴確認、30分後」「12時35分に巡回」「訪室5分後、授乳確認3時間後」のような日本語を
/// タスク名と時間の組に分ける。1 回の入力に複数のタスクを含めてよい（音声一括登録）。
enum VoiceParser {
    static let defaultTitle = "タスク"

    private enum Kind { case date, hours, clock, minutes, seconds }

    /// 見つけた時間表現 1 つ分
    private struct Token {
        var spec: ParsedTask.Spec
        var needsConfirmation = false
        var note: String?
    }

    /// 日付（＋時刻）。「12月25日の午後2時」「明日の午前10時」「来週の月曜日、午前9時」「3日後」
    private static let datePattern = #"(?:(?:(?<y>\d{4})年)?(?<mo>\d{1,2})月(?<d>\d{1,2})日|(?<rel>今日|きょう|本日|明後日|あさって|明日|あした|あす)|(?<wk>再来週|来週|今週)?の?(?<wd>[日月火水木金土])曜日?|来月の?(?<nmd>\d{1,2})日|(?<nd>\d{1,3})日後)"#
        + #"(?:\s*(?:の|に)?\s*[、,]?\s*(?:(?<mer>午前|午後|朝|夕方|夜)\s*)?(?<h>\d{1,2})\s*(?:時(?!間)|:)\s*(?:(?<half>半)|(?<mi>\d{1,2})\s*分?)?)?"#

    // 並び順に意味がある：日付を最初に、「3時間」を時刻と取り違えないよう時間指定を時刻より先に試す
    private static let patterns: [(Kind, NSRegularExpression)] = [
        (.date, regex(datePattern)),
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
        var tokens: [(range: NSRange, token: Token)] = []
        var index = 0
        while index < ns.length {
            let searchRange = NSRange(location: index, length: ns.length - index)
            var found: (range: NSRange, token: Token)?
            for (kind, re) in patterns {
                guard let match = re.firstMatch(in: text, options: [.anchored], range: searchRange),
                      match.range.length > 0,
                      let token = makeToken(kind: kind, match: match, in: ns, now: now, calendar: calendar)
                else { continue }
                found = (match.range, token)
                break
            }
            if let found {
                tokens.append(found)
                index = found.range.location + found.range.length
            } else {
                index += 1
            }
        }
        // 時間の言葉がなければ、言ったこと全部を「やりかけ」にする（「点滴確認、訪室」なら 2 件）
        guard !tokens.isEmpty else {
            return components(text, followsTime: false).map {
                ParsedTask(title: $0, spec: .open, dueDate: now)
            }
        }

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
                spec: token.token.spec,
                dueDate: dueDate(for: token.token.spec, now: now, calendar: calendar),
                needsConfirmation: token.token.needsConfirmation,
                note: token.token.note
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
        case .on(let date):
            return date
        case .open:
            return now
        }
    }

    // MARK: - 内部処理

    private static func makeToken(
        kind: Kind,
        match m: NSTextCheckingResult,
        in ns: NSString,
        now: Date,
        calendar: Calendar
    ) -> Token? {
        if kind == .date {
            return makeDateToken(match: m, in: ns, now: now, calendar: calendar)
        }
        return makeSpec(kind: kind, match: m, in: ns, now: now, calendar: calendar).map { Token(spec: $0) }
    }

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

        case .date:
            return nil
        }
    }

    /// 日付つきの表現を日時にする。推測で補ったところがあれば確認を求める。
    private static func makeDateToken(
        match m: NSTextCheckingResult,
        in ns: NSString,
        now: Date,
        calendar: Calendar
    ) -> Token? {
        func text(_ name: String) -> String? {
            let r = m.range(withName: name)
            guard r.location != NSNotFound else { return nil }
            return ns.substring(with: r)
        }
        func int(_ name: String) -> Int? { text(name).flatMap { Int($0) } }

        let today = calendar.startOfDay(for: now)
        func addDays(_ n: Int, to date: Date) -> Date { calendar.date(byAdding: .day, value: n, to: date) ?? date }

        var notes: [String] = []
        var confirm = false
        var day: Date
        var isToday = false
        var rollYearIfPast = false
        var rollWeekIfPast = false
        var keepNowTime = false

        if let month = int("mo"), let dayOfMonth = int("d") {
            let year = int("y") ?? calendar.component(.year, from: now)
            var c = DateComponents(year: year, month: month, day: dayOfMonth)
            c.calendar = calendar
            guard c.isValidDate(in: calendar), let date = calendar.date(from: c) else { return nil }
            day = date
            rollYearIfPast = int("y") == nil
        } else if let rel = text("rel") {
            switch rel {
            case "明後日", "あさって": day = addDays(2, to: today)
            case "明日", "あした", "あす": day = addDays(1, to: today)
            default: day = today; isToday = true
            }
        } else if let wdText = text("wd"), let index = ScheduleEngine.weekdaySymbols.firstIndex(of: wdText) {
            let target = index + 1 // 1=日曜 … 7=土曜
            let todayWeekday = calendar.component(.weekday, from: today)
            switch text("wk") {
            case let prefix?:
                // 週は月曜はじまりで数える（「来週の月曜日」＝次の週の月曜）
                let sinceMonday = (todayWeekday + 5) % 7
                let monday = addDays(-sinceMonday, to: today)
                let weeks = prefix == "再来週" ? 2 : prefix == "来週" ? 1 : 0
                day = addDays(weeks * 7 + (target + 5) % 7, to: monday)
                rollWeekIfPast = prefix == "今週"
            case nil:
                day = addDays((target - todayWeekday + 7) % 7, to: today)
                rollWeekIfPast = true
            }
            isToday = calendar.isDate(day, inSameDayAs: today)
        } else if let dayOfMonth = int("nmd") {
            guard let nextMonth = calendar.date(byAdding: .month, value: 1, to: today) else { return nil }
            var c = calendar.dateComponents([.year, .month], from: nextMonth)
            c.day = dayOfMonth
            c.calendar = calendar
            guard c.isValidDate(in: calendar), let date = calendar.date(from: c) else { return nil }
            day = date
        } else if let n = int("nd"), n > 0 {
            day = addDays(n, to: today)
            keepNowTime = true
        } else {
            return nil
        }

        // 時刻
        var hour: Int
        var minute: Int
        if let h = int("h") {
            hour = h
            minute = text("half") != nil ? 30 : (int("mi") ?? 0)
            guard hour <= 24, minute < 60 else { return nil }
            if hour == 24 { hour = 0 }
            switch text("mer") {
            case "午後", "夕方", "夜":
                if hour < 12 { hour += 12 }
            case "午前", "朝":
                if hour == 12 { hour = 0 }
            default:
                if (1...11).contains(hour) {
                    if isToday {
                        // 今日なら「時刻だけ」のときと同じ考え方（午前が過ぎていて午後がこれからなら午後）
                        let am = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: now) ?? now
                        let pm = calendar.date(bySettingHour: hour + 12, minute: minute, second: 0, of: now) ?? now
                        if am <= now && pm > now { hour += 12 }
                    } else {
                        // 午前・午後の指定がない。1〜6 時は午後、7〜11 時は午前とみなし、確認してもらう
                        if hour <= 6 { hour += 12 }
                        confirm = true
                        notes.append(hour >= 12 ? "午後\(hour - 12)時として読み取りました" : "午前\(hour)時として読み取りました")
                    }
                }
            }
        } else if keepNowTime {
            let c = calendar.dateComponents([.hour, .minute], from: now)
            hour = c.hour ?? 9
            minute = c.minute ?? 0
            confirm = true
            notes.append("時刻の指定がないため、いまと同じ時刻にしました")
        } else {
            hour = 9
            minute = 0
            confirm = true
            notes.append("時刻の指定がないため 9:00 にしました")
        }

        guard var date = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day) else { return nil }
        if date <= now {
            if rollYearIfPast, let next = calendar.date(byAdding: .year, value: 1, to: date) {
                date = next
                confirm = true
                notes.append("今年の日付は過ぎているため、\(calendar.component(.year, from: next))年として読み取りました")
            } else if rollWeekIfPast {
                date = addDays(7, to: date)
            }
        }
        return Token(spec: .on(date), needsConfirmation: confirm, note: notes.isEmpty ? nil : notes.joined(separator: "。"))
    }

    /// 全角数字・全角コロン・全角スペースを半角にし、単位の前の漢数字を数字にする（カタカナは変えない）
    static func normalize(_ input: String) -> String {
        convertKanjiNumbers(normalizeWidth(input))
    }

    private static let kanjiNumberRegex = regex(#"[〇零一二三四五六七八九十百千]+(?=[年月日時分秒])"#)

    /// 「十二月二十五日」「三十分後」「二時半」の漢数字を数字にする。
    /// 単位（年月日時分秒）の直前だけを変えるので、「一般」「二人」などの言葉はそのまま。
    static func convertKanjiNumbers(_ text: String) -> String {
        let ns = text as NSString
        var result = ""
        var cursor = 0
        for match in kanjiNumberRegex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            result += ns.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
            let kanji = ns.substring(with: match.range)
            result += kanjiValue(kanji).map(String.init) ?? kanji
            cursor = match.range.location + match.range.length
        }
        result += ns.substring(from: cursor)
        return result
    }

    /// 「二十五」→25、「二〇二七」→2027、「十」→10
    static func kanjiValue(_ kanji: String) -> Int? {
        let digits: [Character: Int] = ["〇": 0, "零": 0, "一": 1, "二": 2, "三": 3, "四": 4, "五": 5, "六": 6, "七": 7, "八": 8, "九": 9]
        let units: [Character: Int] = ["十": 10, "百": 100, "千": 1000]
        if !kanji.contains(where: { units[$0] != nil }) {
            // 位取りの字がなければ、1 字ずつ並べた数（二〇二七）
            var value = 0
            for ch in kanji {
                guard let d = digits[ch] else { return nil }
                value = value * 10 + d
            }
            return value
        }
        var total = 0
        var current = 0
        for ch in kanji {
            if let d = digits[ch] {
                current = d
            } else if let unit = units[ch] {
                total += (current == 0 ? 1 : current) * unit
                current = 0
            } else {
                return nil
            }
        }
        return total + current
    }

    /// 全角数字・全角コロン・全角スペースを半角にする
    static func normalizeWidth(_ input: String) -> String {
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
