import XCTest
@testable import MultiTimer

final class VoiceParserTests: XCTestCase {
    private var calendar: Calendar!
    /// 2026-12-12 10:24（日本時間）
    private var now: Date!

    override func setUp() {
        super.setUp()
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        calendar = cal
        now = cal.date(from: DateComponents(year: 2026, month: 12, day: 12, hour: 10, minute: 24))!
    }

    private func parse(_ text: String) -> [ParsedTask] {
        VoiceParser.parse(text, now: now, calendar: calendar)
    }

    private func at(day: Int = 12, _ hour: Int, _ minute: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    func testTitleThenMinutes() {
        let result = parse("点滴確認、30分後")
        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result.first?.title, "点滴確認")
        XCTAssertEqual(result.first?.spec, .after(30 * 60))
        XCTAssertEqual(result.first?.dueDate, now.addingTimeInterval(30 * 60))
        XCTAssertEqual(result.first?.specText, "30分後")
    }

    func testMinutesWithoutSeparator() {
        let result = parse("訪室5分")
        XCTAssertEqual(result.map(\.title), ["訪室"])
        XCTAssertEqual(result.first?.spec, .after(5 * 60))
    }

    func testHours() {
        XCTAssertEqual(parse("授乳確認3時間").first?.spec, .after(3 * 3600))
        XCTAssertEqual(parse("休憩1時間半").first?.spec, .after(90 * 60))
        XCTAssertEqual(parse("休憩1時間30分後").first?.spec, .after(90 * 60))
    }

    func testSeconds() {
        XCTAssertEqual(parse("うがい90秒").first?.spec, .after(90))
        XCTAssertEqual(parse("体操1分30秒").first?.spec, .after(90))
    }

    func testClockTimeBeforeTitle() {
        let result = parse("12時35分に巡回")
        XCTAssertEqual(result.map(\.title), ["巡回"])
        XCTAssertEqual(result.first?.spec, .at(hour: 12, minute: 35))
        XCTAssertEqual(result.first?.dueDate, at(12, 35))
    }

    func testColonClock() {
        let result = parse("巡回 12:35")
        XCTAssertEqual(result.first?.title, "巡回")
        XCTAssertEqual(result.first?.dueDate, at(12, 35))
    }

    func testHourWithoutMeridiemPrefersAfternoonWhenMorningPassed() {
        // いま 10:24。「3時」は 15:00 とみなす
        let result = parse("3時に回診")
        XCTAssertEqual(result.first?.title, "回診")
        XCTAssertEqual(result.first?.dueDate, at(15, 0))
    }

    func testPassedMorningTimeRollsToTomorrow() {
        let result = parse("午前9時 申し送り")
        XCTAssertEqual(result.first?.title, "申し送り")
        XCTAssertEqual(result.first?.dueDate, at(day: 13, 9, 0))
    }

    func testAfternoonPrefixAndHalf() {
        XCTAssertEqual(parse("午後2時半 カンファレンス").first?.dueDate, at(14, 30))
    }

    func testMultipleTasksInOneSentence() {
        let result = parse("点滴確認30分後、訪室5分後、12時35分に巡回")
        XCTAssertEqual(result.map(\.title), ["点滴確認", "訪室", "巡回"])
        XCTAssertEqual(result.map(\.spec), [.after(1800), .after(300), .at(hour: 12, minute: 35)])
    }

    func testTimeFirstThenTitlesSeparatedByComma() {
        let result = parse("30分後に点滴確認、訪室5分後")
        XCTAssertEqual(result.map(\.title), ["点滴確認", "訪室"])
    }

    func testFullWidthDigits() {
        let result = parse("１０分 カップ麺")
        XCTAssertEqual(result.first?.title, "カップ麺")
        XCTAssertEqual(result.first?.spec, .after(600))
    }

    func testNoTimeBecomesOpenTask() {
        let result = parse("点滴確認")
        XCTAssertEqual(result.map(\.title), ["点滴確認"])
        XCTAssertEqual(result.first?.spec, .open)
        XCTAssertEqual(parse("点滴確認、訪室").map(\.title), ["点滴確認", "訪室"])
        XCTAssertTrue(parse("").isEmpty)
        XCTAssertTrue(parse("、").isEmpty)
    }

    func testMissingTitleUsesDefault() {
        XCTAssertEqual(parse("5分後").first?.title, VoiceParser.defaultTitle)
    }

    func testKatakanaIsKept() {
        XCTAssertEqual(parse("カップ麺3分").first?.title, "カップ麺")
    }
}

/// 日付つきの音声登録（2026-12-12 土曜 10:24 を「いま」とする）
final class VoiceParserDateTests: XCTestCase {
    private var calendar: Calendar!
    private var now: Date!

    override func setUp() {
        super.setUp()
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        calendar = cal
        now = cal.date(from: DateComponents(year: 2026, month: 12, day: 12, hour: 10, minute: 24))!
    }

    private func parse(_ text: String) -> [ParsedTask] {
        VoiceParser.parse(text, now: now, calendar: calendar)
    }

    private func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int, _ min: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    func testTodayAfternoon() {
        let r = parse("今日の午後3時に打ち合わせ")
        XCTAssertEqual(r.map(\.title), ["打ち合わせ"])
        XCTAssertEqual(r.first?.dueDate, date(2026, 12, 12, 15))
        XCTAssertEqual(r.first?.needsConfirmation, false)
    }

    func testTomorrowMorning() {
        let r = parse("明日の午前10時に歯医者")
        XCTAssertEqual(r.map(\.title), ["歯医者"])
        XCTAssertEqual(r.first?.dueDate, date(2026, 12, 13, 10))
        XCTAssertEqual(r.first?.needsConfirmation, false)
    }

    func testMonthDay() {
        let r = parse("12月25日の午後2時に会議")
        XCTAssertEqual(r.map(\.title), ["会議"])
        XCTAssertEqual(r.first?.dueDate, date(2026, 12, 25, 14))
    }

    func testNextWeekMonday() {
        // 2026-12-12 は土曜。来週（月曜はじまり）の月曜は 12/14
        let r = parse("来週の月曜日、午前9時に打ち合わせ")
        XCTAssertEqual(r.map(\.title), ["打ち合わせ"])
        XCTAssertEqual(r.first?.dueDate, date(2026, 12, 14, 9))
    }

    func testPastMonthDayMovesToNextYearAndAsks() {
        let r = parse("1月15日の18時に食事会")
        XCTAssertEqual(r.map(\.title), ["食事会"])
        XCTAssertEqual(r.first?.dueDate, date(2027, 1, 15, 18))
        XCTAssertEqual(r.first?.needsConfirmation, true)
    }

    func testDayAfterTomorrowWithoutMeridiemAsks() {
        let r = parse("明後日の3時に面談")
        XCTAssertEqual(r.first?.dueDate, date(2026, 12, 14, 15))
        XCTAssertEqual(r.first?.needsConfirmation, true)
    }

    func testDateWithoutTimeAsks() {
        let r = parse("明日 歯医者")
        XCTAssertEqual(r.first?.title, "歯医者")
        XCTAssertEqual(r.first?.dueDate, date(2026, 12, 13, 9))
        XCTAssertEqual(r.first?.needsConfirmation, true)
    }

    func testWeekdayAlone() {
        // 今日は土曜。「水曜日の13時」は 12/16
        XCTAssertEqual(parse("水曜日の13時に委員会").first?.dueDate, date(2026, 12, 16, 13))
    }

    func testNextMonthDay() {
        XCTAssertEqual(parse("来月5日の午後1時に研修").first?.dueDate, date(2027, 1, 5, 13))
    }

    func testKanjiNumbers() {
        XCTAssertEqual(parse("点滴確認、三十分後").first?.spec, .after(30 * 60))
        XCTAssertEqual(parse("十二月二十五日の午後二時に会議").first?.dueDate, date(2026, 12, 25, 14))
        XCTAssertEqual(VoiceParser.kanjiValue("二〇二七"), 2027)
        XCTAssertEqual(VoiceParser.kanjiValue("十"), 10)
    }

    func testKanjiWordsAreKept() {
        XCTAssertEqual(parse("一般病棟の巡回、5分後").first?.title, "一般病棟の巡回")
    }

    func testRelativeAndDateTogether() {
        let r = parse("カップラーメン、3分、明日の午前10時に歯医者")
        XCTAssertEqual(r.map(\.title), ["カップラーメン", "歯医者"])
        XCTAssertEqual(r.first?.spec, .after(180))
    }
}
