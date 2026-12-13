import XCTest
@testable import MultiTimer

/// どこまでやったか・やりかけの知らせ方・振り返り・テンプレートの数
@MainActor
final class NudgeInsightsTests: XCTestCase {
    private var clock = Date(timeIntervalSince1970: 1_800_000_000)
    private var storage: MemoryStorage!
    private var notifier: RecordingNotifier!
    private var sync: RecordingSync!

    private func makeStore() -> TaskStore {
        storage = MemoryStorage(AppState())
        notifier = RecordingNotifier()
        sync = RecordingSync()
        return TaskStore(storage: storage, notifier: notifier, sync: sync, now: { [unowned self] in self.clock })
    }

    private func nudges() -> [PlannedNotification] {
        notifier.lastPlan.filter { $0.kind == .nudge }
    }

    // MARK: - どこまでやったか

    func testNoteIsTrimmedClearedAndShownInNudge() throws {
        let store = makeStore()
        let task = try store.addOpenTask(title: "点滴確認")
        store.setNote(task.id, "  ルートまで ")
        XCTAssertEqual(store.state.tasks.first?.note, "ルートまで")
        XCTAssertEqual(nudges().first?.title, "やりかけ：点滴確認（ルートまで）")
        store.setNote(task.id, "   ")
        XCTAssertNil(store.state.tasks.first?.note)
    }

    // MARK: - 知らせ方

    func testEscalationNudgesEarlyThenAtInterval() throws {
        let store = makeStore()
        var settings = store.state.settings
        settings.nudgeEscalation = true
        store.updateSettings(settings)
        try store.addOpenTask(title: "記録")
        let fires = nudges().prefix(4).map { $0.fireDate.timeIntervalSince(clock) / 60 }
        XCTAssertEqual(fires, [5, 15, 35, 55])
    }

    func testDefaultNudgeIsStillEvery20Minutes() throws {
        let store = makeStore()
        try store.addOpenTask(title: "記録")
        let fires = nudges().prefix(3).map { $0.fireDate.timeIntervalSince(clock) / 60 }
        XCTAssertEqual(fires, [20, 40, 60])
    }

    func testQuietHoursSkipNudges() {
        var settings = AppSettings()
        settings.nudgeQuietHoursEnabled = true
        settings.nudgeQuietStartHour = 22
        settings.nudgeQuietEndHour = 7
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        let at = { (h: Int) in calendar.date(from: DateComponents(year: 2026, month: 12, day: 12, hour: h))! }
        XCTAssertTrue(NotificationPlanner.isQuiet(at(23), settings: settings, calendar: calendar))
        XCTAssertTrue(NotificationPlanner.isQuiet(at(3), settings: settings, calendar: calendar))
        XCTAssertFalse(NotificationPlanner.isQuiet(at(7), settings: settings, calendar: calendar))
        XCTAssertFalse(NotificationPlanner.isQuiet(at(12), settings: settings, calendar: calendar))

        let now = at(21)
        var task = TaskItem(title: "記録", dueDate: now, createdAt: now)
        task.openEnded = true
        let plan = NotificationPlanner.plan(NotificationPlanner.Input(
            ownTasks: [task], allActiveTasks: [task], settings: settings,
            pauseUntil: nil, sendsResumeSummary: false, sendsMorningSummary: false,
            now: now, calendar: calendar
        ))
        let hours = plan.filter { $0.kind == .nudge }.map { calendar.component(.hour, from: $0.fireDate) }
        XCTAssertFalse(hours.isEmpty)
        XCTAssertTrue(hours.allSatisfy { $0 >= 7 && $0 < 22 }, "\(hours)")
    }

    // MARK: - 振り返り

    func testInsightsCountLateTasksAndOpenHours() throws {
        let store = makeStore()
        let onTime = try store.addTask(title: "検温", dueDate: clock.addingTimeInterval(10 * 60))
        let late = try store.addTask(title: "点滴交換", dueDate: clock.addingTimeInterval(20 * 60))
        let open = try store.addOpenTask(title: "記録")
        clock = clock.addingTimeInterval(12 * 60)
        store.complete(onTime.id)
        clock = clock.addingTimeInterval(30 * 60)
        store.complete(late.id)
        store.complete(open.id)

        let insights = store.insights(at: clock)
        XCTAssertEqual(insights.completed, 3)
        XCTAssertEqual(insights.onTimeRate, 0.5)
        XCTAssertEqual(insights.averageOpenMinutes, 42)
        XCTAssertEqual(insights.lateTitles, [TaskInsights.TitleCount(title: "点滴交換", count: 1)])
        XCTAssertEqual(insights.openByHour.reduce(0, +), 1)
    }

    func testHiddenNamesKeepNoteOutOfNudge() throws {
        let store = makeStore()
        var settings = store.state.settings
        settings.hideTaskNamesOnWatchFace = true
        store.updateSettings(settings)
        let task = try store.addOpenTask(title: "点滴確認")
        store.setNote(task.id, "ルートまで")
        XCTAssertEqual(nudges().first?.title, "やりかけ：点滴確認")
    }

    func testNoLimitOnTemplates() throws {
        let store = makeStore()
        let item = TemplateItem(title: "検温", timing: .after(600))
        for i in 0..<6 { try store.addTemplate(name: "テンプレート\(i)", items: [item]) }
        XCTAssertEqual(store.state.templates.count, 6)
    }

    func testOldStateWithShiftAndNotesStillDecodes() throws {
        let data = Data(#"{"tasks":[],"shift":{"start":0,"end":3600},"notes":[{"text":"x"}],"settings":{"shiftEndReminderMinutes":30}}"#.utf8)
        XCTAssertNoThrow(try JSONDecoder().decode(AppState.self, from: data))
    }

    func testReviewURLIsNoLongerRouted() {
        XCTAssertNil(AppRoute(url: URL(string: "multitimer://review")!))
        XCTAssertEqual(AppRoute(url: URL(string: "multitimer://voice")!), .voice)
    }
}
