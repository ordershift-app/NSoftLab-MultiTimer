import Foundation

/// 製品名などの表記（画面に出す名前はここにまとめる）。
/// Bundle ID・App Group・課金の商品 ID・保存場所などの識別子は、既存のデータを守るため「multitimer」のまま変えない。
enum Brand {
    static let name = "TaskSave"
    static let nameKana = "タスクセーブ"
    static let proName = "TaskSave Pro"
    static let tagline = "あなたに代わって、覚えておく。"
    static let developer = "NsoftLab"
    /// 製品サイト（予定。まだ公開していない）
    static let siteURL = "https://tasksave.nsoftlab.jp"
}
