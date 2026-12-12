import GoogleMobileAds
import SwiftUI

/// 広告 SDK の準備。無料版で広告を出すときに 1 回だけ始める（有料版の人には読み込まない）。
/// パーソナライズ広告は使わない。タスク・メモ・勤務などの内容は広告 SDK に一切渡さない。
@MainActor
enum AdService {
    private static var started = false

    static var bannerUnitID: String? {
        let id = Bundle.main.object(forInfoDictionaryKey: "MTAdBannerUnitID") as? String
        return (id?.isEmpty ?? true) ? nil : id
    }

    static func startIfNeeded() {
        guard !started else { return }
        started = true
        MobileAds.shared.requestConfiguration.publisherPrivacyPersonalizationState = .disabled
        MobileAds.shared.start(completionHandler: nil)
    }
}

/// 画面下のバナー広告（無料版のタスク・履歴・設定のみ）。
/// 読み込めないとき・オフラインのときは場所ごと消し、ほかの機能には影響させない。
struct AdBanner: View {
    @State private var loaded = false

    var body: some View {
        Group {
            if ScreenshotMode.isActive || AppEnvironment.isRunningTests {
                AdBannerPlaceholder()
            } else if let unitID = AdService.bannerUnitID {
                BannerContainer(unitID: unitID, loaded: $loaded)
                    .frame(width: AdSizeBanner.size.width, height: loaded ? AdSizeBanner.size.height : 0)
                    .frame(maxWidth: .infinity)
                    .onAppear { AdService.startIfNeeded() }
            }
        }
        .accessibilityLabel("広告")
    }
}

private struct BannerContainer: UIViewRepresentable {
    let unitID: String
    @Binding var loaded: Bool

    func makeUIView(context: Context) -> BannerView {
        let banner = BannerView(adSize: AdSizeBanner)
        banner.adUnitID = unitID
        banner.delegate = context.coordinator
        banner.load(Request())
        return banner
    }

    func updateUIView(_ uiView: BannerView, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(loaded: $loaded) }

    final class Coordinator: NSObject, BannerViewDelegate {
        private var loaded: Binding<Bool>
        init(loaded: Binding<Bool>) { self.loaded = loaded }

        func bannerViewDidReceiveAd(_ bannerView: BannerView) {
            loaded.wrappedValue = true
        }

        func bannerView(_ bannerView: BannerView, didFailToReceiveAdWithError error: Error) {
            loaded.wrappedValue = false
        }
    }
}

/// 画面写真・テストで広告の場所だけ見せる
struct AdBannerPlaceholder: View {
    var body: some View {
        Text("広告")
            .font(.caption)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(Color(.secondarySystemBackground))
    }
}
