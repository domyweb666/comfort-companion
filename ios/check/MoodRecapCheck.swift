import Foundation

// 心情打卡和每週、每月回顧的純邏輯測試：一週一月怎麼切、哪些日記進清單、節錄怎麼截、危機那篇不節錄、心情怎麼數、匯出放回來。
// 用法（repo 根目錄）：
//   C=ios/NieNie/Companion
//   swiftc -O -swift-version 5 $C/{TurnResult,CrisisText,Risk,MemoryRules,ChatBackend,CompanionMind,DiaryRules,MoodRules,RecapRules}.swift ios/check/MoodRecapCheck.swift -o /tmp/moodrecap && /tmp/moodrecap
var failed = 0, passed = 0
func check(_ ok: Bool, _ what: String, line: Int = #line) {
    if ok { passed += 1 } else { failed += 1; print("FAIL line \(line): \(what)") }
}

@main struct MoodRecapCheck {
    static func main() {
        moodBasics(); moodMonth(); moodNudge(); moodExport(); periods(); excerpts(); pages()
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
}
