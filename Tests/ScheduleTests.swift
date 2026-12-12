import XCTest
@testable import MultiTimer

/// 繰り返し予定の日付計算
final class ScheduleEngineTests: XCTestCase {
    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        c.locale = Locale(identifier: "ja_JP")
        c.firstWeekday = 1
        return c
    }()

    private func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ min: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    private func schedule(_ rule: RepeatRule, start: Date, end: Date? = nil) -> Schedule {
        Schedule(title: "t", start: start, rule: rule, endDate: end, createdAt: start.addingTimeInterval(-3600))
    }

    // 2026-12-12 は土曜日。12月の金曜は 4・11・18・25 日

    func testWeeklyMondayAndFriday() {
        let s = schedule(.weekly(weekdays: [2, 6]), start: date(2026, 12, 14, 9, 0))
        let result = ScheduleEngine.occurrences(of: s, after: date(2026, 12, 13), through: date(2026, 12, 27, 23, 59), calendar: calendar)
        XCTAssertEqual(result, [
            date(2026, 12, 14, 9), date(2026, 12, 18, 9), date(2026, 12, 21, 9), date(2026, 12, 25, 9),
        ])
    }

    func testSecondFridayOfMonth() {
        let s = schedule(.monthlyWeekday(ordinal: 2, weekday: 6), start: date(2026, 12, 1, 17, 30))
        let result = ScheduleEngine.occurrences(of: s, after: date(2026, 12, 1), through: date(2027, 2, 28), calendar: calendar)
        XCTAssertEqual(result, [date(2026, 12, 11, 17, 30), date(2027, 1, 8, 17, 30), date(2027, 2, 12, 17, 30)])
    }

    func testLastFridayOfMonth() {
        let s = schedule(.monthlyWeekday(ordinal: RepeatRule.lastOrdinal, weekday: 6), start: date(2026, 12, 1, 10))
        let result = ScheduleEngine.occurrences(of: s, after: date(2026, 12, 1), through: date(2027, 2, 28), calendar: calendar)
        XCTAssertEqual(result, [date(2026, 12, 25, 10), date(2027, 1, 29, 10), date(2027, 2, 26, 10)])
    }

    func testMonthlyThirtyFirstSkipsShortMonths() {
        let s = schedule(.monthlyDay(day: 31), start: date(2027, 1, 31, 8))
        XCTAssertEqual(ScheduleEngine.nextOccurrence(of: s, after: date(2027, 1, 31, 9), calendar: calendar), date(2027, 3, 31, 8))
    }

    func testEndDateStopsRepeating() {
        let s = schedule(.daily, start: date(2026, 12, 14, 9), end: date(2026, 12, 16))
        let result = ScheduleEngine.occurrences(of: s, after: date(2026, 12, 13), through: date(2026, 12, 31), calendar: calendar)
        XCTAssertEqual(result.count, 3)
        XCTAssertNil(ScheduleEngine.nextOccurrence(of: s, after: date(2026, 12, 16, 10), calendar: calendar))
    }

    func testNothingBeforeStart() {
        let s = schedule(.daily, start: date(2026, 12, 20, 9))
        XCTAssertEqual(ScheduleEngine.nextOccurrence(of: s, after: date(2026, 12, 12), calendar: calendar), date(2026, 12, 20, 9))
    }

    func testDescriptions() {
        XCTAssertEqual(ScheduleEngine.describe(.weekly(weekdays: [6, 2])), "毎週 月・金")
        XCTAssertEqual(ScheduleEngine.describe(.monthlyWeekday(ordinal: 2, weekday: 6)), "毎月 第2金曜日")
        XCTAssertEqual(ScheduleEngine.describe(.monthlyWeekday(ordinal: RepeatRule.lastOrdinal, weekday: 1)), "毎月 最終日曜日")
        XCTAssertEqual(ScheduleEngine.describe(.monthlyDay(day: 15)), "毎月 15日")
    }

    func testOccurrenceIDIsStable() {
        let id = UUID()
        let d = date(2026, 12, 18, 9)
        XCTAssertEqual(Schedule.occurrenceID(scheduleID: id, date: d), Schedule.occurrenceID(scheduleID: id, date: d))
        XCTAssertNotEqual(Schedule.occurrenceID(scheduleID: id, date: d),
                          Schedule.occurrenceID(scheduleID: id, date: d.addingTimeInterval(7 * 24 * 3600)))
    }
}

/// 繰り返し予定とタスク管理のつながり
@MainActor
final class ScheduleStoreTests: XCTestCase {
    private var clock = Date(timeIntervalSince1970: 1_800_000_000)
    private var storage: MemoryStorage!

    private func makeStore(pro: Bool = true) -> TaskStore {
        var state = AppState()
        state.isPro = pro
        storage = MemoryStorage(state)
        return TaskStore(storage: storage, now: { [unowned self] in self.clock })
    }

    private func scheduledTasks(_ store: TaskStore) -> [TaskItem] {
        store.state.tasks.filter { $0.scheduleID != nil }.sorted { $0.dueDate < $1.dueDate }
    }

    func testRepeatingIsProOnly() {
        let store = makeStore(pro: false)
        XCTAssertThrowsError(try store.addSchedule(title: "物品請求", start: clock.addingTimeInterval(3600), rule: .daily)) {
            XCTAssertEqual($0 as? TaskError, .proOnly)
        }
    }

    func testOneOffFutureTaskIsAllowedOnFreePlan() throws {
        let store = makeStore(pro: false)
        let nextWeek = clock.addingTimeInterval(7 * 24 * 3600)
        try store.addTask(title: "委員会", dueDate: nextWeek)
        XCTAssertEqual(store.activeTasks.first?.dueDate, nextWeek)
    }

    func testWeeklyWithoutWeekdaysIsRejected() {
        let store = makeStore()
        XCTAssertThrowsError(try store.addSchedule(title: "x", start: clock, rule: .weekly(weekdays: []))) {
            XCTAssertEqual($0 as? TaskError, .invalidRepeat)
        }
    }

    func testCreatesOnlyTheNextOccurrence() throws {
        let store = makeStore()
        try store.addSchedule(title: "体重測定", start: clock.addingTimeInterval(3600), rule: .daily)
        XCTAssertEqual(scheduledTasks(store).count, 1)
        XCTAssertEqual(scheduledTasks(store).first?.dueDate, clock.addingTimeInterval(3600))

        // 何度更新しても二重にならない
        store.refresh()
        store.refresh()
        XCTAssertEqual(scheduledTasks(store).count, 1)
    }

    func testNextOccurrenceAppearsAfterTimePasses() throws {
        let store = makeStore()
        try store.addSchedule(title: "体重測定", start: clock.addingTimeInterval(3600), rule: .daily)
        // 1 回目の時刻を過ぎた → 1 回目は時間切れで残り、2 回目が作られる
        clock = clock.addingTimeInterval(2 * 3600)
        store.refresh()
        let tasks = scheduledTasks(store)
        XCTAssertEqual(tasks.count, 2)
        XCTAssertTrue(tasks[0].isOverdue(at: clock))
        XCTAssertGreaterThan(tasks[1].dueDate, clock)
    }

    func testMissedDaysAreLimitedToThree() throws {
        let store = makeStore()
        try store.addSchedule(title: "体重測定", start: clock.addingTimeInterval(3600), rule: .daily)
        // 10 日間アプリを開かなかった
        clock = clock.addingTimeInterval(10 * 24 * 3600)
        store.refresh()
        let overdue = scheduledTasks(store).filter { $0.isOverdue(at: clock) }
        // 1 回目（作成時に作り済み）＋ 直近 3 日分
        XCTAssertLessThanOrEqual(overdue.count, 4)
        XCTAssertEqual(scheduledTasks(store).filter { $0.dueDate > clock }.count, 1)
    }

    func testStoppingCancelsFutureOccurrence() throws {
        let store = makeStore()
        let schedule = try store.addSchedule(title: "体重測定", start: clock.addingTimeInterval(3600), rule: .daily)
        store.stopSchedule(schedule.id)
        XCTAssertTrue(store.activeSchedules.isEmpty)
        XCTAssertTrue(scheduledTasks(store).allSatisfy { $0.status == .cancelled })
        clock = clock.addingTimeInterval(3 * 24 * 3600)
        store.refresh()
        XCTAssertTrue(store.activeTasks.isEmpty)
    }

    func testCalendarShowsPlannedOccurrences() throws {
        let store = makeStore()
        try store.addSchedule(title: "体重測定", start: clock.addingTimeInterval(3600), rule: .daily)
        let inThreeDays = clock.addingTimeInterval(3 * 24 * 3600 + 3600)
        let items = store.calendarItems(on: inThreeDays)
        XCTAssertEqual(items.map(\.title), ["体重測定"])
        XCTAssertTrue(items[0].isRepeating)
    }

    func testMergeDoesNotDuplicateOccurrences() throws {
        let store = makeStore()
        try store.addSchedule(title: "体重測定", start: clock.addingTimeInterval(3600), rule: .daily)
        var other = store.state
        other.merge(store.state)
        XCTAssertEqual(other.tasks.count, store.state.tasks.count)
    }
}
