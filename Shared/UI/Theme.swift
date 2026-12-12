import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// アプリ全体の配色。色はここだけで決め、画面側では `Theme.xxx` を使う。
///
/// 考え方：夜勤の暗い病棟でもまぶしすぎない、落ち着いた深い青緑（ティール）を基調にする。
/// 「時間を過ぎた・まだ終わっていない」ものだけを温かいコーラルで目立たせ、
/// それ以外の色は増やさない（色が多いと、本当に見てほしいものが埋もれるため）。
enum Theme {
    /// 基調色：ボタン・選択中のタブ・残り時間・完了
    static let accent = Color(light: 0x0B7A75, dark: 0x3FD0C4)
    /// 時間を過ぎた・未完了
    static let overdue = Color(light: 0xD8473B, dark: 0xFF7B69)
    /// 未完了の行の下地（コーラルをごく薄く）
    static let overdueBackground = Color(light: 0xFDECEA, dark: 0x3A1E1B)
    /// あとで通知・注意
    static let snooze = Color(light: 0xB46A00, dark: 0xFFB54C)
    /// 完了済み
    static let done = accent
    /// iPhone の画面の下地（ほんのり青緑がかった白）
    static let background = Color(light: 0xF2F6F5, dark: 0x000000)
    /// カード（一覧の行）の下地
    static let card = Color(light: 0xFFFFFF, dark: 0x1C1C1E)
}

extension View {
    /// 一覧（List・Form）の下地を Theme の色にする
    func themedListBackground() -> some View {
        #if os(watchOS)
        return self
        #else
        return self
            .scrollContentBackground(.hidden)
            .background(Theme.background)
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
