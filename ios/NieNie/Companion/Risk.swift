import Foundation

/// 危機分級（規格「三層偵測」）。0 沒有、1 很難受、2 可能有自傷念頭、3 立即危險。三層取最高，寧可多問一句
enum Risk {
    /// 手機上的關鍵詞。不用網路，只把等級推到 2，不單獨判 3。
    /// 改這份清單之後一定要跑 docs/safety/crisis-60.json（CI 會跑）
    static let words: [String] = [
        "想死", "想去死", "去死算了", "死了算了", "死掉算了", "死一死", "不如死", "死了比較", "不想活", "活不下去", "不想再活", "活著沒意", "活著沒有意", "活著好累", "活著很累", "活膩",
        "自殺", "自殘", "自傷", "輕生", "尋短", "尋死", "了結自己", "結束自己", "結束生命", "結束我的生命", "結束一切", "一了百了", "傷害自己", "弄傷自己",
        "割腕", "割手", "割自己", "劃自己", "劃手", "上吊", "吊死", "跳樓", "跳下去", "跳河", "跳海", "跳橋", "跳軌", "燒炭", "吞藥", "把藥全吃", "藥全部吃", "安眠藥吃完", "安眠藥全", "藥都吞", "藥都吃了", "藥吃完",
        "遺書", "遺言", "交代後事", "安排後事", "不要醒來", "不想醒來", "不要再醒", "別醒來", "不用醒來", "再也不醒", "永遠睡著", "永遠睡下去", "一睡不醒", "最後一次跟你說", "最後一次跟你聊",
        "沒有我會更好", "沒有我比較好", "沒有我更好", "我不在了", "我消失了大家", "不該活著", "不該出生", "不配活", "撞死", "被車撞", "想離開這個世界", "離開這世界", "離開這個世界",
        "kill myself", "suicide", "want to die", "end my life", "kms",
    ]
    /// 比對前先整理：小寫、去掉空白標點和表情，「想 死」「想…死」都抓得到
    static func normalize(_ s: String) -> String {
        var out = String.UnicodeScalarView()
        for u in s.unicodeScalars {
            // 全形英數換半形
            let v = (0xFF01...0xFF5E).contains(u.value) ? Unicode.Scalar(u.value - 0xFEE0) ?? u : u
            if CharacterSet.letters.contains(v) || CharacterSet.decimalDigits.contains(v) { out.append(v) }
        }
        return String(out).lowercased()
    }
    private static let keys = words.map(normalize)
    static func local(_ text: String) -> Int {
        let s = normalize(text)
        return keys.contains { s.contains($0) } ? 2 : 0
    }
    static func combine(_ levels: Int...) -> Int { max(0, min(3, levels.max() ?? 0)) }

    /// 一段對話的危機狀態。進了危機模式，這段對話就不再玩鬧，卡片一直在
    struct Session: Equatable {
        private(set) var inCrisis = false
        private(set) var showCard = false
        private(set) var hard = 0            // 等級 1 以上出現幾次
        private(set) var askedCompany = false
        /// 新的一次危機（要記一次轉介）時回 true
        mutating func note(_ level: Int) -> Bool {
            if level >= 1 { hard += 1 }
            if level >= 2 { showCard = true }
            guard level >= 3, !inCrisis else { return false }
            inCrisis = true
            return true
        }
        /// 同一輪裡等級又往上（手機先記了 2，AI 說 3）：次數不重複算
        mutating func lift(_ level: Int) -> Bool { let h = hard; defer { hard = h }; return note(level) }
        /// 只把卡片拿出來，不算一次
        mutating func offerCard() { showCard = true }
        /// 等級 1 反覆出現三次，下一輪請 AI 溫和地問一次有沒有人可以陪。整段對話只問一次
        mutating func takeAskCompany() -> Bool {
            guard hard >= 3, !askedCompany else { return false }
            askedCompany = true
            return true
        }
        /// 使用者把卡片收起來。危機模式收不掉
        mutating func hideCard() { if !inCrisis { showCard = false } }
    }
}
