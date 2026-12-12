import ActivityKit
import Foundation

/// ロック画面・ダイナミックアイランドの「やりかけ」表示を、タスクの状態に合わせて出す・更新する・消す。
/// 新しく出せるのはアプリを開いているときだけ（OS の決まり）。更新と消去はいつでも行う。
@MainActor
final class LiveActivityController {
    static let shared = LiveActivityController()

    private var lastState: OpenTasksActivityAttributes.ContentState?

    func sync(state: AppState, now: Date = Date(), canStart: Bool) {
        let content = state.settings.liveActivityEnabled
            ? OpenTasksActivityAttributes.ContentState.make(state: state, now: now)
            : nil
        let activities = Activity<OpenTasksActivityAttributes>.activities

        guard let content else {
            lastState = nil
            for activity in activities {
                Task { await activity.end(nil, dismissalPolicy: .immediate) }
            }
            return
        }

        if let current = activities.first {
            // 余分なものは閉じ、1 つだけ更新する
            for extra in activities.dropFirst() {
                Task { await extra.end(nil, dismissalPolicy: .immediate) }
            }
            guard content != lastState else { return }
            lastState = content
            Task { await current.update(ActivityContent(state: content, staleDate: nil)) }
        } else if canStart, ActivityAuthorizationInfo().areActivitiesEnabled {
            do {
                _ = try Activity.request(
                    attributes: OpenTasksActivityAttributes(),
                    content: ActivityContent(state: content, staleDate: nil),
                    pushType: nil
                )
                lastState = content
            } catch {
                // 許可されていない・上限など。表示できなくても通知とウィジェットは動く
                lastState = nil
            }
        }
    }
}
