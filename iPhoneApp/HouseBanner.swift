import SwiftUI

/// 画面下の自社の案内（タスク・履歴・設定の画面だけ。BannerPolicy）。
/// よその会社の広告は出さない。外に何も送らず、押したときだけ Safari でオーダーシフトのページを開く。
/// ・高さは前の広告と同じ 50。タブバーとのあいだに余白と区切り線を入れ、タブのつもりで押さないようにする
struct HouseBanner: View {
    static let height: CGFloat = 50
    static let gap: CGFloat = 10

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            Color.clear.frame(height: Self.gap)
            Link(destination: AppLinks.orderShift) {
                HStack(spacing: 10) {
                    Image(systemName: "calendar.badge.checkmark")
                        .font(.title3)
                        .foregroundStyle(.tint)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("勤務表づくりは オーダーシフト")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text("\(Brand.developer) の勤務表ソフト（PC用）")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "arrow.up.right")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity, minHeight: Self.height, maxHeight: Self.height)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("お知らせ：勤務表づくりは オーダーシフト。\(Brand.developer) のページを開きます")
    }
}
