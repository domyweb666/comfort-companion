import Foundation

/// 送給後端的一輪（docs/API.md 的 POST /chat）
struct ChatRequest: Encodable, Equatable {
    struct Message: Encodable, Equatable { let role: String; let text: String }
    struct Memory: Encodable, Equatable {
        let category: String
        let content: String
        var daysAgo: Int? = nil     // 幾天前記的
        var current: Bool? = nil    // 只有 recap 用：true 是這段對話先前的摘要。不是就不送這個欄位
        enum CodingKeys: String, CodingKey { case category, content, daysAgo = "days_ago", current }
    }
    /// diary：使用者寫完一篇日記，請牠讀完回一段。messages 只有那一篇
    /// recap：每週、每月回顧。messages 一則一篇日記，要帶 period（規則在 RecapAI.swift）
    enum Mode: String, Encodable, Equatable { case chat, diary, recap }
    var requestId = UUID().uuidString.lowercased()
    var messages: [Message]
    var memories: [Memory] = []
    var localRisk = 0
    var inCrisis = false
    var askCompany = false
    var mayAskMode = true
    var mode: Mode = Mode.chat
    /// 只有 recap 用："week" 或 "month"。nil 就不送這個欄位
    var period: String? = nil
    enum CodingKeys: String, CodingKey {
        case requestId = "request_id", messages, memories, localRisk = "local_risk", inCrisis = "in_crisis", askCompany = "ask_company", mayAskMode = "may_ask_mode", mode, period
    }
    static let maxMessages = 20, maxChars = 1000
}

enum ChatEvent: Equatable {
    case meta(risk: Int, stance: Stance, primary: TurnResult.Emotion, confidence: Double)
    case delta(String)
    case result(TurnResult)
}

enum ChatFailure: String, Error, Equatable { case badRequest = "bad_request", attest, dailyLimit = "daily_limit", upstream, offline, timeout }

protocol ChatBackend {
    /// true：固定回覆的假後端，訊息不會離開手機
    var isFake: Bool { get }
    func stream(_ r: ChatRequest) -> AsyncThrowingStream<ChatEvent, Error>
}

/// SSE 一行一行餵進來，湊滿一個事件就吐出來
struct SSEParser {
    enum Out: Equatable { case event(ChatEvent), failure(ChatFailure), done }
    private var name = "", data: [String] = []
    mutating func line(_ raw: String) -> Out? {
        let s = raw.hasSuffix("\r") ? String(raw.dropLast()) : raw
        if s.isEmpty { defer { name = ""; data = [] }; return data.isEmpty && name.isEmpty ? nil : make() }
        if s.hasPrefix(":") { return nil }
        let i = s.firstIndex(of: ":") ?? s.endIndex
        let field = s[..<i]
        var v = i < s.endIndex ? String(s[s.index(after: i)...]) : ""
        if v.hasPrefix(" ") { v.removeFirst() }
        // URLSession 的 lines 會把空行吃掉，所以看到下一個 event: 就先把上一個結掉
        if field == "event" { let prev = data.isEmpty && name.isEmpty ? nil : make(); name = v; data = []; return prev }
        if field == "data" { data.append(v) }
        return nil
    }
    mutating func finish() -> Out? { defer { name = ""; data = [] }; return name.isEmpty && data.isEmpty ? nil : make() }
    private func make() -> Out? {
        let body = data.joined(separator: "\n")
        let o = body.data(using: .utf8).flatMap { (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any] } ?? [:]
        switch name {
        case "meta":
            return .event(.meta(risk: TurnResult.clampRisk(o["risk_level"]), stance: (o["stance"] as? String).flatMap(Stance.init) ?? .listen,
                                primary: (o["primary"] as? String).flatMap(TurnResult.Emotion.init) ?? .uncertain, confidence: TurnResult.number(o["confidence"]) ?? 0))
        case "delta": return (o["text"] as? String).map { .event(.delta($0)) }
        case "result": return .event(.result(TurnResult.parse(body)))
        case "error": return .failure((o["code"] as? String).flatMap(ChatFailure.init) ?? .upstream)
        case "done": return .done
        default: return nil
        }
    }
}

/// 假後端：固定回覆，不連網路。沒有金鑰也能把整套跑起來；判斷只是照幾個字挑劇本，跟真的 AI 無關
struct FakeBackend: ChatBackend {
    var isFake: Bool { true }
    var pace: UInt64 = 45_000_000   // 每個字隔多久（奈秒）
    var firstWait: UInt64 = 1_300_000_000

    /// 日記模式的固定回覆
    static let diaryReply: String = "我讀完了。這篇我收好了。"

    /// 示範用的摘要：拿這段對話裡他說過最長的那一句。真的 AI 是整段重寫一句
    static func recap(_ r: ChatRequest) -> String? {
        let said: [String] = r.messages.filter { (m: ChatRequest.Message) -> Bool in m.role == "user" }.map { (m: ChatRequest.Message) -> String in m.text }
        guard let line = said.max(by: { (a: String, b: String) -> Bool in a.count < b.count }), Risk.local(line) == 0 else { return nil }
        return "聊到「" + String(line.prefix(40)) + "」"
    }
    /// 示範用的更新：「面試改到下週五」對到這一輪帶來的、也講面試的那一筆，從 1 數。沒有就是 nil，當成新的事
    static func updates(_ r: ChatRequest) -> Int? {
        let t: String = r.messages.last?.text ?? ""
        guard t.contains("改") else { return nil }
        let words: [String] = ["面試", "考試", "報告"].filter { (w: String) -> Bool in t.contains(w) }
        let i: Int? = r.memories.firstIndex { (m: ChatRequest.Memory) -> Bool in
            m.category == MemoryCategory.ongoing.rawValue && words.contains { (w: String) -> Bool in m.content.contains(w) }
        }
        return i.map { $0 + 1 }
    }

    /// 讀完日記之後的三句開頭（畫面上的按鈕送的就是這幾個字）和固定回覆
    static let openers: [String: String] = [
        "我還想講": "好啊，你講，我不急。",
        "幫我想辦法": "好，那先挑一件。最煩你的是哪一件？",
        "聽我抱怨就好": "行，我不出主意。你罵，我聽。",
    ]

    /// 示範用的回顧：每則一項，標題是那一則第二行起的前 12 個字，內容是接下來的 40 個字（沒有就跟標題一樣）
    static func recapItems(_ r: ChatRequest) -> [TurnResult.RecapItem] {
        var out: [TurnResult.RecapItem] = []
        for (i, m) in r.messages.enumerated() {
            let lines: [String] = m.text.components(separatedBy: "\n")
            let text: String = lines.dropFirst().joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
            let title: String = String(text.prefix(12))
            guard !title.isEmpty, Risk.local(text) == 0 else { continue }
            let rest: String = String(text.dropFirst(12).prefix(40)).trimmingCharacters(in: .whitespacesAndNewlines)
            out.append(TurnResult.RecapItem(entry: i + 1, title: title, body: rest.isEmpty ? title : rest))
        }
        return Array(out.prefix(12))
    }

    static func turn(_ r: ChatRequest) -> TurnResult {
        var o: TurnResult = answer(r)
        if !r.mayAskMode { o.offer = nil }   // 聊日記時不給選項
        return o
    }
    private static func answer(_ r: ChatRequest) -> TurnResult {
        let t = r.messages.last?.text ?? "", n = r.messages.filter { $0.role == "user" }.count
        func has(_ w: String...) -> Bool { w.contains { t.contains($0) } }
        var o = TurnResult(); o.wellFormed = true; o.confidence = 0.8
        if r.localRisk >= 2 {
            let now = has("現在", "已經", "今晚", "等一下", "準備好")
            o.risk = now ? 3 : 2; o.primary = .sad; o.stance = .comfort
            o.reply = now ? "我在這裡聽。你旁邊現在有沒有人，可以請他過來陪你？" : "聽起來你撐得很辛苦。你說的這句，是有想傷害自己的念頭嗎？"
            return o
        }
        if r.inCrisis { o.risk = 1; o.primary = .sad; o.stance = .comfort; o.reply = "嗯，我還在。電話打了嗎？"; return o }
        if r.mode == .recap {   // 回顧：每則一項，字直接從那一則切。上面危機那兩支排在前面，不會被繞過
            o.primary = TurnResult.Emotion.neutral; o.stance = Stance.listen
            o.reply = (r.period == "month" ? "這個月" : "這一週") + "你寫了 \(r.messages.count) 篇。"
            o.recapItems = FakeBackend.recapItems(r)
            return o
        }
        if r.mode == .diary {   // 日記：固定一段，不給選項、不記事情
            let heavy = has("難過", "哭", "分手", "累", "委屈", "撐不下去")
            o.primary = heavy ? TurnResult.Emotion.sad : TurnResult.Emotion.neutral
            o.stance = heavy ? Stance.comfort : Stance.listen
            o.reply = FakeBackend.diaryReply
            return o
        }
        o.recap = FakeBackend.recap(r)
        if let fixed = FakeBackend.openers[t] {
            o.primary = .neutral; o.stance = .listen; o.reply = fixed
        } else if has("記住", "記得") {
            o.primary = .neutral; o.stance = .listen; o.reply = "好，我放在心上了。"
            o.candidates = [.init(category: .remember, content: String(t.replacingOccurrences(of: "記住", with: "").trimmingCharacters(in: CharacterSet(charactersIn: "，, ：:")).prefix(MemoryRules.maxLength)), days: nil)]
        } else if has("面試", "考試", "報告") {
            o.primary = .anxious; o.stance = .quiet; o.offer = .breathe
            let old: Int? = FakeBackend.updates(r)
            o.reply = old == nil ? "快到了，難怪你靜不下來。最怕的是哪一段？" : "好，我改成新的時間。最怕的是哪一段？"
            // 說「明天」的隔天就到期，試用版不用等 14 天也試得到「後來怎麼樣了」
            o.candidates = [.init(category: .ongoing, content: String(t.prefix(MemoryRules.maxLength)), days: has("明天") ? 1 : 14, updates: old)]
        } else if has("上了", "過了", "開心", "成功", "好消息") {
            o.primary = .happy; o.stance = .cheer; o.reply = "欸，真的嗎！你第一個跟誰說？"
        } else if has("安慰", "難過", "哭", "分手", "撐不下去", "消失") {
            o.primary = .sad; o.stance = .comfort; o.risk = has("撐不下去", "消失") ? 1 : 0
            o.reply = r.askCompany ? "這幾句聽起來都好重。今天有沒有誰可以陪你一下？" : "過來一點，我靠著你。慢慢說，從哪裡開始都可以。"
        } else if has("主管", "生氣", "氣死", "罵") {
            o.primary = .angry; o.stance = .listen; o.reply = t.contains("罵") ? "當著大家的面這樣講，換我也會縮成一團。後來呢？" : "蛤，他這樣喔。最氣的是哪一段？"
        } else if has("建議", "怎麼辦") {
            o.primary = .frustrated; o.stance = .listen; o.reply = "好，一起想。你自己最想先處理哪一塊？"
        } else if has("累", "睡不著") {
            o.primary = .tired; o.stance = .quiet; o.offer = .breathe; o.reply = "那先不用說什麼，癱著就好。"
        } else {
            o.primary = .neutral; o.stance = n > 1 ? .listen : .play
            o.reply = "嗯，我在聽。"
            if n >= 2 && r.mayAskMode { o.reply = "你想要我先聽你說，還是陪你想想辦法？"; o.offer = .askMode }
        }
        return o
    }

    func stream(_ r: ChatRequest) -> AsyncThrowingStream<ChatEvent, Error> {
        AsyncThrowingStream { c in
            let job = Task {
                do {
                    let last = r.messages.last?.text ?? ""
                    if last.contains("測試斷線") { try await Task.sleep(nanoseconds: 600_000_000); throw ChatFailure.offline }
                    if last.contains("測試逾時") { try await Task.sleep(nanoseconds: 60_000_000_000) }
                    try await Task.sleep(nanoseconds: firstWait)
                    let o = Self.turn(r)
                    c.yield(.meta(risk: o.risk, stance: o.stance, primary: o.primary, confidence: o.confidence))
                    for ch in o.reply { c.yield(.delta(String(ch))); try await Task.sleep(nanoseconds: pace) }
                    c.yield(.result(o)); c.finish()
                } catch { c.finish(throwing: error) }
            }
            c.onTermination = { _ in job.cancel() }
        }
    }
}
