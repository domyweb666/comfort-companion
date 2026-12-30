import Foundation

// 小工具那個網址的測試：哪個網址算數、亂七八糟的被忽略、鎖著和卡片開著時不多開東西。
// 用法（repo 根目錄）：swiftc -O -swift-version 5 ios/NieNie/Companion/WriteLink.swift ios/check/WriteLinkCheck.swift -o /tmp/w && /tmp/w
var failed = 0, passed = 0
func check(_ ok: Bool, _ what: String, line: Int = #line) {
    if ok { passed += 1 } else { failed += 1; print("FAIL line \(line): \(what)") }
}

@main struct WriteLinkCheck {
    static func main() {
        which(); gate()
        print("write link: \(passed) passed, \(failed) failed")
        exit(failed == 0 ? 0 : 1)
    }

    /// 哪個網址算數
    static func which() {
        check(WriteLink.isWrite(WriteLink.url), "the widget's own link")
        check(WriteLink.url.absoluteString == "cloudiary://write", "the link is spelled the way Info.plist registers it")
        for good in ["cloudiary://write", "CLOUDIARY://write", "Cloudiary://Write"] {
            guard let u = URL(string: good) else { check(false, "could not build \(good)"); continue }
            check(WriteLink.isWrite(u), "\(good) counts")
        }
        let bad: [String] = [
            "cloudiary://", "cloudiary:", "cloudiary:write", "cloudiary:/write", "cloudiary:///write",
            "cloudiary://write/", "cloudiary://write/today", "cloudiary://write?text=hi", "cloudiary://write?", "cloudiary://write#x",
            "cloudiary://write:80", "cloudiary://user@write", "cloudiary://write.evil.example", "cloudiary://writer", "cloudiary://rite",
            "cloudiary://read", "cloudiary://book", "cloudiary://settings", "cloudiary://unlock", "cloudiary://consent", "cloudiary://wipe",
            "cloudiary://diary/write", "cloudiary://x/../write", "cloudiary://%77rite",
            "cloudiaryx://write", "xcloudiary://write", "cloud://write", "https://write", "http://cloudiary/write", "https://example.com/cloudiary://write",
            "file:///write", "write", "//write", "about:blank", "javascript:alert(1)",
        ]
        for b in bad {
            guard let u = URL(string: b) else { passed += 1; continue }   // 連網址都不是的，系統根本不會送進來
            check(!WriteLink.isWrite(u), "\(b) must not count")
            check(WriteLink.answer(u, WriteLink.Scene()) == .ignore, "\(b) is ignored even on a quiet home screen")
        }
    }

    /// 網址對了，還要看畫面現在是什麼樣子
    static func gate() {
        let u: URL = WriteLink.url
        check(WriteLink.answer(u, WriteLink.Scene()) == .write, "quiet home screen: goes to the writing page")
        check(WriteLink.answer(u, WriteLink.Scene(introSeen: false)) == .ignore, "first launch, intro not seen: stays")
        check(WriteLink.answer(u, WriteLink.Scene(pageOpen: true)) == .ignore, "a sheet is open (intro, consent, settings, diary book): stays")
        check(WriteLink.answer(u, WriteLink.Scene(bookShown: false)) == .ignore, "chat, breathing or the tuning desk is open: stays")
        check(WriteLink.answer(u, WriteLink.Scene(atHome: false)) == .ignore, "already writing, or the cloud is reading or talking: stays, the draft is not touched")
        check(WriteLink.answer(u, WriteLink.Scene(card: true)) == .ignore, "the hotline card is up: stays")
        // 鎖著：跟按住書本一樣到寫字頁。結果只有 ignore 和 write 兩種，沒有哪一種會解鎖
        check(WriteLink.answer(u, WriteLink.Scene(locked: true)) == .write, "locked: same as holding the book")
        check(WriteLink.answer(u, WriteLink.Scene(pageOpen: true, locked: true)) == .ignore, "locked with the diary book open: the lock screen stays")
        check(WriteLink.answer(u, WriteLink.Scene(atHome: false, locked: true)) == .ignore, "locked on the talk page: the lock screen stays")
        check(WriteLink.answer(u, WriteLink.Scene(card: true, locked: true)) == .ignore, "locked with the card up: stays")
        // 每一種組合：只有「介紹看過、沒有頁開著、書按得到、書闔著、沒有卡片」會開，鎖不鎖不影響
        for n in 0..<64 {
            let s = WriteLink.Scene(introSeen: n & 1 != 0, pageOpen: n & 2 != 0, bookShown: n & 4 != 0, atHome: n & 8 != 0, card: n & 16 != 0, locked: n & 32 != 0)
            let want: WriteLink.Answer = (s.introSeen && !s.pageOpen && s.bookShown && s.atHome && !s.card) ? .write : .ignore
            check(WriteLink.answer(u, s) == want, "combination \(n)")
            if let other = URL(string: "cloudiary://book") { check(WriteLink.answer(other, s) == .ignore, "another action, combination \(n)") }
        }
    }
}
