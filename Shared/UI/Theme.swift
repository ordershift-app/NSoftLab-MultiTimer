import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// アプリ全体の配色。
///
/// 考え方：白（Watch は黒）の下地に文字は黒（白）、色は 1 色だけ。
/// ボタン・残り時間などの「テーマカラー」はユーザーが設定で選ぶ（標準はモノクロ）。
/// テーマカラーはルートの `.tint(...)` で全画面に配り、画面側では `.tint` / `.foregroundStyle(.tint)` で使う。
/// テーマカラーとは別に、「時間を過ぎた・未完了」だけは赤で必ず目立たせる。
enum Theme {
    /// 時間を過ぎた・未完了（文字とアイコンだけに使い、塗りつぶしはしない）
    static let overdue = Color(light: 0xD93025, dark: 0xFF6B60)
    /// 注意書き（個人情報の注意、聞き取れなかったときなど）
    static let caution = Color(light: 0xB25E00, dark: 0xFFA94D)
    /// スワイプで出るボタン（完了）。テーマカラーに関係なく落ち着いた灰色
    static let swipePrimary = Color(light: 0x3A3A3C, dark: 0x636366)
    /// スワイプで出るボタン（あとで・編集）
    static let swipeSecondary = Color(light: 0x8E8E93, dark: 0x48484A)
}

extension ThemeColor {
    /// ボタンや残り時間の色
    var color: Color {
        switch self {
        case .mono: return .primary
        case .blue: return Color(light: 0x2563EB, dark: 0x60A5FA)
        case .green: return Color(light: 0x15803D, dark: 0x4ADE80)
        case .pink: return Color(light: 0xDB2777, dark: 0xF472B6)
        case .orange: return Color(light: 0xEA580C, dark: 0xFB923C)
        }
    }

    /// テーマカラーで塗ったボタンの上の文字色
    var onColor: Color {
        #if os(watchOS)
        return .black
        #else
        switch self {
        case .mono: return Color(uiColor: .systemBackground)
        default: return .white
        }
        #endif
    }
}

extension AppearanceMode {
    /// nil は端末の設定に合わせる
    var colorScheme: ColorScheme? {
        switch self {
        case .light: return .light
        case .dark: return .dark
        case .system: return nil
        }
    }
}

extension View {
    /// 一覧と設定を、白い下地に区切り線だけのシンプルな見た目にする（iPhone）
    func themedListBackground() -> some View {
        #if os(watchOS)
        return self
        #else
        return self
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Color(uiColor: .systemBackground))
        #endif
    }
}

extension Color {
    /// 0xRRGGBB から色を作る
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }

    /// ライトモードとダークモードで色を変える。Apple Watch は常にダーク側を使う。
    init(light: UInt32, dark: UInt32) {
        #if os(watchOS)
        self.init(hex: dark)
        #else
        self.init(uiColor: UIColor { traits in
            UIColor(Color(hex: traits.userInterfaceStyle == .dark ? dark : light))
        })
        #endif
    }
}
