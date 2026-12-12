import Foundation
import Combine
#if canImport(WidgetKit)
import WidgetKit
#endif

/// タスク・お気に入り・設定をまとめて持ち、変更のたびに保存・通知・同期・文字盤更新を行う。
/// iPhone と Watch の両方で同じものを使う。
@MainActor
final class TaskStore: ObservableObject {
    @Published private(set) var state: AppState
    /// 通知をタップしたときに開くタスク
    @Published var focusedTaskID: UUID?

    private let storage: StateStorage
    private let notifier: TaskNotifying?
    private let sync: StateSyncing?
    private let calendar: Calendar
    private let now: () -> Date

    init(
        storage: StateStorage,
        notifier: TaskNotifying? = nil,
        sync: StateSyncing? = nil,
        calendar: Calendar = .current,
        now: @escaping () -> Date = { Date() }
    ) {
        self.storage = storage
        self.notifier = notifier
        self.sync = sync
        self.calendar = calendar
        self.now = now

        var initial = storage.load() ?? AppState()
        initial.prune(now: now(), retentionDays: PlanLimits(isPro: initial.isPro).historyRetentionDays)
        self.state = initial

        sync?.onReceive = { [weak self] remote in
            Task { @MainActor in self?.receive(remote) }
        }
    }

    // MARK: - 読み取り

    var limits: PlanLimits { PlanLimits(isPro: state.isPro) }

    /// 未完了（時間待ち＋時間切れ）を予定時刻順に
    var activeTasks: [TaskItem] {
        state.tasks.filter(\.isActive).sorted { $0.dueDate < $1.dueDate }
    }

    /// 時間を過ぎても完了していないタスク
    func overdueTasks(at date: Date) -> [TaskItem] {
        activeTasks.filter { $0.dueDate <= date }
    }

    func upcomingTasks(at date: Date) -> [TaskItem] {
        activeTasks.filter { $0.dueDate > date }
    }

    /// 完了・取り消し済み（新しい順）
    var historyTasks: [TaskItem] {
        state.tasks.filter { !$0.isActive }.sorted {
            ($0.completedAt ?? $0.updatedAt) > ($1.completedAt ?? $1.updatedAt)
        }
    }

    /// 勤務別モードを考慮したお気に入り
    var visibleFavorites: [Favorite] {
        guard limits.allowsWorkModes, let mode = state.settings.currentMode else { return state.favorites }
        return state.favorites.filter { $0.mode == nil || $0.mode == mode }
    }

    func task(id: UUID) -> TaskItem? {
        state.tasks.first { $0.id == id }
    }

    // MARK: - タスクの登録

    @discardableResult
    func addTask(title: String, dueDate: Date) throws -> TaskItem {
        let added = try addTasks([(title: title, dueDate: dueDate)])
        return added[0]
    }

    /// まとめて登録する。無料版の上限を超える場合は 1 件も登録しない。
    @discardableResult
    func addTasks(_ items: [(title: String, dueDate: Date)]) throws -> [TaskItem] {
        guard !items.isEmpty else { throw TaskError.nothingRecognized }
        let current = now()
        guard items.allSatisfy({ $0.dueDate > current }) else { throw TaskError.pastDate }
        if let max = limits.maxActiveTasks {
            let active = state.tasks.filter(\.isActive).count
            guard active + items.count <= max else { throw TaskError.activeTaskLimit(max) }
        }
        let newTasks = items.map {
            TaskItem(title: Self.normalizedTitle($0.title), dueDate: $0.dueDate, createdAt: current)
        }
        state.tasks.append(contentsOf: newTasks)
        commit()
        return newTasks
    }

    /// 音声一括登録。時刻は登録ボタンを押した時点から数え直す。
    @discardableResult
    func addParsed(_ parsed: [ParsedTask]) throws -> [TaskItem] {
        let current = now()
        return try addTasks(parsed.map {
            (title: $0.title, dueDate: VoiceParser.dueDate(for: $0.spec, now: current, calendar: calendar))
        })
    }

    /// 繰り返し登録（有料版）。例：2時間ごとに 4 回
    @discardableResult
    func addRepeating(title: String, firstDue: Date, interval: TimeInterval, count: Int) throws -> [TaskItem] {
        guard limits.allowsBulkAndRepeat else { throw TaskError.proOnly }
        guard interval > 0, count > 0 else { throw TaskError.invalidDuration }
        let items = (0..<count).map {
            (title: title, dueDate: firstDue.addingTimeInterval(Double($0) * interval))
        }
        return try addTasks(items)
    }

    /// ワンタップ登録
    @discardableResult
    func startFavorite(_ favorite: Favorite) throws -> TaskItem {
        guard favorite.duration > 0 else { throw TaskError.invalidDuration }
        return try addTask(title: favorite.title, dueDate: now().addingTimeInterval(favorite.duration))
    }

    /// お気に入りの一括開始（有料版）
    @discardableResult
    func startFavorites(_ favorites: [Favorite]) throws -> [TaskItem] {
        if favorites.count > 1 && !limits.allowsBulkAndRepeat { throw TaskError.proOnly }
        let current = now()
        return try addTasks(favorites.map {
            (title: $0.title, dueDate: current.addingTimeInterval($0.duration))
        })
    }

    // MARK: - タスクの操作

    /// ワンタップ完了
    func complete(_ id: UUID) {
        updateActiveTask(id) { task, current in
            task.status = .completed
            task.completedAt = current
        }
    }

    /// あとで通知（既定 5 分後）
    func snooze(_ id: UUID, minutes: Int? = nil) {
        let minutes = max(1, minutes ?? state.settings.snoozeMinutes)
        updateActiveTask(id) { task, current in
            task.dueDate = current.addingTimeInterval(Double(minutes) * 60)
            task.snoozeCount += 1
        }
    }

    func cancel(_ id: UUID) {
        updateActiveTask(id) { task, current in
            task.status = .cancelled
            task.completedAt = current
        }
    }

    private func updateActiveTask(_ id: UUID, _ change: (inout TaskItem, Date) -> Void) {
        guard let index = state.tasks.firstIndex(where: { $0.id == id }),
              state.tasks[index].isActive else { return }
        let current = now()
        change(&state.tasks[index], current)
        state.tasks[index].updatedAt = current
        commit()
    }

    // MARK: - 繰り返し予定（有料版）

    /// 続いている繰り返し予定
    var activeSchedules: [Schedule] {
        state.schedules.filter { !$0.isStopped }
    }

    /// 繰り返し予定を作る。次の 1 回分のタスクはすぐに作られる。
    @discardableResult
    func addSchedule(title: String, start: Date, rule: RepeatRule, endDate: Date? = nil) throws -> Schedule {
        guard limits.allowsBulkAndRepeat else { throw TaskError.proOnly }
        switch rule {
        case .weekly(let weekdays):
            guard !weekdays.isEmpty, weekdays.allSatisfy({ (1...7).contains($0) }) else { throw TaskError.invalidRepeat }
        case .monthlyDay(let day):
            guard (1...31).contains(day) else { throw TaskError.invalidRepeat }
        case .monthlyWeekday(let ordinal, let weekday):
            guard (1...RepeatRule.lastOrdinal).contains(ordinal), (1...7).contains(weekday) else { throw TaskError.invalidRepeat }
        case .daily:
            break
        }
        let current = now()
        let schedule = Schedule(
            title: Self.normalizedTitle(title),
            start: start,
            rule: rule,
            endDate: endDate,
            createdAt: current
        )
        guard ScheduleEngine.nextOccurrence(of: schedule, after: current, calendar: calendar) != nil else {
            throw TaskError.noUpcomingOccurrence
        }
        state.schedules.append(schedule)
        commit()
        return schedule
    }

    /// 繰り返しをやめる。これから先の回のタスクも取り消す（過ぎて未完了の回は残す）。
    func stopSchedule(_ id: UUID) {
        guard let index = state.schedules.firstIndex(where: { $0.id == id }) else { return }
        let current = now()
        state.schedules[index].isStopped = true
        state.schedules[index].updatedAt = current
        for i in state.tasks.indices where state.tasks[i].scheduleID == id
            && state.tasks[i].isActive && state.tasks[i].dueDate > current {
            state.tasks[i].status = .cancelled
            state.tasks[i].completedAt = current
            state.tasks[i].updatedAt = current
        }
        commit()
    }

    /// 繰り返し予定から、必要な回のタスクを作る。
    /// ・アプリを開いていなかった間に過ぎた回（直近 3 日分まで）→ 時間切れのタスクとして
    /// ・次の 1 回 → これから通知するタスクとして
    /// タスクの ID は予定と日時から決まるので、何度呼んでも二重にはならない。
    private func materializeSchedules(now current: Date) {
        let existing = Set(state.tasks.map(\.id))
        for index in state.schedules.indices {
            let schedule = state.schedules[index]
            guard !schedule.isStopped, schedule.origin == .current else { continue }

            let missedFrom = max(schedule.generatedUntil, current.addingTimeInterval(-3 * 24 * 60 * 60))
            var dates = ScheduleEngine.occurrences(of: schedule, after: missedFrom, through: current, calendar: calendar)
            // 次の回がまだ作られていなければ作る
            if schedule.generatedUntil <= current,
               let next = ScheduleEngine.nextOccurrence(of: schedule, after: current, calendar: calendar) {
                dates.append(next)
            }
            guard let last = dates.last, last > schedule.generatedUntil else { continue }

            for date in dates {
                let id = Schedule.occurrenceID(scheduleID: schedule.id, date: date)
                guard !existing.contains(id) else { continue }
                var task = TaskItem(id: id, title: schedule.title, dueDate: date, createdAt: current, origin: schedule.origin)
                task.scheduleID = schedule.id
                state.tasks.append(task)
            }
            state.schedules[index].generatedUntil = last
            state.schedules[index].updatedAt = current
        }
    }

    // MARK: - お気に入り

    func addFavorite(title: String, duration: TimeInterval, mode: WorkMode? = nil) throws {
        guard duration > 0 else { throw TaskError.invalidDuration }
        if let max = limits.maxFavorites, state.favorites.count >= max {
            throw TaskError.favoriteLimit(max)
        }
        let mode = limits.allowsWorkModes ? mode : nil
        state.favorites.append(Favorite(title: Self.normalizedTitle(title), duration: duration, mode: mode))
        touchFavorites()
    }

    func updateFavorite(_ favorite: Favorite) throws {
        guard favorite.duration > 0 else { throw TaskError.invalidDuration }
        guard let index = state.favorites.firstIndex(where: { $0.id == favorite.id }) else { return }
        var updated = favorite
        updated.title = Self.normalizedTitle(favorite.title)
        if !limits.allowsWorkModes { updated.mode = state.favorites[index].mode }
        state.favorites[index] = updated
        touchFavorites()
    }

    func deleteFavorites(_ ids: Set<UUID>) {
        state.favorites.removeAll { ids.contains($0.id) }
        touchFavorites()
    }

    func moveFavorites(from source: IndexSet, to destination: Int) {
        state.favorites.move(fromOffsets: source, toOffset: destination)
        touchFavorites()
    }

    private func touchFavorites() {
        state.favoritesUpdatedAt = now()
        commit()
    }

    // MARK: - 設定・プラン

    func updateSettings(_ settings: AppSettings) {
        var settings = settings
        if !limits.allowsWorkModes { settings.currentMode = nil }
        state.settings = settings
        state.settingsUpdatedAt = now()
        commit()
    }

    /// 有料版の状態。アプリ内課金は未実装のため、現時点では開発用の切り替えからのみ呼ぶ。
    func setPro(_ isPro: Bool) {
        state.isPro = isPro
        state.isProUpdatedAt = now()
        if !isPro { state.settings.currentMode = nil }
        commit()
    }

    // MARK: - 同期・更新

    /// もう一方の端末から届いたデータを取り込む
    func receive(_ remote: AppState) {
        var merged = state
        merged.merge(remote)
        merged.prune(now: now(), retentionDays: PlanLimits(isPro: merged.isPro).historyRetentionDays)
        guard merged != state else { return }
        state = merged
        commit(sendSync: false)
    }

    /// 画面に戻ったときなど。期限切れの履歴を消し、通知を組み直す。
    func refresh() {
        commit(sendSync: false)
    }

    /// 変更を保存し、通知・同期・文字盤に反映する
    private func commit(sendSync: Bool = true) {
        let current = now()
        materializeSchedules(now: current)
        state.prune(now: current, retentionDays: limits.historyRetentionDays)
        storage.save(state)
        notifier?.reschedule(
            tasks: state.tasks.filter { $0.isActive && $0.origin == .current },
            settings: state.settings
        )
        if sendSync {
            sync?.send(state.syncPayload(now: current))
        }
        #if canImport(WidgetKit)
        WidgetCenter.shared.reloadAllTimelines()
        #endif
    }

    static func normalizedTitle(_ title: String) -> String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? VoiceParser.defaultTitle : trimmed
    }
}
