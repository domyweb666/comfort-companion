import Foundation

/// 危機固定句和求助專線。全 App 只有這一個地方寫，改了一眼看得出來。不准讓 AI 產生這些句子。
///
/// 專線核對日期：2026-12-23
/// - 1925：24 小時、免付費。衛福部 https://mohw.gov.tw/cp-2704-48244-1.html
/// - 1995：號碼來自生命線總會 https://www.life1995.org.tw/?aid=2&iid=2 。24 小時只在中研院整理頁看到
///   https://counseling.sinica.edu.tw/pages/2747 ，總會網站沒寫；要不要付費也沒查到，所以畫面不寫「免費」
/// - 1980：時段來自張老師基金會 https://www.1980.org.tw/service_item_show.php?service_item_id=1 ，各地會依人力增減
/// - 119：24 小時。消防署 https://www.nfa.gov.tw/cht/index.php?code=list&ids=66
/// - 110：警政署 https://www.npa.gov.tw/ch/app/artwebsite/view?module=artwebsite&id=1048&serno=e3ad2889-4dee-41cf-aef8-9b9d26dc6950
enum CrisisText {
    struct Line: Identifiable, Equatable { let id: String; let name: String; let number: String; let hours: String }

    static let lines: [Line] = [
        Line(id: "1925", name: "衛福部安心專線", number: "1925", hours: "24 小時，免付費"),
        Line(id: "1995", name: "生命線", number: "1995", hours: "24 小時"),
        Line(id: "1980", name: "張老師專線", number: "1980", hours: "週一到週六 9–12 點、14–17 點、18 點–21:30，週日 9–12 點、14–17 點"),
    ]
    static let urgent: [Line] = [
        Line(id: "119", name: "救護車", number: "119", hours: "有人受傷或已經有生命危險"),
        Line(id: "110", name: "警察", number: "110", hours: "人身安全有立即危險"),
    ]

    /// 等級 3 的開頭。先顯示這句，再接 AI 的一兩句
    static let opener = "我很在意你現在的安全。我是 AI，沒辦法陪你度過這一刻，但有人可以，現在就可以打。"
    /// 等級 3 但 AI 沒接上（斷線、逾時、則數用完）時接在開頭後面
    static let openerAlone = "你可以先打 1925，直接說「我現在很不好」就行。旁邊有人的話，也請他過來陪你。"
    /// 等級 2 但 AI 沒接上時
    static let checkIn = "你剛剛說的話讓我有點擔心。你是有想傷害自己的念頭嗎？想找人說的話，畫面上的電話現在就能打。"
    /// 問錯了的時候
    static let checkInWrong = "謝謝你跟我說，我只是想確定你還好。"
    /// 危機過後，下一次打開只問一次
    static let followUp = "上次你很難受，現在還好嗎？"

    static let cardTitle = "現在就有人可以聽你說"
    static let cardNote = "點一下就會撥號。"
    /// 卡片上接在 cardNote 後面的那一句
    static let cardHours = "1925 和 1995 是 24 小時。"
    /// 播不出去的裝置（沒有電話功能）
    static func cannotCall(_ number: String) -> String { "這台裝置不能打電話，請用手機撥 \(number)。" }
}
