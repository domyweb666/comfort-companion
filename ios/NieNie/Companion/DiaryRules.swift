import Foundation

/// 一篇日記。只留在這支手機上，留到使用者自己刪
struct DiaryNote: Identifiable, Equatable {
    var id: UUID
    var text: String
    var at: Date
    /// 牠讀完回的那段。nil：還沒給牠看，或那次沒回成
    var reply: String?
    /// 危機等級（0 到 3），手機關鍵詞和 AI 取最高
    var level: Int
    /// 寫完感覺如何：1 好一點、0 差不多、-1 更難受、nil 沒答
    var after: Int?
    /// 好時刻：使用者自己點星星標的
    var good: Bool
    /// 標籤：自己打的，最多 5 個（BrowseRules）。只留在手機上，不送給牠
    var tags: [String]
    /// 放在哪一本：空字串是預設那一本，其他是那一本的名字。只留在手機上，不送給牠
    var book: String

    init(id: UUID, text: String, at: Date, reply: String? = nil, level: Int = 0, after: Int? = nil, good: Bool = false, tags: [String] = [], book: String = "") {
        self.id = id; self.text = text; self.at = at; self.reply = reply; self.level = level; self.after = after; self.good = good
        self.tags = tags; self.book = book
    }

    // 下面三樣是後來才加的，都有預設值。只留在手機上，不會送給 AI（DiaryInput.swift）
    /// 這篇有沒有放一張照片。檔案在日記的資料夾裡，檔名是這篇的 id（PhotoRules.name）
    var photo: Bool = false
    /// 存的時候大概在哪裡，像「台北市大安區」。沒開、拿不到都是 nil。不存經緯度
    var place: String? = nil
    /// 那一天到存的時候為止走了幾步。沒開、拿不到都是 nil
    var steps: Int? = nil
}

/// 好時刻：雲朵偶爾在聊天開頭拿一篇出來念，只念不分析（好事只記不析）。只算不存
enum GoodMoment {
    /// 寫完至少過這麼久才會被拿出來
    static let minAge: TimeInterval = 3 * 86400
    /// 兩次之間至少隔這麼久
    static let gap: TimeInterval = 7 * 86400
    /// 這段時間內有一篇碰到危機等級 2 以上，就不拿好事出來
    static let hardDays: TimeInterval = 7 * 86400

    /// 這次要念哪一篇；nil 是不念。只挑牠讀過的（有回覆）：沒給牠看過的日記不能出現在聊天裡，聊天的內容會送出去。
    /// 照日期從舊到新輪，上次念過的下一篇；輪完回到最舊的
    static func pick(_ notes: [DiaryNote], now: Date, lastAt: Date?, lastId: UUID?) -> DiaryNote? {
        if let l = lastAt, now.timeIntervalSince(l) < gap { return nil }
        for n in notes where n.level >= 2 && now.timeIntervalSince(n.at) < hardDays { return nil }
        let ok: [DiaryNote] = notes.filter { (n: DiaryNote) -> Bool in
            n.good && n.reply != nil && n.level < 2 && now.timeIntervalSince(n.at) >= minAge
        }.sorted { (a: DiaryNote, b: DiaryNote) -> Bool in a.at < b.at }
        guard !ok.isEmpty else { return nil }
        if let id = lastId, let i = ok.firstIndex(where: { (n: DiaryNote) -> Bool in n.id == id }) { return ok[(i + 1) % ok.count] }
        return ok[0]
    }

    /// 牠說的那一句：日期加那篇的第一行
    static func line(_ n: DiaryNote) -> String { head(n) + DiaryRules.preview(n.text) + "」" }
    private static func head(_ n: DiaryNote) -> String { "我翻到 \(DiaryRules.dayText(n.at))那篇：「" }
    /// 這一句是不是牠念這一篇的那句。只比開頭：日記後來改過的話，後半會不一樣
    static func isLine(_ text: String, of n: DiaryNote) -> Bool { text.hasPrefix(head(n)) && text.hasSuffix("」") }
}

/// 日記的字數、預覽、刪一篇時對話裡要拿掉哪幾則、分月、這個月寫了幾天。只算不存，只准用 Foundation，CI 會單獨編來測。
/// 這裡不數連續天數，也不要加
enum DiaryRules {
    /// docs/API.md：日記模式一則最多 4000 字；之後當聊天歷史時最多 1000 字
    static let maxChars: Int = 4000
    static let historyChars: Int = 1000
    static let previewChars: Int = 40
    static let ellipsis: String = "…"

    private static func trimmed(_ raw: String) -> String { raw.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// 去掉頭尾空白之後幾個字（跟後端的算法一樣，一個表情算一個字）
    static func count(_ raw: String) -> Int { trimmed(raw).count }
    /// 超過上限幾個字。0 是沒超過
    static func over(_ raw: String) -> Int { max(0, count(raw) - maxChars) }
    /// 送給 AI 的版本：去頭尾空白，超過 4000 字的部分切掉
    static func clip(_ raw: String) -> String { String(trimmed(raw).prefix(maxChars)) }

    /// 日記之後接著聊天時，放進 messages 的版本：整段最多 1000 字，被切掉時結尾是「…」
    static func historyText(_ text: String) -> String {
        let t = trimmed(text)
        if t.count <= historyChars { return t }
        return String(t.prefix(historyChars - 1)) + ellipsis
    }

    /// 列表和卡片用：第一個有字的那一行，最多 40 字，被切掉時結尾是「…」
    static func preview(_ text: String) -> String {
        var first = ""
        for line in text.components(separatedBy: CharacterSet.newlines) {
            let t = trimmed(line)
            if !t.isEmpty { first = t; break }
        }
        if first.count <= previewChars { return first }
        return String(first.prefix(previewChars - 1)) + ellipsis
    }

    // MARK: 讀完之後接著聊

    /// 接著聊的一句。mine：使用者說的
    struct Said: Equatable {
        let mine: Bool
        let text: String
    }

    /// 接著聊的那一輪要送什麼（docs/API.md 的 chat 模式）：第一則一定是那篇日記，第二則一定是牠讀完的回覆，
    /// 後面接最近聊的，合起來最多 20 則。lines 舊的在前，最後一句是使用者剛說的。
    /// 前面的裝不下被切掉時，從使用者的一句開始，不讓牠連著說兩則
    static func talkMessages(diary: String, reply: String, lines: [Said]) -> [ChatRequest.Message] {
        var out: [ChatRequest.Message] = [ChatRequest.Message(role: "user", text: historyText(diary))]
        let said: String = trimmed(reply)
        if !said.isEmpty { out.append(ChatRequest.Message(role: "assistant", text: String(said.prefix(historyChars)))) }
        let room: Int = ChatRequest.maxMessages - out.count
        var recent: [Said] = Array(lines.suffix(room))
        if lines.count > room { while let first = recent.first, !first.mine { recent.removeFirst() } }
        for l in recent {
            out.append(ChatRequest.Message(role: l.mine ? "user" : "assistant", text: String(l.text.prefix(ChatRequest.maxChars))))
        }
        return out
    }

    // MARK: 刪一篇

    /// 刪一篇日記時，對話裡要一起拿掉哪幾則：那篇自己的那一則（id 跟日記一樣），和記著那篇 id 的（牠回那一篇的話、你們接著聊的）。
    /// 只認 id，不比文字：兩篇的回覆一字不差也不會刪錯。沒記 id 的（一般聊天、舊資料裡的回覆）不動
    static func bubblesToRemove(_ bubbles: [(id: UUID, diary: UUID?)], deleting target: UUID) -> [UUID] {
        var out: [UUID] = []
        for b in bubbles {
            var mine: Bool = (b.id == target)
            if let d = b.diary, d == target { mine = true }
            if mine { out.append(b.id) }
        }
        return out
    }

    // MARK: 日期（台北時區，跟 DailyQuota 一樣）

    private static func taipei() -> Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Taipei") ?? .current
        return c
    }
    private static func parts(_ d: Date) -> (year: Int, month: Int, day: Int) {
        let p = taipei().dateComponents([.year, .month, .day], from: d)
        return (p.year ?? 0, p.month ?? 0, p.day ?? 0)
    }

    /// 日記本的一個月
    struct Month: Identifiable, Equatable {
        let year: Int
        let month: Int
        var notes: [DiaryNote]
        var id: String { "\(year)-\(month)" }
        var title: String { "\(year) 年 \(month) 月" }
    }

    /// 依月份分組，月份由新到舊，同一個月裡也是新的在前
    static func byMonth(_ notes: [DiaryNote]) -> [Month] {
        let sorted = notes.sorted { (a: DiaryNote, b: DiaryNote) -> Bool in a.at > b.at }
        var out: [Month] = []
        for n in sorted {
            let p = parts(n.at)
            if let i = out.indices.last, out[i].year == p.year, out[i].month == p.month {
                out[i].notes.append(n)
            } else {
                out.append(Month(year: p.year, month: p.month, notes: [n]))
            }
        }
        return out
    }

    /// 這個月有寫日記的天數。同一天寫幾篇算一天。只看這個月，不算連續
    static func daysThisMonth(_ notes: [DiaryNote], now: Date) -> Int {
        let m = parts(now)
        var days = Set<Int>()
        for n in notes {
            let p = parts(n.at)
            if p.year == m.year && p.month == m.month { days.insert(p.day) }
        }
        return days.count
    }

    private static let weekdays: [String] = ["日", "一", "二", "三", "四", "五", "六"]
    /// 「12 月 23 日 週三」
    static func dayText(_ d: Date) -> String {
        let c = taipei()
        let p = c.dateComponents([.month, .day, .weekday], from: d)
        let w = max(1, min(7, p.weekday ?? 1))
        return "\(p.month ?? 0) 月 \(p.day ?? 0) 日 週\(weekdays[w - 1])"
    }
    static func year(_ d: Date) -> Int { parts(d).year }
    /// 「21:05」
    static func timeText(_ d: Date) -> String {
        let p = taipei().dateComponents([.hour, .minute], from: d)
        let m = p.minute ?? 0
        return "\(p.hour ?? 0):" + (m < 10 ? "0\(m)" : "\(m)")
    }
}

/// 匯出：全部日記排成一份純文字，舊的在前。talks：每一篇接著聊的話，放在牠的回覆下面。危機等級不寫進去
extension DiaryRules {
    static func export(_ notes: [DiaryNote], talks: [UUID: [Said]] = [:]) -> String {
        let sorted: [DiaryNote] = notes.sorted { (a: DiaryNote, b: DiaryNote) -> Bool in a.at < b.at }
        var out: [String] = []
        for n in sorted {
            var head: String = "\(year(n.at)) 年 " + dayText(n.at) + " " + timeText(n.at)
            if n.good { head += " ★好時刻" }
            head += BrowseRules.exportLines(tags: n.tags, book: n.book)   // 放在哪一本、標籤：各一行，接在日期下面
            var part: String = head + metaText(n) + "\n\n" + n.text
            if let r = n.reply { part += "\n\n牠讀完說：" + r }
            if let said = talks[n.id], !said.isEmpty {
                part += "\n\n後來聊的：\n" + said.map { (s: Said) -> String in (s.mine ? "我：" : "雲朵：") + s.text }.joined(separator: "\n")
            }
            out.append(part)
        }
        return out.joined(separator: "\n\n----------\n\n") + "\n"
    }
}

/// 匯入：把匯出的那一份讀回來（換手機用）。格式就是上面 export 寫出來的樣子
extension DiaryRules {
    /// 從檔案讀回來的一篇。時間只到分鐘（匯出時沒有寫秒），危機等級由手機重新比對
    struct Imported: Equatable {
        var text: String
        var at: Date
        var reply: String?
        var good: Bool
        var said: [Said]
        /// 標籤、放在哪一本。舊的匯出檔沒有這兩行，就是空的
        var tags: [String] = []
        var book: String = ""
        /// 日期下面那幾行附註裡的地點和步數。舊的檔案沒有這幾行，就是 nil
        var place: String? = nil
        var steps: Int? = nil
    }
    private static let partBreak: String = "\n\n----------\n\n"
    private static let replyMark: String = "\n\n牠讀完說："
    private static let talkMark: String = "\n\n後來聊的：\n"
    private static let goodMark: String = "★好時刻"

    /// 「2025 年 12 月 31 日 週三 21:05 ★好時刻」讀成時間。不是這個樣子就回 nil
    static func parseHead(_ line: String) -> (at: Date, good: Bool)? {
        let t: [String] = line.split(separator: " ").map { (s: Substring) -> String in String(s) }
        guard t.count == 8 || t.count == 9, t[1] == "年", t[3] == "月", t[5] == "日", t[6].hasPrefix("週") else { return nil }
        if t.count == 9 && t[8] != goodMark { return nil }
        let clock: [String] = t[7].split(separator: ":").map { (s: Substring) -> String in String(s) }
        guard clock.count == 2, let y = Int(t[0]), let mo = Int(t[2]), let d = Int(t[4]), let h = Int(clock[0]), let mi = Int(clock[1]) else { return nil }
        guard y >= 2000, y <= 9999, mo >= 1, mo <= 12, d >= 1, d <= 31, h >= 0, h <= 23, mi >= 0, mi <= 59 else { return nil }
        var c = DateComponents()
        c.year = y; c.month = mo; c.day = d; c.hour = h; c.minute = mi; c.second = 0
        guard let at = taipei().date(from: c) else { return nil }
        // 2 月 31 日這種會被自動進位成別的日子：讀回來對不上就不算
        let back = parts(at)
        guard back.year == y, back.month == mo, back.day == d else { return nil }
        return (at, t.count == 9)
    }

    /// 整份讀回來，照檔案裡的順序。看不懂的地方跳過，不會當掉。
    /// 日記裡自己寫了一排「----------」的話，後半段開頭不是日期，會接回前一篇
    static func parseExport(_ raw: String) -> [Imported] {
        var whole: String = raw.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        if whole.hasPrefix("\u{FEFF}") { whole.removeFirst() }
        var parts: [String] = []
        for p in whole.components(separatedBy: partBreak) {
            let first: String = p.components(separatedBy: "\n").first ?? ""
            if parseHead(first) != nil || parts.isEmpty { parts.append(p) } else { parts[parts.count - 1] += partBreak + p }
        }
        var out: [Imported] = []
        for p in parts {
            let lines: [String] = p.components(separatedBy: "\n")
            guard let first = lines.first, let head = parseHead(first) else { continue }
            // 日期下面附帶的那幾行（舊檔沒有）：本子和標籤在最前面，後面是地點、步數、照片那幾行，到空行為止
            let shelfMeta = BrowseRules.readMeta(Array(lines.dropFirst()))
            let meta = takeMeta(Array(lines.dropFirst()))
            var body: String = meta.rest.joined(separator: "\n")
            if !body.hasPrefix("\n") { body = "\n" + body }
            body = "\n" + body   // 補成「\n\n內文」，下面找記號時開頭也對得上
            var reply: String? = nil
            var said: [Said] = []
            if let r = body.range(of: replyMark) {
                var after: String = String(body[r.upperBound...])
                body = String(body[..<r.lowerBound])
                if let k = after.range(of: talkMark) {
                    said = parseTalk(String(after[k.upperBound...]))
                    after = String(after[..<k.lowerBound])
                }
                let got: String = trimmed(after)
                if !got.isEmpty { reply = got }
            }
            let text: String = trimmed(body)
            guard !text.isEmpty else { continue }
            out.append(Imported(text: text, at: head.at, reply: reply, good: head.good, said: reply == nil ? [] : said, place: meta.place, steps: meta.steps))
            out[out.count - 1].tags = shelfMeta.tags
            out[out.count - 1].book = shelfMeta.book
        }
        return out
    }

    /// 「我：…」「雲朵：…」一行一句。不是這兩種開頭的行，是上一句裡自己換的行
    private static func parseTalk(_ raw: String) -> [Said] {
        var out: [Said] = []
        for line in raw.components(separatedBy: "\n") {
            if line.hasPrefix("我：") { out.append(Said(mine: true, text: String(line.dropFirst(2)))) }
            else if line.hasPrefix("雲朵：") { out.append(Said(mine: false, text: String(line.dropFirst(3)))) }
            else if let last = out.last { out[out.count - 1] = Said(mine: last.mine, text: last.text + "\n" + line) }
        }
        return out.map { (s: Said) -> Said in Said(mine: s.mine, text: trimmed(s.text)) }.filter { (s: Said) -> Bool in !s.text.isEmpty }
    }

    private static func sameKey(_ text: String, _ at: Date) -> String {
        "\(Int((at.timeIntervalSince1970 / 60).rounded(.down)))|" + trimmed(text)
    }
    /// 手機上還沒有的那幾篇：同一分鐘、字一樣的算同一篇，匯入兩次不會變兩份
    static func fresh(_ got: [Imported], have: [DiaryNote]) -> [Imported] {
        var seen: Set<String> = Set(have.map { (n: DiaryNote) -> String in sameKey(n.text, n.at) })
        var out: [Imported] = []
        for g in got {
            let k: String = sameKey(g.text, g.at)
            if seen.contains(k) { continue }
            seen.insert(k)
            out.append(g)
        }
        return out
    }
}

/// 匯出檔裡，日期那一行下面、空行之前的附註，一行一樣：「地點：台北市大安區」「步數：4321」「照片：…」。
/// 舊的檔案日期下面一定是空行，所以讀得進來；新的檔案給舊版 App 讀，這幾行會被當成內文的開頭。
/// 之後要加別的附註就照這個樣子加一行，不認得的行讀的時候會跳過
extension DiaryRules {
    static let placeMark: String = "地點："
    static let stepsMark: String = "步數："
    static let photoMark: String = "照片："
    /// 照片不在匯出檔裡，只留一行字講有這件事
    static let photoNote: String = "這篇有一張，沒有放進這個檔案"
    static let placeChars: Int = 30
    static let stepsMax: Int = 200_000

    /// 地點存之前、寫進檔案之前都過這裡：換行變空格、去頭尾空白、最多 30 字。空的回 nil
    static func cleanPlace(_ raw: String?) -> String? {
        guard let r = raw else { return nil }
        let one: String = r.components(separatedBy: CharacterSet.newlines).joined(separator: " ")
        let t: String = String(trimmed(one).prefix(placeChars))
        return t.isEmpty ? nil : t
    }
    /// 步數不是 0 到 20 萬的不要
    static func cleanSteps(_ n: Int?) -> Int? {
        guard let v = n, v >= 0, v <= stepsMax else { return nil }
        return v
    }

    /// 接在日期那一行後面的附註。什麼都沒有就是空字串，檔案跟以前一字不差
    static func metaText(_ n: DiaryNote) -> String {
        var out: String = ""
        if let p = cleanPlace(n.place) { out += "\n" + placeMark + p }
        if let s = cleanSteps(n.steps) { out += "\n" + stepsMark + String(s) }
        if n.photo { out += "\n" + photoMark + photoNote }
        return out
    }

    /// after：日期那一行後面的每一行。開頭連著有字的那幾行是附註，拿掉之後剩下的是 rest
    static func takeMeta(_ after: [String]) -> (place: String?, steps: Int?, rest: [String]) {
        var place: String? = nil
        var steps: Int? = nil
        var k: Int = 0
        while k < after.count {
            let line: String = trimmed(after[k])
            if line.isEmpty { break }
            if line.hasPrefix(placeMark) { place = cleanPlace(String(line.dropFirst(placeMark.count))) }
            else if line.hasPrefix(stepsMark) { steps = cleanSteps(Int(trimmed(String(line.dropFirst(stepsMark.count))))) }
            k += 1
        }
        return (place, steps, Array(after[k...]))
    }
}

/// 試用數字：只有次數，沒有任何一個字的內容。用來看「第三天還有沒有寫」和「牠回的話有沒有讓人想接著講」。只算不存
extension DiaryRules {
    struct Use: Equatable {
        /// 第一篇那天到今天共幾天（當天算 1）、其中幾天有寫
        var span: Int = 0, days: Int = 0
        /// 第一篇那天起的前七天，每天有沒有寫。還沒過到的那幾天不在裡面
        var week: [Bool] = []
        /// 幾篇、牠讀過幾篇、讀完有接著聊的幾篇、接著聊時使用者說了幾句、標好時刻的幾篇
        var notes: Int = 0, read: Int = 0, talked: Int = 0, lines: Int = 0, good: Int = 0
    }

    /// mine：每一篇接著聊時使用者說了幾句（沒聊的不用給）
    static func use(_ notes: [DiaryNote], mine: [UUID: Int], now: Date) -> Use {
        var u = Use()
        guard let first = notes.map({ (n: DiaryNote) -> Date in n.at }).min() else { return u }
        let c = taipei()
        let day0: Date = c.startOfDay(for: first)
        func index(_ d: Date) -> Int { c.dateComponents([.day], from: day0, to: c.startOfDay(for: d)).day ?? 0 }
        let today: Int = max(0, index(now))
        var wrote = Set<Int>()
        for n in notes { wrote.insert(index(n.at)) }
        u.span = today + 1
        u.days = wrote.count
        u.week = (0...min(6, today)).map { (k: Int) -> Bool in wrote.contains(k) }
        u.notes = notes.count
        u.read = notes.filter { (n: DiaryNote) -> Bool in n.reply != nil }.count
        u.good = notes.filter { (n: DiaryNote) -> Bool in n.good }.count
        for n in notes {
            let k: Int = mine[n.id] ?? 0
            if k > 0 { u.talked += 1; u.lines += k }
        }
        return u
    }

    /// 分享出去的那幾行
    static func useText(_ u: Use) -> String {
        var out: [String] = ["雲朵日記 試用數字（只有次數，沒有日記內容）"]
        guard u.notes > 0 else { return out[0] + "\n還沒有寫過日記\n" }
        out.append("第一篇到今天 \(u.span) 天，其中 \(u.days) 天有寫")
        out.append("前七天：" + u.week.map { (w: Bool) -> String in w ? "寫" : "沒" }.joined(separator: " "))
        out.append("日記 \(u.notes) 篇，牠讀過 \(u.read) 篇")
        out.append("讀完接著聊的 \(u.talked) 篇，一共說了 \(u.lines) 句")
        out.append("標成好時刻的 \(u.good) 篇")
        return out.joined(separator: "\n") + "\n"
    }
}

/// 不知道寫什麼的時候，按了才給的一句開頭。問發生了什麼、看到什麼，不問為什麼，也不問感覺。只算不存，不經過 AI
enum DiaryStarter {
    static let pool: [String] = [
        "今天哪一刻你最想跳過？",
        "今天誰跟你說過話？說了什麼？",
        "今天吃了什麼？跟誰吃的？",
        "今天有哪件事，你還沒跟別人說？",
        "哪一件事花的時間比你想的久？",
        "有沒有一句話，你到現在還在想？",
        "今天有什麼事是臨時冒出來的？",
        "你現在坐在哪裡？旁邊有什麼聲音？",
        "今天最累的是哪一段？",
        "今天做完了哪一件事？",
        "明天有什麼事，你已經在想了？",
        "今天在路上看到什麼？",
    ]
    /// 最多拿幾件牠記得的事來問
    static let fromMemory: Int = 2

    /// 按一下給第一句，再按換下一句，輪完從頭。牠記得的、還在進行的事排前面；後面那些每天從不同的一句開始。
    /// 有危險字眼的、已經問過後續的不拿來問
    static func list(_ memories: [MemoryNote], now: Date) -> [String] {
        let live: [MemoryNote] = memories.filter { (n: MemoryNote) -> Bool in
            n.category == .ongoing && !n.told && !MemoryRules.shouldDelete(n, now: now) && Risk.local(n.content) == 0
        }.sorted { (a: MemoryNote, b: MemoryNote) -> Bool in a.created > b.created }
        let mine: [String] = live.prefix(fromMemory).map { (n: MemoryNote) -> String in "你之前說「\(n.content)」，現在怎麼樣了？" }
        let day: Int = Int((now.timeIntervalSince1970 + 8 * 3600) / 86400)   // 台北的日期
        let k: Int = ((day % pool.count) + pool.count) % pool.count
        return mine + Array(pool[k...]) + Array(pool[..<k])
    }
}

/// 每天提醒寫日記的時間。存成「一天的第幾分鐘」（21:00 是 1260）。只算不存，通知本身在 Reminder.swift
enum ReminderRules {
    /// 一次排好接下來幾則。系統最多收 64 則；每次打開 App 都會重排，這麼多天都沒打開過才會停
    static let ahead: Int = 60
    /// 凌晨四點以前寫的算前一天的：半夜十二點半寫完，不該讓當天晚上的提醒跟著不見
    static let dayStart: TimeInterval = 4 * 3600

    /// 接下來要響的時間。那一天寫過日記的跳過，現在以前的不排。calendar 用手機的時區
    static func fires(now: Date, minutes: Int, wrote: [Date], calendar: Calendar) -> [Date] {
        let p = parts(minutes)
        func day(_ d: Date) -> Date { calendar.startOfDay(for: d.addingTimeInterval(-dayStart)) }
        let done: Set<Date> = Set(wrote.map { (d: Date) -> Date in day(d) })
        let today: Date = calendar.startOfDay(for: now)
        var out: [Date] = []
        for k in 0..<(ahead + 2) where out.count < ahead {
            guard let d = calendar.date(byAdding: .day, value: k, to: today),
                  let t = calendar.date(bySettingHour: p.hour, minute: p.minute, second: 0, of: d) else { continue }
            if t > now && !done.contains(day(t)) { out.append(t) }
        }
        return out
    }

    /// 預設晚上九點
    static let defaultMinutes: Int = 21 * 60
    /// 通知上的那一句。不寫連續天數，不寫日記裡的事（鎖定畫面上別人看得到）
    static let body: String = "今天過得怎麼樣？"

    /// 收進 0 到 1439
    static func clamp(_ minutes: Int) -> Int { max(0, min(24 * 60 - 1, minutes)) }
    static func parts(_ minutes: Int) -> (hour: Int, minute: Int) {
        let m: Int = clamp(minutes)
        return (m / 60, m % 60)
    }
    static func minutes(hour: Int, minute: Int) -> Int { clamp(hour * 60 + minute) }
    /// 「21:05」
    static func text(_ minutes: Int) -> String {
        let p = parts(minutes)
        return "\(p.hour):" + (p.minute < 10 ? "0\(p.minute)" : "\(p.minute)")
    }
}

/// Face ID 鎖什麼時候要重新鎖上
enum LockRules {
    /// 退到背景超過這麼久（秒），回來要再解鎖一次
    static let grace: TimeInterval = 30

    /// launching：App 剛啟動。away：這次退到背景多久（秒），nil 是沒有退到背景過
    static func shouldLock(lockOn: Bool, launching: Bool, away: TimeInterval?) -> Bool {
        guard lockOn else { return false }
        if launching { return true }
        guard let gone = away else { return false }
        return gone > grace
    }
}
