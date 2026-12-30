import Foundation

/// 回顧的 AI 版：哪幾篇日記可以送、每篇送多少字、回來的項目怎麼對回日記、存在手機上的樣子、什麼時候不能顯示。
/// 不用 AI 的那一版（RecapRules.page）留著當備案：沒按過、沒整理成、這段期間有讓人擔心的日記，都用那一版。
/// 合約在 docs/API.md 的 recap 模式。只算不存，只准用 Foundation，CI 會單獨編來測
enum RecapAI {
    /// 一次最多送幾篇、每則（含第一行）最多幾個字：後端超過會退回
    static let maxEntries: Int = 31
    static let maxMessage: Int = 600
    /// 日記原文整次大約送多少字，平均分給每一篇；每篇最少、最多幾個字
    static let totalChars: Int = 6000
    static let minEach: Int = 150
    static let maxEach: Int = 500
    /// 牠開頭那一句最多留幾個字，超過就不留
    static let maxLead: Int = 120

    // MARK: 送哪幾篇

    /// 這段期間的日記，舊的在前
    static func inPeriod(_ p: RecapRules.Period, _ diaries: [DiaryNote]) -> [DiaryNote] {
        diaries.filter { (n: DiaryNote) -> Bool in n.at >= p.start && n.at < p.end }
            .sorted { (a: DiaryNote, b: DiaryNote) -> Bool in a.at < b.at }
    }
    /// 可以送的：這段期間內、牠讀過、等級 0 或 1。舊的在前，超過 31 篇只留最新的 31 篇
    static func sendable(_ p: RecapRules.Period, _ diaries: [DiaryNote]) -> [DiaryNote] {
        let ok: [DiaryNote] = inPeriod(p, diaries).filter { (n: DiaryNote) -> Bool in n.reply != nil && n.level < 2 }
        return Array(ok.suffix(maxEntries))
    }
    /// 這段期間有等級 2 以上的日記：整個不呼叫 AI，存好的那一份也不顯示
    static func blocked(_ p: RecapRules.Period, _ diaries: [DiaryNote]) -> Bool {
        inPeriod(p, diaries).contains { (n: DiaryNote) -> Bool in n.level >= 2 }
    }
    static func canCall(_ p: RecapRules.Period, _ diaries: [DiaryNote]) -> Bool {
        !blocked(p, diaries) && !sendable(p, diaries).isEmpty
    }

    // MARK: 送出去的樣子

    /// 每篇日記原文最多送幾個字
    static func perEntry(_ count: Int) -> Int { max(minEach, min(maxEach, totalChars / max(1, count))) }

    /// 「【1】12 月 28 日 週一」
    static func head(_ index: Int, _ at: Date) -> String { "【\(index)】" + DiaryRules.dayText(at) }

    /// 一則：第一行是編號和日期，第二行起是日記原文。原文超過 cap 就切掉、結尾補「…」；整則不超過 600 字
    static func message(_ n: DiaryNote, index: Int, cap: Int) -> String {
        let h: String = head(index, n.at)
        let room: Int = max(1, min(cap, maxMessage - h.count - 1))
        let t: String = n.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let body: String = t.count <= room ? t : String(t.prefix(room - 1)) + DiaryRules.ellipsis
        return h + "\n" + body
    }

    /// 組出這一次的請求，和送出去的那幾篇（順序跟 messages 一樣）。不能呼叫就是 nil
    static func request(_ p: RecapRules.Period, _ diaries: [DiaryNote]) -> (request: ChatRequest, sent: [DiaryNote])? {
        guard canCall(p, diaries) else { return nil }
        let sent: [DiaryNote] = sendable(p, diaries)
        let cap: Int = perEntry(sent.count)
        var lines: [ChatRequest.Message] = []
        for (i, n) in sent.enumerated() {
            lines.append(ChatRequest.Message(role: "user", text: message(n, index: i + 1, cap: cap)))
        }
        var req = ChatRequest(messages: lines, memories: [], localRisk: 0, inCrisis: false, askCompany: false, mayAskMode: false, mode: ChatRequest.Mode.recap)
        req.period = p.span == RecapRules.Span.week ? "week" : "month"
        return (req, sent)
    }

    // MARK: 回來的項目

    /// 牠整理的一項，對到一篇日記
    struct Item: Equatable {
        var diary: UUID
        var title: String
        var body: String
    }

    /// 照送出的順序對回日記：entry 從 1 數，對不到的丟掉。有危險字眼的那一項也不留
    static func items(_ got: [TurnResult.RecapItem], sent: [DiaryNote]) -> [Item] {
        var out: [Item] = []
        for g in got {
            guard g.entry >= 1, g.entry <= sent.count else { continue }
            guard Risk.local(g.title + " " + g.body) == 0 else { continue }
            out.append(Item(diary: sent[g.entry - 1].id, title: g.title, body: g.body))
        }
        return out
    }

    /// 牠開頭那一句：太長、有危險字眼就不留（空字串）
    static func cleanLead(_ raw: String) -> String {
        let s: String = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return s.count <= maxLead && Risk.local(s) == 0 ? s : ""
    }

    /// 沒整理成時頁面上那一行字
    static func failLine(_ f: ChatFailure) -> String {
        switch f {
        case .timeout: return "等太久了，這次沒整理成。可以再按一次。"
        case .offline: return "網路斷了，這次沒整理成。"
        case .dailyLimit: return "今天的 \(DailyQuota.limit) 則用完了，明天再整理。"
        case .attest: return "這台裝置還沒通過檢查，現在沒辦法整理。"
        case .badRequest, .upstream: return "我這邊出了點狀況，這次沒整理成。"
        }
    }

    // MARK: 存在手機上的一份

    /// 「w-2026-12-28」（那一週的週一）、「m-2026-12」
    static func key(_ p: RecapRules.Period) -> String {
        let q = MoodRules.taipei().dateComponents([.year, .month, .day], from: p.start)
        let y: Int = q.year ?? 0, m: Int = q.month ?? 0, d: Int = q.day ?? 0
        let mm: String = m < 10 ? "0\(m)" : "\(m)"
        let dd: String = d < 10 ? "0\(d)" : "\(d)"
        switch p.span {
        case .week: return "w-\(y)-\(mm)-\(dd)"
        case .month: return "m-\(y)-\(mm)"
        }
    }

    struct Saved: Equatable {
        var key: String
        /// 什麼時候整理的
        var made: Date
        /// 牠開頭那一句。可能是空的
        var lead: String
        var items: [Item]
        /// 送出當下那幾篇的指紋（哪幾篇、各自的字）。之後有新的、改過的、刪掉的，指紋就不一樣
        var stamp: String
    }

    /// 字的指紋（FNV-1a）。只用來比有沒有改過，不能拿來還原
    private static func mark(_ text: String) -> String {
        var h: UInt64 = 0xcbf29ce484222325
        for b in text.utf8 {
            h ^= UInt64(b)
            h = h &* 0x100000001b3
        }
        return String(h, radix: 16)
    }
    static func stamp(_ notes: [DiaryNote]) -> String {
        notes.map { (n: DiaryNote) -> String in n.id.uuidString + "|" + mark(n.text) }.joined(separator: ",")
    }
    /// 指紋裡記著的那幾篇
    static func sentIDs(_ s: Saved) -> [UUID] {
        s.stamp.components(separatedBy: ",").compactMap { (part: String) -> UUID? in
            UUID(uuidString: String(part.prefix { (c: Character) -> Bool in c != "|" }))
        }
    }
    /// 存的那一份是不是舊了：現在可以送的那幾篇跟當時送的不一樣。只用來決定要不要放「重新整理」，不會自己重跑
    static func isStale(_ s: Saved, _ now: [DiaryNote]) -> Bool { s.stamp != stamp(now) }

    private struct FileItem: Codable {
        var diary: String
        var title: String
        var body: String
    }
    private struct File: Codable {
        var key: String
        var made: Double
        var lead: String
        var items: [FileItem]
        var stamp: String
    }

    static func encode(_ list: [Saved]) -> Data {
        let files: [File] = list.map { (s: Saved) -> File in
            File(key: s.key, made: s.made.timeIntervalSince1970, lead: s.lead,
                 items: s.items.map { (i: Item) -> FileItem in FileItem(diary: i.diary.uuidString, title: i.title, body: i.body) }, stamp: s.stamp)
        }
        return (try? JSONEncoder().encode(files)) ?? Data("[]".utf8)
    }
    /// 讀不懂整份回 nil（呼叫的人不能拿空的去蓋掉檔案）。看不懂的那一份、那一項跳過
    static func decode(_ data: Data) -> [Saved]? {
        guard let files = try? JSONDecoder().decode([File].self, from: data) else { return nil }
        var out: [Saved] = []
        for f in files {
            guard !f.key.isEmpty, f.made.isFinite else { continue }
            var items: [Item] = []
            for i in f.items {
                guard let id = UUID(uuidString: i.diary), !i.title.isEmpty, !i.body.isEmpty else { continue }
                items.append(Item(diary: id, title: i.title, body: i.body))
            }
            out.append(Saved(key: f.key, made: Date(timeIntervalSince1970: f.made), lead: f.lead, items: items, stamp: f.stamp))
        }
        return out
    }

    /// 刪掉一篇日記之後：那一篇的項目拿掉。牠開頭那一句可能提到那一篇，一起拿掉。沒送過那一篇的不動
    static func forget(_ s: Saved, diary: UUID) -> Saved {
        guard sentIDs(s).contains(diary) || s.items.contains(where: { (i: Item) -> Bool in i.diary == diary }) else { return s }
        var out: Saved = s
        out.items = s.items.filter { (i: Item) -> Bool in i.diary != diary }
        out.lead = ""
        return out
    }

    // MARK: 顯示

    /// 存的那一份現在能不能顯示，能的話回要顯示的樣子。回 nil 就用備案版：
    /// 這段期間現在有等級 2 以上的日記、有一項對到的日記現在是等級 2 以上、或項目一項都不剩。
    /// 日記已經刪掉的項目拿掉；送過的日記有刪掉的，牠開頭那一句也不顯示
    static func shown(_ s: Saved, _ p: RecapRules.Period, _ diaries: [DiaryNote]) -> Saved? {
        guard s.key == key(p), !blocked(p, diaries) else { return nil }
        var byId: [UUID: DiaryNote] = [:]
        for n in diaries { byId[n.id] = n }
        var out: Saved = s
        out.items = []
        for i in s.items {
            guard let n = byId[i.diary] else { continue }
            if n.level >= 2 { return nil }
            out.items.append(i)
        }
        if sentIDs(s).contains(where: { (id: UUID) -> Bool in byId[id] == nil }) { out.lead = "" }
        return out.items.isEmpty ? nil : out
    }

    /// 畫面上的一項：牠整理的字，加上那篇日記的日期
    struct Row: Identifiable, Equatable {
        var id: Int
        var diary: UUID
        var day: String
        var title: String
        var body: String
    }
    /// 把要顯示的那一份排成畫面上的兩段：牠整理的項目（照日記的日期排，同一篇的照牠給的順序），
    /// 和牠沒整理到的那幾篇（沒給牠看的、牠沒列的），用備案版的節錄
    static func rows(_ s: Saved, _ entries: [RecapRules.Entry]) -> (items: [Row], rest: [RecapRules.Entry]) {
        var order: [UUID: Int] = [:]
        for (i, e) in entries.enumerated() { order[e.id] = i }
        var picked: [(at: Int, seq: Int, item: Item)] = []
        for (k, i) in s.items.enumerated() {
            guard let at = order[i.diary] else { continue }
            picked.append((at: at, seq: k, item: i))
        }
        picked.sort { (a: (at: Int, seq: Int, item: Item), b: (at: Int, seq: Int, item: Item)) -> Bool in
            a.at != b.at ? a.at < b.at : a.seq < b.seq
        }
        var items: [Row] = []
        var used = Set<UUID>()
        for (n, x) in picked.enumerated() {
            used.insert(x.item.diary)
            items.append(Row(id: n, diary: x.item.diary, day: entries[x.at].day, title: x.item.title, body: x.item.body))
        }
        let rest: [RecapRules.Entry] = entries.filter { (e: RecapRules.Entry) -> Bool in !used.contains(e.id) }
        return (items, rest)
    }
}
