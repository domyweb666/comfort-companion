import Foundation

// 翻日記本的純邏輯測試：月曆哪幾天有寫、那年今天挑哪一篇、標籤、分本搬遷、匯出再匯入。
// 自己一支執行檔，不跟 CompanionCheck.swift 一起編（兩邊都有 @main）。
// 用法（repo 根目錄）：swiftc -O -swift-version 5 ios/NieNie/Companion/{TurnResult,CrisisText,Risk,MemoryRules,ChatBackend,CompanionMind,DiaryRules,BrowseRules}.swift ios/check/BrowseCheck.swift -o /tmp/b && /tmp/b
var failed = 0, passed = 0
func check(_ ok: Bool, _ what: String, line: Int = #line) {
    if ok { passed += 1 } else { failed += 1; print("FAIL line \(line): \(what)") }
}

@main struct BrowseCheck {
    static func main() {
        calendar(); onThisDay(); tags(); finding(); books(); exporting()
        print("browse: \(passed) passed, \(failed) failed")
        exit(failed == 0 ? 0 : 1)
    }

    /// 台北時間「2026-12-31T21:05」
    static func at(_ s: String) -> Date {
        let f = ISO8601DateFormatter()
        return f.date(from: s + ":00+08:00")!
    }
    static func note(_ text: String, _ when: String, level: Int = 0, good: Bool = false, tags: [String] = [], book: String = "") -> DiaryNote {
        DiaryNote(id: UUID(), text: text, at: at(when), reply: nil, level: level, after: nil, good: good, tags: tags, book: book)
    }

    static func calendar() {
        let dec = BrowseRules.page(year: 2026, month: 12)
        check(dec.days == 31 && dec.leading == 2, "December 2026 starts on a Tuesday, 31 days")
        let feb = BrowseRules.page(year: 2026, month: 2)
        check(feb.days == 28 && feb.leading == 0, "February 2026 starts on a Sunday, 28 days")
        let leap = BrowseRules.page(year: 2024, month: 2)
        check(leap.days == 29 && leap.leading == 4, "February 2024 has 29 days, starts on a Thursday")
        // 前後翻月
        let i = BrowseRules.monthIndex(year: 2026, month: 12)
        check(BrowseRules.yearMonth(i).year == 2026 && BrowseRules.yearMonth(i).month == 12, "month index round trip")
        check(BrowseRules.yearMonth(i + 1).year == 2027 && BrowseRules.yearMonth(i + 1).month == 1, "after December comes January of the next year")
        check(BrowseRules.yearMonth(i - 12).year == 2025 && BrowseRules.yearMonth(i - 12).month == 12, "twelve months back")
        check(BrowseRules.monthIndex(of: at("2027-01-01T00:30")) == i + 1, "the month is the Taipei month")
        for y in 2020...2030 { for m in 1...12 {
            let back = BrowseRules.yearMonth(BrowseRules.monthIndex(year: y, month: m))
            check(back.year == y && back.month == m, "round trip \(y)-\(m)")
        } }
        // 哪幾天有寫
        let a = note("早上", "2026-12-03T08:00")
        let b = note("晚上", "2026-12-03T22:10", good: true)
        let c = note("月底", "2026-12-31T23:59")
        let d = note("跨年後", "2027-01-01T00:01", good: true)
        let e = note("上個月", "2026-11-30T23:59")
        let marks = BrowseRules.marks([d, c, b, a, e], year: 2026, month: 12)
        check(marks.count == 2, "two days written in December")
        check(marks[3] == BrowseRules.DayMark(ids: [a.id, b.id], good: true), "same day: both entries, oldest first, marked good")
        check(marks[31] == BrowseRules.DayMark(ids: [c.id], good: false), "23:59 on the 31st still belongs to December")
        check(BrowseRules.marks([d, c, b, a, e], year: 2027, month: 1)[1]?.ids == [d.id], "00:01 belongs to January")
        check(BrowseRules.marks([], year: 2026, month: 12).isEmpty, "no notes, no marks")
        check(BrowseRules.firstMonth([d, c, e]) == BrowseRules.monthIndex(year: 2026, month: 11) && BrowseRules.firstMonth([]) == nil, "earliest month")
    }

    static func onThisDay() {
        let now = at("2026-12-31T09:00")
        let last = note("去年跨年", "2025-12-31T21:05")
        let older = note("前年跨年", "2024-12-31T20:00", good: true)
        check(BrowseRules.onThisDay([older, last], now: now) == BrowseRules.Memory(note: last, years: 1), "the nearest year wins")
        check(BrowseRules.onThisDay([older], now: now)?.years == 2, "two years ago when last year has nothing")
        check(BrowseRules.onThisDay([note("今天", "2026-12-31T08:00"), note("昨天", "2026-12-30T08:00"), note("去年昨天", "2025-12-30T08:00")], now: now) == nil, "today, yesterday and last year's yesterday do not count")
        check(BrowseRules.onThisDay([], now: now) == nil, "nothing written: no card")
        // 同一天好幾篇：先拿好時刻，再拿最早的
        let m1 = note("早", "2025-12-31T07:00"), m2 = note("晚", "2025-12-31T23:00"), m3 = note("好", "2025-12-31T12:00", good: true)
        check(BrowseRules.onThisDay([m2, m1], now: now)?.note == m1, "same day: the earliest")
        check(BrowseRules.onThisDay([m2, m3, m1], now: now)?.note == m3, "same day: a good moment first")
        // 危機：那一篇不拿；最近七天有就整張不出來
        let hard = note("很難受的一天", "2025-12-31T21:00", level: 2)
        check(BrowseRules.onThisDay([hard], now: now) == nil, "a level 2 entry is never brought up")
        check(BrowseRules.onThisDay([hard, older], now: now)?.note == older, "skips the hard one, takes the next year back")
        check(BrowseRules.onThisDay([last, note("這週", "2026-12-27T10:00", level: 2)], now: now) == nil, "a hard entry four days ago: no card")
        check(BrowseRules.onThisDay([last, note("這週", "2026-12-27T10:00", level: 3)], now: now) == nil, "level 3 four days ago: no card")
        check(BrowseRules.onThisDay([last, note("上上週", "2026-12-20T10:00", level: 2)], now: now)?.note == last, "a hard entry eleven days ago no longer blocks")
        check(BrowseRules.onThisDay([last, note("這週", "2026-12-27T10:00", level: 1)], now: now)?.note == last, "level 1 does not block")
        // 台北的日期：台北 1 月 1 日凌晨，要找的是 1 月 1 日
        let early = at("2027-01-01T00:30")
        check(BrowseRules.onThisDay([last], now: early) == nil && BrowseRules.onThisDay([note("元旦", "2026-01-01T10:00")], now: early)?.years == 1, "the day is the Taipei day")
        // 2 月 29 日只在 2 月 29 日出現
        let leap = note("閏日", "2024-02-29T10:00")
        check(BrowseRules.onThisDay([leap], now: at("2025-02-28T10:00")) == nil && BrowseRules.onThisDay([leap], now: at("2025-03-01T10:00")) == nil, "29 February does not show on other days")
        check(BrowseRules.onThisDay([leap], now: at("2028-02-29T10:00"))?.years == 4, "29 February comes back four years later")
        check(BrowseRules.yearsText(1) == "去年的今天" && BrowseRules.yearsText(2) == "前年的今天" && BrowseRules.yearsText(5) == "5 年前的今天", "how the card says it")
    }

    static func tags() {
        check(BrowseRules.cleanTag("  #工作 ") == "工作" && BrowseRules.cleanTag("＃旅 行\n") == "旅行", "hash signs and spaces are dropped")
        check(BrowseRules.cleanTag("") == nil && BrowseRules.cleanTag(" # ") == nil, "nothing left: no tag")
        check(BrowseRules.cleanTag(String(repeating: "字", count: 20)) == String(repeating: "字", count: 12), "twelve characters at most")
        check(BrowseRules.cleanTags(["工作", " 工作", "Work", "work", "", "旅行"]) == ["工作", "Work", "旅行"], "duplicates keep the first spelling")
        check(BrowseRules.cleanTags(["1", "2", "3", "4", "5", "6"]) == ["1", "2", "3", "4", "5"], "five at most")
        check(BrowseRules.adding("#家人", to: ["工作"]) == ["工作", "家人"], "add one")
        check(BrowseRules.adding("工作", to: ["工作"]) == nil && BrowseRules.adding("  ", to: []) == nil, "already there, or empty: nothing to add")
        check(BrowseRules.adding("6", to: ["1", "2", "3", "4", "5"]) == nil, "the sixth is refused")
        check(BrowseRules.removing("WORK", from: ["Work", "旅行"]) == ["旅行"], "remove ignores case")
        check(BrowseRules.renaming("工作", to: "上班", in: ["家人", "工作", "旅行"]) == ["家人", "上班", "旅行"], "rename keeps the place")
        check(BrowseRules.renaming("工作", to: " ", in: ["家人", "工作"]) == ["家人"], "renamed to nothing: removed")
        check(BrowseRules.renaming("工作", to: "家人", in: ["家人", "工作", "旅行"]) == ["家人", "旅行"], "renamed to an existing one: merged")
        check(BrowseRules.unpackTags(BrowseRules.packTags(["工作", "旅行"])) == ["工作", "旅行"] && BrowseRules.unpackTags("") == [] && BrowseRules.packTags([]) == "", "stored one per line")
        let notes = [note("a", "2026-12-01T10:00", tags: ["工作", "家人"]), note("b", "2026-12-02T10:00", tags: ["工作"]), note("c", "2026-12-03T10:00", tags: ["旅行"]), note("d", "2026-12-04T10:00")]
        let counts = BrowseRules.tagCounts(notes)
        check(counts.map { $0.tag } == ["工作", "家人", "旅行"] && counts.map { $0.count } == [2, 1, 1], "tags by how many entries use them")
        check(BrowseRules.tagCounts([note("a", "2026-12-01T10:00", tags: ["Work"]), note("b", "2026-12-02T10:00", tags: ["work"])]) == [BrowseRules.TagCount(tag: "Work", count: 2)], "case does not split a tag")
        check(BrowseRules.live("工作", in: counts) == "工作" && BrowseRules.live("沒人用", in: counts) == nil && BrowseRules.live(nil, in: counts) == nil, "a tag nobody uses any more is not a filter")
    }

    static func finding() {
        let a = note("今天加班到九點", "2026-12-01T10:00", tags: ["工作"], book: "")
        let b = note("跟阿青去吃火鍋", "2026-12-02T10:00", tags: ["朋友", "吃"], book: "")
        let c = note("在京都走了兩萬步", "2026-12-03T10:00", tags: ["旅行"], book: "旅行")
        let d = note("Meeting ran late", "2026-12-04T10:00", tags: ["Work"], book: "工作")
        let all = [d, c, b, a]
        check(BrowseRules.find(all, book: nil, tag: nil, word: "") == all, "no filter: everything, same order")
        check(BrowseRules.find(all, book: "", tag: nil, word: "") == [b, a], "the default book holds the ones with no book")
        check(BrowseRules.find(all, book: "旅行", tag: nil, word: "") == [c] && BrowseRules.find(all, book: "沒有這本", tag: nil, word: "").isEmpty, "one book")
        check(BrowseRules.find(all, book: nil, tag: "工作", word: "") == [a] && BrowseRules.find(all, book: nil, tag: "work", word: "") == [d], "one tag, case ignored")
        check(BrowseRules.find(all, book: "工作", tag: "工作", word: "").isEmpty, "book and tag both have to match")
        check(BrowseRules.find(all, book: nil, tag: nil, word: "火鍋") == [b], "search the text")
        check(BrowseRules.find(all, book: nil, tag: nil, word: "旅行") == [c], "search finds a tag, even when the text does not say it")
        check(BrowseRules.find(all, book: nil, tag: nil, word: " #朋 ") == [b], "search with a hash sign and part of a tag")
        check(BrowseRules.find(all, book: nil, tag: nil, word: "meeting") == [d] && BrowseRules.find(all, book: nil, tag: nil, word: "WORK") == [d], "search ignores case")
        check(BrowseRules.find(all, book: "", tag: nil, word: "京都").isEmpty && BrowseRules.find(all, book: nil, tag: nil, word: "找不到的字").isEmpty, "nothing found")
        // 書名不算搜尋的字：搜「工作」不會把整本「工作」都列出來，只有內文或標籤有的
        check(BrowseRules.find(all, book: nil, tag: nil, word: "工作") == [a], "the book name is not searched")
        check(BrowseRules.count(all, book: nil) == 4 && BrowseRules.count(all, book: "") == 2 && BrowseRules.count(all, book: "工作") == 1, "how many in a book")
    }

    static func books() {
        typealias Shelf = BrowseRules.Shelf
        let empty = Shelf()
        check(empty.books.isEmpty && empty.now == nil && BrowseRules.writeBook(empty) == "", "a new phone: no extra books, looking at everything, writing to the default one")
        check(BrowseRules.title(nil) == "全部" && BrowseRules.title("") == "我的日記" && BrowseRules.title("工作") == "工作", "names on screen")
        check(BrowseRules.cleanBook("  工作\n筆記 ") == "工作 筆記" && BrowseRules.cleanBook(" \n ") == nil, "book name tidied")
        check(BrowseRules.cleanBook(String(repeating: "字", count: 30))?.count == 12, "twelve characters at most")
        // 開
        guard let one = BrowseRules.adding(book: " 工作 ", to: empty) else { check(false, "add a book"); return }
        check(one == Shelf(books: ["工作"], now: "工作") && BrowseRules.writeBook(one) == "工作", "a new book is selected, and new entries go there")
        check(BrowseRules.bookProblem("", in: one) == .empty && BrowseRules.bookProblem("工作", in: one) == .taken, "empty and taken")
        check(BrowseRules.bookProblem("我的日記", in: one) == .taken && BrowseRules.bookProblem("全部", in: one) == .taken, "the two built-in names cannot be used")
        check(BrowseRules.adding(book: "工作", to: one) == nil, "cannot add the same name twice")
        var full = empty
        for k in 1...BrowseRules.maxBooks { full = BrowseRules.adding(book: "第\(k)本", to: full) ?? full }
        check(full.books.count == BrowseRules.maxBooks && BrowseRules.bookProblem("再一本", in: full) == .full && BrowseRules.adding(book: "再一本", to: full) == nil, "eight books at most")
        check(BrowseRules.bookProblem("改個名", in: full, renaming: "第1本") == nil, "a full shelf can still rename")
        // 改名
        let two = BrowseRules.adding(book: "旅行", to: one) ?? one
        check(two == Shelf(books: ["工作", "旅行"], now: "旅行"), "second book")
        check(BrowseRules.renaming(book: "工作", to: "上班", in: two) == Shelf(books: ["上班", "旅行"], now: "旅行"), "rename keeps the place")
        check(BrowseRules.renaming(book: "旅行", to: "出門", in: two) == Shelf(books: ["工作", "出門"], now: "出門"), "renaming the one being looked at follows it")
        check(BrowseRules.renaming(book: "工作", to: "旅行", in: two) == nil && BrowseRules.renaming(book: "工作", to: " ", in: two) == nil, "cannot rename to a taken or empty name")
        check(BrowseRules.renaming(book: "沒有這本", to: "新的", in: two) == nil, "cannot rename a book that is not there")
        check(BrowseRules.renaming(book: "工作", to: "工作", in: two) == two, "renaming to itself changes nothing")
        // 刪：日記搬回預設那一本，一篇都不少
        let a = note("a", "2026-12-01T10:00", book: "工作"), b = note("b", "2026-12-02T10:00", book: "旅行"), c = note("c", "2026-12-03T10:00")
        let after = BrowseRules.moved([a, b, c], from: "旅行", to: "")
        check(after.count == 3 && after.map { $0.book } == ["工作", "", ""] && after.map { $0.id } == [a.id, b.id, c.id] && after[1].text == "b", "deleting a book moves its entries to the default one and keeps them all")
        check(BrowseRules.removing(book: "旅行", from: two) == Shelf(books: ["工作"], now: ""), "the deleted book was being looked at: now the default one")
        check(BrowseRules.removing(book: "工作", from: two) == Shelf(books: ["旅行"], now: "旅行"), "deleting another book leaves the view alone")
        check(BrowseRules.moved([a, b, c], from: "工作", to: "上班").map { $0.book } == ["上班", "旅行", ""], "renaming a book moves its entries")
        // 舊資料：沒有 book 的日記都在預設那一本
        let old = DiaryNote(id: UUID(), text: "舊的", at: at("2025-06-01T10:00"), reply: "嗯", level: 0, after: nil, good: true)
        check(old.book == "" && old.tags.isEmpty && BrowseRules.find([old], book: "", tag: nil, word: "") == [old], "entries from before this feature sit in the default book with no tags")
        // 寫新的一篇放哪一本
        check(BrowseRules.writeBook(Shelf(books: ["工作"], now: nil)) == "" && BrowseRules.writeBook(Shelf(books: ["工作"], now: "")) == "", "looking at everything or the default: write to the default")
        check(BrowseRules.writeBook(Shelf(books: ["工作"], now: "不在了")) == "", "the selected book is gone: write to the default")
        // 對帳
        check(BrowseRules.tidy(Shelf(books: ["工作", "工作", ""], now: "旅行"), notes: [b, a, c]) == Shelf(books: ["工作", "旅行"], now: "旅行"), "books used by entries are put back on the shelf, no duplicates")
        check(BrowseRules.tidy(empty, notes: [b, a, c]) == Shelf(books: ["工作", "旅行"], now: nil), "a lost shelf is rebuilt from the entries, oldest use first")
        check(BrowseRules.tidy(Shelf(books: ["空的"], now: "沒有這本"), notes: []) == Shelf(books: ["空的"], now: nil), "an empty book stays; a selection that is gone goes back to everything")
        check(BrowseRules.tidy(two, notes: [c]) == two && BrowseRules.tidy(Shelf(books: [], now: ""), notes: []) == Shelf(books: [], now: ""), "nothing to fix")
        // 存檔
        let data = try? JSONEncoder().encode(two)
        check(data.flatMap { try? JSONDecoder().decode(Shelf.self, from: $0) } == two, "the shelf survives being saved")
        let none = try? JSONEncoder().encode(Shelf(books: ["工作"], now: nil))
        check(none.flatMap { try? JSONDecoder().decode(Shelf.self, from: $0) } == Shelf(books: ["工作"], now: nil), "looking at everything survives too")
    }

    static func exporting() {
        typealias Imported = DiaryRules.Imported
        let plain = note("第一篇", "2025-12-31T21:05", good: true)
        let tagged = note("第二篇\n第二行", "2026-01-01T09:00", tags: ["工作", "加班"], book: "工作")
        let onlyTags = note("標籤：這一行是內文，不是標籤", "2026-01-02T09:00", tags: ["家人"])
        let onlyBook = note("本子：這一行也是內文", "2026-01-03T09:00", book: "旅行")
        // 沒有標籤、在預設那一本的：跟加功能之前一字不差
        check(DiaryRules.export([plain]) == "2025 年 12 月 31 日 週三 21:05 ★好時刻\n\n第一篇\n", "an entry with no tags and no book exports exactly as before")
        check(DiaryRules.export([tagged]) == "2026 年 1 月 1 日 週四 9:00\n本子：工作\n標籤：#工作 #加班\n\n第二篇\n第二行\n", "book and tags sit under the date line")
        check(BrowseRules.exportLines(tags: [], book: "") == "" && BrowseRules.exportLines(tags: ["a"], book: "") == "\n標籤：#a" && BrowseRules.exportLines(tags: [], book: "b") == "\n本子：b", "one line each, only when there is something")
        // 匯出再匯入
        var withReply = tagged
        withReply.reply = "讀完了"
        let said: [DiaryRules.Said] = [DiaryRules.Said(mine: true, text: "我還想講"), DiaryRules.Said(mine: false, text: "你講")]
        let file = DiaryRules.export([onlyBook, onlyTags, withReply, plain], talks: [withReply.id: said])
        let got = DiaryRules.parseExport(file)
        check(got.count == 4, "four entries come back")
        guard got.count == 4 else { return }
        check(got[0] == Imported(text: "第一篇", at: plain.at, reply: nil, good: true, said: []) && got[0].tags.isEmpty && got[0].book == "", "plain entry")
        check(got[1].text == "第二篇\n第二行" && got[1].at == tagged.at && got[1].reply == "讀完了" && got[1].said == said && got[1].tags == ["工作", "加班"] && got[1].book == "工作", "book, tags, reply and the talk all come back")
        check(got[2].text == onlyTags.text && got[2].tags == ["家人"] && got[2].book == "", "a text that begins with 標籤： stays text")
        check(got[3].text == onlyBook.text && got[3].tags.isEmpty && got[3].book == "旅行", "a text that begins with 本子： stays text")
        // 再匯出一次要一模一樣
        let again: [DiaryNote] = got.map { (g: Imported) -> DiaryNote in DiaryNote(id: UUID(), text: g.text, at: g.at, reply: g.reply, level: 0, after: nil, good: g.good, tags: g.tags, book: g.book) }
        var talks: [UUID: [DiaryRules.Said]] = [:]
        for (i, g) in got.enumerated() where !g.said.isEmpty { talks[again[i].id] = g.said }
        check(DiaryRules.export(again, talks: talks) == file, "export, import, export: the same file")
        // 舊格式的檔案照樣讀得進來，內文開頭剛好是「標籤：」也不會被吃掉
        let oldFile = "2025 年 12 月 31 日 週三 21:05 ★好時刻\n\n標籤：我以前寫的第一行\n第二行\n\n牠讀完說：讀完了\n\n----------\n\n2026 年 1 月 1 日 週四 9:00\n\n第二篇\n"
        let old = DiaryRules.parseExport(oldFile)
        check(old.count == 2 && old[0].text == "標籤：我以前寫的第一行\n第二行" && old[0].reply == "讀完了" && old[0].good && old[0].tags.isEmpty && old[0].book == "" && old[1].text == "第二篇", "a file from before this feature reads the same as ever")
        check(DiaryRules.parseExport(oldFile.replacingOccurrences(of: "\n", with: "\r\n")).count == 2, "old file with Windows line endings")
        // 手改過的檔案
        let m = BrowseRules.readMeta(["本子：  我的日記 ", "標籤：#a  ＃b a #" + String(repeating: "長", count: 20), "", "本子：不算"])
        check(m.used == 2 && m.book == "" && m.tags == ["a", "b", String(repeating: "長", count: 12)], "the default book's own name means the default book; tags are tidied")
        check(BrowseRules.readMeta(["", "標籤：#a"]).used == 0 && BrowseRules.readMeta([]).used == 0 && BrowseRules.readMeta(["內文", "標籤：#a"]).used == 0, "only the lines right under the date count")
        check(BrowseRules.readMeta(["本子：全部"]).book == "" && BrowseRules.readMeta(["標籤："]).tags.isEmpty, "odd values fall back to nothing")
        let six = DiaryRules.parseExport("2026 年 1 月 1 日 週四 9:00\n標籤：#1 #2 #3 #4 #5 #6\n\n內文\n")
        check(six.count == 1 && six[0].tags == ["1", "2", "3", "4", "5"] && six[0].text == "內文", "more than five tags in a file: the first five")
        // 同一篇不會放兩次：標籤、本子不一樣也算同一篇（同一分鐘、字一樣）
        check(DiaryRules.fresh(got, have: [plain, tagged, onlyTags, onlyBook]).isEmpty, "importing the same file twice adds nothing")
    }
}
