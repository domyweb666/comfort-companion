import Foundation

/// 桌面和鎖定畫面的小工具點下去開的網址（ios/Widget/CloudWidget.swift）。App 只認這一個，其他一律不理。
/// 這個檔案小工具那邊也會編進去（project.yml 的 CloudWidget），所以只能用 Foundation
enum WriteLink {
    static let text: String = "cloudiary://write"
    static let url: URL = URL(string: WriteLink.text)!

    /// 是不是「去寫日記」那個網址。只比大小寫以外一字不差的：帶路徑、帶問號後面的字、帶井號的都不算。
    /// 網址任何 App 都叫得動，所以不從裡面讀任何東西，也沒有「帶一段字進來」這種事
    static func isWrite(_ url: URL) -> Bool { url.absoluteString.lowercased() == text }

    /// 網址進來那一刻畫面的樣子（ContentView 填）
    struct Scene: Equatable {
        /// 第一次開啟的介紹頁看過了沒
        var introSeen: Bool = true
        /// 有從下面升上來的頁開著：介紹、同意、設定、日記本、單篇、選提醒時間
        var pageOpen: Bool = false
        /// 主畫面那本書現在按不按得到。聊天、一起呼吸、調節台開著的時候書不在畫面上
        var bookShown: Bool = true
        /// 書還闔著放在主畫面（DiaryFlow.stage 是 .home）。正在寫、牠在讀、在聊都不是
        var atHome: Bool = true
        /// 專線卡片開著
        var card: Bool = false
        /// Face ID 鎖著。鎖著按住書本也打得開寫字頁（紙是空的，舊草稿、日記本、牠記得的事都要解鎖才有），網址照一樣的規則走，不多開什麼
        var locked: Bool = false
    }
    /// 只有兩種結果，沒有「解鎖」「跳過同意」「關掉卡片」這種
    enum Answer: Equatable { case ignore, write }

    /// 現在手指按得到那本書、按滿會到寫字頁，網址才帶去寫字頁。其他時候什麼都不做，App 照常停在原本的畫面
    static func answer(_ url: URL, _ s: Scene) -> Answer {
        guard isWrite(url) else { return .ignore }
        guard s.introSeen, !s.pageOpen, s.bookShown, s.atHome, !s.card else { return .ignore }
        return .write
    }
}
