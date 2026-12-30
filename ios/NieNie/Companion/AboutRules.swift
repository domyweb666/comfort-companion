import Foundation

/// 設定頁最下面那一塊：版本那一行、長按複製的版本資訊。畫面在 Chat/SettingsExtras.swift。
/// 這裡只吃版本、系統、機型、語言這幾個字串，拿不到日記、記憶、心情，所以複製出去的字裡不會有那些
enum AboutRules {
    static let appName: String = "雲朵日記"

    /// Info.plist 讀不到時用問號頂著，不留空白
    static func clean(_ s: String?) -> String {
        let t: String = (s ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? "?" : t
    }

    /// 「雲朵日記 0.1.0 (14.1)」
    static func versionLine(version: String?, build: String?) -> String {
        "\(appName) \(clean(version)) (\(clean(build)))"
    }

    /// 長按頁尾複製的那幾行：版本、iOS、機型、語言，一行一樣
    static func info(version: String?, build: String?, os: String?, machine: String?, language: String?) -> String {
        [
            versionLine(version: version, build: build),
            "iOS \(clean(os))",
            "機型 \(clean(machine))",
            "語言 \(clean(language))",
        ].joined(separator: "\n")
    }

    static let copyHint: String = "長按可以複製版本資訊"
    static let copied: String = "版本資訊複製好了"
}

/// 設定 →「意見回饋」：寫信過來。信箱在打包的時候才放進 Info.plist（FeedbackEmail），這個 repo 是公開的，不寫在程式裡
enum FeedbackRules {
    static let title: String = "意見回饋"
    static let subject: String = "[\(AboutRules.appName)] 意見回饋"

    /// Info.plist 裡的信箱。沒填、沒換成真的值、不像信箱的都回 nil，那一列就不出現
    static func address(_ s: String?) -> String? {
        let t: String = (s ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let parts: [Substring] = t.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty, parts[1].contains("."), !t.contains(" "), !t.contains("$") else { return nil }
        return t
    }

    /// 信的內文：上面留給人寫，最下面是版本那四行（跟長按頁尾複製的一樣，看得到也刪得掉）
    static func body(_ info: String) -> String { "（請在這裡寫下你的想法）\n\n\n\n——\n" + info }

    /// 手機沒設定信箱帳號時，交給別的寄信 App
    static func mailto(_ address: String, info: String) -> URL? {
        var c: URLComponents = URLComponents()
        c.scheme = "mailto"
        c.path = address
        c.queryItems = [URLQueryItem(name: "subject", value: subject), URLQueryItem(name: "body", value: body(info))]
        return c.url
    }

    static func noMail(_ address: String) -> String { "這支手機沒有可以寄信的 App。你可以用別的方式寫信到 \(address)。" }
}

/// 頁尾的三個連結，和同一家做的其他 App。跟豆鍵（App/Veggie/VeggieConfig.swift）用同一份內容
enum FamilyRules {
    static let madeBy: String = "Made by DOMYWEB"
    static let title: String = "蔬菜家族的其他 App"
    static let get: String = "取得"

    struct Place: Equatable {
        let name: String
        /// 圖檔的名字。nil 是用系統的地球圖
        let icon: String?
        let address: String
    }
    static let places: [Place] = [
        Place(name: "網站", icon: nil, address: "https://domyweb.org/"),
        Place(name: "Facebook", icon: "Facebook", address: "https://www.facebook.com/profile.php?id=61556891560581"),
        Place(name: "Instagram", icon: "Instagram", address: "https://www.instagram.com/domyweb_fc/"),
    ]

    /// 只放 App Store 上找得到的
    struct App: Equatable {
        let name: String
        let line: String
        let store: Int
        var address: String { "https://apps.apple.com/app/id\(store)" }
    }
    static let apps: [App] = [
        App(name: "茄記", line: "想到就記", store: 6829151838),
        App(name: "豆鍵", line: "字大鍵緊，少按錯的注音鍵盤", store: 6829152938),
    ]
}

/// 設定 →「新功能」：每一版改了什麼。內建在程式裡，傳新的一版上去之前在 all 補一筆（放哪裡都可以，畫面照日期排）
enum WhatsNew {
    struct Release: Equatable {
        /// 20261231 這種寫法的日期，拿來排順序
        let day: Int
        /// TestFlight 上的 build 編號，像 "14.1"。還沒傳上去的那一版先留 nil
        let build: String?
        let points: [String]
        /// 那一版的版本號。到 0.2.0 之後的新條目要自己寫上去，舊的不會跟著變
        var version: String = "0.1.0"
    }

    static let all: [Release] = [
        Release(day: 20261231, build: "17.1", points: [
            "日記本可以換成月曆看、貼標籤、多開幾本分開放。一年前的今天有寫的話，會翻出來給你看。",
            "一篇日記可以放一張照片。照片只留在手機上，牠看不到。",
            "紙空著的時候，上面會有一句題目。地點和步數可以到設定打開，預設是關的。",
            "多了心情打卡，還有每週、每月回顧。",
            "桌面和鎖定畫面可以放小工具，點一下直接寫。",
            "牠會問你之前提過的事後來怎麼樣了。",
            "存出來的日記可以放回來。日記也會跟著 iPhone 的備份走，換手機帶得走。",
            "日記本打開過幾次之後，要按住的時間變短。",
            "設定多了使用說明、新功能、開源授權。存一份出來和放回來，從設定也進得去。",
            "有話想說，按設定的「意見回饋」就可以寫信過來。",
        ]),
        Release(day: 20261230, build: "14.1", points: [
            "名字改成「雲朵日記」。",
            "雲朵換成麻糬的樣子，圖示和日記本封面也一起換了。",
            "把牠拉長的時候，邊緣不會再冒出尖角。",
            "修掉剛打開時偶爾會閃退的問題。",
        ]),
        Release(day: 20261230, build: "12.1", points: [
            "雲朵身上的毛拿掉了。",
        ]),
        Release(day: 20261229, build: "11.1", points: [
            "日記本要按住才會打開，點一下不會開。",
            "背景聲預設是 lofi 音樂，白噪音拿掉了，雨和柴火還在。",
            "雲朵的聲音整套重做。",
        ]),
        Release(day: 20261229, build: "10.2", points: [
            "主畫面只剩一本飄著的日記，打開的時候書會升起來、翻開。",
            "牠讀完之後可以接著聊，聊完收進日記本，跟那一篇放在一起。",
            "日記的字換成思源宋體。",
        ]),
        Release(day: 20261228, build: "9.2", points: [
            "主畫面只留寫日記，聊天和一起呼吸的按鈕收掉了。",
            "背景換成星空。",
            "寫日記可以按麥克風用講的。",
        ]),
        Release(day: 20261226, build: "8.1", points: [
            "牠讀完就在日記那一頁回你，不用跳到別的地方。",
            "空白頁可以按「給我一句開頭」。",
            "日記可以改，也可以全部存一份出來。日記本可以找字。",
            "寫到一半的日記，關掉 App 再打開還在。",
            "今天寫過日記，提醒就不會再響。",
        ]),
        Release(day: 20261225, build: "7.1", points: [
            "接上真的 AI，牠開始讀你寫的日記。",
        ]),
        Release(day: 20261225, build: "6.1", points: [
            "改成日記 App：寫完存起來，牠會讀。點一下小鎖，那一篇就不給牠看。",
            "可以每天提醒你寫，時間自己選。",
            "喜歡的那幾篇可以標成好時刻。",
        ]),
        Release(day: 20261225, build: "4.1", points: [
            "第一個測試版。有一朵可以捏的雲，牠會記得你說過的事。回話還是固定的幾句。",
        ]),
    ]

    /// "14.1" → [14, 1]。nil（還沒有編號的那一版）排在同一天的最前面
    static func parts(_ build: String?) -> [Int] {
        guard let b = build else { return [Int.max] }
        return b.split(separator: ".").map { (s: Substring) -> Int in Int(s) ?? 0 }
    }

    /// a 是不是比 b 新：先比日期，同一天再比 build
    static func newer(_ a: Release, _ b: Release) -> Bool {
        if a.day != b.day { return a.day > b.day }
        let x: [Int] = parts(a.build), y: [Int] = parts(b.build)
        for i in 0..<max(x.count, y.count) {
            let p: Int = i < x.count ? x[i] : 0, q: Int = i < y.count ? y[i] : 0
            if p != q { return p > q }
        }
        return false
    }

    /// 畫面上的順序：最新的在最上面
    static func sorted(_ list: [Release]) -> [Release] { list.sorted(by: newer) }

    /// 「2026 年 12 月 30 日」
    static func dayText(_ day: Int) -> String {
        "\(day / 10000) 年 \(day / 100 % 100) 月 \(day % 100) 日"
    }

    /// 日期旁邊的小字：「0.1.0 (14.1)」。還沒有編號的那一版沒有這一行
    static func buildText(_ r: Release) -> String? {
        guard let b = r.build else { return nil }
        return "\(r.version) (\(b))"
    }

    /// 每一版上面那一行：「2026 年 12 月 30 日 · 0.1.0 (14.1)」
    static func title(_ r: Release) -> String {
        guard let b = buildText(r) else { return dayText(r.day) }
        return dayText(r.day) + " · " + b
    }
}

/// 設定 →「使用說明」。一段一個標題，下面幾句話
enum HelpText {
    struct Part: Equatable {
        let title: String
        let lines: [String]
    }

    static let parts: [Part] = [
        Part(title: "捏牠", lines: [
            "雲朵飄在星空裡，可以捏、可以拉、可以揉，放著不管牠也會自己飄。什麼都不寫，光捏也行。",
            "聲音和震動在設定裡調。背景聲有 lofi 音樂、雨、柴火，也可以整個靜音。",
        ]),
        Part(title: "寫日記", lines: [
            "按住主畫面那本日記不放，書才會打開。只點一下不會開，這樣捏雲朵的時候不會誤碰。打開過幾次之後，要按的時間會短一點。",
            "紙是空的時候，上面會有一句題目，不想答就按「換一句」。題目可以到設定的「寫日記的時候」關掉。",
            "懶得打字就按麥克風，用講的。",
            "寫到一半關掉沒關係，字會留著，下次打開還在。",
        ]),
        Part(title: "牠會讀，也會回你", lines: [
            "按「存起來」，牠就會讀這一篇，讀完回你幾句。讀日記、回話的是 AI，第一次給牠看之前會先問你同不同意。",
            "讀完想接著聊，直接回牠就好，下面也有幾句現成的可以點。聊完按「收進日記本」，聊的話會跟那一篇放在一起。",
            "牠讀一篇算 1 則，接著聊的每一句也算 1 則。每天的則數用完了，日記照樣能寫，隔天牠再讀。",
        ]),
        Part(title: "小鎖：這一篇不給牠看", lines: [
            "寫字頁下面有一朵小雲，旁邊寫「牠會讀這篇」。點一下變成鎖頭，這一篇就只存在手機上，不會送出去。",
            "之後想給牠看，到日記本打開那一篇，按「給牠看」。",
        ]),
        Part(title: "好時刻", lines: [
            "紙的右上角有一條書籤，點一下，這一篇就標成好時刻。日記本裡那一篇旁邊會多一條小書籤，每週、每月回顧也會跟你說標了幾篇。",
        ]),
        Part(title: "日記本", lines: [
            "主畫面右上角的書，或設定裡的「日記本」。",
            "可以換成月曆看、找日記裡的字、貼標籤，也可以多開幾本分開放。一年前的今天有寫的話，最上面會翻出來給你看。",
            "打開一篇可以改、可以刪。改過的不會重新給牠看，牠之前回的話會留著。",
        ]),
        Part(title: "牠記得的事", lines: [
            "牠讀日記、跟你聊的時候會記下幾件事，像你提過的人、快到的事。時間到了，你下次打開寫字頁，牠會問你後來怎麼樣了。",
            "牠記了什麼都在設定的「牠記得的事」，點一筆可以改或刪，也可以整個關掉。你的心情不會被記下來。",
        ]),
        Part(title: "照片、地點和步數", lines: [
            "一篇可以放一張照片。照片只留在手機上，牠看不到。",
            "地點和步數預設是關的，想記再到設定打開。地點只記到「台北市大安區」這麼粗。這兩樣也不會給牠看。",
        ]),
        Part(title: "心情", lines: [
            "主畫面那本書旁邊有一顆「心情」，點進去五個選一個就記好了，不用打字。",
            "記過的在設定的「心情」，一個月一張月曆。心情只存在手機上，牠讀不到。",
        ]),
        Part(title: "每週、每月回顧", lines: [
            "在日記本最上面，設定裡也有。手機會把這一週、這個月寫過的日記照日期排出來，都是你自己寫的字。",
            "也可以請牠幫你整理。要你自己按了才會送，送出去的只有牠讀過的日記，算 1 則。牠沒整理成的時候，你看到的還是手機排的那一版。",
        ]),
        Part(title: "每天提醒", lines: [
            "設定裡可以打開「每天提醒我寫日記」，時間自己選。通知只有一句話，沒有日記裡的字。今天已經寫過，就不會再吵你。",
        ]),
        Part(title: "用 Face ID 鎖住日記", lines: [
            "在設定的「隱私」打開。打開之後，離開 App 超過 30 秒再回來，日記本、牠記得的事、心情和回顧都要解鎖才看得到。",
            "鎖著的時候還是可以捏牠，也可以寫新的日記。",
        ]),
        Part(title: "換手機怎麼帶走", lines: [
            "日記存在這支手機上，會跟著 iPhone 的備份走。有開 iCloud 備份，或有備份到電腦，換手機還原之後日記就在。",
            "沒開備份的話，到設定的「資料」按「存一份出來」，存成一個文字檔。到了新手機，在同一個地方按「把存出來的那一份放回來」，選那個檔案。日記本裡也有這兩個入口。",
            "存出來的檔案只有字，照片不在裡面。",
        ]),
        Part(title: "小工具", lines: [
            "桌面和鎖定畫面都可以放雲朵日記的小工具，點一下直接到寫字頁。小工具上不會出現日記裡的任何字。",
        ]),
        Part(title: "你的資料", lines: [
            "哪些東西會送出去、哪些只留在手機上，寫在設定的「你的資料去哪裡」。",
        ]),
    ]
}

/// 設定 →「開源授權」：App 裡包的、別人做的東西，還有 AI 生成的聲音和圖。只列查得到來源的
enum CreditText {
    struct Sound: Equatable {
        /// Freesound 上的編號，網址是 https://freesound.org/s/編號/
        let id: Int
        let name: String
        let by: String
    }

    static let fontName: String = "思源宋體（Noto Serif TC）"
    static let fontBy: String = "© 2017-2023 Adobe (http://www.adobe.com/)。Noto 是 Google Inc. 的商標。"
    static let fontUse: String = "日記和標題的字。授權是 SIL Open Font License 1.1，全文在下面。"
    /// 授權全文那個檔案（Resources/fonts/OFL.txt）讀不到時顯示的字
    static let fontMissing: String = "SIL Open Font License 1.1：https://scripts.sil.org/OFL"

    static let soundHead: String = "雨和柴火的聲音"
    static let soundUse: String = "背景聲的雨和柴火，是從 Freesound 上這幾段錄音剪出來的。作者都用 CC0 1.0 釋出，放棄了著作權。謝謝他們。"
    static let sounds: [Sound] = [
        Sound(id: 399072, name: "Rain_Loop.wav", by: "Snoopy20111"),
        Sound(id: 869851, name: "Rain_Hitting_Window_9", by: "SignatureSoundsOrg"),
        Sound(id: 592345, name: "Rain balcony window perspective", by: "supersnd"),
        Sound(id: 158692, name: "Distant Thunder and Rain from Half Open Window 1", by: "RutgerMuller"),
        Sound(id: 501417, name: "Aachen_Burning Fireplace Crackling Fire Sounds", by: "visionear"),
        Sound(id: 370938, name: "fire-crackling.wav", by: "jmehlferber"),
        Sound(id: 563766, name: "fire crackles", by: "florianreichelt"),
        Sound(id: 484338, name: "Fireplace crackling wood little flame", by: "BonnyOrbit"),
    ]
    static func soundLine(_ s: Sound) -> String { "\(s.name)（\(s.by)，freesound.org/s/\(s.id)）" }
    static let cc0: String = "CC0 1.0：https://creativecommons.org/publicdomain/zero/1.0/"

    /// 來源記在 HANDOFF.md（cloud-*.wav、space.jpg）和史萊姆那個專案的 design_lofi.py（bgm-lofi.caf）
    static let madeHead: String = "其他的聲音和圖"
    static let made: [String] = [
        "雲朵的聲音是用 AI 生成的（ElevenLabs Sound Effects，透過 fal.ai），再剪成一段一段。",
        "星空那張圖是用 AI 生成的（Google Nano Banana，透過 fal.ai）。",
        "lofi 音樂是自己寫程式做出來的原創曲。",
    ]
}
