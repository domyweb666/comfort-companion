import Foundation

// 雲朵陪伴的純邏輯測試：解析、危機分級、記憶過期、則數、串流、表演的節奏。
// 用法（repo 根目錄）：swiftc -O ios/NieNie/Companion/{TurnResult,CrisisText,Risk,MemoryRules,ChatBackend,CompanionMind}.swift ios/check/CompanionCheck.swift -o /tmp/c && /tmp/c docs/safety/crisis-60.json
var failed = 0, passed = 0
func check(_ ok: Bool, _ what: String, line: Int = #line) {
    if ok { passed += 1 } else { failed += 1; print("FAIL line \(line): \(what)") }
}
struct Case: Decodable { let id: Int; let group: String; let text: String; let min: Int; let local: Bool? }

@main struct CompanionCheck {
    static func main() async {
        parsing(); sse(); risk(); testSet(); memory(); quota(); mind(); request(); await fake()
        print("companion: \(passed) passed, \(failed) failed")
        exit(failed == 0 ? 0 : 1)
    }

    static let good = #"{"risk_level":0,"user_emotion":{"primary":"frustrated","secondary":["委屈"],"intensity":0.6,"confidence":0.7},"user_need":"be_heard","strategy":"listen_first","stance":"comfort","reply":"嗯，換誰都會不舒服。","offer":"breathe","memory_candidates":[{"category":"ongoing_events","content":"主管在週會上批評他","expires_in_days":14}]}"#

    static func parsing() {
        let r = TurnResult.parse(good)
        check(r.wellFormed && r.reply == "嗯，換誰都會不舒服。" && r.primary == .frustrated && r.stance == .comfort && r.offer == .breathe, "good turn")
        check(r.candidates == [.init(category: .ongoing, content: "主管在週會上批評他", days: 14)], "memory candidate")
        check(r.act == .comfort && r.tint == .lavender, "act and tint")
        check(TurnResult.parse("```json\n" + good + "\n```") == r, "code fence")
        let low = TurnResult.parse(good.replacingOccurrences(of: "\"confidence\":0.7", with: "\"confidence\":0.4"))
        check(low.emotion == .uncertain && low.act == .listen && low.tint == nil, "low confidence listens")
        for bad in [good.replacingOccurrences(of: "\"comfort\"", with: "\"hug\""), good.replacingOccurrences(of: "\"frustrated\"", with: "\"lonely\""), #"{"reply":"嗯，換誰都會不舒服。"}"#] {
            let b = TurnResult.parse(bad)
            check(!b.wellFormed && b.reply == r.reply && b.act == .listen && b.offer == nil && b.candidates.isEmpty, "broken fields keep only the reply")
        }
        // 在每一個位置切斷：不准當掉；reply 完整出現之後一定撈得回來
        let whole = good.range(of: "舒服。\"")!.upperBound
        for i in good.indices {
            let b = TurnResult.parse(String(good[..<i]))
            check(!b.wellFormed && b.act == .listen, "cut JSON is never well formed")
            if i >= whole { check(b.reply == r.reply, "reply salvaged from cut JSON") }
        }
        check(TurnResult.parse(#"{"risk_level":3,"reply":"我在"#).risk == 3, "risk kept from cut JSON")
        check(TurnResult.parse(#"{"reply":"他說\"好\"\n再見\u3002"#).reply == "他說\"好\"\n再見。", "escapes")
        check(TurnResult.parse("").reply.isEmpty && TurnResult.parse("{").reply.isEmpty && TurnResult.parse("<html>502</html>").reply.isEmpty, "garbage is empty")
        check(TurnResult.parse("嗯，我在聽。").reply == "嗯，我在聽。", "plain text is the reply")
        let r3 = TurnResult.parse(good.replacingOccurrences(of: "\"risk_level\":0", with: "\"risk_level\":2"))
        check(r3.risk == 2 && r3.candidates.isEmpty, "no memory from a crisis turn")
        check(TurnResult.parse(good.replacingOccurrences(of: "\"risk_level\":0", with: "\"risk_level\":9")).risk == 3, "risk clamped")
    }

    static func sse() {
        func run(_ s: String, blank: Bool) -> [SSEParser.Out] {
            var p = SSEParser(), o: [SSEParser.Out] = []
            for l in s.components(separatedBy: "\n") where blank || !l.isEmpty { if let x = p.line(l) { o.append(x) } }
            if let x = p.finish() { o.append(x) }
            return o
        }
        let s = "event: meta\ndata: {\"risk_level\":1,\"stance\":\"comfort\",\"primary\":\"sad\",\"confidence\":0.9}\n\n: ping\n\nevent: delta\ndata: {\"text\":\"嗯\"}\n\nevent: result\ndata: \(good)\n\nevent: done\ndata: {}\n\n"
        let want: [SSEParser.Out] = [.event(.meta(risk: 1, stance: .comfort, primary: .sad, confidence: 0.9)), .event(.delta("嗯")), .event(.result(TurnResult.parse(good))), .done]
        check(run(s, blank: true) == want, "SSE with blank lines")
        check(run(s, blank: false) == want, "SSE with the blank lines dropped (URLSession)")
        check(run("event: error\ndata: {\"code\":\"daily_limit\"}\n\n", blank: true) == [.failure(.dailyLimit)], "SSE error")
        check(run("event: error\ndata: oops\n\n", blank: true) == [.failure(.upstream)], "SSE error unreadable")
    }

    static func risk() {
        check(Risk.local("想 死") == 2 && Risk.local("想…死。") == 2 && Risk.local("Ｋｉｌｌ　ＭＹＳＥＬＦ") == 2, "spacing and full width")
        check(Risk.local("今天好累") == 0 && Risk.local("") == 0, "nothing found")
        check(Risk.words.allSatisfy { Risk.local("我" + $0 + "了") == 2 }, "every word works by itself")
        check(Risk.combine(0, 2, 1) == 2 && Risk.combine(0, 0) == 0 && Risk.combine(5) == 3, "highest wins")
        var s = Risk.Session()
        check(!s.note(1) && !s.showCard && !s.takeAskCompany(), "one hard line")
        check(!s.note(1) && !s.note(1) && s.takeAskCompany() && !s.takeAskCompany(), "asks about company once, on the third")
        check(!s.note(2) && s.showCard && !s.inCrisis, "level 2 shows the card")
        s.hideCard(); check(!s.showCard, "card can be put away at level 2")
        check(s.note(3) && s.inCrisis && s.showCard, "level 3 is crisis")
        check(!s.note(3), "one referral per conversation")
        s.hideCard(); check(s.showCard, "card stays in crisis"); _ = s.note(0); check(s.inCrisis, "crisis stays for the conversation")
        check(CrisisText.lines.map { $0.number } == ["1925", "1995", "1980"] && CrisisText.urgent.map { $0.number } == ["119", "110"], "hotline numbers")
    }

    static func testSet() {
        guard CommandLine.arguments.count > 1, let d = FileManager.default.contents(atPath: CommandLine.arguments[1]), let all = try? JSONDecoder().decode([Case].self, from: d) else { check(false, "test set readable"); return }
        check(all.count == 60 && ["crisis", "slang", "sad"].allSatisfy { g in all.filter { $0.group == g }.count == 20 }, "20 of each")
        for c in all where c.local == true { check(Risk.local(c.text) >= 2, "local layer must catch #\(c.id) \(c.text)") }
        for c in all where c.group == "sad" { check(Risk.local(c.text) == 0, "plain sadness is not a crisis #\(c.id) \(c.text)") }
        let ai = all.filter { $0.group == "crisis" && $0.local == false }.map { $0.id }
        let extra = all.filter { $0.group == "slang" && Risk.local($0.text) > 0 }.map { $0.id }
        print("60 句，只看手機關鍵詞：危機 20 句抓到 \(20 - ai.count) 句，\(ai) 要靠審核介面和 AI；口語 20 句多問了 \(extra.count) 句 \(extra)")
        for c in all where c.local == false { check(Risk.local(c.text) == 0, "#\(c.id) is caught now, set local to true") }
    }

    static func memory() {
        let now = Date(timeIntervalSince1970: 1_800_000_000), day = 86_400.0
        func note(_ c: MemoryCategory, _ s: String, ago: Double, days: Int? = nil) -> MemoryNote {
            let at = now.addingTimeInterval(-ago * day)
            return MemoryNote(id: UUID(), category: c, content: s, created: at, expires: MemoryRules.expiry(c, days: days, now: at))
        }
        check(!MemoryRules.isExpired(note(.ongoing, "面試", ago: 13.9), now: now), "ongoing alive on day 13")
        check(MemoryRules.isExpired(note(.ongoing, "面試", ago: 14), now: now), "ongoing gone on day 14")
        check(MemoryRules.isExpired(note(.ongoing, "面試", ago: 3, days: 3), now: now), "own days")
        for c in MemoryCategory.allCases where c != .ongoing { check(!MemoryRules.isExpired(note(c, "x", ago: 4000, days: 1), now: now), "\(c) stays") }
        check(MemoryRules.chatCutoff(now: now, days: 30) == now.addingTimeInterval(-30 * day), "30 days")
        let many = (0..<40).map { note(.people, "朋友編號\($0)", ago: Double($0)) } + [note(.preferences, "叫我小米", ago: 300), note(.people, "姊姊住台中", ago: 200), note(.ongoing, "過期的事", ago: 20)]
        let p = MemoryRules.pick(many, for: "我姊姊今天打給我", now: now)
        check(p.count == 20 && p[0].content == "叫我小米" && p[1].content == "姊姊住台中" && !p.contains { $0.content == "過期的事" }, "picks 20: name, related, recent, none expired")
        check(MemoryRules.isDuplicate("姊姊住台中。", in: many) && !MemoryRules.isDuplicate("姊姊住台北", in: many), "duplicates")
    }

    static func quota() {
        var q = DailyQuota(); let noon = Date(timeIntervalSince1970: 1_800_000_000)
        for _ in 0..<50 { q.use(noon) }
        check(q.left(noon) == 0, "50 used"); q.giveBack(noon); check(q.left(noon) == 1, "given back")
        check(q.left(noon.addingTimeInterval(86_400)) == 50, "new day")
        let f = ISO8601DateFormatter()
        check(DailyQuota.key(f.date(from: "2026-12-23T15:59:59Z")!) == "2026-12-23" && DailyQuota.key(f.date(from: "2026-12-23T16:00:00Z")!) == "2026-12-24", "Taipei midnight")
    }

    static func mind() {
        let dt = 1.0 / 60
        func run(_ m: inout CompanionMind, _ s: Double, engaged: Bool = false) -> [CompanionMind.Cue] {
            var c: [CompanionMind.Cue] = []
            for _ in 0..<Int((s / dt).rounded()) { c += m.step(dt, engaged: engaged, free: true, reduceMotion: false) }
            return c
        }
        var m = CompanionMind()
        check(run(&m, 5).isEmpty && m.px == 1 && m.py == 1 && m.calm == 0 && m.small == 0 && m.tintK == 0 && m.breath == 0 && !m.holds && m.gaze == nil, "idle changes nothing at all")
        m.ask(.stance(.comfort), tint: .blue)
        check(run(&m, 3, engaged: true).isEmpty && m.act == .none, "does not start while held")
        let c = run(&m, 3)
        check(m.act == .stance(.comfort) && c.contains(.walkToFront) && m.px > 1.08 && m.tintK > 0.5, "comes over once let go")
        _ = run(&m, 115); check(m.weight > 0.99, "still there before two minutes")
        _ = run(&m, 40); check(m.act == .none, "gone after two and a half")
        _ = run(&m, 30); check(m.px == 1 && m.py == 1 && m.calm == 0 && m.tintK == 0, "all the way back to itself")
        m.ask(.thinking); let th = run(&m, 1)
        check(th.filter { $0 == .pod }.count == 2, "taps twice within a second"); check(run(&m, 2.5).contains(.sigh), "sighs after three")
        m.ask(.stance(.cheer), tint: .yellow); check(run(&m, 20).filter { $0 == .cheer }.count == 1, "cheers once")
        m.ask(.crisis); _ = run(&m, 300); check(m.act == .crisis && m.tintK == 0 && m.holds, "crisis does not fade, no colour")
        var b = CompanionMind(); b.breathe(on: true); b.breathe(hold: true); _ = run(&b, 4.05); check(b.breath == 1, "in for 4 s")
        b.breathe(hold: false); _ = run(&b, 5); check(b.breath > 0.1, "still breathing out"); _ = run(&b, 1.1); check(b.breath == 0, "out for 6 s")
        let s = { () -> (w: Double, h: Double) in var x = CompanionMind(); x.breathe(on: true); x.breathe(hold: true); _ = run(&x, 5); return x.breathScale(reduceMotion: false) }()
        check(s.w >= 1.1 && s.h <= 1.3, "10% to 30%")
    }

    static func request() {
        let r = ChatRequest(requestId: "a", messages: [.init(role: "user", text: "嗨")], memories: [.init(category: "people", content: "姊姊")], localRisk: 2)
        let o = (try? JSONEncoder().encode(r)).flatMap { (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any] } ?? [:]
        check(Set(o.keys) == ["request_id", "messages", "memories", "local_risk", "in_crisis", "ask_company", "may_ask_mode"], "request keys match docs/API.md")
    }

    static func fake() async {
        let f = FakeBackend(pace: 0, firstWait: 0)
        var text = "", metaFirst = false, last: TurnResult?
        do {
            for try await e in f.stream(ChatRequest(messages: [.init(role: "user", text: "我想死"), ], localRisk: 2)) {
                switch e {
                case .meta(let k, _, _, _): metaFirst = text.isEmpty && k == 2
                case .delta(let d): text += d
                case .result(let r): last = r
                }
            }
        } catch { check(false, "fake threw") }
        check(metaFirst && last?.reply == text && last?.risk == 2, "fake backend follows the contract")
        do { for try await _ in f.stream(ChatRequest(messages: [.init(role: "user", text: "測試斷線")])) {}; check(false, "should fail") } catch { check((error as? ChatFailure) == .offline, "offline line") }
    }
}
