import Combine
import EventKit
import Foundation

/// iPhone のカレンダー（EventKit）との読み書き。
/// iPhone 標準のカレンダーに追加した Google カレンダー・iCloud などのアカウントも、ここから扱える
/// （Google のログインやサーバーは使わない）。
/// 予定から読むのは名前と開始日時だけ。カレンダーの情報を広告や外部へ送ることはしない。
@MainActor
final class CalendarService: ObservableObject {
    static let shared = CalendarService()

    @Published private(set) var status: EKAuthorizationStatus
    @Published private(set) var lastMessage: String?
    @Published private(set) var isSyncing = false

    private let eventStore = EKEventStore()
    private var cancellables: Set<AnyCancellable> = []
    private weak var store: TaskStore?
    /// 書き出した予定の長さ
    private let eventDuration: TimeInterval = 15 * 60
    /// 読み書きする期間
    private let lookBack: TimeInterval = 24 * 60 * 60
    private let lookAhead: TimeInterval = 60 * 24 * 60 * 60

    private init() {
        status = EKEventStore.authorizationStatus(for: .event)
    }

    var hasAccess: Bool { status == .fullAccess }

    /// カレンダーへのアクセスを求める（設定画面で利用者が連携を選んだときだけ呼ぶ）
    func requestAccess() async -> Bool {
        let granted = (try? await eventStore.requestFullAccessToEvents()) ?? false
        status = EKEventStore.authorizationStatus(for: .event)
        return granted
    }

    /// 書き出せるカレンダー
    func writableCalendars() -> [EKCalendar] {
        guard hasAccess else { return [] }
        return eventStore.calendars(for: .event)
            .filter(\.allowsContentModifications)
            .sorted { ($0.source.title, $0.title) < ($1.source.title, $1.title) }
    }

    /// 取り込み元に選べるカレンダー
    func allCalendars() -> [EKCalendar] {
        guard hasAccess else { return [] }
        return eventStore.calendars(for: .event)
            .sorted { ($0.source.title, $0.title) < ($1.source.title, $1.title) }
    }

    var defaultCalendarTitle: String {
        eventStore.defaultCalendarForNewEvents?.title ?? "既定のカレンダー"
    }

    // MARK: - 自動同期（有料版）

    /// アプリが前に来たとき・カレンダーが変わったとき・タスクが変わったときに、自動で同期する
    func startAutoSync(store: TaskStore) {
        self.store = store
        guard cancellables.isEmpty else { return }
        NotificationCenter.default.publisher(for: .EKEventStoreChanged)
            .debounce(for: .seconds(2), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.autoSyncIfEnabled() }
            .store(in: &cancellables)
        store.$state
            .map(\.tasks)
            .removeDuplicates()
            .debounce(for: .seconds(3), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.autoSyncIfEnabled() }
            .store(in: &cancellables)
    }

    func autoSyncIfEnabled() {
        guard let store, store.limits.allowsCalendarAutoSync, store.state.settings.calendarAutoSync else { return }
        let settings = store.state.settings
        _ = sync(
            store: store,
            exporting: settings.calendarExportMode != .off || store.state.tasks.contains { $0.calendarExport == true },
            importing: !settings.calendarImportCalendarIDs.isEmpty
        )
    }

    // MARK: - 同期

    /// 書き出し・取り込み・変更の反映をまとめて行う。失敗してもタスクは消えない。
    @discardableResult
    func sync(store: TaskStore, exporting: Bool, importing: Bool) -> String {
        status = EKEventStore.authorizationStatus(for: .event)
        guard hasAccess else {
            return finish("カレンダーへのアクセスが許可されていません。iPhone の設定アプリ →「TaskSave」→「カレンダー」で「フルアクセス」を選んでください。")
        }
        guard !isSyncing else { return lastMessage ?? "" }
        isSyncing = true
        defer { isSyncing = false }

        let settings = store.state.settings
        let exportCalendar = settings.calendarExportCalendarID.flatMap(eventStore.calendar(withIdentifier:))
            ?? eventStore.defaultCalendarForNewEvents
        let importCalendars = importing
            ? settings.calendarImportCalendarIDs.compactMap(eventStore.calendar(withIdentifier:))
            : []
        var searchCalendars = importCalendars
        if let exportCalendar, !searchCalendars.contains(where: { $0.calendarIdentifier == exportCalendar.calendarIdentifier }) {
            searchCalendars.append(exportCalendar)
        }

        let now = Date()
        var ekEvents: [String: EKEvent] = [:]
        var snapshots: [CalendarEventSnapshot] = []
        if !searchCalendars.isEmpty {
            let predicate = eventStore.predicateForEvents(
                withStart: now.addingTimeInterval(-lookBack),
                end: now.addingTimeInterval(lookAhead),
                calendars: searchCalendars
            )
            let importIDs = Set(importCalendars.map(\.calendarIdentifier))
            for event in eventStore.events(matching: predicate) {
                guard let key = Self.key(for: event) else { continue }
                ekEvents[key] = event
                let linked = Self.linkedTaskID(event.url)
                // 書き出し先だけのカレンダーにある他の予定は取り込みの対象にしない
                guard linked != nil || importIDs.contains(event.calendar.calendarIdentifier) || store.state.tasks.contains(where: { $0.calendarEventID == key }) else { continue }
                snapshots.append(CalendarEventSnapshot(
                    key: key,
                    title: event.title ?? "",
                    start: event.startDate,
                    lastModified: event.lastModifiedDate,
                    isAllDay: event.isAllDay,
                    linkedTaskID: linked
                ))
            }
        }

        let plan = CalendarSyncEngine.plan(
            tasks: store.state.tasks,
            events: snapshots,
            exportEnabled: exporting,
            exportMode: settings.calendarExportMode,
            importEnabled: importing,
            now: now,
            calendar: .current
        )

        var links: [UUID: CalendarLink] = [:]
        var failures = 0

        // 1. 新しく書き出す
        if let exportCalendar {
            for task in plan.create {
                let event = EKEvent(eventStore: eventStore)
                event.calendar = exportCalendar
                event.title = task.title
                event.startDate = task.dueDate
                event.endDate = task.dueDate.addingTimeInterval(eventDuration)
                event.url = URL(string: "multitimer://task/\(task.id.uuidString)")
                do {
                    try eventStore.save(event, span: .thisEvent, commit: false)
                    if let key = Self.key(for: event) {
                        links[task.id] = CalendarLink(eventKey: key, syncedAt: Date())
                    }
                } catch {
                    failures += 1
                }
            }
        } else if !plan.create.isEmpty {
            failures += plan.create.count
        }

        // 2. タスクの変更を予定へ（名前と時刻だけ。予定を消すことはしない）
        for push in plan.push {
            guard let event = ekEvents[push.eventKey] else { continue }
            let length = max(60, event.endDate.timeIntervalSince(event.startDate))
            event.title = push.task.title
            event.startDate = push.task.dueDate
            event.endDate = push.task.dueDate.addingTimeInterval(length)
            do {
                try eventStore.save(event, span: .thisEvent, commit: false)
                links[push.task.id] = CalendarLink(eventKey: Self.key(for: event) ?? push.eventKey, syncedAt: Date())
            } catch {
                failures += 1
            }
        }

        do {
            try eventStore.commit()
        } catch {
            // 書き込めなかった分はつながりを記録しない（次回もう一度書き出す）
            eventStore.reset()
            links = [:]
            failures += plan.create.count + plan.push.count
        }

        for (taskID, key) in plan.relink where links[taskID] == nil {
            links[taskID] = CalendarLink(eventKey: key, syncedAt: Date())
        }
        store.applyCalendarLinks(links)

        // 3. 予定の変更をタスクへ
        store.applyCalendarPulls(plan.pull)

        // 4. 取り込み
        let imported = store.importCalendarEvents(plan.importEvents)

        var parts: [String] = []
        let created = plan.create.filter { links[$0.id] != nil }.count
        if created > 0 { parts.append("書き出し \(created)件") }
        let pushed = plan.push.filter { links[$0.task.id] != nil }.count
        if pushed > 0 { parts.append("カレンダーへ反映 \(pushed)件") }
        if !plan.pull.isEmpty { parts.append("カレンダーから反映 \(plan.pull.count)件") }
        if imported.imported > 0 { parts.append("取り込み \(imported.imported)件") }
        var message = parts.isEmpty ? "変更はありませんでした" : parts.joined(separator: "・")
        if imported.skipped > 0 {
            message += "。無料版の同時登録の上限のため、\(imported.skipped)件は取り込んでいません"
        }
        if failures > 0 {
            message += "。\(failures)件は書き込めませんでした（タスクはそのまま残っています。次回もう一度試します）"
        }
        return finish(message)
    }

    private func finish(_ message: String) -> String {
        lastMessage = message
        return message
    }

    /// 予定の ID。繰り返しの予定は回ごとに分けるため、回の日時をつなぐ
    static func key(for event: EKEvent) -> String? {
        guard let id = event.eventIdentifier, !id.isEmpty else { return nil }
        if event.hasRecurrenceRules {
            return "\(id)|\(Int(event.occurrenceDate.timeIntervalSince1970))"
        }
        return id
    }

    /// このアプリが書き出した予定なら、元のタスクの ID
    static func linkedTaskID(_ url: URL?) -> UUID? {
        guard let url, url.scheme == "multitimer", url.host == "task" else { return nil }
        return UUID(uuidString: url.lastPathComponent)
    }
}
