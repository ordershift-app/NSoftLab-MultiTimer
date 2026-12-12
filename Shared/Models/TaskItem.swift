import Foundation

/// タスクを登録した端末。通知はタスクを登録した端末だけが鳴らす（iPhone と Watch で二重に鳴らないようにするため）。
enum DeviceKind: String, Codable, Sendable {
    case phone
    case watch

    static var current: DeviceKind {
        #if os(watchOS)
        return .watch
        #else
        return .phone
        #endif
    }
}

enum TaskStatus: String, Codable, Sendable {
    /// 時間待ち、または時間を過ぎて未完了
    case active
    /// 完了済み
    case completed
    /// 取り消し
    case cancelled
    /// 登録の取り消し（元に戻す）で消したもの。履歴にも出さない。
    /// 同期でもう一方の端末から復活しないよう、1 日だけ印として残す
    case removed
}

/// タイマー付きのタスク。「時間を知らせる」だけでなく「完了」まで管理する。
struct TaskItem: Identifiable, Codable, Hashable, Sendable {
    var id: UUID
    var title: String
    var dueDate: Date
    var createdAt: Date
    var updatedAt: Date
    var status: TaskStatus
    var completedAt: Date?
    var snoozeCount: Int
    var origin: DeviceKind
    /// 繰り返し予定から自動で作られたタスクなら、その予定の ID
    var scheduleID: UUID?
    /// テンプレート（一括登録）から作られたタスクなら、そのテンプレートの ID
    var templateID: UUID?
    /// 連携しているカレンダーの予定（EventKit の予定 ID と開始日時をつないだもの）
    var calendarEventID: String?
    /// カレンダーと最後にそろえた日時（双方向同期で無限に更新し合わないための目印）
    var calendarSyncedAt: Date?
    /// このタスクだけカレンダーに書き出すか（nil は設定に従う）
    var calendarExport: Bool?
    /// カレンダーから取り込んだタスク
    var importedFromCalendar: Bool?
    /// 時間を決めない「やりかけ」。完了するまで、ときどき手首に知らせる。
    /// このとき dueDate は「次に知らせる間隔を数えはじめる時刻」（登録時刻・あとで通知の時刻）
    var openEnded: Bool?
    /// どこまでやったか（「ルートまで確認済み」など）。中断したところから再開するためのひとこと
    var note: String?
    /// 申し送った（次の人に引き継いだので、自分の一覧からは外す）
    var handedOver: Bool?
    /// 次の勤務へ持ち越した（勤務外は知らせず、次に勤務を始めたら元に戻る）
    var carriedOver: Bool?

    init(
        id: UUID = UUID(),
        title: String,
        dueDate: Date,
        createdAt: Date = Date(),
        origin: DeviceKind = .current
    ) {
        self.id = id
        self.title = title
        self.dueDate = dueDate
        self.createdAt = createdAt
        self.updatedAt = createdAt
        self.status = .active
        self.completedAt = nil
        self.snoozeCount = 0
        self.origin = origin
        self.scheduleID = nil
    }

    var isActive: Bool { status == .active }
    var isHandedOver: Bool { handedOver == true }
    var isCarriedOver: Bool { carriedOver == true }

    /// 時間を決めない「やりかけ」か
    var isOpenEnded: Bool { openEnded == true }

    /// 時間を過ぎても完了していない（やりかけは時間がないので含めない）
    func isOverdue(at now: Date) -> Bool {
        status == .active && !isOpenEnded && dueDate <= now
    }
}
