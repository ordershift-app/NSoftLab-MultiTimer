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

    func testNoTimeReturnsEmpty() {
        XCTAssertTrue(parse("ただのメモ").isEmpty)
        XCTAssertTrue(parse("").isEmpty)
    }

    func testMissingTitleUsesDefault() {
        XCTAssertEqual(parse("5分後").first?.title, VoiceParser.defaultTitle)
    }

    func testKatakanaIsKept() {
        XCTAssertEqual(parse("カップ麺3分").first?.title, "カップ麺")
    }
}
