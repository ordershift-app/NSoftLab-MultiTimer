import Foundation
import Combine
#if canImport(WidgetKit)
import WidgetKit
#endif

/// 文字盤・通知・ディープリンクから開く画面
enum AppRoute: Equatable, Sendable {
    /// 音声で登録
    case voice
    /// 未完了の一覧
    case active
    /// 今日の一覧
    case today
    /// テンプレートの一覧
    case templates
    /// 申し送り前の一覧（今日やったこと・やりかけ）
    case review
}

extension AppRoute {
    /// multitimer://voice・multitimer://active・multitimer://today・multitimer://templates
    init?(url: URL) {
        guard url.scheme == "multitimer" else { return nil }
        switch url.host {
        case "voice": self = .voice
        case "active", "overdue": self = .active
        case "today": self = .today
        case "templates": self = .templates
        case "review": self = .review
        default: return nil
        }
    }

    var url: URL {
        switch self {
        case .voice: return URL(string: "multitimer://voice")!
        case .active: return URL(string: "multitimer://active")!
        case .today: return URL(string: "multitimer://today")!
        case .templates: return URL(string: "multitimer://templates")!
        case .review: return URL(string: "multitimer://review")!
        }
    }
}

/// 直前の操作を元に戻すための記録
struct UndoAction: Equatable, Sendable {
    var id = UUID()
    /// 「完了しました」など、画面に出す言葉
    var message: String
    var expiresAt: Date
    /// 操作前のタスク。nil はその操作で新しくできたタスク
    var tasksBefore: [UUID: TaskItem?]
    /// 操作前の設定（再通知の設定を変えたとき）
    var settingsBefore: AppSettings?
}

/// タスク・お気に入り・設定をまとめて持ち、変更のたびに保存・通知・同期・文字盤更新を行う。
/// iPhone と Watch の両方で同じものを使う。
@MainActor
final class TaskStore: ObservableObject {
    @Published private(set) var state: AppState
    /// 通知をタップしたときに開くタスク
    @Published var focusedTaskID: UUID?
    /// 文字盤・通知から開く画面
    @Published var route: AppRoute?
    /// 直前の操作の取り消し（PlanLimits.undoWindow 秒だけ）
    @Published private(set) var undoAction: UndoAction?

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
        initial.pruneRemoved(now: now())
        initial.prune(now: now(), retentionDays: PlanLimits(isPro: initial.isPro).storageRetentionDays)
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
        activeTasks.filter { $0.isOverdue(at: date) }
    }

    func upcomingTasks(at date: Date) -> [TaskItem] {
        activeTasks.filter { !$0.isOpenEnded && $0.dueDate > date }
    }

    /// 時間を決めない「やりかけ」（古い順）
    var openTasks: [TaskItem] {
        state.tasks.filter { $0.isActive && $0.isOpenEnded }.sorted { $0.createdAt < $1.createdAt }
    }

    /// 完了・取り消し済み（新しい順）
    /// 履歴に出す範囲の始まり（無料版は直近 7 日。それより前も消さずに残している）
    private var historyStart: Date {
        guard let days = limits.historyRetentionDays else { return .distantPast }
        return now().addingTimeInterval(-Double(days) * 24 * 60 * 60)
    }

    var historyTasks: [TaskItem] {
        let start = historyStart
        return state.tasks.filter {
            !$0.isActive && $0.status != .removed && ($0.completedAt ?? $0.updatedAt) >= start
        }.sorted {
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
        try addTasks(items.map { (title: $0.title, dueDate: Optional($0.dueDate)) }, templateID: nil)
    }

    /// 時間を決めない「やりかけ」を登録する。完了するまで、ときどき手首に知らせる。
    @discardableResult
    func addOpenTask(title: String) throws -> TaskItem {
        try addTasks([(title: title, dueDate: nil)], templateID: nil)[0]
    }

    /// dueDate が nil のものは「やりかけ」として登録する
    private func addTasks(_ items: [(title: String, dueDate: Date?)], templateID: UUID?) throws -> [TaskItem] {
        guard !items.isEmpty else { throw TaskError.nothingRecognized }
        let current = now()
        guard items.allSatisfy({ ($0.dueDate ?? .distantFuture) > current }) else { throw TaskError.pastDate }
        if let max = limits.maxActiveTasks {
            let active = state.tasks.filter(\.isActive).count
            guard active + items.count <= max else {
                if templateID != nil {
                    throw TaskError.templateOverLimit(needed: items.count, available: Swift.max(0, max - active), max: max)
                }
                throw TaskError.activeTaskLimit(max)
            }
        }
        let newTasks = items.map { item -> TaskItem in
            var task = TaskItem(title: Self.normalizedTitle(item.title), dueDate: item.dueDate ?? current, createdAt: current)
            task.templateID = templateID
            if item.dueDate == nil { task.openEnded = true }
            return task
        }
        recordUndo(newTasks.count > 1 ? "\(newTasks.count)件を登録しました" : "登録しました", taskIDs: newTasks.map(\.id))
        state.tasks.append(contentsOf: newTasks)
        commit()
        return newTasks
    }

    /// 音声一括登録。時刻は登録ボタンを押した時点から数え直す。
    @discardableResult
    func addParsed(_ parsed: [ParsedTask]) throws -> [TaskItem] {
        let current = now()
        return try addTasks(parsed.map { item -> (title: String, dueDate: Date?) in
            if item.spec == .open { return (item.title, nil) }
            return (item.title, VoiceParser.dueDate(for: item.spec, now: current, calendar: calendar))
        }, templateID: nil)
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

    /// ワンタップ完了。カレンダーの予定は消さない（完了状態はアプリの中だけで持つ）
    func complete(_ id: UUID) {
        updateActiveTask(id, undoMessage: "完了しました") { task, current in
            task.status = .completed
            task.completedAt = current
        }
    }

    /// あとで通知（既定 5 分後）
    func snooze(_ id: UUID, minutes: Int? = nil) {
        let minutes = max(1, minutes ?? state.settings.snoozeMinutes)
        updateActiveTask(id, undoMessage: "\(minutes)分後にしました") { task, current in
            task.dueDate = current.addingTimeInterval(Double(minutes) * 60)
            task.snoozeCount += 1
            // やりかけは「あとで通知」の時刻に知らせる時間つきのタスクになる
            task.openEnded = nil
        }
    }

    /// 取り消し（削除）。カレンダーの予定は消さない
    /// 申し送った：次の人に引き継いだので、自分の一覧と知らせから外す（取り消しとは分けて残す）
    func handOver(_ id: UUID) {
        updateActiveTask(id, undoMessage: "申し送りにしました") { task, current in
            task.status = .cancelled
            task.handedOver = true
            task.carriedOver = nil
            task.completedAt = current
        }
    }

    func cancel(_ id: UUID) {
        updateActiveTask(id, undoMessage: "取り消しました") { task, current in
            task.status = .cancelled
            task.completedAt = current
        }
    }

    /// 時刻を変える
    func changeDueDate(_ id: UUID, to date: Date) throws {
        guard date > now() else { throw TaskError.pastDate }
        updateActiveTask(id, undoMessage: "時刻を変えました") { task, _ in
            task.dueDate = date
            task.openEnded = nil
        }
    }

    /// 名前を変える
    func rename(_ id: UUID, to title: String) {
        updateActiveTask(id, undoMessage: nil) { task, _ in
            task.title = Self.normalizedTitle(title)
        }
    }

    /// どこまでやったかを残す（空にすると消す）
    func setNote(_ id: UUID, _ note: String?) {
        let trimmed = note?.trimmingCharacters(in: .whitespacesAndNewlines)
        updateActiveTask(id, undoMessage: nil) { task, _ in
            task.note = (trimmed?.isEmpty ?? true) ? nil : trimmed
        }
    }

    /// このタスクをカレンダーに書き出すか（nil は設定に従う）
    func setCalendarExport(_ id: UUID, _ value: Bool?) {
        updateActiveTask(id, undoMessage: nil) { task, _ in
            task.calendarExport = value
        }
    }

    private func updateActiveTask(_ id: UUID, undoMessage: String?, _ change: (inout TaskItem, Date) -> Void) {
        guard let index = state.tasks.firstIndex(where: { $0.id == id }),
              state.tasks[index].isActive else { return }
        let current = now()
        if let undoMessage { recordUndo(undoMessage, taskIDs: [id]) }
        change(&state.tasks[index], current)
        state.tasks[index].updatedAt = current
        commit()
    }

    // MARK: - 元に戻す

    /// いま取り消せる操作（時間が過ぎたものは nil）
    func currentUndo(at date: Date? = nil) -> UndoAction? {
        guard let action = undoAction, action.expiresAt > (date ?? now()) else { return nil }
        return action
    }

    /// 操作の前の状態を覚えておく。新しく作るタスクの ID は「前はなかった」として覚える
    private func recordUndo(_ message: String, taskIDs: [UUID], settingsBefore: AppSettings? = nil) {
        var before: [UUID: TaskItem?] = [:]
        for id in taskIDs {
            before[id] = .some(state.tasks.first { $0.id == id })
        }
        undoAction = UndoAction(
            message: message,
            expiresAt: now().addingTimeInterval(PlanLimits.undoWindow),
            tasksBefore: before,
            settingsBefore: settingsBefore
        )
    }

    /// 直前の操作を元に戻す。通知・同期・カレンダー連携の情報も操作前に戻る。
    @discardableResult
    func undo() -> Bool {
        guard let action = currentUndo() else {
            undoAction = nil
            return false
        }
        let current = now()
        for (id, before) in action.tasksBefore {
            let index = state.tasks.firstIndex { $0.id == id }
            switch (before, index) {
            case (let item?, let index?):
                var restored = item
                // 同期で操作後の状態に負けないよう、更新日時だけは今にする
                restored.updatedAt = current
                state.tasks[index] = restored
            case (let item?, nil):
                var restored = item
                restored.updatedAt = current
                state.tasks.append(restored)
            case (nil, let index?):
                // 登録の取り消し：履歴にも残さない
                state.tasks[index].status = .removed
                state.tasks[index].completedAt = current
                state.tasks[index].updatedAt = current
            case (nil, nil):
                break
            }
        }
        if let settings = action.settingsBefore {
            state.settings = settings
            state.settingsUpdatedAt = current
        }
        undoAction = nil
        commit()
        return true
    }

    func dismissUndo() {
        undoAction = nil
    }

    // MARK: - 通知の一時停止

    /// 一時停止中か
    func isPaused(at date: Date? = nil) -> Bool {
        guard let until = state.pauseUntil else { return false }
        return until > (date ?? now())
    }

    /// 通知を止める（15分・30分・1時間・2時間・任意）。無期限には止めない
    func pauseNotifications(minutes: Int) {
        let minutes = min(max(1, minutes), PlanLimits.maxPauseMinutes)
        let current = now()
        state.pauseUntil = current.addingTimeInterval(Double(minutes) * 60)
        state.pauseOrigin = .current
        state.pauseUpdatedAt = current
        commit()
    }

    /// 今すぐ再開する。止めていた間に時間が来た未完了タスクがあれば、まとめて 1 回だけ知らせる
    func resumeNotifications() {
        guard isPaused() else { return }
        let current = now()
        // 1 秒後に再開したことにして、まとめの通知を予約する
        state.pauseUntil = current.addingTimeInterval(1)
        state.pauseOrigin = .current
        state.pauseUpdatedAt = current
        commit()
    }

    // MARK: - 勤務

    /// いまの勤務（勤務中でなければ nil）
    func activeShift(at date: Date? = nil) -> ShiftSession? {
        guard let shift = state.shift, shift.isActive(at: date ?? now()) else { return nil }
        return shift
    }

    /// 勤務を終えるときの、残っていることの扱い
    enum ShiftEndChoice: Sendable {
        /// すべて申し送った（一覧から外す）
        case handOverAll
        /// 次の勤務へ持ち越す（残し、勤務外は知らせない）
        case carryOver
    }

    /// 勤務を始める。終わる予定の時刻の少し前に「申し送り前の確認」を知らせる。
    /// 前の勤務から持ち越したものは、ふつうのやりかけ・未完了に戻す。
    func startShift(end: Date) {
        let current = now()
        guard end > current else { return }
        for i in state.tasks.indices where state.tasks[i].isActive && state.tasks[i].isCarriedOver {
            state.tasks[i].carriedOver = nil
            state.tasks[i].updatedAt = current
        }
        state.shift = ShiftSession(start: current, end: end)
        state.shiftUpdatedAt = current
        commit()
    }

    /// 勤務を終える（申し送り前の一覧は、この勤務の分を見られる）。
    /// 残っていることは消さず、申し送ったか持ち越すかを選んでもらう。
    func endShift(remaining choice: ShiftEndChoice = .carryOver) {
        guard var shift = state.shift, shift.endedAt == nil else { return }
        let current = now()
        let remainingIDs = Set(shiftReview(at: current).remaining.map(\.id))
        for i in state.tasks.indices where remainingIDs.contains(state.tasks[i].id) {
            switch choice {
            case .handOverAll:
                state.tasks[i].status = .cancelled
                state.tasks[i].handedOver = true
                state.tasks[i].completedAt = current
            case .carryOver:
                state.tasks[i].carriedOver = true
            }
            state.tasks[i].updatedAt = current
        }
        shift.endedAt = current
        state.shift = shift
        state.shiftUpdatedAt = current
        commit()
    }

    // MARK: - 勤務中のメモ

    /// 気になったこと・特徴的だったことを時刻つきで残す
    @discardableResult
    func addNote(_ text: String) -> ShiftNote? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let note = ShiftNote(text: trimmed, createdAt: now())
        state.notes.append(note)
        commit()
        return note
    }

    /// メモを書き直す（空にすると消す）
    func updateNote(_ id: UUID, text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let index = state.notes.firstIndex(where: { $0.id == id && !$0.deleted }) else { return }
        if trimmed.isEmpty { return deleteNote(id) }
        guard state.notes[index].text != trimmed else { return }
        state.notes[index].text = trimmed
        state.notes[index].updatedAt = now()
        commit()
    }

    func deleteNote(_ id: UUID) {
        guard let index = state.notes.firstIndex(where: { $0.id == id && !$0.deleted }) else { return }
        state.notes[index].deleted = true
        state.notes[index].updatedAt = now()
        commit()
    }

    // MARK: - テンプレート（一括登録）

    func addTemplate(name: String, items: [TemplateItem]) throws {
        guard !items.isEmpty else { throw TaskError.emptyTemplate }
        if let max = limits.maxTemplates, state.templates.count >= max {
            throw TaskError.templateLimit(max)
        }
        state.templates.append(TaskTemplate(name: Self.normalizedTitle(name), items: items))
        touchTemplates()
    }

    func updateTemplate(_ template: TaskTemplate) throws {
        guard !template.items.isEmpty else { throw TaskError.emptyTemplate }
        guard let index = state.templates.firstIndex(where: { $0.id == template.id }) else { return }
        var updated = template
        updated.name = Self.normalizedTitle(template.name)
        state.templates[index] = updated
        touchTemplates()
    }

    func deleteTemplates(_ ids: Set<UUID>) {
        state.templates.removeAll { ids.contains($0.id) }
        touchTemplates()
    }

    func moveTemplates(from source: IndexSet, to destination: Int) {
        state.templates.move(fromOffsets: source, toOffset: destination)
        touchTemplates()
    }

    private func touchTemplates() {
        state.templatesUpdatedAt = now()
        commit()
    }

    /// 二重登録とみなす時間（同じテンプレートをこの秒数以内にもう一度押したら確認する）
    static let templateDuplicateWindow: TimeInterval = 5 * 60

    /// テンプレートのタスクをまとめて登録する。
    /// 無料版で上限を超える場合は 1 件も登録せず、何件足りないかを伝える（黙って一部だけ登録しない）。
    /// 少し前に同じテンプレートを登録していれば、allowDuplicate が false のあいだは登録しない。
    @discardableResult
    func startTemplate(_ template: TaskTemplate, allowDuplicate: Bool = false) throws -> [TaskItem] {
        guard limits.allowsTemplates else { throw TaskError.proOnly }
        guard !template.items.isEmpty else { throw TaskError.emptyTemplate }
        let current = now()
        if !allowDuplicate {
            let recent = state.tasks.contains {
                $0.templateID == template.id && $0.isActive
                    && current.timeIntervalSince($0.createdAt) < Self.templateDuplicateWindow
            }
            if recent { throw TaskError.templateRecentlyStarted }
        }
        let items = template.items.map { item -> (title: String, dueDate: Date?) in
            switch item.timing {
            case .after(let seconds):
                // 「すぐ」は 1 秒後（過去の時刻では登録できないため）
                return (item.title, current.addingTimeInterval(Swift.max(1, seconds)))
            case .at(let hour, let minute):
                return (item.title, VoiceParser.dueDate(for: .at(hour: hour, minute: minute), now: current, calendar: calendar))
            }
        }
        return try addTasks(items, templateID: template.id)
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
        if !limits.allowsCalendarAutoSync { settings.calendarAutoSync = false }
        let old = state.settings
        if old.renotifyIntervalMinutes != settings.renotifyIntervalMinutes
            || old.renotifyCount != settings.renotifyCount
            || old.snoozeMinutes != settings.snoozeMinutes {
            recordUndo("再通知の設定を変えました", taskIDs: [], settingsBefore: old)
        }
        state.settings = settings
        state.settingsUpdatedAt = now()
        commit()
    }

    /// 有料版の状態。アプリ内課金は未実装のため、現時点では開発用の切り替えからのみ呼ぶ。
    /// 履歴に出す勤務中のメモ
    var historyNotes: [ShiftNote] {
        let start = historyStart
        return state.notes.filter { !$0.deleted && $0.createdAt >= start }
    }

    /// 有料版の契約の状態を反映する。やめても、登録済みのタスク・通知・テンプレート・履歴は消さない
    /// （上限を超えている分は新しい登録だけを止める）。
    func setPro(_ isPro: Bool) {
        guard state.isPro != isPro else { return }
        state.isPro = isPro
        state.isProUpdatedAt = now()
        if !isPro {
            state.settings.currentMode = nil
            state.settings.calendarAutoSync = false
        }
        commit()
    }

    // MARK: - カレンダー連携

    /// 書き出した予定・結び直した予定とのつながりを記録する
    func applyCalendarLinks(_ links: [UUID: CalendarLink]) {
        guard !links.isEmpty else { return }
        let current = now()
        for (id, link) in links {
            guard let index = state.tasks.firstIndex(where: { $0.id == id }) else { continue }
            state.tasks[index].calendarEventID = link.eventKey
            // もう一方の端末にもつながりを伝えるため更新日時を進める。
            // そろえた日時を同じにして「タスク側が変わった」と見なさないようにする
            state.tasks[index].updatedAt = current
            state.tasks[index].calendarSyncedAt = max(current, link.syncedAt)
        }
        commit()
    }

    /// カレンダー側で変わった名前・日時をタスクに反映する（完了状態はアプリの中だけで持つので変えない）
    func applyCalendarPulls(_ pulls: [CalendarPull]) {
        guard !pulls.isEmpty else { return }
        let current = now()
        for pull in pulls {
            guard let index = state.tasks.firstIndex(where: { $0.id == pull.taskID }),
                  state.tasks[index].isActive else { continue }
            state.tasks[index].title = Self.normalizedTitle(pull.title)
            state.tasks[index].dueDate = pull.start
            state.tasks[index].updatedAt = current
            state.tasks[index].calendarSyncedAt = current
        }
        commit()
    }

    /// カレンダーの予定をタスクとして取り込む。
    /// 無料版の上限を超える分は取り込まず、その件数を返す（黙って捨てない）。
    @discardableResult
    func importCalendarEvents(_ events: [CalendarEventSnapshot]) -> (imported: Int, skipped: Int) {
        let current = now()
        let future = events.filter { $0.start > current }.sorted { $0.start < $1.start }
        guard !future.isEmpty else { return (0, 0) }
        var available = future.count
        if let max = limits.maxActiveTasks {
            available = Swift.max(0, max - state.tasks.filter(\.isActive).count)
        }
        let taking = future.prefix(available)
        for event in taking {
            var task = TaskItem(title: Self.normalizedTitle(event.title), dueDate: event.start, createdAt: current)
            task.calendarEventID = event.key
            task.calendarSyncedAt = current
            task.importedFromCalendar = true
            state.tasks.append(task)
        }
        if !taking.isEmpty { commit() }
        return (taking.count, future.count - taking.count)
    }

    // MARK: - 同期・更新

    /// もう一方の端末から届いたデータを取り込む
    func receive(_ remote: AppState) {
        var merged = state
        merged.merge(remote)
        merged.prune(now: now(), retentionDays: PlanLimits(isPro: merged.isPro).storageRetentionDays)
        merged.pruneRemoved(now: now())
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
        state.prune(now: current, retentionDays: limits.storageRetentionDays)
        state.pruneRemoved(now: current)
        if let until = state.pauseUntil, until <= current.addingTimeInterval(-24 * 60 * 60) {
            // 一時停止が終わって 1 日たったら記録を片づける
            state.pauseUntil = nil
            state.pauseOrigin = nil
        }
        storage.save(state)
        if let notifier {
            notifier.reschedule(
                notificationPlan(now: current),
                snoozeMinutes: state.settings.snoozeMinutes,
                activeTaskIDs: Set(state.tasks.filter(\.isActive).map(\.id))
            )
        }
        if sendSync {
            sync?.send(state.syncPayload(now: current))
        }
        #if canImport(WidgetKit)
        WidgetCenter.shared.reloadAllTimelines()
        #endif
    }

    /// いまの状態から、予約する通知を組み立てる
    func notificationPlan(now current: Date) -> [PlannedNotification] {
        let active = state.tasks.filter(\.isActive)
        let pauseOrigin = state.pauseOrigin ?? .phone
        return NotificationPlanner.plan(NotificationPlanner.Input(
            ownTasks: active.filter { $0.origin == .current },
            allActiveTasks: active,
            settings: state.settings,
            pauseUntil: state.pauseUntil,
            sendsResumeSummary: pauseOrigin == .current,
            sendsMorningSummary: DeviceKind.current == .phone,
            plannedCountByDay: plannedOccurrenceCounts(from: current, days: NotificationPlanner.morningSummaryDays),
            now: current,
            calendar: calendar,
            shift: state.shift,
            sendsShiftReminder: state.shift?.origin == .current
        ))
    }

    /// 今日から days 日分、まだタスクになっていない繰り返し予定の回数（日の始まり → 件数）
    private func plannedOccurrenceCounts(from current: Date, days: Int) -> [Date: Int] {
        guard !activeSchedules.isEmpty else { return [:] }
        var result: [Date: Int] = [:]
        let today = calendar.startOfDay(for: current)
        for offset in 0..<days {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today) else { continue }
            result[day] = calendarItems(on: day, calendar: calendar).filter {
                if case .planned = $0.kind { return true }
                return false
            }.count
        }
        return result
    }

    static func normalizedTitle(_ title: String) -> String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? VoiceParser.defaultTitle : trimmed
    }
}
