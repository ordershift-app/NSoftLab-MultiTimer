import Foundation

/// iPhone のタブ（画面下の案内を出すかどうかの判断に使う）
enum PhoneTab: Int, CaseIterable, Sendable {
    case tasks = 0
    case calendar
    case favorites
    case history
    case settings
}

/// 画面下の「自社の案内」を出す場所の決まり。
/// TaskSave は完全無料で、よその会社の広告は出さない（2026-12-13 に Google の広告をやめた。
/// 前の作りは docs/archive/AdBanner.swift.txt）。出すのは N Soft Lab とオーダーシフトの案内だけ。
/// 業務の妨げにならないよう、iPhone のタスク・履歴・設定の画面下だけに出す。
/// 登録・編集の画面（シートで開き、案内を覆う）、Apple Watch、通知、ロック画面、ダイナミックアイランドには出さない。
enum BannerPolicy {
    static let bannerTabs: Set<PhoneTab> = [.tasks, .history, .settings]

    static func showsBanner(on tab: PhoneTab) -> Bool {
        bannerTabs.contains(tab)
    }
}
