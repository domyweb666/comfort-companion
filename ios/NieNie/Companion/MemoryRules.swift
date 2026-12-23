import Foundation

/// 四類記憶（規格「記憶」）。rawValue 是跟後端約好的字
enum MemoryCategory: String, CaseIterable, Codable {
    case preferences, people, ongoing = "ongoing_events", remember = "remember_this"
    var name: String {
        switch self {
        case .preferences: return "稱呼與偏好"
        case .people: return "重要的人"
        case .ongoing: return "正在發生的事"
        case .remember: return "你要我記住的"
        }
    }
}

struct MemoryNote: Equatable {
    var id: UUID
    var category: MemoryCategory
    var content: String
    var created: Date
    var expires: Date?
}

/// 過期、去重複、每輪挑哪 20 筆、對話留幾天。只算不存
enum MemoryRules {
    static let maxLength = 100, perTurn = 20, ongoingDays = 14
    static let keepChoices = [7, 14, 30], keepDefault = 30
    private static let day: TimeInterval = 86_400

    static func expiry(_ c: MemoryCategory, days: Int?, now: Date) -> Date? {
        c == .ongoing ? now.addingTimeInterval(Double(days ?? ongoingDays) * day) : nil
    }
    static func isExpired(_ n: MemoryNote, now: Date) -> Bool { n.expires.map { $0 <= now } ?? false }
    /// 早於這個時間的對話要刪
    static func chatCutoff(now: Date, days: Int) -> Date { now.addingTimeInterval(-Double(days) * day) }
    static func isDuplicate(_ text: String, in notes: [MemoryNote]) -> Bool {
        let k = Risk.normalize(text)
        return k.isEmpty || notes.contains { Risk.normalize($0.content) == k }
    }
    /// 每輪帶給 AI 的：沒過期的，先看跟這句話像不像（共用幾個兩字詞），再看新舊。稱呼與偏好一定先帶
    static func pick(_ notes: [MemoryNote], for text: String, now: Date) -> [MemoryNote] {
        let q = pairs(text)
        let live = notes.filter { !isExpired($0, now: now) }
        let scored = live.map { n -> (MemoryNote, Double) in
            let hit = Double(pairs(n.content).intersection(q).count)
            let age = max(0, now.timeIntervalSince(n.created)) / day
            return (n, (n.category == .preferences ? 100 : 0) + min(hit, 5) * 2 + 1 / (1 + age / 7))
        }
        return scored.sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0.created > $1.0.created }.prefix(perTurn).map { $0.0 }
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
