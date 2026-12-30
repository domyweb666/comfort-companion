import Foundation

// 設定頁補的那幾樣的測試：版本那一行、長按複製的版本資訊（裡面只有版本、系統、機型、語言）、新功能清單的順序、使用說明和授權頁的字。
// 用法（repo 根目錄）：swiftc -O -swift-version 5 ios/NieNie/Companion/AboutRules.swift ios/check/AboutCheck.swift -o /tmp/a && /tmp/a
var failed = 0, passed = 0
func check(_ ok: Bool, _ what: String, line: Int = #line) {
    if ok { passed += 1 } else { failed += 1; print("FAIL line \(line): \(what)") }
}

@main struct AboutCheck {
    static func main() {
        version(); feedback(); family(); news(); help(); credits()
        print("about: \(passed) passed, \(failed) failed")
        exit(failed == 0 ? 0 : 1)
    }

    /// 版本那一行、複製出去的那幾行
    static func version() {
        check(AboutRules.versionLine(version: "0.1.0", build: "14.1") == "雲朵日記 0.1.0 (14.1)", "the footer line")
        check(AboutRules.versionLine(version: nil, build: nil) == "雲朵日記 ? (?)", "nothing in Info.plist: question marks, not blanks")
        check(AboutRules.versionLine(version: "  ", build: "") == "雲朵日記 ? (?)", "blank counts as missing")
        check(AboutRules.clean(" 1.2 \n") == "1.2", "trimmed")

        let text: String = AboutRules.info(version: "0.1.0", build: "14.1", os: "18.2", machine: "iPhone15,2", language: "zh-Hant-TW")
        check(text == "雲朵日記 0.1.0 (14.1)\niOS 18.2\n機型 iPhone15,2\n語言 zh-Hant-TW", "the copied text, exactly")
        let lines: [String] = text.components(separatedBy: "\n")
        check(lines.count == 4, "four lines: app, iOS, machine, language")
        check(lines.first == AboutRules.versionLine(version: "0.1.0", build: "14.1"), "first line is the footer line")

        // 拿掉傳進去的五個值和固定的幾個字，什麼都不剩：複製出去的字裡沒有別的東西
        var rest: String = text
        for known in ["雲朵日記", "0.1.0", "14.1", "iPhone15,2", "zh-Hant-TW", "18.2", "iOS", "機型", "語言", "(", ")", "\n", " "] {
            rest = rest.replacingOccurrences(of: known, with: "")
        }
        check(rest.isEmpty, "nothing in the copied text but the five values and their labels, left over: \(rest)")
        for word in ["日記本", "篇", "筆", "心情", "記得", "記憶", "則"] {
            check(!text.contains(word), "the copied text never mentions \(word)")
        }

        let none: String = AboutRules.info(version: nil, build: nil, os: nil, machine: nil, language: nil)
        check(none == "雲朵日記 ? (?)\niOS ?\n機型 ?\n語言 ?", "all missing: still four lines")
        check(!AboutRules.copied.isEmpty && !AboutRules.copyHint.isEmpty, "the two small lines exist")
    }

    /// 意見回饋：信箱沒放進來就沒有那一列；信裡只有版本那四行
    static func feedback() {
        check(FeedbackRules.address(" feedback@example.com \n") == "feedback@example.com", "trimmed address")
        for bad in [nil, "", "  ", "$(FEEDBACK_EMAIL)", "nobody", "@example.com", "a@b", "a@b@c.d", "a b@example.com"] as [String?] {
            check(FeedbackRules.address(bad) == nil, "not an address, no row: \(bad ?? "nil")")
        }
        let info: String = AboutRules.info(version: "0.1.0", build: "14.1", os: "18.2", machine: "iPhone15,2", language: "zh-Hant-TW")
        check(FeedbackRules.body(info).hasSuffix("——\n" + info), "the four version lines close the letter")
        let u: URL? = FeedbackRules.mailto("feedback@example.com", info: info)
        let c: URLComponents? = u.flatMap { (x: URL) -> URLComponents? in URLComponents(url: x, resolvingAgainstBaseURL: false) }
        check(c?.scheme == "mailto" && c?.path == "feedback@example.com", "mailto goes to the address")
        check(c?.queryItems?.first(where: { (q: URLQueryItem) -> Bool in q.name == "subject" })?.value == "[雲朵日記] 意見回饋", "subject survives the URL")
        check(c?.queryItems?.first(where: { (q: URLQueryItem) -> Bool in q.name == "body" })?.value == FeedbackRules.body(info), "body survives the URL")
    }

    static func family() {
        check(FamilyRules.places.count == 3 && FamilyRules.apps.count >= 2, "three links, two apps")
        for a in FamilyRules.places.map({ (p: FamilyRules.Place) -> String in p.address }) + FamilyRules.apps.map({ (x: FamilyRules.App) -> String in x.address }) {
            check(URL(string: a)?.scheme == "https", "an https link: \(a)")
        }
        check(!FamilyRules.apps.contains(where: { (x: FamilyRules.App) -> Bool in x.name == AboutRules.appName }), "does not list itself")
    }

    /// 新功能：最新的在最上面，怎麼擺進去都一樣
    static func news() {
        let list: [WhatsNew.Release] = WhatsNew.sorted(WhatsNew.all)
        check(list.count == WhatsNew.all.count && list.count >= 2, "nothing dropped by sorting")
        for i in 1..<list.count {
            check(WhatsNew.newer(list[i - 1], list[i]), "row \(i - 1) is newer than row \(i)")
            check(!WhatsNew.newer(list[i], list[i - 1]), "and not the other way round, row \(i)")
            check(list[i - 1].day >= list[i].day, "dates go down the page, row \(i)")
        }
        check(WhatsNew.sorted(WhatsNew.all.reversed()) == list, "reversed input, same order")
        var turned: [WhatsNew.Release] = WhatsNew.all
        for _ in 0..<WhatsNew.all.count {
            turned.append(turned.removeFirst())
            check(WhatsNew.sorted(turned) == list, "rotated input, same order")
        }
        check(WhatsNew.sorted([]).isEmpty, "empty list")

        // build 照數字比，不是照字比：9.2 比 10.2 舊
        let a = WhatsNew.Release(day: 20270101, build: "9.2", points: ["x"]), b = WhatsNew.Release(day: 20270101, build: "10.2", points: ["x"])
        let c = WhatsNew.Release(day: 20270101, build: "10.10", points: ["x"]), d = WhatsNew.Release(day: 20270101, build: nil, points: ["x"])
        let e = WhatsNew.Release(day: 20261231, build: "99.9", points: ["x"]), f = WhatsNew.Release(day: 20270101, build: "10", points: ["x"])
        check(WhatsNew.newer(b, a), "10.2 is newer than 9.2")
        check(WhatsNew.newer(c, b), "10.10 is newer than 10.2")
        check(WhatsNew.newer(b, f) && !WhatsNew.newer(f, b), "10.2 is newer than 10")
        check(WhatsNew.newer(d, c), "the one without a build yet is the newest of its day")
        check(WhatsNew.newer(a, e), "a later day beats a bigger build")
        check(!WhatsNew.newer(a, a) && !WhatsNew.newer(d, d), "nothing is newer than itself")
        check(WhatsNew.sorted([e, a, d, c, f, b]) == [d, c, b, f, a, e], "mixed list")
        check(WhatsNew.parts("14.1") == [14, 1] && WhatsNew.parts("7") == [7] && WhatsNew.parts(nil) == [Int.max], "build numbers")

        var seen: Set<String> = []
        var noBuild: Int = 0
        for r in WhatsNew.all {
            let month: Int = r.day / 100 % 100, day: Int = r.day % 100
            check(r.day / 10000 >= 2026 && (1...12).contains(month) && (1...31).contains(day), "a real date: \(r.day)")
            check(seen.insert("\(r.day) \(r.build ?? "-")").inserted, "no release listed twice: \(r.day) \(r.build ?? "-")")
            if r.build == nil { noBuild += 1 }
            check(!r.points.isEmpty, "\(r.day) has something to say")
            check(Set(r.points).count == r.points.count, "\(r.day): no line twice")
            for p in r.points {
                check(p.hasSuffix("。"), "ends like a sentence: \(p)")
                plain(p)
            }
        }
        check(noBuild <= 1, "at most one release still waiting for its build number")
        if let top = list.first, let last = list.last {
            check(top.day == WhatsNew.all.map({ (r: WhatsNew.Release) -> Int in r.day }).max(), "newest day on top")
            check(last.build == "4.1", "the first TestFlight build is at the bottom")
        }

        check(WhatsNew.dayText(20261230) == "2026 年 12 月 30 日", "date")
        check(WhatsNew.dayText(20270105) == "2027 年 1 月 5 日", "no leading zeros")
        check(WhatsNew.title(WhatsNew.Release(day: 20261230, build: "14.1", points: ["x"])) == "2026 年 12 月 30 日 · 0.1.0 (14.1)", "title with a build")
        check(WhatsNew.title(WhatsNew.Release(day: 20261231, build: nil, points: ["x"])) == "2026 年 12 月 31 日", "title without one")
        check(WhatsNew.title(WhatsNew.Release(day: 20270301, build: "20.1", points: ["x"], version: "0.2.0")) == "2027 年 3 月 1 日 · 0.2.0 (20.1)", "a later version keeps its own number")
        check(WhatsNew.buildText(WhatsNew.Release(day: 20261231, build: nil, points: ["x"])) == nil, "no build, no small line")
    }

    /// 給人看的字：沒有程式的東西，沒有這個 App 不放的東西
    static func plain(_ s: String) {
        check(!s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "not blank")
        for bad in ["`", ".swift", "commit", "TestFlight", "run ", "SwiftUI", "backend", "token", "API"] {
            check(!s.contains(bad), "no tech talk (\(bad)): \(s)")
        }
        // 專線只在專線卡片上；這幾樣還沒有，不能寫得像有
        for bad in ["1925", "1995", "1980", "專線", "評分", "同步", "恢復購買", "http"] {
            check(!s.contains(bad), "not in this app's settings (\(bad)): \(s)")
        }
        for bad in ["而是", "不只是", "不僅", "總而言之", "旅程", "賦能", "擁抱", "值得", "讓我們", "——"] {
            check(!s.contains(bad), "reads like a machine wrote it (\(bad)): \(s)")
        }
    }

    static func help() {
        check(HelpText.parts.count >= 10, "the help page covers the app")
        check(Set(HelpText.parts.map { (p: HelpText.Part) -> String in p.title }).count == HelpText.parts.count, "no title twice")
        var all: String = ""
        for p in HelpText.parts {
            check(!p.title.isEmpty && !p.lines.isEmpty, "\(p.title) has a body")
            plain(p.title)
            for l in p.lines {
                check(l.hasSuffix("。"), "ends like a sentence: \(l)")
                plain(l)
                all += l
            }
        }
        // 多米點名要講到的那幾樣
        for must in ["捏", "按住", "存起來", "小雲", "給牠看", "收進日記本", "書籤", "牠記得的事", "照片", "地點", "步數", "心情", "回顧", "Face ID", "備份", "存一份出來", "放回來", "小工具"] {
            check(all.contains(must) || HelpText.parts.contains(where: { (p: HelpText.Part) -> Bool in p.title.contains(must) }), "the help page mentions \(must)")
        }
        // 回顧的 AI 整理後端還沒上線：只能說「可以請牠」，不能保證
        for bad in ["一定會", "保證", "馬上就會"] { check(!all.contains(bad), "no promises (\(bad))") }
        check(all.contains("沒整理成"), "the recap line says what happens when the AI does not come back")
        check(all.contains("照片不在裡面"), "the export has no photos, and the help page says so")
    }

    static func credits() {
        check(CreditText.sounds.count == 8, "eight recordings behind rain and fire")
        check(Set(CreditText.sounds.map { (s: CreditText.Sound) -> Int in s.id }).count == CreditText.sounds.count, "no recording twice")
        for s in CreditText.sounds {
            let line: String = CreditText.soundLine(s)
            check(line.contains(s.name) && line.contains(s.by) && line.contains("freesound.org/s/\(s.id)"), "name, author and where to find it: \(s.id)")
        }
        check(CreditText.fontBy.contains("Adobe"), "the font's copyright holder")
        check(CreditText.fontUse.contains("SIL Open Font License"), "the font's licence by name")
        check(CreditText.cc0.contains("CC0 1.0"), "the recordings' licence by name")
        for s in CreditText.made { plain(s) }
    }
}
