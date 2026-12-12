import XCTest
@testable import MultiTimer

@MainActor
final class PauseUndoTemplateTests: XCTestCase {
    private var clock = Date(timeIntervalSince1970: 1_800_000_000)
    private var storage: MemoryStorage!
    private var notifier: RecordingNotifier!
    private var sync: RecordingSync!

    private func makeStore(_ state: AppState? = nil) -> TaskStore {
        storage = MemoryStorage(state)
        notifier = RecordingNotifier()
        sync = RecordingSync()
        return TaskStore(storage: storage, notifier: notifier, sync: sync, now: { [unowned self] in self.clock })
    }

    // MARK: - 通知の一時停止

    func testPauseSkipsNotificationsDuringPauseAndSendsOneSummary() throws {
        let store = makeStore()
        try store.addTask(title: "停止中に来る", dueDate: clock.addingTimeInterval(10 * 60))
        try store.addTask(title: "再開後に来る", dueDate: clock.addingTimeInterval(60 * 60))
        store.pauseNotifications(minutes: 30)

        XCTAssertTrue(store.isPaused())
        XCTAssertEqual(store.state.pauseUntil, clock.addingTimeInterval(30 * 60))
        XCTAssertEqual(notifier.lastTaskTitles, ["再開後に来る"], "止めている間の通知は鳴らさない")
        let summaries = notifier.lastPlan.filter { $0.kind == .resumeSummary }
        XCTAssertEqual(summaries.count, 1, "再開時のまとめは 1 回だけ")
        XCTAssertEqual(summaries.first?.fireDate, clock.addingTimeInterval(30 * 60))
        XCTAssertEqual(summaries.first?.body, "未完了のタスクが1件あります。")
        // タスクは消えず、完了にもならない
        XCTAssertEqual(store.activeTasks.count, 2)
    }

    func testPauseIsNeverIndefinite() {
        let store = makeStore()
        store.pauseNotifications(minutes: 100_000)
        XCTAssertEqual(store.state.pauseUntil, clock.addingTimeInterval(Double(PlanLimits.maxPauseMinutes) * 60))
    }

    func testPauseEndsAutomatically() {
        let store = makeStore()
        store.pauseNotifications(minutes: 15)
        clock = clock.addingTimeInterval(16 * 60)
        XCTAssertFalse(store.isPaused())
    }

    func testResumeNowSchedulesSummaryRightAway() throws {
        let store = makeStore()
        try store.addTask(title: "巡回", dueDate: clock.addingTimeInterval(5 * 60))
        store.pauseNotifications(minutes: 60)
        clock = clock.addingTimeInterval(10 * 60)
        store.resumeNotifications()
        XCTAssertFalse(store.isPaused(at: clock.addingTimeInterval(2)))
        XCTAssertEqual(notifier.lastPlan.filter { $0.kind == .resumeSummary }.count, 1)
    }

    func testNoSummaryWhenNothingIsLeft() {
        let store = makeStore()
        store.pauseNotifications(minutes: 30)
        XCTAssertTrue(notifier.lastPlan.filter { $0.kind == .resumeSummary }.isEmpty)
    }

    func testPauseIsSyncedAndSurvivesReload() {
        let store = makeStore()
        store.pauseNotifications(minutes: 60)
        XCTAssertEqual(sync.sent.last?.pauseUntil, clock.addingTimeInterval(3600))
        let reloaded = TaskStore(storage: storage, now: { [unowned self] in self.clock })
        XCTAssertTrue(reloaded.isPaused())
    }

    func testPauseFromOtherDeviceIsMerged() {
        let store = makeStore()
        var remote = store.state
        remote.pauseUntil = clock.addingTimeInterval(1800)
        remote.pauseOrigin = DeviceKind.current == .phone ? .watch : .phone
        remote.pauseUpdatedAt = clock
        store.receive(remote)
        XCTAssertTrue(store.isPaused())
        XCTAssertTrue(notifier.lastPlan.filter { $0.kind == .resumeSummary }.isEmpty, "まとめは止めた端末だけが出す")
    }

    // MARK: - 元に戻す

    func testUndoComplete() throws {
        let store = makeStore()
        let task = try store.addTask(title: "点滴確認", dueDate: clock.addingTimeInterval(600))
        store.complete(task.id)
        XCTAssertEqual(store.currentUndo()?.message, "完了しました")
        XCTAssertTrue(store.undo())
        XCTAssertEqual(store.task(id: task.id)?.status, .active)
        XCTAssertEqual(notifier.lastTaskTitles, ["点滴確認"], "通知も元に戻る")
        XCTAssertNil(store.currentUndo())
    }

    func testUndoExpiresAfterWindow() throws {
        let store = makeStore()
        let task = try store.addTask(title: "点滴確認", dueDate: clock.addingTimeInterval(600))
        store.complete(task.id)
        clock = clock.addingTimeInterval(PlanLimits.undoWindow + 1)
        XCTAssertFalse(store.undo())
        XCTAssertEqual(store.task(id: task.id)?.status, .completed)
    }

    func testUndoRegistrationRemovesWithoutHistory() throws {
        let store = makeStore()
        let added = try store.addTasks([
            (title: "A", dueDate: clock.addingTimeInterval(60)),
            (title: "B", dueDate: clock.addingTimeInterval(120)),
        ])
        XCTAssertEqual(store.currentUndo()?.message, "2件を登録しました")
        store.undo()
        XCTAssertTrue(store.activeTasks.isEmpty)
        XCTAssertTrue(store.historyTasks.isEmpty, "取り消した登録は履歴にも出さない")
        // 同期の相手に「消した」ことが伝わるよう印を送る
        let sent = try XCTUnwrap(sync.sent.last)
        XCTAssertEqual(Set(sent.tasks.filter { $0.status == .removed }.map(\.id)), Set(added.map(\.id)))
    }

    func testUndoCancelAndTimeChange() throws {
        let store = makeStore()
        let task = try store.addTask(title: "訪室", dueDate: clock.addingTimeInterval(600))
        try store.changeDueDate(task.id, to: clock.addingTimeInterval(1200))
        store.undo()
        XCTAssertEqual(store.task(id: task.id)?.dueDate, clock.addingTimeInterval(600))

        store.cancel(task.id)
        store.undo()
        XCTAssertEqual(store.task(id: task.id)?.status, .active)
    }

    func testUndoRestoresCalendarLink() throws {
        let store = makeStore()
        let task = try store.addTask(title: "会議", dueDate: clock.addingTimeInterval(86_400 * 2))
        store.applyCalendarLinks([task.id: CalendarLink(eventKey: "E1", syncedAt: clock)])
        store.complete(task.id)
        store.undo()
        XCTAssertEqual(store.task(id: task.id)?.calendarEventID, "E1")
    }

    func testUndoRenotifySettings() {
        let store = makeStore()
        var settings = store.state.settings
        settings.renotifyIntervalMinutes = 10
        store.updateSettings(settings)
        XCTAssertNotNil(store.currentUndo())
        store.undo()
        XCTAssertEqual(store.state.settings.renotifyIntervalMinutes, 5)
    }

    // MARK: - テンプレート

    private func dayShift() -> TaskTemplate {
        TaskTemplate(name: "日勤開始", items: [
            TemplateItem(title: "業務確認", timing: .after(0)),
            TemplateItem(title: "巡回", timing: .after(30 * 60)),
            TemplateItem(title: "物品確認", timing: .after(60 * 60)),
        ])
    }

    func testTemplateCRUDAndOrder() throws {
        let store = makeStore()
        try store.addTemplate(name: "日勤開始", items: dayShift().items)
        try store.addTemplate(name: "外出準備", items: [TemplateItem(title: "戸締まり確認", timing: .after(600))])
        XCTAssertEqual(store.state.templates.map(\.name), ["日勤開始", "外出準備"])
        store.moveTemplates(from: IndexSet(integer: 1), to: 0)
        XCTAssertEqual(store.state.templates.map(\.name), ["外出準備", "日勤開始"])
        var edited = store.state.templates[0]
        edited.name = "おでかけ"
        try store.updateTemplate(edited)
        XCTAssertEqual(store.state.templates[0].name, "おでかけ")
        store.deleteTemplates([edited.id])
        XCTAssertEqual(store.state.templates.count, 1)
        XCTAssertThrowsError(try store.addTemplate(name: "空", items: [])) {
            XCTAssertEqual($0 as? TaskError, .emptyTemplate)
        }
    }

    func testStartTemplateRegistersAll() throws {
        let store = makeStore()
        let added = try store.startTemplate(dayShift())
        XCTAssertEqual(added.map(\.title), ["業務確認", "巡回", "物品確認"])
        XCTAssertEqual(added[1].dueDate, clock.addingTimeInterval(30 * 60))
        XCTAssertEqual(store.currentUndo()?.message, "3件を登録しました")
    }

    func testTemplateOverFreeLimitRegistersNothingAndExplains() throws {
        let store = makeStore()
        try store.addTask(title: "既存", dueDate: clock.addingTimeInterval(60))
        XCTAssertThrowsError(try store.startTemplate(dayShift())) {
            XCTAssertEqual($0 as? TaskError, .templateOverLimit(needed: 3, available: 2, max: 3))
        }
        XCTAssertEqual(store.activeTasks.count, 1, "黙って一部だけ登録しない")
    }

    func testTemplateDuplicateIsPrevented() throws {
        var state = AppState()
        state.isPro = true
        let store = makeStore(state)
        let template = dayShift()
        try store.startTemplate(template)
        XCTAssertThrowsError(try store.startTemplate(template)) {
            XCTAssertEqual($0 as? TaskError, .templateRecentlyStarted)
        }
        XCTAssertEqual(try store.startTemplate(template, allowDuplicate: true).count, 3)
    }
}

final class NotificationPlannerTests: XCTestCase {
    private var calendar: Calendar!
    private var now: Date!

    override func setUp() {
        super.setUp()
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        calendar = cal
        // 2026-12-12（土）06:00
        now = cal.date(from: DateComponents(year: 2026, month: 12, day: 12, hour: 6))!
    }

    private func input(_ tasks: [TaskItem], settings: AppSettings) -> NotificationPlanner.Input {
        NotificationPlanner.Input(
            ownTasks: tasks, allActiveTasks: tasks, settings: settings,
            pauseUntil: nil, sendsResumeSummary: true, sendsMorningSummary: true,
            now: now, calendar: calendar
        )
    }

    func testRenotifyAfterDue() {
        let task = TaskItem(title: "巡回", dueDate: now.addingTimeInterval(600), createdAt: now)
        let plan = NotificationPlanner.plan(input([task], settings: AppSettings()))
        XCTAssertEqual(plan.count, 4, "予定時刻 + 再通知 3 回")
        XCTAssertEqual(plan[1].fireDate, now.addingTimeInterval(600 + 300))
    }

    func testMorningSummaryCounts() {
        var settings = AppSettings()
        settings.morningSummaryEnabled = true
        settings.morningSummaryHour = 7
        let overdue = TaskItem(title: "昨日の残り", dueDate: now.addingTimeInterval(-25 * 3600), createdAt: now)
        let today1 = TaskItem(title: "A", dueDate: now.addingTimeInterval(3 * 3600), createdAt: now)
        let today2 = TaskItem(title: "B", dueDate: now.addingTimeInterval(5 * 3600), createdAt: now)
        let plan = NotificationPlanner.plan(input([overdue, today1, today2], settings: settings))
        let morning = plan.filter { $0.kind == .morningSummary }
        XCTAssertEqual(morning.count, 7)
        XCTAssertEqual(morning.first?.fireDate, calendar.date(from: DateComponents(year: 2026, month: 12, day: 12, hour: 7)))
        XCTAssertEqual(morning.first?.body, "本日の予定は2件です。期限を過ぎた未完了タスクが1件あります。")
        XCTAssertTrue(morning[1].body.contains("時点の件数"), "先の日の件数は確定ではないと分かるようにする")
    }

    func testMorningSummaryWeekdaysAndOff() {
        var settings = AppSettings()
        settings.morningSummaryEnabled = true
        settings.morningSummaryWeekdays = [2] // 月曜だけ
        let plan = NotificationPlanner.plan(input([], settings: settings))
        XCTAssertEqual(plan.filter { $0.kind == .morningSummary }.count, 1)
        settings.morningSummaryEnabled = false
        XCTAssertTrue(NotificationPlanner.plan(input([], settings: settings)).isEmpty)
    }
}

@MainActor
final class CalendarSyncTests: XCTestCase {
    private var calendar: Calendar!
    private var now: Date!

    override func setUp() {
        super.setUp()
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        calendar = cal
        now = cal.date(from: DateComponents(year: 2026, month: 12, day: 12, hour: 10))!
    }

    private func plan(_ tasks: [TaskItem], _ events: [CalendarEventSnapshot] = [],
                      mode: CalendarExportMode = .all, importing: Bool = false) -> CalendarSyncEngine.Plan {
        CalendarSyncEngine.plan(tasks: tasks, events: events, exportEnabled: mode != .off, exportMode: mode,
                                importEnabled: importing, now: now, calendar: calendar)
    }

    private func task(_ title: String, hoursLater: Double) -> TaskItem {
        TaskItem(title: title, dueDate: now.addingTimeInterval(hoursLater * 3600), createdAt: now)
    }

    func testExportModes() {
        let today = task("今日", hoursLater: 2)
        let tomorrow = task("明日", hoursLater: 24)
        XCTAssertTrue(plan([today, tomorrow], mode: .off).create.isEmpty, "初期値は連携しない")
        XCTAssertEqual(plan([today, tomorrow], mode: .futureDaysOnly).create.map(\.title), ["明日"])
        XCTAssertEqual(plan([today, tomorrow], mode: .all).create.count, 2)
    }

    func testPerTaskOptInAndOut() {
        var optIn = task("個別に書き出す", hoursLater: 1)
        optIn.calendarExport = true
        var optOut = task("書き出さない", hoursLater: 30)
        optOut.calendarExport = false
        XCTAssertEqual(plan([optIn, optOut], mode: .futureDaysOnly).create.map(\.title), ["個別に書き出す"])
    }

    func testCompletedTaskNeverDeletesOrRecreates() {
        var done = task("会議", hoursLater: 30)
        done.status = .completed
        done.calendarEventID = "E1"
        done.updatedAt = now
        done.calendarSyncedAt = now.addingTimeInterval(-60)
        let event = CalendarEventSnapshot(key: "E1", title: "会議", start: done.dueDate, lastModified: now.addingTimeInterval(-60), isAllDay: false)
        XCTAssertTrue(plan([done], [event]).isEmpty)
        XCTAssertTrue(plan([done], []).isEmpty, "予定が見つからなくても作り直さない")
    }

    func testEventEditIsPulled() {
        var linked = task("会議", hoursLater: 30)
        linked.calendarEventID = "E1"
        linked.calendarSyncedAt = now
        let moved = CalendarEventSnapshot(key: "E1", title: "会議（変更）", start: linked.dueDate.addingTimeInterval(3600),
                                          lastModified: now.addingTimeInterval(120), isAllDay: false)
        XCTAssertEqual(plan([linked], [moved]).pull, [CalendarPull(taskID: linked.id, title: "会議（変更）", start: moved.start)])
    }

    func testTaskEditIsPushed() {
        var linked = task("会議", hoursLater: 30)
        linked.calendarEventID = "E1"
        linked.calendarSyncedAt = now
        linked.updatedAt = now.addingTimeInterval(60)
        linked.title = "会議A"
        let event = CalendarEventSnapshot(key: "E1", title: "会議", start: linked.dueDate, lastModified: now, isAllDay: false)
        XCTAssertEqual(plan([linked], [event]).push.map(\.eventKey), ["E1"])
    }

    func testSameContentDoesNothingSoNoLoop() {
        var linked = task("会議", hoursLater: 30)
        linked.calendarEventID = "E1"
        linked.calendarSyncedAt = now
        linked.updatedAt = now.addingTimeInterval(60)
        let event = CalendarEventSnapshot(key: "E1", title: "会議", start: linked.dueDate, lastModified: now.addingTimeInterval(90), isAllDay: false)
        XCTAssertTrue(plan([linked], [event]).isEmpty)
    }

    func testImportSkipsOwnEventsAndDuplicates() {
        let existing = task("歯医者", hoursLater: 24)
        let siri = CalendarEventSnapshot(key: "S1", title: "打ち合わせ", start: now.addingTimeInterval(5 * 3600), lastModified: nil, isAllDay: false)
        let own = CalendarEventSnapshot(key: "O1", title: "点滴確認", start: now.addingTimeInterval(3600), lastModified: nil, isAllDay: false, linkedTaskID: UUID())
        let same = CalendarEventSnapshot(key: "D1", title: "歯医者", start: existing.dueDate, lastModified: nil, isAllDay: false)
        let past = CalendarEventSnapshot(key: "P1", title: "昔", start: now.addingTimeInterval(-3600), lastModified: nil, isAllDay: false)
        let allDay = CalendarEventSnapshot(key: "A1", title: "誕生日", start: now.addingTimeInterval(86_400), lastModified: nil, isAllDay: true)
        let result = plan([existing], [siri, own, same, past, allDay], mode: .off, importing: true)
        XCTAssertEqual(result.importEvents.map(\.key), ["S1"])
    }

    func testRelinkInsteadOfDuplicate() {
        let t = task("会議", hoursLater: 30)
        let event = CalendarEventSnapshot(key: "E9", title: "会議", start: t.dueDate, lastModified: nil, isAllDay: false, linkedTaskID: t.id)
        let result = plan([t], [event])
        XCTAssertTrue(result.create.isEmpty)
        XCTAssertEqual(result.relink, [t.id: "E9"])
    }

    func testStoreImportRespectsFreeLimit() {
        var clock = now!
        let store = TaskStore(storage: MemoryStorage(), now: { clock })
        let events = (0..<5).map {
            CalendarEventSnapshot(key: "K\($0)", title: "予定\($0)", start: now.addingTimeInterval(Double($0 + 1) * 3600), lastModified: nil, isAllDay: false)
        }
        let result = store.importCalendarEvents(events)
        XCTAssertEqual(result.imported, PlanLimits.freeMaxActiveTasks)
        XCTAssertEqual(result.skipped, 5 - PlanLimits.freeMaxActiveTasks)
        XCTAssertTrue(store.activeTasks.allSatisfy { $0.importedFromCalendar == true })
        clock = clock.addingTimeInterval(1)
        _ = clock
    }
}


/// 時間を決めない「やりかけ」
@MainActor
final class OpenTaskTests: XCTestCase {
    private var clock = Date(timeIntervalSince1970: 1_800_000_000)
    private var notifier: RecordingNotifier!

    private func makeStore() -> TaskStore {
        notifier = RecordingNotifier()
        return TaskStore(storage: MemoryStorage(), notifier: notifier, now: { [unowned self] in self.clock })
    }

    func testVoiceWithoutTimeRegistersOpenTask() throws {
        let store = makeStore()
        let added = try store.addParsed(VoiceParser.parse("点滴確認", now: clock))
        XCTAssertEqual(added.first?.isOpenEnded, true)
        XCTAssertEqual(store.openTasks.map(\.title), ["点滴確認"])
        clock = clock.addingTimeInterval(3 * 3600)
        XCTAssertTrue(store.overdueTasks(at: clock).isEmpty, "時間がないので期限超過にはならない")
        XCTAssertTrue(store.upcomingTasks(at: clock).isEmpty)
    }

    func testNudgesEveryInterval() throws {
        let store = makeStore()
        try store.addOpenTask(title: "点滴確認")
        let nudges = notifier.lastPlan.filter { $0.kind == .nudge }
        XCTAssertEqual(nudges.count, NotificationPlanner.nudgeSlots)
        XCTAssertEqual(nudges.first?.fireDate, clock.addingTimeInterval(20 * 60), "既定は 20 分おき")
        XCTAssertEqual(nudges[1].fireDate, clock.addingTimeInterval(40 * 60))
        XCTAssertEqual(nudges.first?.title, "やりかけ：点滴確認")
        XCTAssertTrue(notifier.lastTaskTitles.isEmpty, "やりかけに時刻の通知は作らない")
    }

    func testManyOpenTasksShareOneNudge() throws {
        let store = makeStore()
        try store.addOpenTask(title: "点滴確認")
        clock = clock.addingTimeInterval(60)
        try store.addOpenTask(title: "記録")
        let nudges = notifier.lastPlan.filter { $0.kind == .nudge }
        XCTAssertEqual(Set(nudges.map(\.fireDate)).count, nudges.count, "同じ時刻に 2 回鳴らさない")
        XCTAssertEqual(nudges.first?.title, "やりかけ：点滴確認", "いちばん古いものの名前")
        XCTAssertEqual(nudges.first?.body, "ほかに1件のやりかけがあります")
    }

    func testCompletingStopsNudges() throws {
        let store = makeStore()
        let task = try store.addOpenTask(title: "点滴確認")
        store.complete(task.id)
        XCTAssertTrue(notifier.lastPlan.filter { $0.kind == .nudge }.isEmpty)
    }

    func testNoNudgeWhilePaused() throws {
        let store = makeStore()
        try store.addOpenTask(title: "点滴確認")
        store.pauseNotifications(minutes: 60)
        let nudges = notifier.lastPlan.filter { $0.kind == .nudge }
        XCTAssertTrue(nudges.allSatisfy { $0.fireDate >= clock.addingTimeInterval(3600) })
    }

    func testSettingATimeMakesItTimed() throws {
        let store = makeStore()
        let task = try store.addOpenTask(title: "点滴確認")
        try store.changeDueDate(task.id, to: clock.addingTimeInterval(1800))
        XCTAssertEqual(store.task(id: task.id)?.isOpenEnded, false)
        XCTAssertEqual(notifier.lastTaskTitles, ["点滴確認"])
    }

    func testNudgeIntervalSetting() throws {
        let store = makeStore()
        var settings = store.state.settings
        settings.nudgeIntervalMinutes = 30
        store.updateSettings(settings)
        try store.addOpenTask(title: "巡回")
        XCTAssertEqual(notifier.lastPlan.first { $0.kind == .nudge }?.fireDate, clock.addingTimeInterval(30 * 60))
    }

    func testOpenTaskCountsTowardFreeLimit() throws {
        let store = makeStore()
        for i in 0..<PlanLimits.freeMaxActiveTasks { try store.addOpenTask(title: "やりかけ\(i)") }
        XCTAssertThrowsError(try store.addOpenTask(title: "もう1件"))
    }
}
