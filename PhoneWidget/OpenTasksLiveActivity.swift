import ActivityKit
import SwiftUI
import WidgetKit

/// ロック画面・ダイナミックアイランドの「やりかけ」表示。
/// タップで未完了の一覧を開く。
struct OpenTasksLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: OpenTasksActivityAttributes.self) { context in
            LockScreenView(state: context.state)
                .padding(14)
                .activityBackgroundTint(nil)
                .widgetURL(URL(string: "multitimer://active"))
        } dynamicIsland: { context in
            let state = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: symbol(state))
                        .font(.title2)
                        .foregroundStyle(state.overdueCount > 0 ? Theme.overdue : .primary)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text("\(state.totalCount)件")
                        .font(.title3.bold())
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(state.displayTitle)
                        .font(.headline)
                        .lineLimit(1)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    SubLine(state: state)
                }
            } compactLeading: {
                Image(systemName: symbol(state))
                    .foregroundStyle(state.overdueCount > 0 ? Theme.overdue : .primary)
            } compactTrailing: {
                Text("\(state.totalCount)")
                    .monospacedDigit()
            } minimal: {
                Text("\(state.totalCount)")
                    .monospacedDigit()
            }
            .widgetURL(URL(string: "multitimer://active"))
        }
    }

    private func symbol(_ state: OpenTasksActivityAttributes.ContentState) -> String {
        if state.paused { return "bell.slash.fill" }
        return state.overdueCount > 0 ? "exclamationmark.circle.fill" : "hand.point.up.left.fill"
    }
}

private struct LockScreenView: View {
    let state: OpenTasksActivityAttributes.ContentState

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(state.displayTitle)
                    .font(.headline)
                    .lineLimit(1)
                SubLine(state: state)
            }
            Spacer()
            VStack(spacing: 0) {
                Text("\(state.totalCount)")
                    .font(.title.bold())
                    .monospacedDigit()
                Text("件")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct SubLine: View {
    let state: OpenTasksActivityAttributes.ContentState

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if !state.hideNames, let note = state.note, !note.isEmpty {
                Text(note)
                    .font(.caption)
                    .lineLimit(1)
            }
            HStack(spacing: 4) {
                Text(state.overdueCount > 0 && state.openCount == 0 ? "時間を過ぎて" : "はじめてから")
                Text(state.since, style: .timer)
                    .monospacedDigit()
                if state.paused {
                    Text("・通知停止中")
                }
            }
            .font(.caption)
            .foregroundStyle(state.overdueCount > 0 ? Theme.overdue : .secondary)
        }
    }
}
