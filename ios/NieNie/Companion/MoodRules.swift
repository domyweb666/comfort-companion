import Foundation

/// 心情打卡的五種。數字會存進手機上的檔案，不要改；要改字只改 name
enum Mood: Int, CaseIterable, Sendable {
    case bright = 5, fine = 4, plain = 3, low = 2, rough = 1

    /// 畫面上和匯出檔裡的字。不能有空格（匯出檔靠空格分欄）
    var name: String {
        switch self {
        case .bright: return "很好"
        case .fine: return "還不錯"
        case .plain: return "普通"
        case .low: return "悶悶的"
        case .rough: return "很糟"
        }
    }
    /// 系統內建的小圖示（SF Symbols）：用天氣畫，不用表情臉
    var symbol: String {
        switch self {
        case .bright: return "sun.max"
        case .fine: return "cloud.sun"
        case .plain: return "cloud"
        case .low: return "cloud.drizzle"
        case .rough: return "cloud.heavyrain"
        }
    }
}

/// 一筆心情打卡。只留在這支手機上，不送給 AI
struct MoodNote: Identifiable, Equatable, Sendable {
    var id: UUID
    var at: Date
    var mood: Mood
    /// 選填的那一句。沒寫是空字串
    var line: String

    init(id: UUID, at: Date, mood: Mood, line: String = "") {
        self.id = id; self.at = at; self.mood = mood; self.line = line
    }
}

/// 心情打卡的規則：那一句怎麼收、存成什麼樣子、一個月怎麼排、各幾次、匯出和放回來。只算不存，只准用 Foundation，CI 會單獨編來測。
/// 這裡只數次數。不算平均、不比高低、不數連續天數，也不要加
enum MoodRules {
    /// 那一句最多幾個字
    static let maxLine: Int = 40
    /// 寫完日記之後這麼久以內，主畫面那顆心情按鈕下面的字換成「順手選一個」
    static let nudgeWindow: TimeInterval = 10 * 60

    /// 那一句：換行變成空格、去頭尾空白、最多 40 字
    static func clean(_ raw: String) -> String {
        let flat: String = raw.components(separatedBy: CharacterSet.newlines).joined(separator: " ")
        return String(flat.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxLine))
    }

    // MARK: 存檔的樣子（JSON）

    private struct Saved: Codable {
        var id: String
        var at: Double
        var mood: Int
        var line: String
    }

    static func encode(_ notes: [MoodNote]) -> Data {
        let list: [Saved] = notes.map { (n: MoodNote) -> Saved in
            Saved(id: n.id.uuidString, at: n.at.timeIntervalSince1970, mood: n.mood.rawValue, line: n.line)
        }
        return (try? JSONEncoder().encode(list)) ?? Data("[]".utf8)
    }
    /// 讀不懂整份回 nil（呼叫的人不能拿空的去蓋掉檔案）。其中幾筆看不懂的跳過
    static func decode(_ data: Data) -> [MoodNote]? {
        guard let list = try? JSONDecoder().decode([Saved].self, from: data) else { return nil }
        var out: [MoodNote] = []
        for s in list {
            guard let id = UUID(uuidString: s.id), let m = Mood(rawValue: s.mood), s.at.isFinite else { continue }
            out.append(MoodNote(id: id, at: Date(timeIntervalSince1970: s.at), mood: m, line: clean(s.line)))
        }
        return out
    }

    // MARK: 日期（台北時區，跟 DiaryRules 一樣）

    static func taipei() -> Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Taipei") ?? .current
        c.firstWeekday = 2   // 一週從週一開始
        return c
    }
    static func yearMonth(_ d: Date) -> (year: Int, month: Int) {
        let p = taipei().dateComponents([.year, .month], from: d)
        return (p.year ?? 0, p.month ?? 1)
    }
    /// 往前（負的）或往後幾個月
    static func shift(year: Int, month: Int, by: Int) -> (year: Int, month: Int) {
        let n: Int = year * 12 + (month - 1) + by
        let y: Int = Int((Double(n) / 12).rounded(.down))
        return (y, n - y * 12 + 1)
    }
    /// 那個月的第一天零點，和下個月的第一天零點
    static func monthRange(year: Int, month: Int) -> (start: Date, end: Date) {
        let c = taipei()
        var a = DateComponents()
        a.year = year; a.month = month; a.day = 1
        let next = shift(year: year, month: month, by: 1)
        var b = DateComponents()
        b.year = next.year; b.month = next.month; b.day = 1
        let start: Date = c.date(from: a) ?? Date(timeIntervalSince1970: 0)
        let end: Date = c.date(from: b) ?? start
        return (start, end)
    }

    // MARK: 一個月的格子

    /// 統計頁的一個月。days[0] 是 1 號那天選過的心情，照時間排，沒選是空的
    struct Month: Equatable {
        var year: Int
        var month: Int
        /// 1 號前面要空幾格（週一排第一格）
        var lead: Int
        var days: [[Mood]]
        /// 各種心情各幾次，順序跟 Mood.allCases 一樣
        var counts: [Int]
        var total: Int
        var title: String { "\(year) 年 \(month) 月" }
    }

    static func month(_ notes: [MoodNote], year: Int, month: Int) -> Month {
        let c = taipei()
        let r = monthRange(year: year, month: month)
        let length: Int = max(28, min(31, c.dateComponents([.day], from: r.start, to: r.end).day ?? 30))
        let weekday: Int = c.component(.weekday, from: r.start)   // 1 是週日
        let lead: Int = (weekday + 5) % 7
        var days: [[Mood]] = Array(repeating: [], count: length)
        let mine: [MoodNote] = notes.filter { (n: MoodNote) -> Bool in n.at >= r.start && n.at < r.end }
            .sorted { (a: MoodNote, b: MoodNote) -> Bool in a.at < b.at }
        for n in mine {
            let d: Int = c.component(.day, from: n.at)
            if d >= 1 && d <= length { days[d - 1].append(n.mood) }
        }
        let k: [Int] = counts(mine)
        return Month(year: year, month: month, lead: lead, days: days, counts: k, total: mine.count)
    }

    /// 各種心情各幾次，順序跟 Mood.allCases 一樣
    static func counts(_ notes: [MoodNote]) -> [Int] {
        Mood.allCases.map { (m: Mood) -> Int in notes.filter { (n: MoodNote) -> Bool in n.mood == m }.count }
    }
    /// start（含）到 end（不含）之間的
    static func within(_ notes: [MoodNote], from start: Date, to end: Date) -> [MoodNote] {
        notes.filter { (n: MoodNote) -> Bool in n.at >= start && n.at < end }
    }
    /// 「還不錯 3、普通 2」。0 次的不寫；全部 0 次是空字串
    static func countsText(_ counts: [Int]) -> String {
        var parts: [String] = []
        for (i, m) in Mood.allCases.enumerated() where i < counts.count && counts[i] > 0 {
            parts.append("\(m.name) \(counts[i])")
        }
        return parts.joined(separator: "、")
    }

    // MARK: 寫完日記順手選一個

    /// 主畫面那顆按鈕下面的字要不要換成「順手選一個」：最新那篇日記是十分鐘內寫的、之後還沒打過卡。
    /// 那篇讓人擔心（等級 2 以上）就不提
    static func nudge(lastDiaryAt: Date?, lastDiaryLevel: Int, moods: [MoodNote], now: Date) -> Bool {
        guard let at = lastDiaryAt, lastDiaryLevel < 2 else { return false }
        let gone: TimeInterval = now.timeIntervalSince(at)
        guard gone >= 0, gone < nudgeWindow else { return false }
        return !moods.contains { (n: MoodNote) -> Bool in n.at >= at }
    }

    // MARK: 匯出和放回來

    /// 匯出檔最後面那一段的開頭。舊的匯出檔沒有這一段
    static let marker: String = "【心情打卡】"
    private static let sectionBreak: String = "\n\n----------\n\n"

    /// 「2026 年 12 月 31 日 週四 21:05 還不錯 那一句」
    static func exportLine(_ n: MoodNote) -> String {
        var s: String = "\(DiaryRules.year(n.at)) 年 " + DiaryRules.dayText(n.at) + " " + DiaryRules.timeText(n.at) + " " + n.mood.name
        let line: String = clean(n.line)
        if !line.isEmpty { s += " " + line }
        return s
    }

    /// 把心情接在日記的匯出檔後面，舊的在前。沒有心情就原樣回去，跟舊格式一字不差
    static func exportFile(diary: String, moods: [MoodNote]) -> String {
        guard !moods.isEmpty else { return diary }
        let sorted: [MoodNote] = moods.sorted { (a: MoodNote, b: MoodNote) -> Bool in a.at < b.at }
        let part: String = marker + "\n" + sorted.map { (n: MoodNote) -> String in exportLine(n) }.joined(separator: "\n") + "\n"
        var d: String = diary
        while d.hasSuffix("\n") { d.removeLast() }
        return d.isEmpty ? part : d + sectionBreak + part
    }

    /// 從檔案讀回來的一筆。時間只到分鐘
    struct Imported: Equatable {
        var at: Date
        var mood: Mood
        var line: String
    }

    /// 一行讀成一筆。不是那個樣子就回 nil
    static func parseLine(_ raw: String) -> Imported? {
        let t: [String] = raw.split(separator: " ", maxSplits: 9, omittingEmptySubsequences: false).map { (s: Substring) -> String in String(s) }
        guard t.count >= 9 else { return nil }
        guard let head = DiaryRules.parseHead(t[0..<8].joined(separator: " ")), !head.good else { return nil }
        guard let mood = Mood.allCases.first(where: { (m: Mood) -> Bool in m.name == t[8] }) else { return nil }
        return Imported(at: head.at, mood: mood, line: t.count > 9 ? clean(t[9]) : "")
    }

    /// 把匯出檔拆成兩半：日記那一半（交給 DiaryRules.parseExport）和心情。沒有心情那一段的舊檔，日記那一半就是原本整份
    static func split(_ raw: String) -> (diary: String, moods: [Imported]) {
        var whole: String = raw.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        if whole.hasPrefix("\u{FEFF}") { whole.removeFirst() }
        let diary: String
        let tail: String
        if whole.hasPrefix(marker + "\n") {
            diary = ""
            tail = String(whole.dropFirst(marker.count + 1))
        } else if let r = whole.range(of: sectionBreak + marker + "\n", options: .backwards) {
            diary = String(whole[..<r.lowerBound]) + "\n"
            tail = String(whole[r.upperBound...])
        } else {
            return (raw, [])
        }
        var moods: [Imported] = []
        for line in tail.components(separatedBy: "\n") {
            if let m = parseLine(line) { moods.append(m) }
        }
        return (diary, moods)
    }

    private static func sameKey(_ at: Date, _ mood: Mood, _ line: String) -> String {
        "\(Int((at.timeIntervalSince1970 / 60).rounded(.down)))|\(mood.rawValue)|" + clean(line)
    }
    /// 手機上還沒有的那幾筆：同一分鐘、同一種心情、那一句一樣的算同一筆，放兩次不會變兩份。
    /// 檔案裡自己重複的照樣都留（同一分鐘真的點了兩次）
    static func fresh(_ got: [Imported], have: [MoodNote]) -> [Imported] {
        let seen: Set<String> = Set(have.map { (n: MoodNote) -> String in sameKey(n.at, n.mood, n.line) })
        return got.filter { (g: Imported) -> Bool in !seen.contains(sameKey(g.at, g.mood, g.line)) }
    }
}
