import XCTest
@testable import MultiTimer

final class MemoryStorage: StateStorage {
    var stored: AppState?
    init(_ state: AppState? = nil) { stored = state }
    func load() -> AppState? { stored }
    func save(_ state: AppState) { stored = state }
}

final class RecordingNotifier: TaskNotifying {
    var lastPlan: [PlannedNotification] = []
    var callCount = 0
    func reschedule(_ plan: [PlannedNotification], snoozeMinutes: Int, activeTaskIDs: Set<UUID>) {
        lastPlan = plan
        callCount += 1
    }
    /// 通知を鳴らす予定のタスク名（重なりなし、予定順）
    var lastTaskTitles: [String] {
        var seen = Set<UUID>()
        return lastPlan.filter { $0.kind == .task }.compactMap { item in
            guard let id = item.taskID, seen.insert(id).inserted else { return nil }
            return item.title
        }
    }
}

final class RecordingSync: StateSyncing {
    var onReceive: ((AppState) -> Void)?
    var sent: [AppState] = []
    func send(_ state: AppState) { sent.append(state) }
}

@MainActor
final class TaskStoreTests: XCTestCase {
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

    /// お気に入りを 4 種類入れた無料版
    private func favoritesState() -> AppState {
        var state = AppState()
        state.favorites = ["点滴確認", "服薬", "検温", "記録"].map { Favorite(title: $0, duration: 30 * 60) }
        return state
    }

    private func proState() -> AppState {
        var state = AppState()
        state.isPro = true
        return state
    }

    // MARK: 同時タイマー登録

    func testOldSettingsGetDefaultLook() throws {
        // テーマカラーを追加する前に保存されたデータでも読めて、白・モノクロになる
        let json = #"{"renotifyIntervalMinutes":10,"renotifyCount":2,"snoozeMinutes":5}"#
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))
        XCTAssertEqual(settings.renotifyIntervalMinutes, 10)
        XCTAssertEqual(settings.themeColor, .mono)
        XCTAssertEqual(settings.appearance, .light)
    }

    func testThemeChoiceIsSavedAndSynced() {
        let store = makeStore()
        var settings = store.state.settings
        settings.themeColor = .pink
        settings.appearance = .dark
        store.updateSettings(settings)
        XCTAssertEqual(store.state.settings.themeColor, .pink)
        XCTAssertEqual(store.state.settings.appearance, .dark)
        XCTAssertEqual(storage.stored?.settings.themeColor, .pink)
        XCTAssertEqual(sync.sent.last?.settings.themeColor, .pink)
    }

    func testFreePlanAllowsThreeActiveTasks() throws {
        let store = makeStore()
        for i in 1...3 {
            try store.addTask(title: "タスク\(i)", dueDate: clock.addingTimeInterval(60))
        }
        XCTAssertThrowsError(try store.addTask(title: "4件目", dueDate: clock.addingTimeInterval(60))) {
            XCTAssertEqual($0 as? TaskError, .activeTaskLimit(3))
        }
        XCTAssertEqual(store.activeTasks.count, 3)
    }

    func testCompletingFreesASlot() throws {
        let store = makeStore()
        let first = try store.addTask(title: "1", dueDate: clock.addingTimeInterval(60))
        try store.addTask(title: "2", dueDate: clock.addingTimeInterval(60))
        try store.addTask(title: "3", dueDate: clock.addingTimeInterval(60))
        store.complete(first.id)
        XCTAssertNoThrow(try store.addTask(title: "4", dueDate: clock.addingTimeInterval(60)))
    }

    func testBulkAddOverLimitAddsNothing() {
        let store = makeStore()
        let items = (1...4).map { (title: "\($0)", dueDate: clock.addingTimeInterval(60)) }
        XCTAssertThrowsError(try store.addTasks(items))
        XCTAssertTrue(store.activeTasks.isEmpty)
    }

    func testProPlanIsUnlimited() throws {
        let store = makeStore(proState())
        for i in 1...10 {
            try store.addTask(title: "\(i)", dueDate: clock.addingTimeInterval(60))
        }
        XCTAssertEqual(store.activeTasks.count, 10)
    }

    func testPastDateIsRejected() {
        let store = makeStore()
        XCTAssertThrowsError(try store.addTask(title: "過去", dueDate: clock.addingTimeInterval(-1))) {
            XCTAssertEqual($0 as? TaskError, .pastDate)
        }
    }

    func testEmptyTitleBecomesDefault() throws {
        let store = makeStore()
        let task = try store.addTask(title: "  ", dueDate: clock.addingTimeInterval(60))
        XCTAssertEqual(task.title, VoiceParser.defaultTitle)
    }

    // MARK: 完了・再通知

    func testOverdueAndComplete() throws {
        let store = makeStore()
        let task = try store.addTask(title: "点滴確認", dueDate: clock.addingTimeInterval(60))
        XCTAssertTrue(store.overdueTasks(at: clock).isEmpty)
        clock = clock.addingTimeInterval(120)
        XCTAssertEqual(store.overdueTasks(at: clock).map(\.id), [task.id])

        store.complete(task.id)
        XCTAssertTrue(store.activeTasks.isEmpty)
        XCTAssertEqual(store.historyTasks.first?.status, .completed)
        XCTAssertEqual(store.historyTasks.first?.completedAt, clock)
        XCTAssertTrue(notifier.lastTaskTitles.isEmpty, "完了したタスクの通知は残さない")
    }

    func testSnoozeMovesDueDate() throws {
        let store = makeStore()
        let task = try store.addTask(title: "訪室", dueDate: clock.addingTimeInterval(60))
        clock = clock.addingTimeInterval(120)
        store.snooze(task.id)
        let updated = try XCTUnwrap(store.task(id: task.id))
        XCTAssertEqual(updated.dueDate, clock.addingTimeInterval(5 * 60))
        XCTAssertEqual(updated.snoozeCount, 1)
        XCTAssertTrue(store.overdueTasks(at: clock).isEmpty)
    }

    func testNotifierGetsOnlyActiveTasksFromThisDevice() throws {
        var state = AppState()
        var fromOther = TaskItem(title: "他の端末", dueDate: clock.addingTimeInterval(60), createdAt: clock)
        fromOther.origin = DeviceKind.current == .phone ? .watch : .phone
        state.tasks = [fromOther]
        let store = makeStore(state)
        try store.addTask(title: "この端末", dueDate: clock.addingTimeInterval(60))
        XCTAssertEqual(notifier.lastTaskTitles, ["この端末"])
    }

    // MARK: 有料版の機能

    func testRepeatIsProOnly() {
        let store = makeStore()
        XCTAssertThrowsError(try store.addRepeating(title: "巡回", firstDue: clock.addingTimeInterval(60), interval: 3600, count: 2)) {
            XCTAssertEqual($0 as? TaskError, .proOnly)
        }
    }

    func testRepeatCreatesTasksAtIntervals() throws {
        let store = makeStore(proState())
        let first = clock.addingTimeInterval(60)
        try store.addRepeating(title: "巡回", firstDue: first, interval: 7200, count: 4)
        XCTAssertEqual(store.activeTasks.map(\.dueDate), (0..<4).map { first.addingTimeInterval(Double($0) * 7200) })
    }

    func testStartingSeveralFavoritesIsProOnly() {
        let store = makeStore(favoritesState())
        let two = Array(store.state.favorites.prefix(2))
        XCTAssertThrowsError(try store.startFavorites(two)) {
            XCTAssertEqual($0 as? TaskError, .proOnly)
        }
        XCTAssertNoThrow(try store.startFavorites([two[0]]))
    }

    func testWorkModeFiltersFavorites() throws {
        var state = proState()
        state.favorites = [
            Favorite(title: "共通", duration: 60),
            Favorite(title: "日勤", duration: 60, mode: .day),
            Favorite(title: "夜勤", duration: 60, mode: .night),
        ]
        state.settings.currentMode = .night
        let store = makeStore(state)
        XCTAssertEqual(store.visibleFavorites.map(\.title), ["共通", "夜勤"])

        store.setPro(false)
        XCTAssertEqual(store.visibleFavorites.count, 3, "無料版ではモードで絞り込まない")
    }

    // MARK: お気に入り

    func testFreePlanAllowsFiveFavorites() throws {
        let store = makeStore(favoritesState())
        XCTAssertEqual(store.state.favorites.count, 4)
        try store.addFavorite(title: "5件目", duration: 60)
        XCTAssertThrowsError(try store.addFavorite(title: "6件目", duration: 60)) {
            XCTAssertEqual($0 as? TaskError, .favoriteLimit(5))
        }
    }

    func testOneTapStart() throws {
        let store = makeStore(favoritesState())
        let favorite = store.state.favorites[0]
        let task = try store.startFavorite(favorite)
        XCTAssertEqual(task.title, favorite.title)
        XCTAssertEqual(task.dueDate, clock.addingTimeInterval(favorite.duration))
    }

    // MARK: 履歴

    func testFreePlanKeepsSevenDaysOfHistory() throws {
        let store = makeStore()
        let old = try store.addTask(title: "古い", dueDate: clock.addingTimeInterval(60))
        store.complete(old.id)
        clock = clock.addingTimeInterval(8 * 24 * 3600)
        store.refresh()
        XCTAssertTrue(store.historyTasks.isEmpty, "見えるのは 7 日分")
        XCTAssertEqual(store.state.tasks.count, 1, "消さずに残す")
        clock = clock.addingTimeInterval(90 * 24 * 3600)
        store.refresh()
        XCTAssertTrue(store.state.tasks.isEmpty, "90 日を過ぎたら端末から消す")
    }

    func testCancellingProKeepsHistoryAndShowsItAgainOnResubscribe() throws {
        let store = makeStore(proState())
        let old = try store.addTask(title: "古い", dueDate: clock.addingTimeInterval(60))
        store.complete(old.id)
        clock = clock.addingTimeInterval(30 * 24 * 3600)
        store.setPro(false)
        XCTAssertTrue(store.historyTasks.isEmpty)
        store.setPro(true)
        XCTAssertEqual(store.historyTasks.count, 1, "有料版に戻せばまた見られる")
    }

    func testProPlanKeepsHistory() throws {
        let store = makeStore(proState())
        let old = try store.addTask(title: "古い", dueDate: clock.addingTimeInterval(60))
        store.complete(old.id)
        clock = clock.addingTimeInterval(30 * 24 * 3600)
        store.refresh()
        XCTAssertEqual(store.historyTasks.count, 1)
    }

    // MARK: 保存と同期

    func testChangesAreSavedAndSent() throws {
        let store = makeStore()
        try store.addTask(title: "保存", dueDate: clock.addingTimeInterval(60))
        XCTAssertEqual(storage.stored?.tasks.count, 1)
        XCTAssertEqual(sync.sent.last?.tasks.count, 1)
    }

    func testReceiveMergesNewerChanges() throws {
        let store = makeStore()
        let task = try store.addTask(title: "点滴確認", dueDate: clock.addingTimeInterval(600))

        var remote = store.state
        var remoteTask = try XCTUnwrap(remote.tasks.first)
        remoteTask.status = .completed
        remoteTask.completedAt = clock.addingTimeInterval(10)
        remoteTask.updatedAt = clock.addingTimeInterval(10)
        remote.tasks = [remoteTask, TaskItem(title: "Watch で登録", dueDate: clock.addingTimeInterval(60), createdAt: clock, origin: .watch)]

        store.receive(remote)
        XCTAssertEqual(store.task(id: task.id)?.status, .completed)
        XCTAssertEqual(store.activeTasks.map(\.title), ["Watch で登録"])
    }

    func testReceiveIgnoresOlderChanges() throws {
        let store = makeStore()
        let task = try store.addTask(title: "新しい", dueDate: clock.addingTimeInterval(600))
        var remote = store.state
        remote.tasks[0].title = "古い"
        remote.tasks[0].updatedAt = clock.addingTimeInterval(-60)
        store.receive(remote)
        XCTAssertEqual(store.task(id: task.id)?.title, "新しい")
    }

    func testStateDecodesWithMissingKeys() throws {
        let data = Data(#"{"tasks":[]}"#.utf8)
        let state = try JSONDecoder().decode(AppState.self, from: data)
        XCTAssertTrue(state.favorites.isEmpty, "最初は空。追加画面のよく使う項目から選ぶ")
        XCTAssertEqual(state.settings.snoozeMinutes, 5)
        XCTAssertFalse(state.isPro)
    }
}

@MainActor
final class FavoriteSuggestionTests: XCTestCase {
    func testSuggestionsAreNurseTasksWithoutDurations() {
        XCTAssertEqual(Favorite.suggestions.count, 10)
        XCTAssertEqual(Set(Favorite.suggestions).count, 10, "重複なし")
        XCTAssertFalse(Favorite.suggestions.contains("確認"), "何の確認か分からない名前は入れない")
        XCTAssertTrue(Favorite.defaults.isEmpty, "最初から無料版の上限を埋めない")
    }

    func testEachOccupationHasTenDistinctSuggestions() {
        for occupation in Occupation.allCases {
            XCTAssertEqual(occupation.suggestions.count, 10, occupation.label)
            XCTAssertEqual(Set(occupation.suggestions).count, 10, occupation.label)
        }
        XCTAssertEqual(AppSettings().occupation, .nurse, "最初は看護")
    }

    func testOldSettingsDecodeAsNurse() throws {
        let data = Data(#"{"tasks":[],"settings":{"snoozeMinutes":5}}"#.utf8)
        let state = try JSONDecoder().decode(AppState.self, from: data)
        XCTAssertEqual(state.settings.occupation, .nurse)
    }
}

final class DurationFormatterTests: XCTestCase {
    func testText() {
        XCTAssertEqual(DurationFormatter.text(30 * 60), "30分")
        XCTAssertEqual(DurationFormatter.text(3 * 3600), "3時間")
        XCTAssertEqual(DurationFormatter.text(5400), "1時間30分")
        XCTAssertEqual(DurationFormatter.text(90), "1分30秒")
        XCTAssertEqual(DurationFormatter.text(0), "0分")
    }
}
