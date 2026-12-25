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

    init(id: UUID, text: String, at: Date, reply: String? = nil, level: Int = 0, after: Int? = nil, good: Bool = false) {
        self.id = id; self.text = text; self.at = at; self.reply = reply; self.level = level; self.after = after; self.good = good
    }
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
    static func line(_ n: DiaryNote) -> String { "我翻到 \(DiaryRules.dayText(n.at))那篇：「\(DiaryRules.preview(n.text))」" }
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

    // MARK: 刪一篇

    /// 刪一篇日記時，對話裡要一起拿掉哪幾則：那篇自己的那一則（id 跟日記一樣），和記著那篇 id 的（牠回那一篇的話）。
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
    /// 「21:05」
    static func timeText(_ d: Date) -> String {
        let p = taipei().dateComponents([.hour, .minute], from: d)
        let m = p.minute ?? 0
        return "\(p.hour ?? 0):" + (m < 10 ? "0\(m)" : "\(m)")
    }
}

/// 每天提醒寫日記的時間。存成「一天的第幾分鐘」（21:00 是 1260）。只算不存，通知本身在 Reminder.swift
enum ReminderRules {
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
