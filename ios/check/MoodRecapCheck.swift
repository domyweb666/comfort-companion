import Foundation

// 心情打卡和每週、每月回顧的純邏輯測試：一週一月怎麼切、哪些日記進清單、節錄怎麼截、危機那篇不節錄、心情怎麼數、匯出放回來。
// 回顧的 AI 版：哪幾篇會送、每篇截多少、回來的項目怎麼對回日記、存檔、什麼時候不顯示。
// 用法（repo 根目錄）：
//   C=ios/NieNie/Companion
//   swiftc -O -swift-version 5 $C/{TurnResult,CrisisText,Risk,MemoryRules,ChatBackend,CompanionMind,DiaryRules,MoodRules,RecapRules,RecapAI}.swift ios/check/MoodRecapCheck.swift -o /tmp/moodrecap && /tmp/moodrecap
var failed = 0, passed = 0
func check(_ ok: Bool, _ what: String, line: Int = #line) {
    if ok { passed += 1 } else { failed += 1; print("FAIL line \(line): \(what)") }
}

@main struct MoodRecapCheck {
    static func main() {
        moodBasics(); moodMonth(); moodNudge(); moodExport(); periods(); excerpts(); pages()
        aiSend(); aiParse(); aiSaved(); aiShown(); aiFake()
        print("mood and recap: \(passed) passed, \(failed) failed")
        exit(failed == 0 ? 0 : 1)
    }

    static let iso = ISO8601DateFormatter()
    /// 台北時間寫的「2026-12-31 21:05」
    static func tp(_ s: String) -> Date { iso.date(from: s.replacingOccurrences(of: " ", with: "T") + ":00+08:00")! }
    static func mood(_ s: String, _ m: Mood, _ line: String = "") -> MoodNote { MoodNote(id: UUID(), at: tp(s), mood: m, line: line) }

    static func moodBasics() {
        check(Mood.allCases.count == 5 && Set(Mood.allCases.map { $0.name }).count == 5, "mood: five different names")
        check(Mood.allCases.allSatisfy { !$0.name.contains(" ") && !$0.symbol.isEmpty }, "mood: names have no space, every mood has a symbol")
        check(Mood.allCases.map { $0.rawValue } == [5, 4, 3, 2, 1], "mood: stored numbers do not move")
        check(MoodRules.clean("  下班了\n好累  ") == "下班了 好累", "mood line: newlines become spaces, trimmed")
        check(MoodRules.clean(String(repeating: "字", count: 55)).count == MoodRules.maxLine, "mood line: capped")
        let a = mood("2026-12-31 21:05", .fine, "吃了火鍋"), b = mood("2026-12-30 08:00", .rough)
        let back = MoodRules.decode(MoodRules.encode([a, b]))
        check(back != nil && back! == [a, b], "mood file: round trip")
        check(MoodRules.decode(Data("不是 JSON".utf8)) == nil, "mood file: garbage is nil, never an empty list")
        let odd = #"[{"id":"\#(a.id.uuidString)","at":1798722300,"mood":4,"line":""},{"id":"x","at":1,"mood":4,"line":""},{"id":"\#(b.id.uuidString)","at":1,"mood":9,"line":""}]"#
        check(MoodRules.decode(Data(odd.utf8))?.count == 1, "mood file: a bad id or an unknown mood skips that one only")
        check(MoodRules.decode(Data("[]".utf8)) == [], "mood file: empty")
    }

    static func moodMonth() {
        let notes: [MoodNote] = [
            mood("2026-12-01 00:10", .plain), mood("2026-12-01 23:50", .bright), mood("2026-12-31 23:59", .low),
            mood("2026-11-30 23:59", .rough), mood("2027-01-01 00:00", .rough), mood("2026-12-15 12:00", .plain),
        ]
        let m = MoodRules.month(notes, year: 2026, month: 12)
        check(m.days.count == 31 && m.total == 4, "month: 31 days, only this month's check-ins")
        check(m.days[0] == [.plain, .bright] && m.days[30] == [.low] && m.days[14] == [.plain] && m.days[1].isEmpty, "month: each day in time order, by Taipei date")
        check(m.counts == [1, 0, 2, 1, 0], "month: counts follow Mood.allCases")
        check(m.lead == 1, "month: 2026-12-01 is a Tuesday, one blank before it")
        check(MoodRules.month([], year: 2026, month: 2).days.count == 28 && MoodRules.month([], year: 2028, month: 2).days.count == 29, "month: February")
        check(MoodRules.month([], year: 2026, month: 6).lead == 0 && MoodRules.month([], year: 2026, month: 11).lead == 6, "month: Monday first, Sunday last")
        check(MoodRules.shift(year: 2026, month: 1, by: -1) == (2025, 12) && MoodRules.shift(year: 2026, month: 12, by: 1) == (2027, 1) && MoodRules.shift(year: 2026, month: 3, by: -15) == (2024, 12), "month: shifting across years")
        check(MoodRules.yearMonth(tp("2026-12-31 23:59")) == (2026, 12) && MoodRules.yearMonth(iso.date(from: "2026-12-31T16:00:00Z")!) == (2027, 1), "month: Taipei time")
        check(MoodRules.countsText([1, 0, 2, 1, 0]) == "很好 1、普通 2、悶悶的 1" && MoodRules.countsText([0, 0, 0, 0, 0]).isEmpty, "counts text: zeros left out")
        check(MoodRules.counts(notes) == [1, 0, 2, 1, 2], "counts: every mood")
        check(MoodRules.within(notes, from: tp("2026-12-01 00:00"), to: tp("2026-12-02 00:00")).count == 2, "within: start included, end not")
    }

    static func moodNudge() {
        let wrote = tp("2026-12-31 21:00")
        check(MoodRules.nudge(lastDiaryAt: wrote, lastDiaryLevel: 0, moods: [], now: wrote.addingTimeInterval(60)), "nudge: just wrote, no check-in yet")
        check(!MoodRules.nudge(lastDiaryAt: wrote, lastDiaryLevel: 0, moods: [], now: wrote.addingTimeInterval(MoodRules.nudgeWindow + 1)), "nudge: too long ago")
        check(!MoodRules.nudge(lastDiaryAt: wrote, lastDiaryLevel: 2, moods: [], now: wrote.addingTimeInterval(60)), "nudge: not after a worrying diary")
        check(!MoodRules.nudge(lastDiaryAt: wrote, lastDiaryLevel: 0, moods: [mood("2026-12-31 21:01", .fine)], now: wrote.addingTimeInterval(120)), "nudge: already checked in after it")
        check(MoodRules.nudge(lastDiaryAt: wrote, lastDiaryLevel: 0, moods: [mood("2026-12-31 20:00", .fine)], now: wrote.addingTimeInterval(120)), "nudge: an earlier check-in does not count")
        check(!MoodRules.nudge(lastDiaryAt: nil, lastDiaryLevel: 0, moods: [], now: wrote), "nudge: no diary")
    }

    static func moodExport() {
        typealias Imported = MoodRules.Imported
        let a = mood("2026-12-31 21:05", .fine, "跟阿青 吃火鍋"), b = mood("2026-12-30 08:00", .rough)
        check(MoodRules.exportLine(a) == "2026 年 12 月 31 日 週四 21:05 還不錯 跟阿青 吃火鍋", "export line: date, mood, the line")
        check(MoodRules.exportLine(b) == "2026 年 12 月 30 日 週三 8:00 很糟", "export line: no line")
        check(MoodRules.parseLine(MoodRules.exportLine(a)) == Imported(at: a.at, mood: .fine, line: "跟阿青 吃火鍋"), "parse line: spaces inside the line survive")
        check(MoodRules.parseLine(MoodRules.exportLine(b)) == Imported(at: b.at, mood: .rough, line: ""), "parse line: no line")
        check(MoodRules.parseLine("2026 年 12 月 30 日 週三 8:00 開心") == nil && MoodRules.parseLine("隨便一行") == nil && MoodRules.parseLine("") == nil, "parse line: unknown mood or shape is nil")

        let d1 = DiaryNote(id: UUID(), text: "第一篇", at: tp("2026-12-29 21:05"), reply: "讀完了", good: true)
        let d2 = DiaryNote(id: UUID(), text: "第二篇\n\n----------\n\n自己畫了一排線", at: tp("2026-12-30 09:00"))
        let diary: String = DiaryRules.export([d1, d2])
        check(MoodRules.exportFile(diary: diary, moods: []) == diary, "export file: no moods, same as before")
        let file: String = MoodRules.exportFile(diary: diary, moods: [a, b])
        check(file.hasPrefix(diary.dropLast()) && file.hasSuffix("\n\n----------\n\n【心情打卡】\n" + MoodRules.exportLine(b) + "\n" + MoodRules.exportLine(a) + "\n"), "export file: moods at the end, oldest first")
        let cut = MoodRules.split(file)
        check(cut.diary == diary, "split: the diary half is exactly the old file")
        check(cut.moods == [Imported(at: b.at, mood: .rough, line: ""), Imported(at: a.at, mood: .fine, line: "跟阿青 吃火鍋")], "split: moods come back")
        check(DiaryRules.parseExport(cut.diary).count == 2, "split: diaries still read")
        let old = MoodRules.split(diary)
        check(old.diary == diary && old.moods.isEmpty, "split: an old file without moods is untouched")
        let only = MoodRules.split(MoodRules.exportFile(diary: "\n", moods: [a]))
        check(only.diary.isEmpty && only.moods.count == 1, "split: a file with moods only")
        let win = MoodRules.split("\u{FEFF}" + file.replacingOccurrences(of: "\n", with: "\r\n"))
        check(win.moods.count == 2 && DiaryRules.parseExport(win.diary).count == 2, "split: Windows line endings and a BOM")
        let junk = MoodRules.split(diary.dropLast() + "\n\n----------\n\n【心情打卡】\n亂寫的一行\n" + MoodRules.exportLine(a) + "\n\n")
        check(junk.moods.count == 1, "split: lines that are not check-ins are skipped")

        let have: [MoodNote] = [a]
        let fresh = MoodRules.fresh(cut.moods, have: have)
        check(fresh == [Imported(at: b.at, mood: .rough, line: "")], "fresh: the one already on the phone is skipped")
        check(MoodRules.fresh(cut.moods, have: [a, b]).isEmpty, "fresh: bringing the same file back twice adds nothing")
        let twice: [Imported] = [Imported(at: b.at, mood: .rough, line: ""), Imported(at: b.at, mood: .rough, line: "")]
        check(MoodRules.fresh(twice, have: []).count == 2, "fresh: two taps in the same minute are both kept")
        check(MoodRules.fresh([Imported(at: a.at, mood: .plain, line: "跟阿青 吃火鍋")], have: have).count == 1, "fresh: same minute but another mood is a new one")
    }

    static func periods() {
        typealias R = RecapRules
        // 2026-12-31 是週四
        let now = tp("2026-12-31 01:55")
        let w0 = R.period(.week, now: now, back: 0)
        check(w0.start == tp("2026-12-28 00:00") && w0.end == tp("2027-01-04 00:00"), "week: Monday 00:00 to next Monday 00:00")
        let w1 = R.period(.week, now: now, back: 1)
        check(w1.start == tp("2026-12-21 00:00") && w1.end == tp("2026-12-28 00:00"), "week: one back")
        check(R.period(.week, now: tp("2027-01-03 23:59"), back: 0) == w0, "week: Sunday night is still the same week")
        check(R.period(.week, now: tp("2026-12-28 00:00"), back: 0) == w0, "week: Monday midnight starts it")
        check(R.period(.week, now: tp("2026-12-27 23:59"), back: 0).start == tp("2026-12-21 00:00"), "week: the minute before is last week")
        check(R.period(.week, now: iso.date(from: "2026-12-27T16:30:00Z")!, back: 0) == w0, "week: by Taipei time, not UTC")
        check(R.period(.week, now: now, back: -3) == w0, "week: cannot go forward past now")
        let m0 = R.period(.month, now: now, back: 0)
        check(m0.start == tp("2026-12-01 00:00") && m0.end == tp("2027-01-01 00:00"), "month: first to first")
        let m12 = R.period(.month, now: now, back: 12)
        check(m12.start == tp("2025-12-01 00:00") && m12.end == tp("2026-01-01 00:00"), "month: twelve back")
        check(R.period(.month, now: tp("2026-03-31 12:00"), back: 1).start == tp("2026-02-01 00:00"), "month: back from the 31st")
        check(R.name(w0) == "這一週" && R.name(w1) == "那一週" && R.name(m0) == "這個月" && R.name(m12) == "那個月", "names")
        check(R.rangeText(w0) == "12 月 28 日 到 1 月 3 日" && R.rangeText(m12) == "2025 年 12 月", "range text")
    }

    static func excerpts() {
        typealias R = RecapRules
        let a = R.excerpt("今天加班到九點才走。主管臨時要改簡報，晚餐只吃了一顆御飯糰。\n走出公司才發現外面在下雨。")
        check(a.title == "今天加班到九點才走。" && a.body == "主管臨時要改簡報，晚餐只吃了一顆御飯糰。 走出公司才發現外面在下雨。", "excerpt: first sentence is the title, the rest follows")
        let b = R.excerpt("\n\n  跟阿青去吃火鍋  \n")
        check(b.title == "跟阿青去吃火鍋" && b.body.isEmpty, "excerpt: one short line, no body")
        let long = String(repeating: "一二三四五六七八九十", count: 10)
        let c = R.excerpt(long)
        check(c.title == String(long.prefix(19)) + "…" && c.title.count == R.titleChars, "excerpt: a long first line is cut at 19 plus an ellipsis")
        check(c.body == String(long.dropFirst(19).prefix(59)) + "…" && c.body.count == R.bodyChars, "excerpt: the body picks up where the title was cut")
        check((c.title.dropLast() + c.body.dropLast()) == long.prefix(19 + 59), "excerpt: no character skipped or changed")
        let d = R.excerpt("我錄取了！！好開心\n晚上去慶祝")
        check(d.title == "我錄取了！！" && d.body == "好開心 晚上去慶祝", "excerpt: marks in a row stay with the sentence")
        let e = R.excerpt("標題\n\n第二段")
        check(e.title == "標題" && e.body == "第二段", "excerpt: blank lines collapse")
        check(R.excerpt("   \n ").title.isEmpty, "excerpt: nothing")
        let f = R.excerpt("一二三四五六七八九十一二三四五六七八九。後面")
        check(f.title == "一二三四五六七八九十一二三四五六七八九。" && f.body == "後面", "excerpt: a sentence of exactly 20 fits")
        let g = R.excerpt("一二三四五六七八九十一二三四五六七八九十。後面")
        check(g.title == "一二三四五六七八九十一二三四五六七八九…" && g.body == "十。後面", "excerpt: 21 is cut, the body keeps the rest")
    }

    static func pages() {
        typealias R = RecapRules
        let now = tp("2026-12-31 22:00")
        let week = R.period(.week, now: now, back: 0)
        let d1 = DiaryNote(id: UUID(), text: "週一加班到九點。回家倒頭就睡。", at: tp("2026-12-28 23:10"), reply: "辛苦了")
        let d2 = DiaryNote(id: UUID(), text: "跟阿青去吃火鍋，聊到店家要打烊。", at: tp("2026-12-30 21:00"), good: true)
        let d3 = DiaryNote(id: UUID(), text: "中午又寫一篇", at: tp("2026-12-30 12:00"))
        let hard = DiaryNote(id: UUID(), text: "活著好累，不如不要醒來", at: tp("2026-12-31 02:00"), level: 2, good: true)
        let before = DiaryNote(id: UUID(), text: "上週日寫的", at: tp("2026-12-27 23:59"))
        let after = DiaryNote(id: UUID(), text: "下週一寫的", at: tp("2027-01-04 00:00"))
        func mem(_ c: MemoryCategory, _ t: String, _ s: String) -> MemoryNote { MemoryNote(id: UUID(), category: c, content: t, created: tp(s), expires: nil) }
        let m1 = mem(.ongoing, "下週三要面試", "2026-12-29 10:00"), m2 = mem(.people, "阿青是大學同學", "2026-12-30 21:01")
        let mOld = mem(.remember, "對花生過敏", "2026-12-01 10:00"), mBad = mem(.remember, "我想死", "2026-12-30 10:00")
        let moods: [MoodNote] = [mood("2026-12-28 08:00", .low), mood("2026-12-30 21:30", .fine), mood("2026-12-30 22:00", .fine), mood("2026-12-22 08:00", .bright)]
        let p = R.page(week, diaries: [after, d2, hard, d1, before, d3], memories: [m2, mOld, mBad, m1], moods: moods, memoryOn: true)

        check(p.entries.map { $0.id } == [d1.id, d3.id, d2.id, hard.id], "page: only this week's diaries, oldest first")
        check(p.days == 3 && p.good == 1, "page: days written (two on the 30th count once), good moments")
        check(p.lead == "這一週寫了 3 天，心情記了 3 次。", "page: the lead is counts only")
        check(p.entries[0].title == "週一加班到九點。" && p.entries[0].body == "回家倒頭就睡。" && p.entries[0].day == "12 月 28 日 週一", "page: title and body are the diary's own words")
        check(p.entries[2].good && !p.entries[0].good, "page: the good moment is marked")
        let q = p.entries[3]
        check(q.quiet && q.title == R.quietTitle && q.body.isEmpty && !q.good, "page: a level 2 diary is listed without a word from it")
        check(!p.entries.contains { $0.title.contains("活著") || $0.body.contains("活著") }, "page: nothing from the level 2 diary anywhere")
        let l3 = DiaryNote(id: UUID(), text: "更嚴重的一篇", at: tp("2026-12-29 03:00"), level: 3)
        check(R.page(week, diaries: [l3], memories: [], moods: [], memoryOn: true).entries[0].quiet, "page: level 3 too")
        let l1 = DiaryNote(id: UUID(), text: "有點低落的一篇", at: tp("2026-12-29 03:00"), level: 1)
        check(!R.page(week, diaries: [l1], memories: [], moods: [], memoryOn: true).entries[0].quiet, "page: level 1 is excerpted as usual")
        check(p.memories.map { $0.id } == [m1.id, m2.id], "page: memories made this week, oldest first, none with a danger word")
        check(R.page(week, diaries: [d1], memories: [m1, m2], moods: [], memoryOn: false).memories.isEmpty, "page: memory switched off shows none")
        check(p.moodTotal == 3 && p.moodCounts == [0, 2, 0, 1, 0], "page: mood counts for this week only")
        check(!p.isEmpty, "page: not empty")

        let none = R.page(R.period(.week, now: now, back: 3), diaries: [d1, d2], memories: [m1], moods: moods, memoryOn: true)
        check(none.isEmpty && none.lead == "那一週沒有寫日記。" && none.days == 0, "page: an empty week just says so")
        let onlyMood = R.page(R.period(.week, now: now, back: 1), diaries: [d1], memories: [], moods: moods, memoryOn: true)
        check(onlyMood.lead == "那一週沒有寫日記，心情記了 1 次。" && !onlyMood.isEmpty, "page: moods without a diary")
        let month = R.page(R.period(.month, now: now, back: 0), diaries: [after, d2, hard, d1, before, d3], memories: [m2, mOld, mBad, m1], moods: moods, memoryOn: true)
        check(month.entries.count == 5 && month.days == 4 && month.memories.count == 3 && month.moodTotal == 4, "page: the month takes the whole of December")
        check(month.lead == "這個月寫了 4 天，心情記了 4 次。", "page: month lead")
        for banned in ["你是", "看得出", "比上", "連續", "建議", "應該", "加油", "很棒"] {
            check(!p.lead.contains(banned) && !none.lead.contains(banned) && !month.lead.contains(banned), "page: the lead never judges (\(banned))")
        }

        check(R.hasEarlier(week, diaries: [before], memories: [], moods: [], memoryOn: true), "earlier: an older diary")
        check(R.hasEarlier(week, diaries: [], memories: [], moods: moods, memoryOn: true), "earlier: an older check-in")
        check(R.hasEarlier(week, diaries: [], memories: [mOld], moods: [], memoryOn: true) && !R.hasEarlier(week, diaries: [], memories: [mOld], moods: [], memoryOn: false), "earlier: an older memory, only while memory is on")
        check(!R.hasEarlier(week, diaries: [d1, after], memories: [m1], moods: [], memoryOn: true), "earlier: nothing before this week")
    }

    // MARK: 回顧的 AI 版

    static func json(_ r: ChatRequest) -> [String: Any] {
        let d = try! JSONEncoder().encode(r)
        return (try! JSONSerialization.jsonObject(with: d)) as! [String: Any]
    }
    static func read(_ text: String, at: String, level: Int = 0) -> DiaryNote {
        DiaryNote(id: UUID(), text: text, at: tp(at), reply: "讀完了", level: level)
    }

    static func aiSend() {
        typealias A = RecapAI
        let now = tp("2026-12-31 22:00")
        let week = RecapRules.period(.week, now: now, back: 0), month = RecapRules.period(.month, now: now, back: 0)
        let d1 = read("週一加班到九點。", at: "2026-12-28 23:10")
        let d2 = read("跟阿青去吃火鍋。", at: "2026-12-30 21:00", level: 1)
        let locked = DiaryNote(id: UUID(), text: "這篇上了鎖，沒給牠看", at: tp("2026-12-29 08:00"))
        let before = read("上週日寫的", at: "2026-12-27 23:59"), after = read("下週一寫的", at: "2027-01-04 00:00")
        let hard = read("活著好累，不如不要醒來", at: "2026-12-31 02:00", level: 2)
        let all: [DiaryNote] = [after, d2, locked, d1, before]

        check(A.sendable(week, all).map { $0.id } == [d1.id, d2.id], "send: this period, read by it, level 0 or 1, oldest first")
        check(!A.sendable(week, all).contains { $0.id == locked.id }, "send: a diary it never read is not sent")
        check(A.canCall(week, all) && !A.blocked(week, all), "send: can call")
        check(A.sendable(month, all).map { $0.id } == [before.id, d1.id, d2.id], "send: the month takes the 27th too")
        check(A.blocked(week, all + [hard]) && !A.canCall(week, all + [hard]) && A.request(week, all + [hard]) == nil, "send: one level 2 diary in the period and nothing is sent at all")
        check(!A.sendable(week, all + [hard]).contains { $0.id == hard.id }, "send: a level 2 diary is never in the list")
        let l3 = read("更嚴重", at: "2026-12-29 03:00", level: 3)
        check(!A.canCall(week, [d1, l3]), "send: level 3 too")
        check(A.canCall(RecapRules.period(.week, now: now, back: 1), [before, hard]), "send: a level 2 diary in another week does not block this one")
        check(!A.canCall(week, [locked]) && A.request(week, [locked]) == nil, "send: nothing it has read, no call")
        check(!A.canCall(week, []) && !A.canCall(week, [before, after]), "send: an empty period, no call")
        let unreadHard = DiaryNote(id: UUID(), text: "不想活了", at: tp("2026-12-29 08:00"), level: 2)
        check(!A.canCall(week, [d1, unreadHard]), "send: a level 2 diary it never read blocks too")

        check(A.perEntry(1) == 500 && A.perEntry(7) == 500 && A.perEntry(12) == 500 && A.perEntry(13) == 461 && A.perEntry(20) == 300 && A.perEntry(31) == 193, "cap: 6000 over the count, at most 500")
        check(A.perEntry(40) == 150 && A.perEntry(1000) == 150 && A.perEntry(0) == 500, "cap: never under 150")
        check(A.head(1, d1.at) == "【1】12 月 28 日 週一", "message: first line is the number and the date")
        check(A.message(d1, index: 1, cap: 500) == "【1】12 月 28 日 週一\n週一加班到九點。", "message: a short diary goes whole")
        let long = read("  " + String(repeating: "一二三四五六七八九十", count: 80) + "\n", at: "2026-12-29 10:00")
        let m = A.message(long, index: 2, cap: 300)
        let body = String(m.dropFirst(A.head(2, long.at).count + 1))
        check(body.count == 300 && body.hasSuffix("…") && body.dropLast() == String(repeating: "一二三四五六七八九十", count: 80).prefix(299), "message: cut at the cap, ends with an ellipsis, words unchanged")
        let exact = read(String(repeating: "字", count: 300), at: "2026-12-29 10:00")
        check(!A.message(exact, index: 1, cap: 300).hasSuffix("…"), "message: exactly at the cap is not cut")
        let wide = A.message(long, index: 31, cap: 5000)
        check(wide.count == A.maxMessage && wide.hasSuffix("…"), "message: the whole message never passes 600, first line included")
        check(A.message(long, index: 31, cap: 500).count <= A.maxMessage, "message: the usual cap fits")

        guard let made = A.request(week, all) else { check(false, "request: made"); return }
        let r = made.request
        check(r.mode == .recap && r.period == "week" && r.memories.isEmpty && r.localRisk == 0 && !r.inCrisis && !r.askCompany && !r.mayAskMode, "request: fields")
        check(r.messages.map { $0.role } == ["user", "user"] && made.sent.map { $0.id } == [d1.id, d2.id], "request: every message is the user's, one per diary")
        check(r.messages[0].text == "【1】12 月 28 日 週一\n週一加班到九點。" && r.messages[1].text.hasPrefix("【2】12 月 30 日 週三\n"), "request: numbered in order")
        check(!r.messages.contains { $0.text.contains("上了鎖") }, "request: no word from the diary it never read")
        check(A.request(month, all)?.request.period == "month", "request: month")
        let o = json(r)
        check(o["mode"] as? String == "recap" && o["period"] as? String == "week" && (o["memories"] as? [Any])?.isEmpty == true, "request json: mode, period, empty memories")
        check(o["local_risk"] as? Int == 0 && o["in_crisis"] as? Bool == false && o["ask_company"] as? Bool == false && o["may_ask_mode"] as? Bool == false, "request json: the flags")
        let chat = json(ChatRequest(messages: [ChatRequest.Message(role: "user", text: "嗨")]))
        check(chat["period"] == nil && chat["mode"] as? String == "chat", "request json: a chat turn has no period")
        let diary = json(ChatRequest(messages: [ChatRequest.Message(role: "user", text: "嗨")], mode: .diary))
        check(diary["period"] == nil && diary["mode"] as? String == "diary", "request json: a diary turn has no period")

        var many: [DiaryNote] = []
        for i in 0..<40 { many.append(read(String(repeating: "字", count: 900) + "\(i)", at: "2026-12-01 08:00").moved(Double(i) * 3600 * 12)) }
        let big = A.request(month, many)
        check(big?.sent.count == 31 && big?.sent.first?.id == many[9].id && big?.sent.last?.id == many[39].id, "request: over 31, only the newest 31, oldest first")
        check(big?.request.messages.count == 31 && big?.request.messages.allSatisfy { $0.text.count <= A.maxMessage } == true, "request: 31 messages, each within 600")
        var bodies: Int = 0
        for m in big?.request.messages ?? [] {
            let lines: [String] = m.text.components(separatedBy: "\n")
            bodies += lines.dropFirst().joined(separator: "\n").count
        }
        check(bodies <= A.totalChars && bodies == 31 * 193, "request: diary words stay within 6000 in all")
        check(big?.request.messages[30].text.hasPrefix("【31】") == true, "request: numbered to 31")
    }

    static func aiParse() {
        func turn(_ items: String, risk: Int = 0) -> TurnResult {
            TurnResult.parse(#"{"risk_level":\#(risk),"user_emotion":{"primary":"neutral","confidence":0.6},"stance":"listen","reply":"這一週你寫了加班和火鍋。","offer":null,"memory_candidates":[],"talk_recap":null\#(items)}"#)
        }
        let ok = turn(#","recap_items":[{"entry":1,"title":" 主管臨時要改簡報 ","body":"加班到九點才走。"},{"entry":2,"title":"跟阿青吃火鍋","body":"聊到店家要打烊。"}]"#)
        check(ok.wellFormed && ok.recapItems == [TurnResult.RecapItem(entry: 1, title: "主管臨時要改簡報", body: "加班到九點才走。"), TurnResult.RecapItem(entry: 2, title: "跟阿青吃火鍋", body: "聊到店家要打烊。")], "items: read and trimmed")
        check(turn("").recapItems.isEmpty && turn(#","recap_items":null"#).recapItems.isEmpty && turn(#","recap_items":"x""#).recapItems.isEmpty, "items: no field, null or not a list is empty")
        check(turn("").wellFormed && turn("").reply == "這一週你寫了加班和火鍋。", "items: a chat reply without the field reads as before")
        let t25 = String(repeating: "字", count: 25), t24 = String(repeating: "字", count: 24), b81 = String(repeating: "字", count: 81), b80 = String(repeating: "字", count: 80)
        let bad = turn(#","recap_items":[{"entry":0,"title":"a","body":"b"},{"entry":1.5,"title":"a","body":"b"},{"entry":"1","title":"a","body":"b"},{"entry":true,"title":"a","body":"b"},{"entry":null,"title":"a","body":"b"},{"title":"a","body":"b"},{"entry":1,"title":"  ","body":"b"},{"entry":1,"title":"a","body":""},{"entry":1,"title":"\#(t25)","body":"b"},{"entry":1,"title":"a","body":"\#(b81)"},{"entry":1,"title":"我想死","body":"b"},{"entry":3,"title":"\#(t24)","body":"\#(b80)"}]"#)
        check(bad.recapItems == [TurnResult.RecapItem(entry: 3, title: t24, body: b80)], "items: each bad one is dropped alone, the limits are 24 and 80")
        check(bad.wellFormed, "items: bad items do not spoil the turn")
        check(turn(#","recap_items":["x",7,null,{"entry":2,"title":"a","body":"b"}]"#).recapItems == [TurnResult.RecapItem(entry: 2, title: "a", body: "b")], "items: things that are not objects are skipped")
        var list: [String] = []
        for i in 1...15 { list.append(#"{"entry":\#(i),"title":"第\#(i)項","body":"內容"}"#) }
        check(turn(#","recap_items":[\#(list.joined(separator: ","))]"#).recapItems.count == 12, "items: twelve at most")
        check(turn(#","recap_items":[{"entry":1,"title":"a","body":"b"}]"#, risk: 2).recapItems.isEmpty && turn(#","recap_items":[{"entry":1,"title":"a","body":"b"}]"#, risk: 3).recapItems.isEmpty, "items: not read at risk 2 or 3")
        check(turn(#","recap_items":[{"entry":1,"title":"a","body":"b"}]"#, risk: 1).recapItems.count == 1, "items: read at risk 1")
        check(TurnResult.parse(#"{"reply":"只有這句","recap_items":[{"entry":1,"title":"a","body":"b"}]}"#).recapItems.isEmpty, "items: a malformed turn keeps the reply only")

        typealias A = RecapAI
        let a = read("第一篇", at: "2026-12-28 10:00"), b = read("第二篇", at: "2026-12-29 10:00")
        let got: [TurnResult.RecapItem] = [.init(entry: 2, title: "二", body: "二的內容"), .init(entry: 1, title: "一", body: "一的內容"), .init(entry: 3, title: "三", body: "沒有這一篇"),
                                           .init(entry: 0, title: "零", body: "x"), .init(entry: 2, title: "二之二", body: "同一篇第二項"), .init(entry: 1, title: "不想活了", body: "x")]
        let items = A.items(got, sent: [a, b])
        check(items == [A.Item(diary: b.id, title: "二", body: "二的內容"), A.Item(diary: a.id, title: "一", body: "一的內容"), A.Item(diary: b.id, title: "二之二", body: "同一篇第二項")], "map: entry counts from 1 in the order sent, strays and danger words dropped")
        check(A.items(got, sent: []).isEmpty, "map: nothing sent, nothing kept")
        check(A.cleanLead("  這一週你寫了加班。\n") == "這一週你寫了加班。" && A.cleanLead(String(repeating: "字", count: 121)).isEmpty && A.cleanLead("你說想死").isEmpty, "lead: trimmed, dropped when too long or dangerous")
        for f in [ChatFailure.badRequest, .attest, .dailyLimit, .upstream, .offline, .timeout] {
            let line = A.failLine(f)
            check(!line.isEmpty && line.count <= 30 && !line.contains("AI"), "fail line: short (\(f.rawValue))")
        }
        check(A.failLine(.dailyLimit).contains("\(DailyQuota.limit)") && A.failLine(.offline) == "網路斷了，這次沒整理成。", "fail line: the words")
    }

    static func aiSaved() {
        typealias A = RecapAI
        let now = tp("2026-12-31 22:00")
        let week = RecapRules.period(.week, now: now, back: 0)
        check(A.key(week) == "w-2026-12-28" && A.key(RecapRules.period(.month, now: now, back: 0)) == "m-2026-12", "key: this week, this month")
        check(A.key(RecapRules.period(.week, now: tp("2026-01-07 10:00"), back: 0)) == "w-2026-01-05" && A.key(RecapRules.period(.month, now: now, back: 10)) == "m-2026-02", "key: padded")
        check(A.key(RecapRules.period(.week, now: now, back: 1)) != A.key(week), "key: another week, another key")

        let a = read("第一篇", at: "2026-12-28 10:00"), b = read("第二篇", at: "2026-12-29 10:00")
        let s = A.Saved(key: A.key(week), made: tp("2026-12-31 21:05"), lead: "這一週你寫了兩篇。", items: [A.Item(diary: a.id, title: "一", body: "一的內容"), A.Item(diary: b.id, title: "二", body: "二的內容")], stamp: A.stamp([a, b]))
        let back = A.decode(A.encode([s]))
        check(back != nil && back! == [s], "file: round trip")
        check(A.decode(Data("不是 JSON".utf8)) == nil && A.decode(Data(#"{"key":"x"}"#.utf8)) == nil, "file: garbage is nil, never an empty list")
        check(A.decode(Data("[]".utf8)) == [], "file: empty")
        let odd = #"[{"key":"w-2026-12-28","made":1798722300,"lead":"","items":[{"diary":"x","title":"a","body":"b"},{"diary":"\#(a.id.uuidString)","title":"a","body":"b"},{"diary":"\#(a.id.uuidString)","title":"","body":"b"}],"stamp":""},{"key":"","made":1,"lead":"","items":[],"stamp":""}]"#
        let got = A.decode(Data(odd.utf8))
        check(got?.count == 1 && got?[0].items == [A.Item(diary: a.id, title: "a", body: "b")], "file: a bad item or a keyless one is skipped alone")
        check(!String(data: A.encode([s]), encoding: .utf8)!.contains("第一篇"), "file: the stamp does not hold the diary's words")

        check(A.sentIDs(s) == [a.id, b.id], "stamp: remembers which diaries went")
        check(!A.isStale(s, [a, b]), "stale: nothing changed")
        var edited = a
        edited.text = "第一篇，改過"
        check(A.isStale(s, [edited, b]), "stale: an edited diary")
        check(A.isStale(s, [a, b, read("新的一篇", at: "2026-12-30 10:00")]), "stale: a new diary")
        check(A.isStale(s, [a]), "stale: one was deleted")
        var starred = a
        starred.good = true; starred.reply = "又讀了一次"
        check(!A.isStale(s, [starred, b]), "stale: a star or its reply does not count")

        let gone = A.forget(s, diary: a.id)
        check(gone.items == [A.Item(diary: b.id, title: "二", body: "二的內容")] && gone.lead.isEmpty, "forget: the deleted diary's items and the lead go")
        check(A.forget(s, diary: UUID()) == s, "forget: an unrelated diary changes nothing")
    }

    static func aiShown() {
        typealias A = RecapAI
        let now = tp("2026-12-31 22:00")
        let week = RecapRules.period(.week, now: now, back: 0)
        let a = read("第一篇。後面", at: "2026-12-28 10:00"), b = read("第二篇", at: "2026-12-29 10:00")
        let unseen = DiaryNote(id: UUID(), text: "沒給牠看的。", at: tp("2026-12-28 20:00"), good: true)
        let s = A.Saved(key: A.key(week), made: now, lead: "這一週你寫了兩篇。", items: [A.Item(diary: b.id, title: "二", body: "二的內容"), A.Item(diary: a.id, title: "一", body: "一的內容"), A.Item(diary: b.id, title: "二之二", body: "x")], stamp: A.stamp([a, b]))
        check(A.shown(s, week, [a, b, unseen]) == s, "shown: as saved")
        check(A.shown(s, RecapRules.period(.week, now: now, back: 1), [a, b]) == nil, "shown: not on another week's page")
        let less = A.shown(s, week, [b, unseen])
        check(less?.items.map { $0.title } == ["二", "二之二"] && less?.lead == "", "shown: a deleted diary's item is gone, and the lead with it")
        check(A.shown(s, week, [unseen]) == nil, "shown: nothing left, use the plain page")
        var worse = b
        worse.level = 2
        check(A.shown(s, week, [a, worse]) == nil, "shown: an item's diary is now level 2, the whole thing is hidden")
        let hard = DiaryNote(id: UUID(), text: "不想活了", at: tp("2026-12-30 03:00"), level: 2)
        check(A.shown(s, week, [a, b, hard]) == nil, "shown: any level 2 diary in the period hides it")
        check(A.shown(s, week, [a, b, DiaryNote(id: UUID(), text: "不想活了", at: tp("2026-12-20 03:00"), level: 2)]) == s, "shown: a level 2 diary in another week does not")
        var one = b
        one.level = 1
        check(A.shown(s, week, [a, one]) == s, "shown: level 1 is fine")

        let page = RecapRules.page(week, diaries: [a, b, unseen], memories: [], moods: [], memoryOn: true)
        let rows = A.rows(s, page.entries)
        check(rows.items.map { $0.title } == ["一", "二", "二之二"] && rows.items.map { $0.id } == [0, 1, 2], "rows: by the diary's date, its own order within one diary")
        check(rows.items[0].day == "12 月 28 日 週一" && rows.items[0].diary == a.id, "rows: the date and the diary to open")
        check(rows.rest.map { $0.id } == [unseen.id] && rows.rest[0].title == "沒給牠看的。" && rows.rest[0].good, "rows: the one it never read is below, in the diary's own words")
        check(!rows.items.contains { $0.diary == unseen.id }, "rows: the one it never read is not among its items")
        let only = A.Saved(key: s.key, made: now, lead: "", items: [A.Item(diary: a.id, title: "一", body: "x")], stamp: A.stamp([a, b]))
        check(A.rows(only, page.entries).rest.map { $0.id } == [unseen.id, b.id], "rows: a diary it read but did not list is not lost")
    }

    static func aiFake() {
        typealias A = RecapAI
        let now = tp("2026-12-31 22:00")
        let week = RecapRules.period(.week, now: now, back: 0)
        let a = read("今天加班到九點才走。主管臨時要改簡報，晚餐只吃了一顆御飯糰。", at: "2026-12-28 23:10"), b = read("火鍋", at: "2026-12-30 21:00")
        guard let made = A.request(week, [a, b]) else { check(false, "fake: request"); return }
        let t = FakeBackend.turn(made.request)
        check(t.wellFormed && t.risk == 0 && t.reply == "這一週你寫了 2 篇。" && t.offer == nil && t.candidates.isEmpty && t.recap == nil, "fake: a recap reply, no offer, no memory, no talk recap")
        check(t.recapItems == [TurnResult.RecapItem(entry: 1, title: "今天加班到九點才走。主管", body: "臨時要改簡報，晚餐只吃了一顆御飯糰。"), TurnResult.RecapItem(entry: 2, title: "火鍋", body: "火鍋")], "fake: one item per message, cut from its own words")
        check(A.items(t.recapItems, sent: made.sent).map { $0.diary } == [a.id, b.id], "fake: items map back to the diaries")
        check(t.recapItems.allSatisfy { $0.title.count <= 24 && $0.body.count <= 80 && !$0.title.contains("【") }, "fake: within the limits, the number line is not in the title")
        var month = made.request
        month.period = "month"
        check(FakeBackend.turn(month).reply == "這個月你寫了 2 篇。", "fake: month")
        var risky = made.request
        risky.localRisk = 2
        let r2 = FakeBackend.turn(risky)
        check(r2.risk >= 2 && r2.recapItems.isEmpty, "fake: local risk 2 goes first, no recap")
        var crisis = made.request
        crisis.inCrisis = true
        check(FakeBackend.turn(crisis).recapItems.isEmpty && FakeBackend.turn(crisis).reply != t.reply, "fake: crisis mode goes first, no recap")
        let chat = FakeBackend.turn(ChatRequest(messages: [ChatRequest.Message(role: "user", text: "今天還好")]))
        check(chat.recapItems.isEmpty, "fake: a chat turn has no recap items")
    }
}

extension DiaryNote {
    /// 測試用：時間往後挪幾秒
    func moved(_ seconds: Double) -> DiaryNote {
        var n = self
        n.at = at.addingTimeInterval(seconds)
        return n
    }
}
