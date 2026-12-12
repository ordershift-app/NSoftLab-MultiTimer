import XCTest
@testable import MultiTimer

/// 勤務・申し送り前の一覧・どこまでやったか・知らせ方・振り返り
@MainActor
final class ShiftReviewTests: XCTestCase {
    private var clock = Date(timeIntervalSince1970: 1_800_000_000)
    private var storage: MemoryStorage!
    private var notifier: RecordingNotifier!
    private var sync: RecordingSync!

    private func makeStore(pro: Bool = false) -> TaskStore {
        var state = AppState()
        state.isPro = pro
        storage = MemoryStorage(state)
        notifier = RecordingNotifier()
        sync = RecordingSync()
        return TaskStore(storage: storage, notifier: notifier, sync: sync, now: { [unowned self] in self.clock })
    }

    private func nudges() -> [PlannedNotification] {
        notifier.lastPlan.filter { $0.kind == .nudge }
    }

    // MARK: - 勤務

    func testShiftEndReminderIsScheduledBeforeEnd() throws {
        let store = makeStore()
        try store.addOpenTask(title: "記録")
        store.startShift(end: clock.addingTimeInterval(8 * 3600))
        XCTAssertNotNil(store.activeShift())
        let reminders = notifier.lastPlan.filter { $0.kind == .shiftEnd }
        XCTAssertEqual(reminders.count, 1)
        XCTAssertEqual(reminders.first?.fireDate, clock.addingTimeInterval(8 * 3600 - 30 * 60), "既定は 30 分前")
        XCTAssertEqual(reminders.first?.body.contains("1件"), true)
        XCTAssertEqual(sync.sent.last?.shift?.end, clock.addingTimeInterval(8 * 3600), "勤務はもう一方の端末にも送る")
    }

    func testShiftReminderCanBeTurnedOff() {
        let store = makeStore()
        var settings = store.state.settings
        settings.shiftEndReminderMinutes = 0
        store.updateSettings(settings)
        store.startShift(end: clock.addingTimeInterval(8 * 3600))
        XCTAssertTrue(notifier.lastPlan.filter { $0.kind == .shiftEnd }.isEmpty)
    }

    func testEndShiftCancelsReminder() {
        let store = makeStore()
        store.startShift(end: clock.addingTimeInterval(8 * 3600))
        store.endShift()
        XCTAssertNil(store.activeShift())
        XCTAssertTrue(notifier.lastPlan.filter { $0.kind == .shiftEnd }.isEmpty)
    }

    func testNudgesStopAtShiftEnd() throws {
        let store = makeStore()
        try store.addOpenTask(title: "記録")
        store.startShift(end: clock.addingTimeInterval(60 * 60))
        let fires = nudges().map(\.fireDate)
        XCTAssertEqual(fires, [20, 40, 60].map { clock.addingTimeInterval(Double($0) * 60) },
                       "勤務の終わりより後は鳴らさない")
    }

    func testShiftFromOtherDeviceIsMergedButReminderOnlyOnStartingDevice() {
        let store = makeStore()
        var remote = store.state
        var shift = ShiftSession(start: clock, end: clock.addingTimeInterval(8 * 3600))
        shift.origin = DeviceKind.current == .phone ? .watch : .phone
        remote.shift = shift
        remote.shiftUpdatedAt = clock
        store.receive(remote)
        XCTAssertNotNil(store.activeShift())
        XCTAssertTrue(notifier.lastPlan.filter { $0.kind == .shiftEnd }.isEmpty, "知らせは始めた端末だけ")
    }

    func testForgottenShiftEndsAutomatically() {
        let store = makeStore()
        store.startShift(end: clock.addingTimeInterval(8 * 3600))
        clock = clock.addingTimeInterval(10 * 3600 + 1)
        XCTAssertNil(store.activeShift(), "終わる予定から 2 時間で勤務外とみなす")
    }

    // MARK: - 申し送り前の一覧

    func testReviewListsDoneRemainingAndUpcoming() throws {
        let store = makeStore(pro: true)
        store.startShift(end: clock.addingTimeInterval(8 * 3600))
        let done = try store.addTask(title: "検温", dueDate: clock.addingTimeInterval(10 * 60))
        try store.addTask(title: "点滴交換", dueDate: clock.addingTimeInterval(30 * 60))
        try store.addTask(title: "夕の配薬", dueDate: clock.addingTimeInterval(5 * 3600))
        try store.addOpenTask(title: "記録")
        clock = clock.addingTimeInterval(15 * 60)
        store.complete(done.id)
        clock = clock.addingTimeInterval(30 * 60)

        let review = store.shiftReview(at: clock)
        XCTAssertTrue(review.isShift)
        XCTAssertEqual(review.done.map(\.title), ["検温"])
        XCTAssertEqual(Set(review.remaining.map(\.title)), ["点滴交換", "記録"])
        XCTAssertEqual(review.upcoming.map(\.title), ["夕の配薬"])
    }

    func testReviewWithoutShiftStartsAtMidnight() throws {
        let store = makeStore()
        let calendar = Calendar.current
        let review = store.shiftReview(at: clock, calendar: calendar)
        XCTAssertFalse(review.isShift)
        XCTAssertEqual(review.since, calendar.startOfDay(for: clock))
    }

    func testHandoverTextIncludesNotes() throws {
        let store = makeStore()
        let task = try store.addOpenTask(title: "点滴確認")
        store.setNote(task.id, "  ルートまで確認済み ")
        let text = store.shiftReview(at: clock).handoverText(now: clock)
        XCTAssertTrue(text.contains("・点滴確認（ルートまで確認済み） やりかけ"), text)
        XCTAssertTrue(text.contains("■ やったこと（0件）"))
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
        let store = makeStore(pro: true)
        XCTAssertTrue(store.limits.allowsInsights)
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

    func testInsightsArePaidOnly() {
        XCTAssertFalse(makeStore(pro: false).limits.allowsInsights)
    }

    func testReviewRouteURL() {
        XCTAssertEqual(AppRoute(url: URL(string: "multitimer://review")!), .review)
        XCTAssertEqual(AppRoute.review.url.absoluteString, "multitimer://review")
    }

    // MARK: - 勤務中のメモ

    func testNotesAppearInReviewAndHandoverText() throws {
        let store = makeStore()
        store.startShift(end: clock.addingTimeInterval(8 * 3600))
        clock = clock.addingTimeInterval(10 * 60)
        store.addNote("  夕食は半量 ")
        clock = clock.addingTimeInterval(10 * 60)
        store.addNote("医師に報告済み")
        XCTAssertNil(store.addNote("   "), "空のメモは残さない")

        let review = store.shiftReview(at: clock)
        XCTAssertEqual(review.notes.map(\.text), ["夕食は半量", "医師に報告済み"])
        let text = review.handoverText(now: clock)
        XCTAssertTrue(text.contains("■ メモ（2件）"), text)
        XCTAssertTrue(text.contains("夕食は半量"))
        XCTAssertEqual(sync.sent.last?.notes.count, 2, "メモはもう一方の端末にも送る")
    }

    func testEditAndDeleteNote() throws {
        let store = makeStore()
        let note = try XCTUnwrap(store.addNote("血糖 測定"))
        clock = clock.addingTimeInterval(60)
        store.updateNote(note.id, text: "血糖 再測定")
        XCTAssertEqual(store.shiftReview(at: clock).notes.first?.text, "血糖 再測定")
        store.deleteNote(note.id)
        XCTAssertTrue(store.shiftReview(at: clock).notes.isEmpty)
        XCTAssertEqual(store.state.notes.first?.deleted, true, "同期のため印を残す")
        clock = clock.addingTimeInterval(25 * 3600)
        store.refresh()
        XCTAssertTrue(store.state.notes.isEmpty, "1 日たったら印も消す")
    }

    func testNotesMergeFromOtherDevice() {
        let store = makeStore()
        var remote = store.state
        remote.notes = [ShiftNote(text: "Watch で残したメモ", createdAt: clock)]
        store.receive(remote)
        XCTAssertEqual(store.shiftReview(at: clock).notes.map(\.text), ["Watch で残したメモ"])
    }

    func testFreePlanKeepsNotesFor7Days() {
        let store = makeStore()
        store.addNote("古いメモ")
        clock = clock.addingTimeInterval(8 * 24 * 3600)
        store.refresh()
        XCTAssertTrue(store.historyNotes.isEmpty)
        clock = clock.addingTimeInterval(90 * 24 * 3600)
        store.refresh()
        XCTAssertTrue(store.state.notes.isEmpty)
    }

    // MARK: - 勤務の終わりの扱い

    func testHandOverRemovesFromRemainingButKeepsRecord() throws {
        let store = makeStore()
        store.startShift(end: clock.addingTimeInterval(8 * 3600))
        let task = try store.addOpenTask(title: "家族へ連絡")
        store.handOver(task.id)
        let review = store.shiftReview(at: clock)
        XCTAssertTrue(review.remaining.isEmpty)
        XCTAssertTrue(review.cancelled.isEmpty, "取り消しとは分ける")
        XCTAssertEqual(review.handedOver.map(\.title), ["家族へ連絡"])
        XCTAssertTrue(review.handoverText(now: clock).contains("■ 申し送ったこと（1件）"))
        XCTAssertTrue(nudges().isEmpty)
        XCTAssertNotNil(store.currentUndo(at: clock), "申し送りも取り消せる")
    }

    func testEndShiftCarryOverKeepsTasksButStopsNudgesUntilNextShift() throws {
        let store = makeStore()
        store.startShift(end: clock.addingTimeInterval(8 * 3600))
        try store.addOpenTask(title: "記録")
        store.endShift(remaining: .carryOver)
        XCTAssertEqual(store.activeTasks.count, 1, "持ち越しても消さない")
        XCTAssertEqual(store.activeTasks.first?.isCarriedOver, true)
        XCTAssertTrue(nudges().isEmpty, "勤務外は知らせない")

        clock = clock.addingTimeInterval(16 * 3600)
        store.startShift(end: clock.addingTimeInterval(8 * 3600))
        XCTAssertEqual(store.activeTasks.first?.isCarriedOver, false)
        XCTAssertFalse(nudges().isEmpty, "次の勤務で知らせが戻る")
    }

    func testEndShiftHandOverAll() throws {
        let store = makeStore()
        store.startShift(end: clock.addingTimeInterval(8 * 3600))
        try store.addOpenTask(title: "記録")
        try store.addTask(title: "巡回", dueDate: clock.addingTimeInterval(60))
        clock = clock.addingTimeInterval(5 * 60)
        store.endShift(remaining: .handOverAll)
        XCTAssertTrue(store.activeTasks.isEmpty)
        XCTAssertEqual(store.shiftReview(at: clock).handedOver.count, 2)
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

    func testFreePlanAllowsThreeTemplates() throws {
        let store = makeStore()
        let item = TemplateItem(title: "検温", timing: .after(600))
        for i in 0..<3 { try store.addTemplate(name: "テンプレート\(i)", items: [item]) }
        XCTAssertThrowsError(try store.addTemplate(name: "4つめ", items: [item])) {
            XCTAssertEqual($0 as? TaskError, .templateLimit(3))
        }
        XCTAssertNoThrow(try makeStore(pro: true).addTemplate(name: "有料版", items: [item]))
    }
}
