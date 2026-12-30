import Foundation

/// 每週、每月回顧。只用手機上已經有的東西排出來：日記的原文節錄、好時刻、牠這段期間記下的事、心情打卡的次數。
/// 不經過 AI、不連網。只列事情：不歸納他是什麼樣的人、不評這段過得好不好、不給建議，也不數連續天數。要加東西先看這幾條。
/// 只算不存，只准用 Foundation，CI 會單獨編來測
enum RecapRules {
    enum Span: Int, CaseIterable {
        case week, month
    }

    /// 一段期間：start（含）到 end（不含），台北時間。back 是往前翻了幾格，0 是現在這一週、這個月
    struct Period: Equatable {
        var span: Span
        var back: Int
        var start: Date
        var end: Date
    }

    /// 一週從週一零點到下週一零點
    static func period(_ span: Span, now: Date, back: Int) -> Period {
        let c = MoodRules.taipei()
        let k: Int = max(0, back)
        switch span {
        case .week:
            let today: Date = c.startOfDay(for: now)
            let weekday: Int = c.component(.weekday, from: today)   // 1 是週日
            let sinceMonday: Int = (weekday + 5) % 7
            let start: Date = c.date(byAdding: .day, value: -sinceMonday - 7 * k, to: today) ?? today
            let end: Date = c.date(byAdding: .day, value: 7, to: start) ?? start.addingTimeInterval(7 * 86400)
            return Period(span: span, back: k, start: start, end: end)
        case .month:
            let ym = MoodRules.yearMonth(now)
            let at = MoodRules.shift(year: ym.year, month: ym.month, by: -k)
            let r = MoodRules.monthRange(year: at.year, month: at.month)
            return Period(span: span, back: k, start: r.start, end: r.end)
        }
    }

    /// 「這一週」「這個月」；往前翻的是「那一週」「那個月」
    static func name(_ p: Period) -> String {
        switch p.span {
        case .week: return p.back == 0 ? "這一週" : "那一週"
        case .month: return p.back == 0 ? "這個月" : "那個月"
        }
    }
    private static func monthDay(_ d: Date) -> String {
        let q = MoodRules.taipei().dateComponents([.month, .day], from: d)
        return "\(q.month ?? 0) 月 \(q.day ?? 0) 日"
    }
    /// 「12 月 28 日 到 1 月 3 日」「2026 年 12 月」
    static func rangeText(_ p: Period) -> String {
        switch p.span {
        case .week: return monthDay(p.start) + " 到 " + monthDay(p.end.addingTimeInterval(-3600))
        case .month:
            let ym = MoodRules.yearMonth(p.start)
            return "\(ym.year) 年 \(ym.month) 月"
        }
    }

    // MARK: 節錄

    static let titleChars: Int = 20
    static let bodyChars: Int = 60
    private static let stops: Set<Character> = ["。", "！", "？", "!", "?"]

    private static func flat(_ s: String) -> String {
        s.components(separatedBy: CharacterSet.whitespacesAndNewlines).filter { (w: String) -> Bool in !w.isEmpty }.joined(separator: " ")
    }

    /// 從日記原文切出標題和下面那一兩行，字不改。
    /// 標題：第一個有字的那一行的第一句（到句號、問號、驚嘆號為止），超過 20 字就切在第 19 個字、補「…」。
    /// 內容：緊接在標題後面的字，換行變成空格，最多 60 字，被切掉時結尾是「…」。標題切在哪，內容就從哪接下去，中間不跳字
    static func excerpt(_ text: String) -> (title: String, body: String) {
        let lines: [String] = text.components(separatedBy: CharacterSet.newlines)
        var first: String = ""
        var rest: [String] = []
        for (i, l) in lines.enumerated() {
            let t: String = l.trimmingCharacters(in: .whitespaces)
            if !t.isEmpty {
                first = t
                rest = Array(lines[(i + 1)...])
                break
            }
        }
        guard !first.isEmpty else { return ("", "") }
        let chars: [Character] = Array(first)
        var cut: Int = chars.count
        if let i = chars.firstIndex(where: { (c: Character) -> Bool in stops.contains(c) }) {
            cut = i + 1
            // 「！！」「？！」連在一起的算同一句
            while cut < chars.count && stops.contains(chars[cut]) { cut += 1 }
        }
        var title: String
        if cut <= titleChars {
            title = String(chars[..<cut])
        } else {
            cut = titleChars - 1
            title = String(chars[..<cut]) + DiaryRules.ellipsis
        }
        title = title.trimmingCharacters(in: .whitespaces)
        let after: String = flat(String(chars[cut...]) + "\n" + rest.joined(separator: "\n"))
        let body: String = after.count <= bodyChars ? after : String(after.prefix(bodyChars - 1)) + DiaryRules.ellipsis
        return (title, body)
    }

    // MARK: 排出一頁

    /// 清單上的一篇日記
    struct Entry: Identifiable, Equatable {
        /// 那篇日記的 id，點了就打開它
        var id: UUID
        var at: Date
        /// 「12 月 28 日 週一」
        var day: String
        var title: String
        var body: String
        var good: Bool
        /// 危機等級 2 以上的那一篇：不節錄，只說這天有寫
        var quiet: Bool
    }

    struct Page: Equatable {
        /// 最上面那一句，只講次數
        var lead: String
        /// 舊的在前
        var entries: [Entry]
        /// 這段期間牠新記下、或改過的事，舊的在前。關了記憶就是空的
        var memories: [MemoryNote]
        /// 各種心情各幾次，順序跟 Mood.allCases 一樣
        var moodCounts: [Int]
        var moodTotal: Int
        /// 有寫的天數（同一天寫幾篇算一天）、標成好時刻的篇數
        var days: Int
        var good: Int
        var isEmpty: Bool { entries.isEmpty && memories.isEmpty && moodTotal == 0 }
    }

    static let quietTitle: String = "這天有寫"

    static func page(_ p: Period, diaries: [DiaryNote], memories: [MemoryNote], moods: [MoodNote], memoryOn: Bool) -> Page {
        let c = MoodRules.taipei()
        let mine: [DiaryNote] = diaries.filter { (n: DiaryNote) -> Bool in n.at >= p.start && n.at < p.end }
            .sorted { (a: DiaryNote, b: DiaryNote) -> Bool in a.at < b.at }
        var days = Set<Date>()
        var entries: [Entry] = []
        for n in mine {
            days.insert(c.startOfDay(for: n.at))
            let day: String = DiaryRules.dayText(n.at)
            if n.level >= 2 {
                entries.append(Entry(id: n.id, at: n.at, day: day, title: quietTitle, body: "", good: false, quiet: true))
            } else {
                let x = excerpt(n.text)
                entries.append(Entry(id: n.id, at: n.at, day: day, title: x.title, body: x.body, good: n.good, quiet: false))
            }
        }
        var kept: [MemoryNote] = []
        if memoryOn {
            kept = memories.filter { (m: MemoryNote) -> Bool in
                m.created >= p.start && m.created < p.end && Risk.local(m.content) == 0
            }.sorted { (a: MemoryNote, b: MemoryNote) -> Bool in a.created < b.created }
        }
        let checked: [MoodNote] = MoodRules.within(moods, from: p.start, to: p.end)
        let good: Int = entries.filter { (e: Entry) -> Bool in e.good }.count
        return Page(lead: lead(p, days: days.count, moods: checked.count), entries: entries, memories: kept,
                    moodCounts: MoodRules.counts(checked), moodTotal: checked.count, days: days.count, good: good)
    }

    /// 最上面那一句。沒寫就說沒有，不催
    static func lead(_ p: Period, days: Int, moods: Int) -> String {
        let who: String = name(p)
        let wrote: String = days > 0 ? "\(who)寫了 \(days) 天" : "\(who)沒有寫日記"
        return moods > 0 ? "\(wrote)，心情記了 \(moods) 次。" : "\(wrote)。"
    }

    /// 還能不能再往前翻：這段期間開始之前，手機上還有沒有東西
    static func hasEarlier(_ p: Period, diaries: [DiaryNote], memories: [MemoryNote], moods: [MoodNote], memoryOn: Bool) -> Bool {
        if diaries.contains(where: { (n: DiaryNote) -> Bool in n.at < p.start }) { return true }
        if moods.contains(where: { (n: MoodNote) -> Bool in n.at < p.start }) { return true }
        return memoryOn && memories.contains { (m: MemoryNote) -> Bool in m.created < p.start }
    }
}
