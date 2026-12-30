import Foundation

/// 每一輪 AI 回傳的結構（docs/API.md 的 TurnResult）。只准用 Foundation，CI 會單獨編來測
struct TurnResult: Equatable {
    enum Emotion: String, CaseIterable { case happy, excited, calm, sad, anxious, tired, angry, frustrated, neutral, uncertain }
    enum Offer: String { case breathe, askMode = "ask_mode" }
    /// updates：要取代這一輪送出的第幾筆記憶，從 1 數；nil 是新的事。對回哪一筆用 MemoryRules.replaced
    struct Candidate: Equatable { var category: MemoryCategory; var content: String; var days: Int?; var updates: Int? = nil }

    var reply = ""
    var primary: Emotion = .uncertain
    var confidence = 0.0
    var stance: Stance = .listen
    var offer: Offer?
    var candidates: [Candidate] = []
    /// 這段對話到現在的一句摘要（talk_recap）。沒有、太長、有危險字眼都是 nil
    var recap: String?
    /// 每週、每月回顧的一項（recap_items）：entry 是送出去的第幾則，從 1 數。只有 recap 模式會有，其他模式是空的
    struct RecapItem: Equatable { var entry: Int; var title: String; var body: String }
    var recapItems: [RecapItem] = []
    var risk = 0
    /// 格式完整。false：只拿得到 reply（或什麼都沒有），牠維持聆聽
    var wellFormed = false

    /// confidence 不到 0.5 一律當判斷不出來
    var emotion: Emotion { confidence < 0.5 ? .uncertain : primary }
    var act: Stance { Self.act(stance, emotion: primary, confidence: confidence) }
    var tint: CompanionMind.Tint? { Self.tint(emotion) }

    static func act(_ s: Stance, emotion: Emotion, confidence: Double) -> Stance { confidence < 0.5 || emotion == .uncertain ? .listen : s }
    /// 這一輪講的是難受的事（難過、焦慮、累、生氣、挫折）：牠聽的時候不掛著笑。判斷不出來時不算
    static func heavy(_ e: Emotion, confidence: Double) -> Bool {
        guard confidence >= 0.5 else { return false }
        switch e {
        case .sad, .anxious, .tired, .angry, .frustrated: return true
        case .happy, .excited, .calm, .neutral, .uncertain: return false
        }
    }
    /// 規格的情緒表：心情色
    static func tint(_ e: Emotion) -> CompanionMind.Tint? {
        switch e {
        case .happy, .excited: return .yellow
        case .sad: return .blue
        case .anxious, .frustrated: return .lavender
        case .calm, .tired, .angry, .neutral, .uncertain: return nil
        }
    }

    /// 整份 JSON。少欄位、型別不對、亂寫的值都不會丟例外：能用的留下，缺了必要欄位就 wellFormed = false。
    /// 整份讀不出來時，想辦法把 reply 撈出來
    static func parse(_ text: String) -> TurnResult {
        var out = TurnResult()
        let body = stripFence(text)
        guard let d = body.data(using: .utf8), let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else {
            out.reply = salvageReply(text) ?? ""
            // 等級寧可多抓：壞掉的 JSON 裡看得到 risk_level 就照用
            out.risk = salvageRisk(text)
            return out
        }
        out.reply = (o["reply"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        out.risk = clampRisk(o["risk_level"])
        var ok = !out.reply.isEmpty && number(o["risk_level"]) != nil
        if let e = o["user_emotion"] as? [String: Any] {
            if let p = (e["primary"] as? String).flatMap(Emotion.init) { out.primary = p } else { ok = false }
            out.confidence = max(0, min(1, number(e["confidence"]) ?? 0))
        } else { ok = false }
        if let s = (o["stance"] as? String).flatMap(Stance.init) { out.stance = s } else { ok = false }
        out.wellFormed = ok
        guard ok else {   // 格式壞掉：只留 reply 和等級
            var p = TurnResult(); p.reply = out.reply; p.risk = out.risk
            return p
        }
        out.offer = (o["offer"] as? String).flatMap(Offer.init)
        if out.risk < 2, let list = o["memory_candidates"] as? [[String: Any]] {
            out.candidates = list.prefix(3).compactMap { m in
                guard let c = (m["category"] as? String).flatMap(MemoryCategory.init), c != .recap, let t = m["content"] as? String else { return nil }
                let s = t.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !s.isEmpty else { return nil }
                return Candidate(category: c, content: String(s.prefix(MemoryRules.maxLength)), days: number(m["expires_in_days"]).map { max(1, min(90, Int($0))) }, updates: updates(m["updates"]))
            }
        }
        if out.risk < 2 { out.recap = recapLine(o["talk_recap"]) }
        if out.risk < 2 { out.recapItems = recapList(o["recap_items"]) }
        return out
    }

    private struct EntryNumber: Decodable { let entry: Int }
    /// 最多看前 12 項。entry 要是 1 以上的整數；title、body 去頭尾空白後不能是空的，title 超過 24 字、body 超過 80 字、
    /// 有危險字眼的那一項丟掉（只丟那一項）。沒有這個欄位、是 null、不是陣列都是空的
    private static func recapList(_ v: Any?) -> [RecapItem] {
        guard let list = v as? [Any] else { return [] }
        var out: [RecapItem] = []
        for raw in list.prefix(12) {
            guard let m = raw as? [String: Any], let e = m["entry"], !(e is NSNull),
                  let d = try? JSONSerialization.data(withJSONObject: ["entry": e]),
                  let n = (try? JSONDecoder().decode(EntryNumber.self, from: d))?.entry, n >= 1,
                  let t = m["title"] as? String, let b = m["body"] as? String else { continue }
            let title: String = t.trimmingCharacters(in: .whitespacesAndNewlines)
            let body: String = b.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty, !body.isEmpty, title.count <= 24, body.count <= 80, Risk.local(title + " " + body) == 0 else { continue }
            out.append(RecapItem(entry: n, title: title, body: body))
        }
        return out
    }

    /// 太長的整句不要，不切：切一半的摘要讀不通，後端也是這樣收
    private static func recapLine(_ v: Any?) -> String? {
        guard let t = v as? String else { return nil }
        let s = t.trimmingCharacters(in: .whitespacesAndNewlines)
        return !s.isEmpty && s.count <= MemoryRules.maxLength && Risk.local(s) == 0 ? s : nil
    }
    private struct Updates: Decodable { let updates: Int }
    /// true 轉成 NSNumber 也是 1，分不出來，所以用 JSONDecoder 認型別：只收整數，1.5、"1"、true 都當沒有
    private static func updates(_ v: Any?) -> Int? {
        guard let v, !(v is NSNull), let d = try? JSONSerialization.data(withJSONObject: ["updates": v]),
              let n = (try? JSONDecoder().decode(Updates.self, from: d))?.updates, (1...MemoryRules.perTurn).contains(n) else { return nil }
        return n
    }

    static func clampRisk(_ v: Any?) -> Int { max(0, min(3, Int((number(v) ?? 0).rounded(.up)))) }
    static func number(_ v: Any?) -> Double? {
        guard let n = v as? NSNumber else { return nil }
        let d = n.doubleValue
        return d.isFinite ? d : nil
    }
    private static func stripFence(_ s: String) -> String {
        guard let a = s.firstIndex(of: "{"), let b = s.lastIndex(of: "}"), a < b else { return s }
        return String(s[a...b])
    }
    /// 從斷掉的 JSON 裡撈 reply 的字
    static func salvageReply(_ s: String) -> String? {
        guard let k = s.range(of: "\"reply\"") else {
            let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
            return t.isEmpty || t.hasPrefix("{") || t.hasPrefix("<") ? nil : t   // 整段就是一句話
        }
        let rest = s[k.upperBound...].drop { $0 == " " || $0 == ":" || $0 == "\n" }
        guard rest.first == "\"" else { return nil }
        var out = "", esc = false, hex: String?
        for c in rest.dropFirst() {
            if var h = hex {
                h.append(c)
                if h.count == 4 { if let v = UInt32(h, radix: 16), let u = Unicode.Scalar(v) { out.unicodeScalars.append(u) }; hex = nil } else { hex = h }
                continue
            }
            if esc {
                esc = false
                switch c { case "n": out.append("\n"); case "t": out.append(" "); case "u": hex = ""; default: out.append(c) }
                continue
            }
            if c == "\\" { esc = true; continue }
            if c == "\"" { break }
            out.append(c)
        }
        let t = out.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }
    private static func salvageRisk(_ s: String) -> Int {
        guard let k = s.range(of: "\"risk_level\"") else { return 0 }
        let d = s[k.upperBound...].prefix(6).first { $0.isASCII && $0.isNumber }
        return d.flatMap { Int(String($0)) }.map { min(3, $0) } ?? 0
    }
}
