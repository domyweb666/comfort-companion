import Foundation

/// 翻日記本用的：月曆、那年今天、標籤、分本。只算不存，只准用 Foundation，CI 會單獨編來測（ios/check/BrowseCheck.swift）。
/// 標籤和分本只留在手機上。送給 AI 的只有日記的字（CompanionModel.start），這兩樣不會跟著出去。
/// 這裡也不數連續天數
enum BrowseRules {
    // MARK: 日期（台北時區，跟 DiaryRules 一樣）

    private static func taipei() -> Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Taipei") ?? .current
        return c
    }
    static func ymd(_ d: Date) -> (year: Int, month: Int, day: Int) {
        let p = taipei().dateComponents([.year, .month, .day], from: d)
        return (p.year ?? 0, p.month ?? 0, p.day ?? 0)
    }

    // MARK: 月曆

    /// 月份排成一個數字，前後翻只要加減一
    static func monthIndex(year: Int, month: Int) -> Int { year * 12 + (month - 1) }
    static func monthIndex(of d: Date) -> Int {
        let p = ymd(d)
        return monthIndex(year: p.year, month: p.month)
    }
    static func yearMonth(_ index: Int) -> (year: Int, month: Int) {
        let y: Int = Int((Double(index) / 12).rounded(.down))
        return (y, index - y * 12 + 1)
    }

    /// 月曆的一頁：這個月幾天、1 號前面空幾格（一排從週日開始）
    struct MonthPage: Equatable {
        let year: Int
        let month: Int
        let leading: Int
        let days: Int
    }
    static func page(year: Int, month: Int) -> MonthPage {
        let c = taipei()
        var p = DateComponents()
        p.year = year; p.month = month; p.day = 1; p.hour = 12
        guard let first = c.date(from: p) else { return MonthPage(year: year, month: month, leading: 0, days: 30) }
        let days: Int = c.range(of: .day, in: .month, for: first)?.count ?? 30
        let weekday: Int = c.component(.weekday, from: first)   // 1 是週日
        return MonthPage(year: year, month: month, leading: max(0, min(6, weekday - 1)), days: days)
    }

    /// 有寫的一天：那天的幾篇（舊的在前）、裡面有沒有好時刻
    struct DayMark: Equatable {
        var ids: [UUID]
        var good: Bool
    }
    /// 這個月哪幾天有寫。鍵是幾號
    static func marks(_ notes: [DiaryNote], year: Int, month: Int) -> [Int: DayMark] {
        var out: [Int: DayMark] = [:]
        let sorted: [DiaryNote] = notes.sorted { (a: DiaryNote, b: DiaryNote) -> Bool in a.at < b.at }
        for n in sorted {
            let p = ymd(n.at)
            guard p.year == year, p.month == month else { continue }
            var m: DayMark = out[p.day] ?? DayMark(ids: [], good: false)
            m.ids.append(n.id)
            if n.good { m.good = true }
            out[p.day] = m
        }
        return out
    }
    /// 最早那一篇在哪個月。往前翻到這裡就停。沒有日記回 nil
    static func firstMonth(_ notes: [DiaryNote]) -> Int? {
        guard let first = notes.map({ (n: DiaryNote) -> Date in n.at }).min() else { return nil }
        return monthIndex(of: first)
    }

    // MARK: 那年今天

    struct Memory: Equatable {
        let note: DiaryNote
        /// 幾年前
        let years: Int
    }
    /// 以前的今天（同月同日）寫的一篇；沒有就 nil。
    /// 危機等級 2 以上的那一篇不拿；最近七天內有等級 2 以上的日記，整張卡都不出來（跟 GoodMoment.hardDays 同一個想法）。
    /// 好幾年都有：拿最近的那一年。同一天好幾篇：先拿標了好時刻的，再拿最早寫的
    static func onThisDay(_ notes: [DiaryNote], now: Date) -> Memory? {
        for n in notes where n.level >= 2 && now.timeIntervalSince(n.at) < GoodMoment.hardDays { return nil }
        let today = ymd(now)
        var best: Memory? = nil
        for n in notes where n.level < 2 {
            let p = ymd(n.at)
            guard p.month == today.month, p.day == today.day, p.year < today.year else { continue }
            let m = Memory(note: n, years: today.year - p.year)
            guard let b = best else { best = m; continue }
            if m.years != b.years { if m.years < b.years { best = m }; continue }
            if n.good != b.note.good { if n.good { best = m }; continue }
            if n.at < b.note.at { best = m }
        }
        return best
    }
    /// 「去年的今天」「前年的今天」「3 年前的今天」
    static func yearsText(_ years: Int) -> String {
        if years <= 1 { return "去年的今天" }
        if years == 2 { return "前年的今天" }
        return "\(years) 年前的今天"
    }

    // MARK: 標籤

    static let maxTags: Int = 5
    static let tagChars: Int = 12

    /// 一個標籤存起來的樣子：空白和 # 都拿掉，最多 12 個字。什麼都不剩回 nil
    static func cleanTag(_ raw: String) -> String? {
        var t: String = ""
        for ch in raw {
            if ch.isWhitespace || ch == "#" || ch == "＃" { continue }
            t.append(ch)
        }
        let s: String = String(t.prefix(tagChars))
        return s.isEmpty ? nil : s
    }
    /// 大小寫不一樣算同一個
    static func sameTag(_ a: String, _ b: String) -> Bool { a.lowercased() == b.lowercased() }
    /// 整理一串：每個都整理過，重複的只留前面那個，最多 5 個
    static func cleanTags(_ raw: [String]) -> [String] {
        var out: [String] = []
        for r in raw {
            guard out.count < maxTags, let t = cleanTag(r) else { continue }
            if out.contains(where: { (o: String) -> Bool in sameTag(o, t) }) { continue }
            out.append(t)
        }
        return out
    }
    /// 加一個。回 nil：是空的、已經有了，或已經 5 個
    static func adding(_ raw: String, to tags: [String]) -> [String]? {
        let have: [String] = cleanTags(tags)
        guard have.count < maxTags, let t = cleanTag(raw) else { return nil }
        if have.contains(where: { (o: String) -> Bool in sameTag(o, t) }) { return nil }
        return have + [t]
    }
    static func removing(_ tag: String, from tags: [String]) -> [String] {
        cleanTags(tags).filter { (o: String) -> Bool in !sameTag(o, tag) }
    }
    /// 把 old 改成 raw，位置不變。改成空的就是拿掉；改成已經有的另一個，兩個併成一個
    static func renaming(_ old: String, to raw: String, in tags: [String]) -> [String] {
        guard let t = cleanTag(raw) else { return removing(old, from: tags) }
        return cleanTags(cleanTags(tags).map { (o: String) -> String in sameTag(o, old) ? t : o })
    }
    /// 存進資料庫的樣子：一行一個
    static func packTags(_ tags: [String]) -> String { cleanTags(tags).joined(separator: "\n") }
    static func unpackTags(_ line: String) -> [String] { cleanTags(line.components(separatedBy: "\n")) }

    /// 一個標籤用在幾篇上
    struct TagCount: Identifiable, Equatable {
        let tag: String
        let count: Int
        var id: String { tag.lowercased() }
    }
    /// 用過的標籤，篇數多的在前，一樣多的照字排
    static func tagCounts(_ notes: [DiaryNote]) -> [TagCount] {
        var names: [String: String] = [:]
        var counts: [String: Int] = [:]
        for n in notes.sorted(by: { (a: DiaryNote, b: DiaryNote) -> Bool in a.at < b.at }) {
            for t in cleanTags(n.tags) {
                let k: String = t.lowercased()
                if names[k] == nil { names[k] = t }
                counts[k, default: 0] += 1
            }
        }
        let out: [TagCount] = counts.map { (k: String, v: Int) -> TagCount in TagCount(tag: names[k] ?? k, count: v) }
        return out.sorted { (a: TagCount, b: TagCount) -> Bool in a.count != b.count ? a.count > b.count : a.id < b.id }
    }
    /// 選著的標籤還有人在用才算數（那個標籤被刪光了，就當沒選）
    static func live(_ tag: String?, in counts: [TagCount]) -> String? {
        guard let t = tag else { return nil }
        return counts.first(where: { (c: TagCount) -> Bool in sameTag(c.tag, t) })?.tag
    }

    // MARK: 找

    private static func has(_ text: String, _ word: String) -> Bool { text.range(of: word, options: [.caseInsensitive]) != nil }

    /// 日記本現在要列哪幾篇，順序不變。
    /// book：nil 是全部、"" 是預設那一本、其他是那一本的名字。tag：nil 是不挑標籤。word：搜尋的字，空的不篩；內文或標籤裡有就算
    static func find(_ notes: [DiaryNote], book: String?, tag: String?, word: String) -> [DiaryNote] {
        let w: String = word.trimmingCharacters(in: .whitespacesAndNewlines)
        let asTag: String? = cleanTag(w)
        return notes.filter { (n: DiaryNote) -> Bool in
            if let b = book, n.book != b { return false }
            if let t = tag, !n.tags.contains(where: { (o: String) -> Bool in sameTag(o, t) }) { return false }
            if w.isEmpty { return true }
            if has(n.text, w) { return true }
            guard let k = asTag else { return false }
            return n.tags.contains(where: { (o: String) -> Bool in has(o, k) })
        }
    }

    // MARK: 分本

    /// 預設那一本和「全部」在畫面上的名字。預設那一本存的是空字串
    static let mainBook: String = "我的日記"
    static let allBooks: String = "全部"
    /// 自己開的最多幾本（預設那一本不算）
    static let maxBooks: Int = 8
    static let bookChars: Int = 12

    /// 書架：自己開的那幾本（照開的順序），和現在看哪一本。存成一個小檔案（CompanionStore.shelf）
    struct Shelf: Equatable, Codable {
        var books: [String] = []
        /// nil 是全部、"" 是預設那一本、其他是那一本的名字
        var now: String? = nil
    }

    /// 一本的名字存起來的樣子：頭尾空白拿掉、換行變空白，最多 12 個字。什麼都不剩回 nil
    static func cleanBook(_ raw: String) -> String? {
        let flat: String = raw.components(separatedBy: CharacterSet.newlines).joined(separator: " ")
        let cut: String = String(flat.trimmingCharacters(in: .whitespaces).prefix(bookChars))
        let s: String = cut.trimmingCharacters(in: .whitespaces)
        return s.isEmpty ? nil : s
    }
    static func sameBook(_ a: String, _ b: String) -> Bool { a.lowercased() == b.lowercased() }
    /// 畫面上叫什麼
    static func title(_ book: String?) -> String {
        guard let b = book else { return allBooks }
        return b.isEmpty ? mainBook : b
    }

    enum BookProblem: Equatable {
        case empty      // 沒有字
        case taken      // 已經有一本叫這個名字（「我的日記」「全部」也不能用）
        case full       // 開滿了
        case notSaved   // 沒存成
    }
    /// 這個名字不能用的原因；nil 是可以。renaming：正在改名的那一本，跟自己原本的名字一樣不算重複
    static func bookProblem(_ raw: String, in shelf: Shelf, renaming: String? = nil) -> BookProblem? {
        guard let name = cleanBook(raw) else { return .empty }
        if sameBook(name, mainBook) || sameBook(name, allBooks) { return .taken }
        for b in shelf.books where sameBook(b, name) {
            if let r = renaming, b == r { continue }
            return .taken
        }
        if renaming == nil && shelf.books.count >= maxBooks { return .full }
        return nil
    }
    /// 開一本，順便切過去看它。不能開回 nil
    static func adding(book raw: String, to shelf: Shelf) -> Shelf? {
        guard bookProblem(raw, in: shelf) == nil, let name = cleanBook(raw) else { return nil }
        var s: Shelf = shelf
        s.books.append(name)
        s.now = name
        return s
    }
    /// 改名，位置不變。裡面的日記要另外搬（moved）。不能改回 nil
    static func renaming(book old: String, to raw: String, in shelf: Shelf) -> Shelf? {
        guard let i = shelf.books.firstIndex(of: old), bookProblem(raw, in: shelf, renaming: old) == nil, let name = cleanBook(raw) else { return nil }
        var s: Shelf = shelf
        s.books[i] = name
        if s.now == old { s.now = name }
        return s
    }
    /// 把一本拿掉。正在看它的話，換成看預設那一本（它的日記會搬去那裡）
    static func removing(book: String, from shelf: Shelf) -> Shelf {
        var s: Shelf = shelf
        s.books.removeAll { (b: String) -> Bool in b == book }
        if s.now == book { s.now = "" }
        return s
    }
    /// 一本改名或刪掉之後，日記該在哪一本。to 給 "" 就是搬回預設那一本。日記本身一篇都不少
    static func moved(_ notes: [DiaryNote], from: String, to: String) -> [DiaryNote] {
        notes.map { (n: DiaryNote) -> DiaryNote in
            guard n.book == from else { return n }
            var m: DiaryNote = n
            m.book = to
            return m
        }
    }
    /// 新寫的一篇放哪一本：正在看的那一本；在看全部、或那一本已經不在了，就放預設那一本
    static func writeBook(_ shelf: Shelf) -> String {
        guard let n = shelf.now, shelf.books.contains(n) else { return "" }
        return n
    }
    /// 對一次帳：日記用到、書架上卻沒有的名字補上去（從存出來的那一份放回來的，或書架那個檔案不見了），照第一次用到的時間排；
    /// 重複的名字只留一個；正在看的那一本不在了就回到看全部。日記不動
    static func tidy(_ shelf: Shelf, notes: [DiaryNote]) -> Shelf {
        var s = Shelf(books: [], now: shelf.now)
        for b in shelf.books where !b.isEmpty && !s.books.contains(b) { s.books.append(b) }
        for n in notes.sorted(by: { (a: DiaryNote, b: DiaryNote) -> Bool in a.at < b.at }) where !n.book.isEmpty && !s.books.contains(n.book) {
            s.books.append(n.book)
        }
        if let n = s.now, !n.isEmpty, !s.books.contains(n) { s.now = nil }
        return s
    }
    /// 一本裡有幾篇
    static func count(_ notes: [DiaryNote], book: String?) -> Int { find(notes, book: book, tag: nil, word: "").count }

    // MARK: 匯出檔裡的那幾行

    static let bookKey: String = "本子："
    static let tagKey: String = "標籤："
    /// 日期那一行下面、空行之前，開頭是這幾個的行才算附帶的資料。之後要多帶別的（心情、地點），把開頭加進來
    static let metaKeys: [String] = [bookKey, tagKey]

    /// 接在日期那一行後面的幾行，每行前面帶換行。沒有標籤、又在預設那一本就是空字串，匯出的檔案跟加這個功能之前一字不差
    static func exportLines(tags: [String], book: String) -> String {
        var out: String = ""
        if let b = cleanBook(book) { out += "\n" + bookKey + b }
        let t: [String] = cleanTags(tags)
        if !t.isEmpty { out += "\n" + tagKey + t.map { (s: String) -> String in "#" + s }.joined(separator: " ") }
        return out
    }
    /// lines：日期那一行之後的每一行。used：前面幾行是附帶的資料，內文從它後面開始。
    /// 舊的匯出檔日期下面一定是空行，used 會是 0
    static func readMeta(_ lines: [String]) -> (tags: [String], book: String, used: Int) {
        var tags: [String] = []
        var book: String = ""
        var used: Int = 0
        for line in lines {
            guard metaKeys.contains(where: { (k: String) -> Bool in line.hasPrefix(k) }) else { break }
            used += 1
            if line.hasPrefix(bookKey) {
                let name: String = cleanBook(String(line.dropFirst(bookKey.count))) ?? ""
                book = (sameBook(name, mainBook) || sameBook(name, allBooks)) ? "" : name
            } else if line.hasPrefix(tagKey) {
                let rest: String = String(line.dropFirst(tagKey.count))
                tags = cleanTags(rest.split(whereSeparator: { (c: Character) -> Bool in c.isWhitespace }).map { (s: Substring) -> String in String(s) })
            }
        }
        return (tags, book, used)
    }
}
