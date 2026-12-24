import Foundation

/// 四類記憶（規格「記憶」），加上每次聊完的一句摘要。rawValue 是跟後端約好的字
enum MemoryCategory: String, CaseIterable, Codable {
    case preferences, people, ongoing = "ongoing_events", remember = "remember_this", recap
    var name: String {
        switch self {
        case .preferences: return "稱呼與偏好"
        case .people: return "重要的人"
        case .ongoing: return "正在發生的事"
        case .remember: return "你要我記住的"
        case .recap: return "聊過的事"
        }
    }
}

struct MemoryNote: Equatable {
    var id: UUID
    var category: MemoryCategory
    var content: String
    var created: Date
    var expires: Date?
    /// ongoing：到期後問過後續了。recap：下一段對話跟他提過了
    var told: Bool = false
}

/// 到期、去重複、每輪挑哪 40 筆、對話留幾天。只算不存
enum MemoryRules {
    static let maxLength = 100, perTurn = 40, ongoingDays = 14
    /// 到期之後：沒問過後續的再留 60 天等著問；問過的（問的時候 expires 設成當下）再留 14 天
    static let waitDays = 60, askedDays = 14
    /// 挑記憶時看使用者最近幾則話
    static let recentLines = 3
    /// 摘要不會到期，聊越多次積越多。每輪最多帶這幾句，才不會把其他記憶擠出去
    static let recapsPerTurn = 10
    /// 送給後端的 days_ago 上限（docs/API.md）
    static let maxDaysAgo = 3650
    static let keepChoices = [7, 14, 30], keepDefault = 30
    private static let day: TimeInterval = 86_400

    static func expiry(_ c: MemoryCategory, days: Int?, now: Date) -> Date? {
        c == .ongoing ? now.addingTimeInterval(Double(days ?? ongoingDays) * day) : nil
    }
    /// 到期：可以問後續了，還不是要刪
    static func isExpired(_ n: MemoryNote, now: Date) -> Bool { n.expires.map { $0 <= now } ?? false }
    /// 哪一天會自己不見。只有 ongoing 有，其他留到使用者自己刪
    static func forgetDate(_ n: MemoryNote) -> Date? {
        guard n.category == .ongoing, let e = n.expires else { return nil }
        return e.addingTimeInterval(Double(n.told ? askedDays : waitDays) * day)
    }
    /// 真的該刪
    static func shouldDelete(_ n: MemoryNote, now: Date) -> Bool { forgetDate(n).map { $0 <= now } ?? false }
    /// 忘掉前先關心的那一筆：到期、沒問過、還沒刪的 ongoing，挑最近到期的。會原句唸出來，所以有危險字眼的不挑
    static func followUp(_ notes: [MemoryNote], now: Date) -> MemoryNote? {
        let due = notes.filter { (n: MemoryNote) -> Bool in
            n.category == .ongoing && !n.told && isExpired(n, now: now) && !shouldDelete(n, now: now) && Risk.local(n.content) == 0
        }
        return due.max { (a: MemoryNote, b: MemoryNote) -> Bool in
            let x = a.expires ?? .distantPast, y = b.expires ?? .distantPast
            return x != y ? x < y : a.created < b.created
        }
    }
    /// 問後續的當下：記下問過了，從現在起再留 14 天
    static func asked(_ n: MemoryNote, now: Date) -> MemoryNote {
        var m = n
        m.told = true; m.expires = now
        return m
    }
    /// 「繼續記」：重新算 14 天，到時候再問一次
    static func renewed(_ n: MemoryNote, now: Date) -> MemoryNote {
        var m = n
        m.told = false; m.expires = expiry(.ongoing, days: nil, now: now)
        return m
    }
    /// 這段對話問過了沒。只看對話的起點不夠：按「忘掉」後那句問話不在了，重開 App 會重新起算，所以兩小時內（same）問過也算
    static func askedLately(_ at: Date?, talkStart: Date, now: Date, same: TimeInterval) -> Bool {
        guard let a = at else { return false }
        return a >= talkStart || now.timeIntervalSince(a) < same
    }
    /// 新的一段開頭要提的那一句：最新的、不是這段的摘要，還沒提過才提。最新的提過了，更早的也不提，那已經不是「上次」。
    /// 使用者可能自己改過內容，有危險字眼的不唸
    static func lastRecap(_ notes: [MemoryNote], talkStart: Date) -> MemoryNote? {
        let old = notes.filter { (n: MemoryNote) -> Bool in n.category == .recap && !isCurrentRecap(n, talkStart: talkStart) }
        guard let n = old.max(by: { (a: MemoryNote, b: MemoryNote) -> Bool in a.created < b.created }) else { return nil }
        return !n.told && Risk.local(n.content) == 0 ? n : nil
    }
    /// 這段還能不能寫摘要。stopped：最近一次決定「這段不寫」的時間
    static func recapStopped(_ stopped: Date?, talkStart: Date) -> Bool { stopped.map { $0 >= talkStart } ?? false }
    /// 幾天前記的，照台北日期算（昨晚記的，過了半夜就是 1）
    static func daysAgo(_ d: Date, now: Date) -> Int {
        var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Asia/Taipei") ?? .current
        let n = c.dateComponents([.day], from: c.startOfDay(for: d), to: c.startOfDay(for: now)).day ?? 0
        return max(0, min(maxDaysAgo, n))
    }
    /// 早於這個時間的對話要刪
    static func chatCutoff(now: Date, days: Int) -> Date { now.addingTimeInterval(-Double(days) * day) }
    static func isDuplicate(_ text: String, in notes: [MemoryNote]) -> Bool {
        let k = Risk.normalize(text)
        return k.isEmpty || notes.contains { Risk.normalize($0.content) == k }
    }
    /// 這段對話自己的摘要：talkStart 之後寫的 recap
    static func isCurrentRecap(_ n: MemoryNote, talkStart: Date?) -> Bool {
        guard n.category == .recap, let t = talkStart else { return false }
        return n.created >= t
    }
    /// 這段對話的摘要要不要帶：這段超過 20 則，前面的送不出去了才帶
    static func sendsCurrentRecap(messages: Int) -> Bool { messages > ChatRequest.maxMessages }

    /// 每輪帶給 AI 的：還沒到刪除期限的，先看跟最近三則使用者的話像不像（同一個主題、共用幾個兩字詞），再看新舊。
    /// 稱呼與偏好一定先帶。texts：使用者說的話，舊的在前。
    /// talkStart、messages：這段對話從哪時開始、到這一則共幾則（使用者和牠都算），用來決定這段的摘要帶不帶
    static func pick(_ notes: [MemoryNote], for texts: [String], now: Date, talkStart: Date? = nil, messages: Int = 0) -> [MemoryNote] {
        var words = Set<String>(), about = Set<String>()
        for t in texts.suffix(recentLines) { words.formUnion(pairs(t)); about.formUnion(topics(in: t)) }
        let withCurrent = sendsCurrentRecap(messages: messages)
        var scored: [(note: MemoryNote, score: Double)] = []
        for n in notes where !shouldDelete(n, now: now) {
            let current = isCurrentRecap(n, talkStart: talkStart)
            if current && !withCurrent { continue }
            let hit = Double(pairs(n.content).intersection(words).count)
            let age = max(0, now.timeIntervalSince(n.created)) / day
            var score: Double = min(hit, 5) * 2 + 1 / (1 + age / 7)
            if !topics(in: n.content).isDisjoint(with: about) { score += 3 }
            if n.category == .preferences { score += 100 }
            if current { score += 200 }
            scored.append((note: n, score: score))
        }
        scored.sort { $0.score != $1.score ? $0.score > $1.score : $0.note.created > $1.note.created }
        var out: [MemoryNote] = [], recaps = 0
        for s in scored where out.count < perTurn {
            if s.note.category == .recap { recaps += 1; if recaps > recapsPerTurn { continue } }
            out.append(s.note)
        }
        return out
    }
    static func pick(_ notes: [MemoryNote], for text: String, now: Date) -> [MemoryNote] { pick(notes, for: [text], now: now) }

    /// 挑好的變成送出去的樣子，順序不變。候選的 updates 就是照這個順序從 1 數
    static func outgoing(_ picked: [MemoryNote], now: Date, talkStart: Date? = nil) -> [ChatRequest.Memory] {
        picked.map { (n: MemoryNote) -> ChatRequest.Memory in
            ChatRequest.Memory(category: n.category.rawValue, content: n.content, daysAgo: daysAgo(n.created, now: now),
                               current: isCurrentRecap(n, talkStart: talkStart) ? true : nil)
        }
    }
    /// 候選要取代哪一筆。sent 是那一輪 pick 出來的，順序要一樣。沒送過的編號、recap 都當成新的事
    static func replaced(by c: TurnResult.Candidate, sent: [MemoryNote]) -> MemoryNote? {
        guard let n = c.updates, n >= 1, n <= sent.count, sent[n - 1].category != .recap else { return nil }
        return sent[n - 1]
    }

    /// 照候選改好的樣子。有危險字眼、跟現在一樣、跟別筆重複的不改（nil）。摘要是另一回事，字一樣不算重複
    static func updated(_ old: MemoryNote, by c: TurnResult.Candidate, among notes: [MemoryNote], now: Date) -> MemoryNote? {
        guard Risk.local(c.content) == 0, !isDuplicate(c.content, in: facts(notes)) else { return nil }
        return MemoryNote(id: old.id, category: c.category, content: c.content, created: now, expires: expiry(c.category, days: c.days, now: now))
    }
    /// 摘要以外的
    static func facts(_ notes: [MemoryNote]) -> [MemoryNote] { notes.filter { $0.category != .recap } }

    /// 主題詞表：字面不一樣也算同一件事，「不想上班」找得到「主管在週會上批評提案」。要加詞直接加
    static let topicWords: [(name: String, words: [String])] = [
        (name: "工作", words: ["工作", "上班", "下班", "加班", "公司", "辦公室", "職場", "主管", "老闆", "同事", "客戶", "提案", "專案", "開會", "會議", "週會", "業績", "出差", "升遷", "離職", "辭職", "轉職", "面試", "履歷", "實習", "打工"]),
        (name: "家人", words: ["家人", "家裡", "爸爸", "媽媽", "我爸", "我媽", "老爸", "老媽", "爸媽", "父母", "姊姊", "姐姐", "我姊", "我姐", "哥哥", "我哥", "弟弟", "我弟", "妹妹", "我妹", "爺爺", "奶奶", "阿公", "阿嬤", "外公", "外婆", "公婆", "婆婆", "兒子", "女兒", "小孩", "孩子", "親戚"]),
        (name: "感情", words: ["感情", "戀愛", "交往", "分手", "復合", "曖昧", "告白", "約會", "吵架", "男友", "女友", "男朋友", "女朋友", "前任", "另一半", "伴侶", "老公", "老婆", "太太", "結婚", "離婚", "婚禮"]),
        (name: "朋友", words: ["朋友", "好友", "閨蜜", "死黨", "麻吉", "室友", "同學", "絕交"]),
        (name: "錢", words: ["錢", "薪水", "加薪", "減薪", "房租", "房貸", "車貸", "學貸", "貸款", "欠債", "負債", "卡費", "帳單", "存款", "投資", "股票"]),
        (name: "學業", words: ["學校", "上課", "下課", "功課", "作業", "報告", "考試", "考上", "期中考", "期末考", "段考", "模擬考", "學測", "重考", "補習", "讀書", "念書", "唸書", "成績", "學分", "老師", "教授", "同學", "論文", "研究所", "畢業", "社團"]),
    ]
    static func topics(in text: String) -> Set<String> {
        let s = Risk.normalize(text)
        return Set(topicWords.filter { t in t.words.contains { s.contains($0) } }.map { $0.name })
    }
    private static func pairs(_ s: String) -> Set<String> {
        let c = Array(Risk.normalize(s))
        guard c.count > 1 else { return [] }
        return Set((0..<(c.count - 1)).map { String(c[$0...($0 + 1)]) })
    }
}

/// 手機端的每日則數。後端才是準的，這裡只是少打一次白工。以台北日期算，跟後端一樣
struct DailyQuota: Equatable {
    static let limit = 50
    var day = "", used = 0
    static func key(_ d: Date) -> String {
        var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Asia/Taipei") ?? .current
        let p = c.dateComponents([.year, .month, .day], from: d)
        return "\(p.year ?? 0)-\(p.month ?? 0)-\(p.day ?? 0)"
    }
    func left(_ now: Date) -> Int { day == Self.key(now) ? max(0, Self.limit - used) : Self.limit }
    mutating func use(_ now: Date) { let k = Self.key(now); if day != k { day = k; used = 0 }; used += 1 }
    mutating func giveBack(_ now: Date) { if day == Self.key(now), used > 0 { used -= 1 } }
    mutating func full(_ now: Date) { day = Self.key(now); used = Self.limit }
}
