import SwiftUI
import WidgetKit

/// 文字盤のコンプリケーション。次のタスクの残り時間と未完了件数を出し、タップでアプリを開く。
struct TaskEntry: TimelineEntry {
    let date: Date
    let next: TaskItem?
    let activeCount: Int
    let overdueCount: Int
}

struct TaskTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> TaskEntry {
        Self.sample
    }

    func getSnapshot(in context: Context, completion: @escaping (TaskEntry) -> Void) {
        if context.isPreview {
            completion(Self.sample)
        } else {
            completion(Self.entry(at: Date(), active: Self.loadActive()))
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<TaskEntry>) -> Void) {
        let active = Self.loadActive()
        let now = Date()
        // 予定時刻ごとに表示を切り替える（残り時間の表示自体は Text のタイマーが自動で進める）
        let upcoming = active.map(\.dueDate).filter { $0 > now }.prefix(20)
        let dates = [now] + upcoming
        let entries = dates.map { Self.entry(at: $0, active: active) }
        let policy: TimelineReloadPolicy = upcoming.isEmpty
            ? .after(now.addingTimeInterval(30 * 60))
            : .atEnd
        completion(Timeline(entries: entries, policy: policy))
    }

    private static func loadActive() -> [TaskItem] {
        let state = FileStateStorage.shared().load() ?? AppState()
        return state.tasks.filter(\.isActive).sorted { $0.dueDate < $1.dueDate }
    }

    private static func entry(at date: Date, active: [TaskItem]) -> TaskEntry {
        let overdue = active.filter { $0.dueDate <= date }
        let next = active.first { $0.dueDate > date } ?? overdue.first
        return TaskEntry(date: date, next: next, activeCount: active.count, overdueCount: overdue.count)
    }

    static let sample = TaskEntry(
        date: Date(),
        next: TaskItem(title: "点滴確認", dueDate: Date().addingTimeInterval(12 * 60 + 35)),
        activeCount: 3,
        overdueCount: 0
    )
}

struct MultiTimerWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: TaskEntry

    var body: some View {
        content
            .widgetURL(URL(string: "multitimer://home"))
            .containerBackground(for: .widget) { Color.clear }
    }

    private var nextIsOverdue: Bool {
        guard let next = entry.next else { return false }
        return next.dueDate <= entry.date
    }

    @ViewBuilder
    private var content: some View {
        switch family {
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 0) {
                    Image(systemName: entry.overdueCount > 0 ? "exclamationmark" : "checklist")
                        .font(.caption)
                    Text("\(entry.activeCount)")
                        .font(.title3.bold())
                }
            }

        case .accessoryCorner:
            Text("\(entry.activeCount)")
                .font(.title3.bold())
                .widgetLabel {
                    if let next = entry.next {
                        Text(next.title)
                    } else {
                        Text("タスクなし")
                    }
                }

        case .accessoryInline:
            if let next = entry.next {
                if nextIsOverdue {
                    Text("\(next.title) 未完了")
                } else {
                    Text("\(next.title) ") + Text(next.dueDate, style: .timer)
                }
            } else {
                Text("タスクなし")
            }

        default: // .accessoryRectangular
            VStack(alignment: .leading, spacing: 1) {
                if let next = entry.next {
                    Text(next.title)
                        .font(.headline)
                        .lineLimit(1)
                    if nextIsOverdue {
                        Text("未完了")
                            .foregroundStyle(Theme.overdue)
                    } else {
                        Text(next.dueDate, style: .timer)
                            .monospacedDigit()
                    }
                } else {
                    Text("タスクなし")
                        .font(.headline)
                }
                Text("未完了 \(entry.overdueCount) / \(entry.activeCount) 件")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

@main
struct MultiTimerWidget: Widget {
    let kind = "MultiTimerWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: TaskTimelineProvider()) { entry in
            MultiTimerWidgetView(entry: entry)
        }
        .configurationDisplayName("マルチタイマー")
        .description("次のタスクの残り時間と未完了の件数")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline, .accessoryCorner])
    }
}
