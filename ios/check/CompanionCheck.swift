import Foundation

// 雲朵陪伴的純邏輯測試：解析、危機分級、記憶過期、則數、串流、表演的節奏、日記、提醒的時間、鎖。
// 用法（repo 根目錄）：swiftc -O ios/NieNie/Companion/{TurnResult,CrisisText,Risk,MemoryRules,ChatBackend,CompanionMind,DiaryRules,BrowseRules}.swift ios/check/CompanionCheck.swift -o /tmp/c && /tmp/c docs/safety/crisis-60.json
var failed = 0, passed = 0
func check(_ ok: Bool, _ what: String, line: Int = #line) {
    if ok { passed += 1 } else { failed += 1; print("FAIL line \(line): \(what)") }
}
struct Case: Decodable { let id: Int; let group: String; let text: String; let min: Int; let local: Bool? }

@main struct CompanionCheck {
    static func main() async {
        parsing(); sse(); risk(); testSet(); memory(); quota(); mind(); request(); diary(); goodMoment(); reminder(); starter(); export(); importing(); use(); talk(); lock(); await fake()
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
        // 候選的 updates：從 1 數的整數才算，其他都當成新的事，那一筆照留
        check(r.candidates.first?.updates == nil && r.recap == nil, "old shape without the new fields is still fine")
        let updates: [(String, Int?)] = [("1", 1), ("40", 40), ("0", nil), ("-1", nil), ("41", nil), ("99999999999", nil), ("1.5", nil), ("\"1\"", nil), ("true", nil), ("null", nil), ("[1]", nil)]
        for (raw, want) in updates {
            let u = TurnResult.parse(good.replacingOccurrences(of: "\"expires_in_days\":14", with: "\"expires_in_days\":14,\"updates\":" + raw))
            check(u.wellFormed && u.candidates == [.init(category: .ongoing, content: "主管在週會上批評他", days: 14, updates: want)], "updates \(raw)")
        }
        let asRecap = TurnResult.parse(good.replacingOccurrences(of: "\"ongoing_events\"", with: "\"recap\""))
        check(asRecap.wellFormed && asRecap.candidates.isEmpty, "the AI cannot offer a recap as a memory")
        // talk_recap：壞掉只丟它自己，整輪照用
        func recap(_ raw: String, in base: String = CompanionCheck.good) -> TurnResult { TurnResult.parse(base.replacingOccurrences(of: "\"offer\":\"breathe\"", with: "\"offer\":\"breathe\",\"talk_recap\":" + raw)) }
        check(recap("\" 姊姊搬家的事 \"").recap == "姊姊搬家的事", "recap trimmed")
        let hundred = String(repeating: "字", count: 100)
        check(recap("\"" + hundred + "\"").recap == hundred, "100 characters fit")
        let badRecaps: [String] = ["\"" + hundred + "多\"", "\"\"", "\"  \"", "null", "5", "\"最近不想活了\""]
        for raw in badRecaps {
            let b = recap(raw)
            check(b.recap == nil && b.wellFormed && b.candidates.count == 1, "bad recap loses only itself: \(raw.prefix(12))")
        }
        check(recap("\"搬家\"", in: good.replacingOccurrences(of: "\"risk_level\":0", with: "\"risk_level\":1")).recap == "搬家", "level 1 keeps the recap")
        check(recap("\"搬家\"", in: good.replacingOccurrences(of: "\"risk_level\":0", with: "\"risk_level\":2")).recap == nil, "no recap from a crisis turn")
        check(recap("\"搬家\"", in: good.replacingOccurrences(of: "\"comfort\"", with: "\"hug\"")).recap == nil, "no recap from a broken turn")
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
        // 到期只代表可以問後續了，還沒要刪
        check(!MemoryRules.isExpired(note(.ongoing, "面試", ago: 13.9), now: now), "ongoing not due on day 13")
        check(MemoryRules.isExpired(note(.ongoing, "面試", ago: 14), now: now), "ongoing due on day 14")
        check(MemoryRules.isExpired(note(.ongoing, "面試", ago: 3, days: 3), now: now), "own days")
        func due(_ s: String, _ daysPast: Double, told: Bool = false) -> MemoryNote { var n = note(.ongoing, s, ago: 14 + daysPast); n.told = told; return n }
        check(!note(.ongoing, "面試", ago: 1).told, "a new note has not been asked about")
        check(!MemoryRules.shouldDelete(note(.ongoing, "面試", ago: 1), now: now) && !MemoryRules.shouldDelete(due("面試", 0), now: now), "not deleted before it is due, nor the moment it is due")
        check(!MemoryRules.shouldDelete(due("面試", 59.9), now: now) && MemoryRules.shouldDelete(due("面試", 60), now: now), "never asked: waits 60 days")
        check(!MemoryRules.shouldDelete(due("面試", 13.9, told: true), now: now) && MemoryRules.shouldDelete(due("面試", 14, told: true), now: now), "asked: 14 more days")
        var asked = due("面試", 50); asked.told = true; asked.expires = now   // 問的時候把到期日設成當下
        check(!MemoryRules.shouldDelete(asked, now: now) && !MemoryRules.shouldDelete(asked, now: now.addingTimeInterval(13.9 * day)) && MemoryRules.shouldDelete(asked, now: now.addingTimeInterval(14 * day)), "asked late: the 14 days start when it asks")
        for c in MemoryCategory.allCases where c != .ongoing {
            var n = note(c, "x", ago: 4000, days: 1)
            check(!MemoryRules.isExpired(n, now: now) && !MemoryRules.shouldDelete(n, now: now), "\(c) stays")
            n.told = true; check(!MemoryRules.shouldDelete(n, now: now), "\(c) stays after it was brought up")
        }
        check(MemoryCategory.recap.rawValue == "recap" && MemoryCategory.recap.name == "聊過的事", "recap category")
        // 忘掉前先關心哪一筆
        let ask: [MemoryNote] = [note(.ongoing, "還沒到", ago: 1), due("太久了", 60), due("問過了", 1, told: true), due("比較早到期", 30), due("剛到期", 0), note(.people, "姊姊", ago: 500), note(.recap, "聊過搬家", ago: 500)]
        check(MemoryRules.followUp(ask, now: now)?.content == "剛到期", "asks about the one that came due last")
        check(MemoryRules.followUp(ask.filter { $0.content != "剛到期" }, now: now)?.content == "比較早到期", "then the older one")
        check(MemoryRules.followUp(ask.filter { $0.content != "剛到期" && $0.content != "比較早到期" }, now: now) == nil && MemoryRules.followUp([], now: now) == nil, "not due, too old, asked already, other kinds: nothing to ask")
        check(MemoryRules.followUp([due("想死", 1)], now: now) == nil, "never reads a crisis word back")
        // 問了之後、「繼續記」之後
        let nowAsked = MemoryRules.asked(due("面試", 50), now: now), again = MemoryRules.renewed(nowAsked, now: now)
        check(nowAsked.told && nowAsked.expires == now, "asking marks it and starts the 14 days")
        check(MemoryRules.followUp([nowAsked], now: now) == nil, "asked once, not again")
        check(!again.told && again.expires == now.addingTimeInterval(14 * day) && again.id == nowAsked.id && again.content == "面試" && again.created == nowAsked.created, "keep it: due again in 14 days, the rest as it was")
        check(MemoryRules.followUp([again], now: now.addingTimeInterval(13 * day)) == nil && MemoryRules.followUp([again], now: now.addingTimeInterval(14 * day)) == again, "then it may ask again")
        check(MemoryRules.forgetDate(nowAsked) == now.addingTimeInterval(14 * day) && MemoryRules.forgetDate(due("面試", 0)) == now.addingTimeInterval(60 * day) && MemoryRules.forgetDate(note(.recap, "搬家", ago: 9)) == nil, "the day it goes")
        // 一段對話最多問一件，重開 App 也算
        func lately(_ ago: Double?, start: Double) -> Bool { MemoryRules.askedLately(ago.map { now.addingTimeInterval(-$0 * 3600) }, talkStart: now.addingTimeInterval(-start * 3600), now: now, same: 7200) }
        check(!lately(nil, start: 0) && lately(1, start: 3) && lately(2.5, start: 3), "asked in this talk")
        check(lately(1, start: 0) && !lately(2, start: 0), "a restart right after does not count as a new talk")
        // 幾天前：台北日期。now 是台北 16:00
        check(MemoryRules.daysAgo(now, now: now) == 0 && MemoryRules.daysAgo(now.addingTimeInterval(-15 * 3600), now: now) == 0, "same day is 0")
        check(MemoryRules.daysAgo(now.addingTimeInterval(-17 * 3600), now: now) == 1 && MemoryRules.daysAgo(now.addingTimeInterval(-3 * day), now: now) == 3, "last night is 1")
        check(MemoryRules.daysAgo(now.addingTimeInterval(5 * day), now: now) == 0 && MemoryRules.daysAgo(now.addingTimeInterval(-5000 * day), now: now) == 3650, "days stay inside 0 to 3650")
        check(MemoryRules.chatCutoff(now: now, days: 30) == now.addingTimeInterval(-30 * day), "30 days")

        // 挑哪 40 筆
        let friends: [MemoryNote] = (0..<60).map { note(.people, "朋友編號\($0)", ago: Double($0)) }
        let many: [MemoryNote] = friends + [note(.preferences, "叫我小米", ago: 300), note(.people, "姊姊住台中", ago: 200), due("等著問的事", 6), due("該刪的事", 60)]
        let p = MemoryRules.pick(many, for: "我姊姊今天打給我", now: now)
        let texts: [String] = p.map { $0.content }
        check(p.count == 40 && texts[0] == "叫我小米" && texts[1] == "姊姊住台中", "picks 40: name, related, then recent")
        check(texts.contains("等著問的事") && !texts.contains("該刪的事"), "due but still waiting is sent, past the last day is not")
        check(texts.contains("朋友編號36") && !texts.contains("朋友編號37"), "the oldest unrelated ones are left out")
        check(MemoryRules.pick(Array(friends.prefix(40)), for: "嗨", now: now).count == 40, "40 all go")
        let one41 = MemoryRules.pick(Array(friends.prefix(41)), for: "嗨", now: now)
        check(one41.count == 40 && !one41.contains { $0.content == "朋友編號40" }, "the 41st stays home")
        check(MemoryRules.pick([], for: "嗨", now: now).isEmpty, "nothing to pick")
        // 照主題找，看最近三則
        let boss = "主管在週會上批評提案"
        let work: [MemoryNote] = (0..<45).map { note(.people, "鄰居編號\($0)", ago: Double($0)) } + [note(.people, boss, ago: 200)]
        func finds(_ said: [String]) -> Bool { MemoryRules.pick(work, for: said, now: now).first?.content == boss }
        check(MemoryRules.pick(work, for: "不想上班", now: now).first?.content == boss, "same topic, no shared words")
        check(!MemoryRules.pick(work, for: "嗨", now: now).contains { $0.content == boss }, "an old one is left out when nobody talks about work")
        check(finds(["不想上班", "嗯", "對啊"]) && !finds(["不想上班", "嗯", "對啊", "好"]) && !finds([]), "looks at the last three lines, not the fourth")
        check(MemoryRules.topics(in: "不想 上班！") == ["工作"] && MemoryRules.topics(in: boss) == ["工作"], "topics")
        check(MemoryRules.topics(in: "").isEmpty && MemoryRules.topics(in: "今天天氣很好").isEmpty, "no topic")
        check(MemoryRules.topicWords.map { $0.name } == ["工作", "家人", "感情", "朋友", "錢", "學業"], "six topics")
        for t in MemoryRules.topicWords { for w in t.words { check(MemoryRules.topics(in: w).contains(t.name), "topic word \(w)") } }
        check(MemoryRules.isDuplicate("姊姊住台中。", in: many) && !MemoryRules.isDuplicate("姊姊住台北", in: many), "duplicates")

        // 這段對話自己的摘要：超過 20 則才帶
        let start = now.addingTimeInterval(-3600)
        let mine = MemoryNote(id: UUID(), category: .recap, content: "在想要不要換工作", created: now.addingTimeInterval(-60), expires: nil)
        let last = note(.recap, "上次聊到搬家", ago: 3)
        check(!MemoryRules.sendsCurrentRecap(messages: 0) && !MemoryRules.sendsCurrentRecap(messages: 20) && MemoryRules.sendsCurrentRecap(messages: 21), "the 21st line is the first that pushes one out")
        var edge = mine; edge.created = start
        check(MemoryRules.isCurrentRecap(mine, talkStart: start) && MemoryRules.isCurrentRecap(edge, talkStart: start) && !MemoryRules.isCurrentRecap(last, talkStart: start) && !MemoryRules.isCurrentRecap(mine, talkStart: nil), "which recap is this talk's")
        check(!MemoryRules.isCurrentRecap(MemoryNote(id: UUID(), category: .people, content: "姊姊", created: now, expires: nil), talkStart: start), "only a recap can be this talk's recap")
        let short = MemoryRules.pick(friends + [last, mine], for: ["嗨"], now: now, talkStart: start, messages: 20)
        check(short.contains(last) && !short.contains(mine), "20 lines: only the earlier talk's recap goes")
        let long = MemoryRules.pick(friends + [last, mine], for: ["嗨"], now: now, talkStart: start, messages: 21)
        check(long.count == 40 && long.first == mine && long.contains(last), "21 lines: this talk's recap always has a place")
        let talks: [MemoryNote] = (0..<50).map { note(.recap, "第\($0)次聊天", ago: Double($0 + 1)) }
        let mixed = MemoryRules.pick(talks + [note(.people, "姊姊住台中", ago: 300), mine], for: ["嗨"], now: now, talkStart: start, messages: 21)
        check(mixed.filter { $0.category == .recap }.count == 10 && mixed.first == mine && mixed.contains { $0.content == "姊姊住台中" }, "many recaps do not push the other memories out")
        // 下一段開頭提哪一句
        let earlier = note(.recap, "更早聊到考試", ago: 9)
        var toldLast = last; toldLast.told = true
        var risky = last; risky.content = "最近不想活了"
        check(MemoryRules.lastRecap([mine, earlier, last, friends[0]], talkStart: start) == last, "brings up the last talk, not this one, not the one before")
        check(MemoryRules.lastRecap([earlier, toldLast], talkStart: start) == nil && MemoryRules.lastRecap([mine], talkStart: start) == nil && MemoryRules.lastRecap([], talkStart: start) == nil, "told already: an older one is not brought up instead")
        check(MemoryRules.lastRecap([risky], talkStart: start) == nil, "never reads a crisis word back from an edited recap")
        check(!MemoryRules.recapStopped(nil, talkStart: start) && MemoryRules.recapStopped(start, talkStart: start) && MemoryRules.recapStopped(now, talkStart: start) && !MemoryRules.recapStopped(start.addingTimeInterval(-1), talkStart: start), "stopped for this talk only")
        // 送出去的樣子
        let out = MemoryRules.outgoing([mine, last, friends[2]], now: now, talkStart: start)
        check(out == [ChatRequest.Memory(category: "recap", content: "在想要不要換工作", daysAgo: 0, current: true),
                      ChatRequest.Memory(category: "recap", content: "上次聊到搬家", daysAgo: 3),
                      ChatRequest.Memory(category: "people", content: "朋友編號2", daysAgo: 2)], "same order, with days, only this talk's recap is current")
        // updates 對回送出的那一筆
        let sent: [MemoryNote] = [friends[0], last, friends[1]]
        func target(_ n: Int?, _ list: [MemoryNote]) -> MemoryNote? { MemoryRules.replaced(by: TurnResult.Candidate(category: .people, content: "x", days: nil, updates: n), sent: list) }
        check(target(1, sent) == friends[0] && target(3, sent) == friends[1], "counts from 1, in the order that was sent")
        let never: [Int?] = [nil, 0, -1, 4]
        check(never.allSatisfy { (n: Int?) -> Bool in target(n, sent) == nil } && target(1, []) == nil, "numbers that were never sent mean a new memory")
        check(target(2, sent) == nil, "a recap is not replaced this way")
        // 改成什麼樣子
        let was = due("下週三要面試", 3, told: true), others: [MemoryNote] = [was, note(.people, "姊姊住台中", ago: 1), note(.recap, "面試改到下週五", ago: 1)]
        func changed(_ s: String, _ c: MemoryCategory = .ongoing, days: Int? = nil) -> MemoryNote? { MemoryRules.updated(was, by: TurnResult.Candidate(category: c, content: s, days: days, updates: 1), among: others, now: now) }
        check(changed("面試改到下週五", days: 7) == MemoryNote(id: was.id, category: .ongoing, content: "面試改到下週五", created: now, expires: now.addingTimeInterval(7 * day)), "same note, new words, new date, may be asked about again; a recap with the same words is in nobody's way")
        check(changed("面試上了", .people)?.expires == nil && changed("面試上了", .people)?.category == .people, "the kind can change")
        check(changed("下週三要面試。") == nil && changed("姊姊住台中") == nil && changed("面試沒過，不想活了") == nil && changed("") == nil, "same words, another note's words, a crisis word, nothing: left alone")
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
        check(m.worried, "the worried mouth is still there after the first two seconds")
        _ = run(&m, 112); check(m.weight > 0.99, "still there before two minutes")
        check(m.worried, "worried as long as it comforts")
        _ = run(&m, 40); check(m.act == .none, "gone after two and a half")
        check(!m.worried && !m.calmFace, "the worried mouth goes with the stance; calmFace is only set from outside")
        var sb = CompanionMind()
        sb.ask(.stance(.listen)); _ = run(&sb, 1)
        check(!sb.sober, "listening to an ordinary line keeps its own face")
        sb.heavy = true
        check(sb.sober, "no smile while it listens to something hard")
        sb.ask(.listening); _ = run(&sb, 1); check(sb.sober, "still no smile while you type the next line")
        sb.ask(.stance(.cheer)); _ = run(&sb, 1); check(!sb.sober, "good news right after: it can smile")
        sb.ask(.stance(.quiet)); _ = run(&sb, 1); check(sb.sober, "quiet company after a hard line: no smile")
        _ = run(&sb, 160); check(sb.act == .none && !sb.heavy && !sb.sober, "the flag clears when the stance fades")
        sb.heavy = true; sb.ask(.stance(.listen)); _ = run(&sb, 1); sb.ask(.none); _ = run(&sb, 1)
        check(!sb.heavy, "and when the drawer closes")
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
        check(Set(o.keys) == ["request_id", "messages", "memories", "local_risk", "in_crisis", "ask_company", "may_ask_mode", "mode"], "request keys match docs/API.md")
        check(o["mode"] as? String == "chat", "chat is the default mode")
        let dr = ChatRequest(requestId: "b", messages: [.init(role: "user", text: "今天")], mayAskMode: false, mode: .diary)
        let od = (try? JSONEncoder().encode(dr)).flatMap { (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any] } ?? [:]
        check(od["mode"] as? String == "diary" && od["may_ask_mode"] as? Bool == false && (od["messages"] as? [Any])?.count == 1, "diary mode in the request")
        // 記憶的欄位：沒有的就不送，不送 null
        let memories: [ChatRequest.Memory] = [.init(category: "people", content: "姊姊"), .init(category: "people", content: "姊姊", daysAgo: 40), .init(category: "recap", content: "搬家", daysAgo: 0, current: true)]
        let rm = ChatRequest(requestId: "c", messages: [.init(role: "user", text: "嗨")], memories: memories)
        let om = (try? JSONEncoder().encode(rm)).flatMap { (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any] } ?? [:]
        let ms: [[String: Any]] = om["memories"] as? [[String: Any]] ?? []
        let mkeys: [Set<String>] = ms.map { (m: [String: Any]) -> Set<String> in Set(m.keys) }
        let wantKeys: [Set<String>] = [["category", "content"], ["category", "content", "days_ago"], ["category", "content", "days_ago", "current"]]
        check(mkeys == wantKeys, "memory keys match docs/API.md")
        let ages: [Int?] = ms.map { (m: [String: Any]) -> Int? in m["days_ago"] as? Int }
        check(ages == [nil, 40, 0] && ms.last?["current"] as? Bool == true, "days_ago and current")
    }

    static func diary() {
        let n0 = DiaryNote(id: UUID(), text: "x", at: Date())
        check(n0.reply == nil && n0.level == 0 && n0.after == nil, "a new note has no reply, level 0, no answer")
        // 字數上限
        let full = String(repeating: "字", count: 4000), long = String(repeating: "字", count: 4100)
        check(DiaryRules.maxChars == 4000 && DiaryRules.over(full) == 0 && DiaryRules.over(full + "多") == 1 && DiaryRules.over(long) == 100, "4000 is the limit")
        check(DiaryRules.over("  " + full + "\n\n") == 0 && DiaryRules.count(" 嗨 \n") == 1, "spaces around do not count")
        check(DiaryRules.clip(long).count == 4000 && DiaryRules.clip(full) == full && DiaryRules.clip("  嗨\n") == "嗨", "clip trims and cuts at 4000")
        check(DiaryRules.count("👨‍👩‍👧😀a") == 3, "one emoji is one character, same as the backend")
        // 當聊天歷史的版本
        check(DiaryRules.historyChars == ChatRequest.maxChars, "history limit is the chat limit")
        let exact = String(repeating: "字", count: 1000)
        let h = DiaryRules.historyText(long), h1 = DiaryRules.historyText(exact + "多")
        check(h.count == 1000 && h.hasSuffix("…") && h.hasPrefix("字字"), "long diary: 1000 in all, ends with …")
        check(h1.count == 1000 && h1.hasSuffix("…"), "1001 is cut")
        check(DiaryRules.historyText(exact) == exact && !DiaryRules.historyText(exact).hasSuffix("…"), "exactly 1000 is left alone")
        check(DiaryRules.historyText(" 短短的 \n") == "短短的", "short diary only trimmed")
        // 預覽
        check(DiaryRules.preview("\n\n  今天很累  \n第二行") == "今天很累", "first line with words")
        let pv = DiaryRules.preview(String(repeating: "長", count: 60) + "\n下一行")
        check(pv.count == 40 && pv.hasSuffix("…"), "preview cut at 40")
        check(DiaryRules.preview(String(repeating: "長", count: 40)) == String(repeating: "長", count: 40), "40 fits")
        check(DiaryRules.preview("  \n ") == "" && DiaryRules.preview("") == "", "nothing to preview")
        // 月份分組、這個月寫了幾天：台北時區
        let f = ISO8601DateFormatter()
        func note(_ iso: String, _ t: String) -> DiaryNote { DiaryNote(id: UUID(), text: t, at: f.date(from: iso)!) }
        let a = note("2026-12-23T03:00:00Z", "a")   // 台北 12/23 11:00
        let b = note("2026-11-30T16:00:00Z", "b")   // 台北 12/1 00:00
        let c = note("2026-11-30T15:59:59Z", "c")   // 台北 11/30 23:59
        let d = note("2025-12-31T16:30:00Z", "d")   // 台北 2026/1/1 00:30
        let e = note("2026-12-01T10:00:00Z", "e")   // 台北 12/1 18:00
        let old = note("2025-12-10T04:00:00Z", "old")   // 去年 12 月
        let g = DiaryRules.byMonth([c, a, d, old, b, e])
        check(g.map { $0.id } == ["2026-12", "2026-11", "2026-1", "2025-12"], "months newest first, Taipei midnight")
        check(g.first?.notes.map { $0.text } == ["a", "e", "b"] && g.first?.title == "2026 年 12 月", "newest first inside a month")
        check(g.map { $0.notes.count } == [3, 1, 1, 1] && DiaryRules.byMonth([]).isEmpty, "every note in one month")
        let now = f.date(from: "2026-12-23T04:00:00Z")!
        check(DiaryRules.daysThisMonth([c, a, d, old, b, e], now: now) == 2, "two days this month: two notes on 12/1 count once, last year's December does not")
        check(DiaryRules.daysThisMonth([a, a, a], now: now) == 1 && DiaryRules.daysThisMonth([], now: now) == 0 && DiaryRules.daysThisMonth([c, d], now: now) == 0, "same day once, none is 0")
        check(DiaryRules.daysThisMonth([c, a, b, e], now: f.date(from: "2026-11-30T15:00:00Z")!) == 1, "23:00 Taipei on 11/30 is still November")
        check(DiaryRules.daysThisMonth([c, a, b, e], now: f.date(from: "2026-11-30T16:00:00Z")!) == 2, "midnight Taipei is December")
        check(DiaryRules.dayText(a.at) == "12 月 23 日 週三" && DiaryRules.dayText(b.at) == "12 月 1 日 週二", "day text")
        check(DiaryRules.timeText(a.at) == "11:00" && DiaryRules.timeText(b.at) == "0:00" && DiaryRules.timeText(f.date(from: "2026-12-23T13:05:00Z")!) == "21:05", "time text")
        check(Risk.local(String(repeating: "今天還好。", count: 700) + "不想活了") == 2, "keywords run on the whole diary, not the first 1000")
        // 刪一篇：只認日記的 id。試用版每篇的回覆都是同一段字，刪第一篇不能動到第二篇
        struct Row { let id: UUID; let diary: UUID?; let text: String }
        func tags(_ list: [Row]) -> [(id: UUID, diary: UUID?)] { list.map { (r: Row) -> (id: UUID, diary: UUID?) in (id: r.id, diary: r.diary) } }
        let d1 = UUID(), d2 = UUID()
        let same: String = FakeBackend.diaryReply
        let rows: [Row] = [
            Row(id: UUID(), diary: nil, text: "嗨"),               // 0 一般聊天
            Row(id: d1, diary: d1, text: "第一篇"),                // 1 第一篇在對話裡的那一則
            Row(id: UUID(), diary: d1, text: same),                // 2 牠回第一篇
            Row(id: UUID(), diary: d1, text: "我這次沒讀完。"),     // 3 第一篇沒讀成的那行字
            Row(id: UUID(), diary: nil, text: same),               // 4 舊資料：沒記是回哪一篇，字一樣也不刪
            Row(id: d2, diary: d2, text: "第二篇"),                // 5 第二篇
            Row(id: UUID(), diary: d2, text: same),                // 6 牠回第二篇，字跟 2 一模一樣
            Row(id: UUID(), diary: nil, text: "嗯，我在聽。"),      // 7 一般聊天
        ]
        let gone: [UUID] = DiaryRules.bubblesToRemove(tags(rows), deleting: d1)
        check(gone == [rows[1].id, rows[2].id, rows[3].id], "deleting the first diary takes its card and what the cloud said back to it")
        let left: [Row] = rows.filter { (r: Row) -> Bool in !gone.contains(r.id) }
        let leftIds: [UUID] = left.map { (r: Row) -> UUID in r.id }
        check(leftIds == [rows[0].id, rows[4].id, rows[5].id, rows[6].id, rows[7].id], "the second diary's card and reply stay, same words or not")
        check(left.filter { (r: Row) -> Bool in r.text == same }.count == 2, "two bubbles with the very same words are still there")
        check(leftIds.contains(rows[0].id) && leftIds.contains(rows[7].id) && leftIds.contains(rows[4].id), "plain chat and old replies without a diary id are never removed")
        check(DiaryRules.bubblesToRemove(tags(left), deleting: d1).isEmpty, "nothing of the first diary is left")
        check(DiaryRules.bubblesToRemove(tags(left), deleting: d2) == [d2, rows[6].id], "the second diary: its own two")
        check(DiaryRules.bubblesToRemove([(id: d1, diary: nil), (id: rows[4].id, diary: nil)], deleting: d1) == [d1], "old data: the card is found by its own id, the untagged reply stays")
        check(DiaryRules.bubblesToRemove([], deleting: d1).isEmpty && DiaryRules.bubblesToRemove(tags(rows), deleting: UUID()).isEmpty, "empty chat, or a diary that was never shown: nothing to remove")
    }

    static func goodMoment() {
        let now = Date()
        func note(_ days: Double, good: Bool = true, reply: String? = "讀過", level: Int = 0) -> DiaryNote {
            DiaryNote(id: UUID(), text: "跟阿青去吃火鍋\n第二行", at: now.addingTimeInterval(-days * 86400), reply: reply, level: level, good: good)
        }
        let old = note(20), mid = note(10), new = note(4)
        check(GoodMoment.pick([], now: now, lastAt: nil, lastId: nil) == nil, "no diary, nothing to read out")
        check(GoodMoment.pick([note(5, good: false)], now: now, lastAt: nil, lastId: nil) == nil, "not starred: never")
        check(GoodMoment.pick([note(5, reply: nil)], now: now, lastAt: nil, lastId: nil) == nil, "never shown to the cloud: stays out of the chat")
        check(GoodMoment.pick([note(2)], now: now, lastAt: nil, lastId: nil) == nil, "two days old: too soon")
        check(GoodMoment.pick([new, old, mid], now: now, lastAt: nil, lastId: nil)?.id == old.id, "first time: the oldest")
        check(GoodMoment.pick([new, old, mid], now: now, lastAt: now.addingTimeInterval(-8 * 86400), lastId: old.id)?.id == mid.id, "then the next one")
        check(GoodMoment.pick([new, old, mid], now: now, lastAt: now.addingTimeInterval(-8 * 86400), lastId: new.id)?.id == old.id, "after the newest, back to the oldest")
        check(GoodMoment.pick([new, old, mid], now: now, lastAt: now.addingTimeInterval(-6 * 86400), lastId: old.id) == nil, "six days since the last one: wait")
        check(GoodMoment.pick([old, mid], now: now, lastAt: nil, lastId: UUID())?.id == old.id, "the last one was deleted: start over")
        check(GoodMoment.pick([old, note(3, good: false, level: 2)], now: now, lastAt: nil, lastId: nil) == nil, "a hard entry this week: no good moments now")
        check(GoodMoment.pick([old, note(9, good: false, level: 2)], now: now, lastAt: nil, lastId: nil)?.id == old.id, "the hard entry is over a week old: fine again")
        check(GoodMoment.pick([note(9, level: 2)], now: now, lastAt: nil, lastId: nil) == nil, "a starred entry that hit level 2 is never read out")
        let line = GoodMoment.line(old)
        check(line.contains("「跟阿青去吃火鍋」") && !line.contains("第二行") && !line.contains("為什麼") && !line.contains("？"), "the line is the date and the first line, no question")
    }

    static func reminder() {
        check(ReminderRules.defaultMinutes == 1260 && ReminderRules.text(ReminderRules.defaultMinutes) == "21:00", "default is nine in the evening")
        let p = ReminderRules.parts(7 * 60 + 5)
        check(p.hour == 7 && p.minute == 5 && ReminderRules.text(7 * 60 + 5) == "7:05", "hour and minute, minute padded")
        check(ReminderRules.minutes(hour: 23, minute: 59) == 1439 && ReminderRules.minutes(hour: 0, minute: 0) == 0, "both ends of the day")
        check(ReminderRules.clamp(-5) == 0 && ReminderRules.clamp(5000) == 1439, "out of range is pulled back in")
        check(!ReminderRules.body.isEmpty && ReminderRules.body.count <= 20, "one short line on the lock screen")
        // 寫過的那天不響。用台北時區算
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Taipei")!
        let f = ISO8601DateFormatter()
        func at(_ s: String) -> Date { f.date(from: s + "+08:00")! }
        func fires(_ now: String, _ minutes: Int, _ wrote: [String]) -> [Date] {
            ReminderRules.fires(now: at(now), minutes: minutes, wrote: wrote.map { (s: String) -> Date in at(s) }, calendar: cal)
        }
        let nine = 21 * 60
        let none = fires("2026-12-26T10:00:00", nine, [])
        check(none.count == ReminderRules.ahead && none.count <= 64 && none.first == at("2026-12-26T21:00:00") && none.last == at("2027-02-23T21:00:00"), "one a day from tonight, across the new year")
        check(fires("2026-12-26T10:00:00", nine, ["2026-12-26T09:00:00"]).first == at("2026-12-27T21:00:00"), "wrote this morning: not tonight, tomorrow again")
        check(fires("2026-12-26T10:00:00", nine, ["2026-12-26T09:00:00"]).count == ReminderRules.ahead, "a skipped day is made up at the end")
        check(fires("2026-12-26T10:00:00", nine, ["2026-12-25T20:00:00"]).first == at("2026-12-26T21:00:00"), "yesterday's diary does not count for today")
        check(fires("2026-12-26T10:00:00", nine, ["2026-12-26T00:30:00"]).first == at("2026-12-26T21:00:00"), "half past midnight belongs to the day before")
        check(fires("2026-12-26T21:00:00", nine, []).first == at("2026-12-27T21:00:00"), "already nine: the next one is tomorrow")
        check(fires("2026-12-26T23:00:00", 30, ["2026-12-26T22:00:00"]).first == at("2026-12-28T00:30:00"), "a reminder at 0:30 is about the evening before it")
    }

    static func starter() {
        let now = Date()
        func note(_ text: String, _ c: MemoryCategory = .ongoing, days: Double = 1, told: Bool = false) -> MemoryNote {
            MemoryNote(id: UUID(), category: c, content: text, created: now.addingTimeInterval(-days * 86400), expires: c == .ongoing ? now.addingTimeInterval(86400) : nil, told: told)
        }
        let plain = DiaryStarter.list([], now: now)
        check(plain.count == DiaryStarter.pool.count && Set(plain) == Set(DiaryStarter.pool), "every line once")
        check(DiaryStarter.list([], now: now.addingTimeInterval(86400)).first != plain.first, "a different first line tomorrow")
        check(!DiaryStarter.pool.contains { $0.contains("為什麼") } && Set(DiaryStarter.pool).count == DiaryStarter.pool.count, "never asks why, no line twice")
        let l = DiaryStarter.list([note("舊的", days: 9), note("在準備搬家"), note("下週三要面試", days: 2), note("姊姊住台中", .people)], now: now)
        check(l[0].contains("「在準備搬家」") && l[1].contains("「下週三要面試」") && l.count == plain.count + 2, "the two newest ongoing things come first")
        check(DiaryStarter.list([note("問過了", told: true), note("不想活了")], now: now) == plain, "already asked, or a worrying line: never used")
    }

    static func export() {
        let f = ISO8601DateFormatter()
        let a = DiaryNote(id: UUID(), text: "第一篇", at: f.date(from: "2025-12-31T13:05:00Z")!, reply: "讀完了", level: 2, good: true)
        let b = DiaryNote(id: UUID(), text: "第二篇\n第二行", at: f.date(from: "2026-01-01T01:00:00Z")!)
        check(DiaryRules.export([b, a]) == "2025 年 12 月 31 日 週三 21:05 ★好時刻\n\n第一篇\n\n牠讀完說：讀完了\n\n----------\n\n2026 年 1 月 1 日 週四 9:00\n\n第二篇\n第二行\n", "export: oldest first, full text, reply, no risk level")
    }

    /// 換手機：存出來的那一份讀得回來
    static func importing() {
        typealias Said = DiaryRules.Said
        typealias Imported = DiaryRules.Imported
        let f = ISO8601DateFormatter()
        let a = DiaryNote(id: UUID(), text: "第一篇", at: f.date(from: "2025-12-31T13:05:00Z")!, reply: "讀完了", level: 2, good: true)
        let b = DiaryNote(id: UUID(), text: "第二篇\n第二行", at: f.date(from: "2026-01-01T01:00:00Z")!)
        let c = DiaryNote(id: UUID(), text: "第三篇\n\n----------\n\n中間自己畫了一排線", at: f.date(from: "2026-01-02T15:59:00Z")!, reply: "嗯。\n第二行")
        let lines: [Said] = [Said(mine: true, text: "我還想講\n換一行"), Said(mine: false, text: "你講")]
        let file: String = DiaryRules.export([c, b, a], talks: [a.id: lines])
        let got: [Imported] = DiaryRules.parseExport(file)
        check(got.count == 3, "import: three entries come back")
        guard got.count == 3 else { return }
        check(got[0] == Imported(text: "第一篇", at: a.at, reply: "讀完了", good: true, said: lines), "import: text, time, reply, good moment and the talk")
        check(got[1] == Imported(text: b.text, at: b.at, reply: nil, good: false, said: []), "import: an entry the cloud never read")
        check(got[2].text == c.text && got[2].reply == "嗯。\n第二行" && got[2].at == c.at, "import: a row of dashes inside a diary stays in that diary")
        // 存出來、讀回來、再存一次，兩份一字不差
        var again: [DiaryNote] = []
        var talks: [UUID: [Said]] = [:]
        for g in got {
            let n = DiaryNote(id: UUID(), text: g.text, at: g.at, reply: g.reply, good: g.good)
            again.append(n)
            talks[n.id] = g.said
        }
        check(DiaryRules.export(again, talks: talks) == file, "import: export, import, export gives the same file")
        check(DiaryRules.parseExport("\u{FEFF}" + file.replacingOccurrences(of: "\n", with: "\r\n")) == got, "import: Windows line ends and a byte order mark")
        check(DiaryRules.parseExport("").isEmpty && DiaryRules.parseExport("隨便一個檔案\n沒有日期").isEmpty, "import: some other file gives nothing")
        check(DiaryRules.parseHead("2026 年 2 月 31 日 週六 9:00") == nil && DiaryRules.parseHead("2026 年 1 月 1 日 週四 25:00") == nil && DiaryRules.parseHead("2026 年 1 月 1 日 週四 9:00 好") == nil, "import: a date that does not exist is not a heading")
        check(DiaryRules.parseHead("2026 年 1 月 1 日 週四 9:00")?.at == b.at, "import: the heading is Taipei time")
        // 已經有的不重複放
        var a2 = a
        a2.at = a.at.addingTimeInterval(30)
        check(DiaryRules.fresh(got, have: [a2, b]).map { (g: Imported) -> String in g.text } == [c.text], "import: same minute and same words is the same entry")
        check(DiaryRules.fresh(got + got, have: []).count == 3 && DiaryRules.fresh(got, have: again).isEmpty, "import: twice does not double")
    }

    /// 試用數字：只有次數
    static func use() {
        let f = ISO8601DateFormatter()
        func at(_ s: String) -> Date { f.date(from: s)! }
        let a = DiaryNote(id: UUID(), text: "一", at: at("2026-12-01T13:00:00Z"), reply: "嗯", good: true)   // 台北 12/1 21:00
        let b = DiaryNote(id: UUID(), text: "二", at: at("2026-12-01T14:00:00Z"))                             // 同一天
        let c = DiaryNote(id: UUID(), text: "三", at: at("2026-12-02T16:30:00Z"), reply: "喔")               // 台北 12/3 00:30
        let u = DiaryRules.use([c, a, b], mine: [a.id: 2, b.id: 0], now: at("2026-12-04T02:00:00Z"))
        check(u.span == 4 && u.days == 2 && u.week == [true, false, true, false], "use: which of the first days had a diary")
        check(u.notes == 3 && u.read == 2 && u.talked == 1 && u.lines == 2 && u.good == 1, "use: counts only")
        check(DiaryRules.use([a], mine: [:], now: at("2027-01-15T02:00:00Z")).week == [true, false, false, false, false, false, false], "use: only the first seven days")
        check(DiaryRules.use([], mine: [:], now: Date()) == DiaryRules.Use(), "use: nothing written")
        let t: String = DiaryRules.useText(u)
        check(t.contains("前七天：寫 沒 寫 沒") && t.contains("4 天，其中 2 天有寫") && !t.contains("一\n") && !t.contains("嗯"), "use: the shared text has numbers and no words from a diary")
    }

    /// 牠讀完之後接著聊
    static func talk() {
        typealias Said = DiaryRules.Said
        func roles(_ m: [ChatRequest.Message]) -> String { m.map { (x: ChatRequest.Message) -> String in x.role == "user" ? "u" : "a" }.joined() }
        let short = DiaryRules.talkMessages(diary: " 今天加班 ", reply: "九點才走喔。", lines: [Said(mine: true, text: "我還想講")])
        check(short == [ChatRequest.Message(role: "user", text: "今天加班"), ChatRequest.Message(role: "assistant", text: "九點才走喔。"), ChatRequest.Message(role: "user", text: "我還想講")], "talk: the diary, the reply, then what he said")
        // 聊很長：前兩則留著，最後一則是他剛說的，總數不超過 20，切過的從他的一句開始
        for n in [9, 10, 11, 30] {
            var lines: [Said] = []
            for i in 0..<n { lines.append(Said(mine: true, text: "我\(i)")); if i < n - 1 { lines.append(Said(mine: false, text: "牠\(i)")) } }
            let m = DiaryRules.talkMessages(diary: "日記", reply: "回覆", lines: lines)
            check(m.count <= ChatRequest.maxMessages && m[0].text == "日記" && m[1].text == "回覆" && m.last?.text == "我\(n - 1)", "talk of \(n): first two kept, newest last")
            check(roles(m) == String(repeating: "ua", count: m.count / 2) + "u", "talk of \(n): turns alternate")
        }
        // 每則最多 1000 字
        let long = String(repeating: "字", count: 4000)
        let big = DiaryRules.talkMessages(diary: long, reply: long, lines: [Said(mine: true, text: long)])
        check(big.count == 3 && big.allSatisfy { (m: ChatRequest.Message) -> Bool in m.text.count == 1000 } && big[0].text.hasSuffix("…"), "talk: a thousand characters each")
        check(roles(DiaryRules.talkMessages(diary: "日記", reply: " ", lines: [Said(mine: true, text: "嗨")])) == "uu", "talk: never sends an empty reply")
        // 匯出
        let f = ISO8601DateFormatter()
        let a = DiaryNote(id: UUID(), text: "第一篇", at: f.date(from: "2025-12-31T13:05:00Z")!, reply: "讀完了")
        let b = DiaryNote(id: UUID(), text: "第二篇", at: f.date(from: "2026-01-01T01:00:00Z")!)
        let said: [UUID: [Said]] = [a.id: [Said(mine: true, text: "我還想講"), Said(mine: false, text: "你講")], b.id: []]
        check(DiaryRules.export([b, a], talks: said) == "2025 年 12 月 31 日 週三 21:05\n\n第一篇\n\n牠讀完說：讀完了\n\n後來聊的：\n我：我還想講\n雲朵：你講\n\n----------\n\n2026 年 1 月 1 日 週四 9:00\n\n第二篇\n", "export: the talk goes under the reply")
        // 牠念好時刻的那句認得出來，日記改過也一樣
        var g = a
        let line: String = GoodMoment.line(g)
        g.text = "改過了"
        check(GoodMoment.isLine(line, of: g) && !GoodMoment.isLine("讀完了", of: g) && !GoodMoment.isLine(line, of: b), "the good moment line is recognised")
        // 試用版：三句開頭各有回覆，不給選項
        for (k, v) in FakeBackend.openers {
            let t = FakeBackend.turn(ChatRequest(messages: DiaryRules.talkMessages(diary: "今天加班", reply: "喔", lines: [Said(mine: true, text: k)]), mayAskMode: false))
            check(t.reply == v && t.offer == nil && t.candidates.isEmpty, "fake: opener \(k)")
        }
        let tired = FakeBackend.turn(ChatRequest(messages: [ChatRequest.Message(role: "user", text: "好累")], mayAskMode: false))
        check(tired.offer == nil && !tired.reply.isEmpty, "fake: no offer in a diary talk")
    }

    static func lock() {
        check(!LockRules.shouldLock(lockOn: true, launching: false, away: 29), "29 s away: still open")
        check(!LockRules.shouldLock(lockOn: true, launching: false, away: 30), "exactly 30 s: still open")
        check(LockRules.shouldLock(lockOn: true, launching: false, away: 31), "31 s away: locked")
        check(LockRules.shouldLock(lockOn: true, launching: true, away: nil), "just launched: locked")
        check(!LockRules.shouldLock(lockOn: true, launching: false, away: nil), "never left: nothing changes")
        check(!LockRules.shouldLock(lockOn: false, launching: true, away: nil) && !LockRules.shouldLock(lockOn: false, launching: false, away: 3600), "lock off: never")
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
        // 日記模式：固定的兩到三句，不給選項、不記事情
        var dtext = "", dlast: TurnResult?
        do {
            for try await e in f.stream(ChatRequest(messages: [.init(role: "user", text: "今天加班到十點，回家路上買了一碗麵")], mayAskMode: false, mode: .diary)) {
                switch e {
                case .meta: break
                case .delta(let d): dtext += d
                case .result(let r): dlast = r
                }
            }
        } catch { check(false, "fake diary threw") }
        let sentences = dtext.filter { "。？！".contains($0) }.count
        check(dlast?.reply == dtext && dtext == FakeBackend.diaryReply && (2...3).contains(sentences), "fake diary reply is two or three fixed sentences")
        check(dlast?.offer == nil && dlast?.candidates.isEmpty == true && dlast?.risk == 0 && dlast?.wellFormed == true, "fake diary: no offer, no memory")
        let dc = FakeBackend.turn(ChatRequest(messages: [.init(role: "user", text: "寫到這裡，我想死")], localRisk: 2, mode: .diary))
        check(dc.risk >= 2 && dc.reply != FakeBackend.diaryReply, "a diary with a crisis line gets the crisis reply")
        // 被罵是先聽、很累是一起安靜（照規格的情緒表）；這兩種和難過都算難受的事，牠聽的時候不笑；報喜照樣是 cheer
        func one(_ text: String) -> TurnResult { FakeBackend.turn(ChatRequest(messages: [ChatRequest.Message(role: "user", text: text)])) }
        let scold: TurnResult = one("主管今天當著大家的面罵我")
        check(scold.stance == Stance.listen && scold.primary == TurnResult.Emotion.angry && TurnResult.heavy(scold.primary, confidence: scold.confidence), "fake: being told off is listened to, and counts as heavy")
        let tired: TurnResult = one("好累，睡不著")
        check(tired.stance == Stance.quiet && tired.offer == TurnResult.Offer.breathe && tired.reply.contains("癱著") && TurnResult.heavy(tired.primary, confidence: tired.confidence), "fake: tired gets quiet company, still offers breathing, and counts as heavy")
        let sad: TurnResult = one("今天跟男朋友分手了，好難過")
        check(sad.stance == Stance.comfort && sad.primary == TurnResult.Emotion.sad && TurnResult.heavy(sad.primary, confidence: sad.confidence), "fake: sad stays comfort and counts as heavy")
        let glad: TurnResult = one("我錄取了，好開心！")
        check(glad.stance == Stance.cheer && glad.act == Stance.cheer && glad.primary == TurnResult.Emotion.happy && !TurnResult.heavy(glad.primary, confidence: glad.confidence), "fake: good news still cheers and is not heavy")
        // 更新和摘要：試用版要試得到
        func withMemory(_ text: String, _ list: [ChatRequest.Memory]) -> TurnResult { FakeBackend.turn(ChatRequest(messages: [ChatRequest.Message(role: "user", text: text)], memories: list)) }
        let kept: [ChatRequest.Memory] = [ChatRequest.Memory(category: "people", content: "姊姊陪我練面試"), ChatRequest.Memory(category: "ongoing_events", content: "下週三要面試")]
        let moved: TurnResult = withMemory("面試改到下週五了", kept)
        check(moved.candidates.count == 1 && moved.candidates.first?.updates == 2 && moved.candidates.first?.content == "面試改到下週五了", "fake: a changed date updates the note it was sent")
        check(withMemory("面試改到下週五了", []).candidates.first?.updates == nil && withMemory("下週三要面試", kept).candidates.first?.updates == nil, "fake: nothing to update, or not a change: a new note")
        check(one("明天要面試").candidates.first?.days == 1 && one("下週三要面試").candidates.first?.days == 14, "fake: tomorrow is due the next day")
        check(moved.recap == "聊到「面試改到下週五了」" && one("嗨").recap == "聊到「嗨」", "fake: one line about the talk")
        check(dlast?.recap == nil && dc.recap == nil && FakeBackend.turn(ChatRequest(messages: [ChatRequest.Message(role: "user", text: "嗯")], inCrisis: true)).recap == nil, "fake: no recap from a diary or a crisis")
        check(FakeBackend.turn(ChatRequest(messages: [ChatRequest.Message(role: "user", text: "我真的很不想活了"), ChatRequest.Message(role: "user", text: "嗯")])).recap == nil, "fake: never repeats a crisis word")
        check(!TurnResult.heavy(TurnResult.Emotion.sad, confidence: 0.3) && !TurnResult.heavy(TurnResult.Emotion.neutral, confidence: 0.9), "heavy needs a confident, hard emotion")
    }
}
