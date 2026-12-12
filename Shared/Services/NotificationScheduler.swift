import Foundation
import UserNotifications

protocol TaskNotifying: AnyObject {
    func reschedule(tasks: [TaskItem], settings: AppSettings)
}

enum NotificationKeys {
    static let category = "TASK_DUE"
    static let completeAction = "TASK_COMPLETE"
    static let snoozeAction = "TASK_SNOOZE"
    static let taskID = "taskID"
}

/// 予定時刻の通知と、完了するまでの自動再通知を登録する。
/// 変更のたびに全部消して登録し直す（数が少ないので単純さを優先）。
final class NotificationScheduler: TaskNotifying {
    /// iOS / watchOS が保持できる予約通知は 64 件まで。少し余裕を持たせる。
    static let maxPending = 60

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

    func reschedule(tasks: [TaskItem], settings: AppSettings) {
        registerCategories(snoozeMinutes: settings.snoozeMinutes)
        center.removeAllPendingNotificationRequests()

        let now = Date()
        let interval = Double(max(1, settings.renotifyIntervalMinutes) * 60)
        let repeats = max(0, settings.renotifyCount)
        var planned: [(fireDate: Date, request: UNNotificationRequest)] = []

        for task in tasks where task.isActive {
            for k in 0...repeats {
                let fireDate = task.dueDate.addingTimeInterval(Double(k) * interval)
                guard fireDate > now else { continue }

                let content = UNMutableNotificationContent()
                content.title = task.title
                content.body = k == 0 ? "時間です" : "まだ完了していません（再通知 \(k)回目）"
                content.sound = .default
                content.categoryIdentifier = NotificationKeys.category
                content.threadIdentifier = task.id.uuidString
                content.userInfo = [NotificationKeys.taskID: task.id.uuidString]

                let trigger = UNTimeIntervalNotificationTrigger(
                    timeInterval: max(1, fireDate.timeIntervalSince(now)),
                    repeats: false
                )
                let request = UNNotificationRequest(
                    identifier: "\(task.id.uuidString)-\(k)",
                    content: content,
                    trigger: trigger
                )
                planned.append((fireDate, request))
            }
        }

        for item in planned.sorted(by: { $0.fireDate < $1.fireDate }).prefix(Self.maxPending) {
            center.add(item.request) { _ in }
        }

        // 完了・取り消し済みのタスクの通知は通知センターからも消す
        let activeIDs = Set(tasks.map { $0.id.uuidString })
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
