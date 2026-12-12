import Foundation

/// iPhone のタブ（広告を出すかどうかの判断に使う）
enum PhoneTab: Int, CaseIterable, Sendable {
    case tasks = 0
    case calendar
    case favorites
    case history
    case settings
}

/// 広告を出す場所の決まり。
/// 業務の妨げにならないよう、出すのは iPhone のタスク・履歴・設定の画面下のバナーだけ。
/// 登録・編集・申し送り前の確認（どれもシートで開き、広告を覆う）、Apple Watch、通知、
/// ロック画面、ダイナミックアイランドには出さない。全画面・動画・見ないと進めない広告は使わない。
enum AdPolicy {
    static let bannerTabs: Set<PhoneTab> = [.tasks, .history, .settings]

    static func showsBanner(on tab: PhoneTab, limits: PlanLimits) -> Bool {
        limits.showsPhoneAds && bannerTabs.contains(tab)
    }
}

/// 有料版のサブスクリプション
enum ProSubscription {
    static let monthlyID = "com.nsoftlab.multitimer.pro.monthly"
    static let yearlyID = "com.nsoftlab.multitimer.pro.yearly"
    static let productIDs = [monthlyID, yearlyID]
    /// 価格の目安（実際の表示は App Store の価格を使う）
    static let plannedMonthlyPrice = "200円"
    static let plannedYearlyPrice = "1,480円"

    /// App Store から受け取った権利の要点
    struct Entitlement: Equatable, Sendable {
        var productID: String
        var expirationDate: Date?
        var revocationDate: Date?
    }

    /// 有料版を使える状態か（返金・取り消しや期限切れは除く）
    static func isActive(_ entitlements: [Entitlement], now: Date) -> Bool {
        entitlements.contains { item in
            productIDs.contains(item.productID)
                && item.revocationDate == nil
                && (item.expirationDate ?? .distantFuture) > now
        }
    }
}
