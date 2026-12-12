import Foundation

/// 勤務別モード（有料版）。お気に入りをモードごとに出し分ける。
enum WorkMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case day
    case evening
    case night
    case off

    var id: String { rawValue }

    var label: String {
        switch self {
        case .day: return "日勤"
        case .evening: return "準夜勤"
        case .night: return "夜勤"
        case .off: return "休日・暮らし"
        }
    }
}

/// ワンタップで開始できるお気に入り
struct Favorite: Identifiable, Codable, Hashable, Sendable {
    var id: UUID
    var title: String
    /// 秒
    var duration: TimeInterval
    /// nil のときはすべてのモードで表示
    var mode: WorkMode?

    init(id: UUID = UUID(), title: String, duration: TimeInterval, mode: WorkMode? = nil) {
        self.id = id
        self.title = title
        self.duration = duration
        self.mode = mode
    }

    /// 初回起動時のお気に入り。最初は空にし、追加画面の「よく使う項目」から選んでもらう
    /// （人によって使う項目が違い、無料版の上限 5 種類も最初から埋めないため）
    static let defaults: [Favorite] = []

    /// 追加画面に並べる「よく使う項目」（看護）。名前だけを用意し、時間は利用者が自分の業務に合わせて決める
    /// （実施の間隔をアプリが決めることはしない）
    static var suggestions: [String] { Occupation.nurse.suggestions }
}

/// 職種。追加画面の「よく使う項目」を切り替える（機能は職種で変わらない）
enum Occupation: String, Codable, CaseIterable, Identifiable, Sendable {
    case nurse
    case care
    case childcare
    case other

    var id: String { rawValue }

    var label: String {
        switch self {
        case .nurse: return "看護"
        case .care: return "介護"
        case .childcare: return "保育"
        case .other: return "その他"
        }
    }

    var suggestions: [String] {
        switch self {
        case .nurse:
            return ["点滴確認", "服薬", "注射", "検温", "血糖測定", "体位変換", "食事", "記録", "連絡", "移送"]
        case .care:
            return ["排泄介助", "おむつ交換", "体位変換", "水分補給", "服薬", "食事介助", "入浴介助", "記録", "巡回", "連絡"]
        case .childcare:
            return ["検温", "午睡チェック", "おむつ交換", "水分補給", "連絡帳", "記録", "保護者連絡", "お迎え確認", "消毒", "片付け"]
        case .other:
            return ["電話の折り返し", "メール返信", "記録", "連絡", "確認の返事", "発注", "片付け", "洗濯物", "支払い", "買い物"]
        }
    }
}
