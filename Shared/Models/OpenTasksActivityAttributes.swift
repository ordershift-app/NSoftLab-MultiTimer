#if os(iOS)
import ActivityKit
import Foundation

/// ロック画面・ダイナミックアイランドに出し続ける「やりかけ」の表示内容
struct OpenTasksActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// いちばん古いやりかけ（または時間を過ぎたタスク）の名前
        var title: String
        /// どこまでやったか
        var note: String?
        /// 数えはじめた時刻（経過時間を出す）
        var since: Date
        /// やりかけの件数
        var openCount: Int
        /// 時間を過ぎた件数
        var overdueCount: Int
        /// 名前を隠す
        var hideNames: Bool
        /// 通知を一時停止中
        var paused: Bool

        var displayTitle: String {
            hideNames ? (overdueCount > 0 && openCount == 0 ? "時間切れ" : "やりかけ") : title
        }

        var totalCount: Int { openCount + overdueCount }

        /// 出すものがなければ nil
        static func make(state: AppState, now: Date) -> ContentState? {
            let active = state.tasks.filter(\.isActive)
            let open = active.filter(\.isOpenEnded).sorted { $0.createdAt < $1.createdAt }
            let overdue = active.filter { $0.isOverdue(at: now) }.sorted { $0.dueDate < $1.dueDate }
            guard let first = overdue.first ?? open.first else { return nil }
            let hide = state.settings.hideTaskNamesOnWatchFace
            // 隠す設定のときは、名前もメモも表示用のデータに入れない
            return ContentState(
                title: hide ? "" : first.title,
                note: hide ? nil : first.note,
                since: first.isOpenEnded ? first.createdAt : first.dueDate,
                openCount: open.count,
                overdueCount: overdue.count,
                hideNames: hide,
                paused: (state.pauseUntil ?? .distantPast) > now
            )
        }
    }
}
#endif
