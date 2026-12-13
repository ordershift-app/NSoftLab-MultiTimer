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
/// ・場所は最初から確保し、読み込めても読み込めなくても高さを変えない（ボタンの位置がずれない）
/// ・タブバーとのあいだに余白と区切り線を入れ、タブのつもりで広告を押さないようにする
/// ・読み込めない・オフラインのときは空白のまま。ほかの機能には影響させない
struct AdBanner: View {
    static let height: CGFloat = 50
    static let gap: CGFloat = 10
    @State private var loaded = false

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            Color.clear.frame(height: Self.gap)
            Group {
                if ScreenshotMode.isActive || AppEnvironment.isRunningTests {
                    AdBannerPlaceholder()
                } else if let unitID = AdService.bannerUnitID {
                    BannerContainer(unitID: unitID, loaded: $loaded)
                        .frame(width: AdSizeBanner.size.width, height: AdSizeBanner.size.height)
                        .opacity(loaded ? 1 : 0)
                        .onAppear { AdService.startIfNeeded() }
                } else {
                    Color.clear
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: Self.height)
        }
        .accessibilityElement(children: .contain)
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
            .frame(width: 320, height: 50)
            .background(Color(.secondarySystemBackground), ignoresSafeAreaEdges: [])
    }
}
