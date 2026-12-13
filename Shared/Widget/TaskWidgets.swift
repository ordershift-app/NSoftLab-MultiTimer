import SwiftUI
import WidgetKit

// Apple Watch の文字盤と iPhone のロック画面のウィジェット（同じコードを両方で使う）。
// 4 種類を用意し、1 つの文字盤・ロック画面に複数並べられる。
// ・すぐ登録：タップで音声登録の画面を開く
// ・お気に入り：タップでお気に入りを開く（もう 1 タップで登録＝2 タップ）
// ・件数：未完了・時間切れ・一時停止中を表示し、タップで未完了の一覧を開く
// ・次の予定：次のタスク名・時刻・残り時間（名前を隠す設定あり）
// 表示は OS が決めた間隔で更新されるため、即時の反映は保証しない。

enum WidgetFamilies {
    #if os(watchOS)
    static let accessory: [WidgetFamily] = [.accessoryCircular, .accessoryCorner, .accessoryInline, .accessoryRectangular]
    #else
    static let accessory: [WidgetFamily] = [.accessoryCircular, .accessoryInline, .accessoryRectangular]
    #endif
}

private enum WidgetLinks {
    static let voice = URL(string: "multitimer://voice")!
    static let active = URL(string: "multitimer://active")!
    static let favorites = URL(string: "multitimer://favorites")!
}

struct TaskEntry: TimelineEntry {
    let date: Date
    let next: TaskItem?
    let activeCount: Int
    let overdueCount: Int
    let pauseUntil: Date?
    let hideNames: Bool
    var openCount = 0

    var isPaused: Bool {
        guard let pauseUntil else { return false }
        return pauseUntil > date
    }

    var nextIsOverdue: Bool {
        guard let next else { return false }
        return next.isOverdue(at: date)
    }

    var nextIsOpen: Bool { next?.isOpenEnded == true }

    /// 名前を隠す設定のときは「次のタスク」「やりかけ」とだけ出す
    var nextTitle: String {
        guard let next else { return "未完了なし" }
        if hideNames { return next.isOpenEnded ? "やりかけ" : "次のタスク" }
        return next.isOpenEnded ? "やりかけ：\(next.title)" : next.title
    }

    /// 「未完了：3件」「時間切れ：2件」「未完了なし」「通知停止中」
    var statusText: String {
        if isPaused { return "通知停止中" }
        if overdueCount > 0 { return "時間切れ：\(overdueCount)件" }
        if activeCount > 0 { return "未完了：\(activeCount)件" }
        return "未完了なし"
    }
}

struct TaskTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> TaskEntry {
        Self.sample
    }

    func getSnapshot(in context: Context, completion: @escaping (TaskEntry) -> Void) {
        if context.isPreview {
            completion(Self.sample)
        } else {
            let state = Self.loadState()
            completion(Self.entry(at: Date(), state: state))
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<TaskEntry>) -> Void) {
        let state = Self.loadState()
        let now = Date()
        // 予定時刻・一時停止の終わりごとに表示を切り替える（残り時間は Text のタイマーが自動で進める）
        var changes = Self.active(state).filter { !$0.isOpenEnded }.map(\.dueDate).filter { $0 > now }
        if let until = state.pauseUntil, until > now { changes.append(until) }
        let upcoming = changes.sorted().prefix(20)
        let entries = ([now] + upcoming).map { Self.entry(at: $0, state: state) }
        let policy: TimelineReloadPolicy = upcoming.isEmpty
            ? .after(now.addingTimeInterval(30 * 60))
            : .atEnd
        completion(Timeline(entries: entries, policy: policy))
    }

    private static func loadState() -> AppState {
        FileStateStorage.shared().load() ?? AppState()
    }

    private static func active(_ state: AppState) -> [TaskItem] {
        state.tasks.filter(\.isActive).sorted { $0.dueDate < $1.dueDate }
    }

    static func entry(at date: Date, state: AppState) -> TaskEntry {
        let active = active(state)
        let overdue = active.filter { $0.isOverdue(at: date) }
        // 出す順：時間を過ぎたもの → いちばん古いやりかけ → 次に時間が来るもの
        let oldestOpen = active.filter(\.isOpenEnded).min { $0.createdAt < $1.createdAt }
        let next = overdue.first ?? oldestOpen ?? active.first(where: { !$0.isOpenEnded && $0.dueDate > date })
        return TaskEntry(
            date: date,
            next: next,
            activeCount: active.count,
            overdueCount: overdue.count,
            pauseUntil: state.pauseUntil,
            hideNames: state.settings.hideTaskNamesOnWatchFace,
            openCount: active.filter(\.isOpenEnded).count
        )
    }

    static let sample = TaskEntry(
        date: Date(),
        next: TaskItem(title: "点滴確認", dueDate: Date().addingTimeInterval(12 * 60 + 35)),
        activeCount: 3,
        overdueCount: 1,
        pauseUntil: nil,
        hideNames: false
    )
}

// MARK: - すぐ登録

struct QuickAddWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: TaskEntry

    var body: some View {
        content
            .widgetURL(WidgetLinks.voice)
            .containerBackground(for: .widget) { Color.clear }
            .accessibilityLabel("音声でタスクを登録")
    }

    @ViewBuilder
    private var content: some View {
        switch family {
        #if os(watchOS)
        case .accessoryCorner:
            Image(systemName: "mic.fill")
                .font(.title3)
                .widgetLabel("登録")
        #endif
        case .accessoryInline:
            Label("話して登録", systemImage: "mic.fill")
        case .accessoryRectangular:
            HStack {
                Image(systemName: "mic.circle.fill")
                    .font(.title)
                VStack(alignment: .leading) {
                    Text("話して登録")
                        .font(.headline)
                    Text("タップですぐ入力")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        default:
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "mic.fill")
                    .font(.title2)
            }
        }
    }
}

struct QuickAddWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "QuickAddWidget", provider: TaskTimelineProvider()) { entry in
            QuickAddWidgetView(entry: entry)
        }
        .configurationDisplayName("すぐ登録")
        .description("タップで音声登録を開きます")
        .supportedFamilies(WidgetFamilies.accessory)
    }
}

// MARK: - お気に入り

struct FavoritesWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: TaskEntry

    var body: some View {
        content
            .widgetURL(WidgetLinks.favorites)
            .containerBackground(for: .widget) { Color.clear }
            .accessibilityLabel("お気に入りを開く")
    }

    @ViewBuilder
    private var content: some View {
        switch family {
        #if os(watchOS)
        case .accessoryCorner:
            Image(systemName: "star.fill")
                .font(.title3)
                .widgetLabel("お気に入り")
        #endif
        case .accessoryInline:
            Label("お気に入りで登録", systemImage: "star.fill")
        case .accessoryRectangular:
            HStack {
                Image(systemName: "star.circle.fill")
                    .font(.title)
                VStack(alignment: .leading) {
                    Text("お気に入り")
                        .font(.headline)
                    Text("タップして選ぶだけ")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        default:
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "star.fill")
                    .font(.title2)
            }
        }
    }
}

struct FavoritesWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "FavoritesWidget", provider: TaskTimelineProvider()) { entry in
            FavoritesWidgetView(entry: entry)
        }
        .configurationDisplayName("お気に入り")
        .description("タップでお気に入りを開きます。選ぶだけで登録できます")
        .supportedFamilies(WidgetFamilies.accessory)
    }
}

// MARK: - 件数

struct CountWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: TaskEntry

    var body: some View {
        content
            .widgetURL(WidgetLinks.active)
            .containerBackground(for: .widget) { Color.clear }
            .accessibilityLabel(entry.statusText)
    }

    private var symbol: String {
        if entry.isPaused { return "bell.slash.fill" }
        if entry.overdueCount > 0 { return "exclamationmark.circle.fill" }
        return entry.activeCount > 0 ? "checklist" : "checkmark.circle"
    }

    @ViewBuilder
    private var content: some View {
        switch family {
        #if os(watchOS)
        case .accessoryCorner:
            Text("\(entry.activeCount)")
                .font(.title3.bold())
                .widgetLabel(entry.statusText)
        #endif
        case .accessoryInline:
            Label(entry.statusText, systemImage: symbol)
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                Label(entry.isPaused ? "通知停止中" : "未完了：\(entry.activeCount)件", systemImage: symbol)
                    .font(.headline)
                Text("時間切れ：\(entry.overdueCount)件")
                    .foregroundStyle(entry.overdueCount > 0 ? Theme.overdue : .secondary)
                if entry.openCount > 0 {
                    Text("やりかけ：\(entry.openCount)件")
                        .font(.caption2)
                }
                if entry.isPaused, let until = entry.pauseUntil {
                    Text("\(DurationFormatter.clock(until)) に再開")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        default:
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 0) {
                    Image(systemName: symbol)
                        .font(.caption)
                    Text("\(entry.overdueCount > 0 ? entry.overdueCount : entry.activeCount)")
                        .font(.title3.bold())
                }
            }
        }
    }
}

struct CountWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "CountWidget", provider: TaskTimelineProvider()) { entry in
            CountWidgetView(entry: entry)
        }
        .configurationDisplayName("未完了の件数")
        .description("未完了・時間切れの件数と一時停止中の表示。タップで未完了の一覧を開きます")
        .supportedFamilies(WidgetFamilies.accessory)
    }
}

// MARK: - 次の予定

struct NextTaskWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: TaskEntry

    var body: some View {
        content
            .widgetURL(WidgetLinks.active)
            .containerBackground(for: .widget) { Color.clear }
    }

    @ViewBuilder
    private var remaining: some View {
        if let next = entry.next {
            if entry.nextIsOpen {
                Text("終わったら完了")
                    .foregroundStyle(.secondary)
            } else if entry.nextIsOverdue {
                Text("時間切れ")
                    .foregroundStyle(Theme.overdue)
            } else {
                Text(next.dueDate, style: .timer)
                    .monospacedDigit()
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch family {
        #if os(watchOS)
        case .accessoryCorner:
            Image(systemName: entry.nextIsOverdue ? "exclamationmark.circle" : "timer")
                .font(.title3)
                .widgetLabel {
                    if let next = entry.next, !entry.nextIsOverdue, !entry.nextIsOpen {
                        Text(next.dueDate, style: .timer)
                    } else {
                        Text(entry.nextTitle)
                    }
                }
        #endif
        case .accessoryInline:
            if let next = entry.next {
                if entry.nextIsOpen {
                    Text(entry.nextTitle)
                } else if entry.nextIsOverdue {
                    Text("\(entry.nextTitle) 時間切れ")
                } else {
                    Text("\(entry.nextTitle) ") + Text(next.dueDate, style: .timer)
                }
            } else {
                Text("未完了なし")
            }
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                Text(entry.nextTitle)
                    .font(.headline)
                    .lineLimit(1)
                if let next = entry.next {
                    HStack(spacing: 4) {
                        if !next.isOpenEnded {
                            Text(DurationFormatter.clock(next.dueDate))
                                .foregroundStyle(.secondary)
                        }
                        remaining
                    }
                }
                if entry.isPaused {
                    Label("通知停止中", systemImage: "bell.slash.fill")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        default:
            ZStack {
                AccessoryWidgetBackground()
                if entry.nextIsOpen {
                    Image(systemName: "hand.point.up.left.fill")
                        .font(.title3)
                } else if let next = entry.next, !entry.nextIsOverdue {
                    Text(next.dueDate, style: .timer)
                        .font(.caption2.monospacedDigit())
                        .multilineTextAlignment(.center)
                        .minimumScaleFactor(0.6)
                        .padding(2)
                } else {
                    Image(systemName: entry.next == nil ? "checkmark" : "exclamationmark")
                        .font(.title3)
                }
            }
        }
    }
}

struct NextTaskWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "MultiTimerWidget", provider: TaskTimelineProvider()) { entry in
            NextTaskWidgetView(entry: entry)
        }
        .configurationDisplayName("やりかけ・次の予定")
        .description("いちばん古いやりかけ、または次のタスクの名前・時刻・残り時間")
        .supportedFamilies(WidgetFamilies.accessory)
    }
}
