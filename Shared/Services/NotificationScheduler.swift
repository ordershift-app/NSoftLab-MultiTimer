import Foundation
import UserNotifications

protocol TaskNotifying: AnyObject {
    /// 予約している通知をすべて入れ替える
    func reschedule(_ plan: [PlannedNotification], snoozeMinutes: Int, activeTaskIDs: Set<UUID>)
}

enum NotificationKeys {
    static let category = "TASK_DUE"
    static let completeAction = "TASK_COMPLETE"
    static let snoozeAction = "TASK_SNOOZE"
    static let taskID = "taskID"
    static let kind = "kind"
}

/// 予定時刻の通知と、完了するまでの自動再通知を登録する。
/// 変更のたびに全部消して登録し直す（数が少ないので単純さを優先）。
final class NotificationScheduler: TaskNotifying {
    private let center = UNUserNotificationCenter.current()
    private var registeredSnoozeMinutes: Int?

    func requestAuthorization() {
        center.requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    private func registerCategories(snoozeMinutes: Int) {
        guard registeredSnoozeMinutes != snoozeMinutes else { return }
        registeredSnoozeMinutes = snoozeMinutes
        let complete = UNNotificationAction(
            identifier: NotificationKeys.completeAction,
            title: "完了",
            options: []
        )
        let snooze = UNNotificationAction(
            identifier: NotificationKeys.snoozeAction,
            title: "あとで通知（\(snoozeMinutes)分後）",
            options: []
        )
        let category = UNNotificationCategory(
            identifier: NotificationKeys.category,
            actions: [complete, snooze],
            intentIdentifiers: [],
            options: [.customDismissAction]
        )
        center.setNotificationCategories([category])
    }

    func reschedule(_ plan: [PlannedNotification], snoozeMinutes: Int, activeTaskIDs: Set<UUID>) {
        registerCategories(snoozeMinutes: snoozeMinutes)
        center.removeAllPendingNotificationRequests()

        let now = Date()
        for item in plan where item.fireDate > now {
            let content = UNMutableNotificationContent()
            content.title = item.title
            content.body = item.body
            content.sound = .default
            var info: [String: String] = [NotificationKeys.kind: item.kind.rawValue]
            if let taskID = item.taskID {
                // 「完了」「あとで通知」ボタンはタスクの通知にだけつける
                content.categoryIdentifier = NotificationKeys.category
                content.threadIdentifier = taskID.uuidString
                info[NotificationKeys.taskID] = taskID.uuidString
            } else {
                content.threadIdentifier = item.kind.rawValue
            }
            content.userInfo = info

            let trigger = UNTimeIntervalNotificationTrigger(
                timeInterval: max(1, item.fireDate.timeIntervalSince(now)),
                repeats: false
            )
            center.add(UNNotificationRequest(identifier: item.id, content: content, trigger: trigger)) { _ in }
        }

        // 完了・取り消し済みのタスクの通知は通知センターからも消す
        let activeIDs = Set(activeTaskIDs.map(\.uuidString))
        center.getDeliveredNotifications { [center] delivered in
            let stale = delivered
                .filter {
                    guard let id = $0.request.content.userInfo[NotificationKeys.taskID] as? String else { return false }
                    return !activeIDs.contains(id)
                }
                .map(\.request.identifier)
            if !stale.isEmpty {
                center.removeDeliveredNotifications(withIdentifiers: stale)
            }
        }
    }
}

/// 通知の「完了」「あとで通知」ボタンと、通知のタップを受け取る
final class NotificationResponder: NSObject, UNUserNotificationCenterDelegate {
    weak var store: TaskStore?

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        // アプリを開いているときも通知を出す
        completionHandler([.banner, .list, .sound])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let info = response.notification.request.content.userInfo
        let summaryRoutes: [String: AppRoute] = [
            PlannedNotification.Kind.morningSummary.rawValue: .today,
            PlannedNotification.Kind.resumeSummary.rawValue: .active,
            PlannedNotification.Kind.shiftEnd.rawValue: .review,
        ]
        if let kind = info[NotificationKeys.kind] as? String, let route = summaryRoutes[kind] {
            // まとめの通知：朝は今日の一覧、一時停止明けは未完了の一覧、勤務の終わりは申し送り前の一覧
            Task { @MainActor [weak self] in
                self?.store?.route = route
                completionHandler()
            }
            return
        }
        guard let idString = info[NotificationKeys.taskID] as? String,
              let id = UUID(uuidString: idString) else {
            completionHandler()
            return
        }
        let action = response.actionIdentifier
        Task { @MainActor [weak self] in
            if let store = self?.store {
                switch action {
                case NotificationKeys.completeAction:
                    store.complete(id)
                case NotificationKeys.snoozeAction:
                    store.snooze(id)
                default:
                    store.focusedTaskID = id
                }
            }
            completionHandler()
        }
    }
}
