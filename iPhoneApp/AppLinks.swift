import Foundation

/// 外部のページ
enum AppLinks {
    /// プライバシーポリシー（Info.plist の MTPrivacyPolicyURL。N Soft Lab のホームページに置く）
    static var privacyPolicy: URL? {
        guard let text = Bundle.main.object(forInfoDictionaryKey: "MTPrivacyPolicyURL") as? String,
              !text.isEmpty else { return nil }
        return URL(string: text)
    }
    /// オーダーシフト（N Soft Lab の勤務表ソフト）。画面下の案内から開く
    static let orderShift = URL(string: "https://ordershift.nsoftlab.jp/")!
    /// 利用規約（Apple 標準の使用許諾契約）
    static let terms = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!
}
