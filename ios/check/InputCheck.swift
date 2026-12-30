import Foundation

// 寫字頁多出來的三樣的純邏輯測試：題目什麼時候出現、換一句不重複、照片的檔名和刪除、地點怎麼組、步數那一行、匯出再匯入。
// 用法（repo 根目錄）：
//   C=ios/NieNie/Companion
//   swiftc -O -swift-version 5 $C/{TurnResult,CrisisText,Risk,MemoryRules,ChatBackend,CompanionMind,DiaryRules,DiaryInput}.swift ios/check/InputCheck.swift -o /tmp/input && /tmp/input
var failed = 0, passed = 0
func check(_ ok: Bool, _ what: String, line: Int = #line) {
    if ok { passed += 1 } else { failed += 1; print("FAIL line \(line): \(what)") }
}

@main struct InputCheck {
    static func main() {
        prompts(); photoNames(); photoFiles(); place(); dayLine(); export(); prefs()
        print("input: \(passed) passed, \(failed) failed")
        exit(failed == 0 ? 0 : 1)
    }

    // MARK: 題目

    static func prompts() {
        let pool: [String] = WritingPrompts.pool
        check(pool.count >= 28 && pool.count <= 34, "about thirty prompts")
        check(Set(pool).count == pool.count, "no prompt twice")
        check(Set(pool).isDisjoint(with: Set(DiaryStarter.pool)), "none is one of the old starter lines")
        for p in pool {
            check(Risk.local(p) == 0, "a prompt never trips the crisis words: \(p)")
            check(!["為什麼", "感覺", "覺得", "心情", "應該"].contains { (w: String) -> Bool in p.contains(w) }, "asks what happened, not why or how it felt: \(p)")
            check(p.hasSuffix("？") && p.count <= 30 && !p.contains("\n"), "one short question: \(p)")
        }

        // 什麼時候出現：開著、紙是空的、牠沒有事要問、沒鎖、專線卡片沒開，五樣都要
        check(WritingPrompts.shows(on: true, draftEmpty: true, asking: false, locked: false, card: false), "empty page, nothing else going on: a prompt")
        check(!WritingPrompts.shows(on: false, draftEmpty: true, asking: false, locked: false, card: false), "switched off in settings: none")
        check(!WritingPrompts.shows(on: true, draftEmpty: false, asking: false, locked: false, card: false), "there is a draft: none")
        check(!WritingPrompts.shows(on: true, draftEmpty: true, asking: true, locked: false, card: false), "the cloud is asking a follow-up: none")
        check(!WritingPrompts.shows(on: true, draftEmpty: true, asking: false, locked: true, card: false), "locked: none")
        check(!WritingPrompts.shows(on: true, draftEmpty: true, asking: false, locked: false, card: true), "the crisis card is up: none")

        // 換一句：照順序走一輪，每一句剛好一次
        for k in [0, 1, 7, pool.count - 1, pool.count, pool.count + 3, -1, -1000, Int.max, Int.min + 1] {
            let l: [String] = WritingPrompts.list(from: k)
            check(l.count == pool.count && Set(l) == Set(pool), "from \(k): every prompt once")
            check(l[0] == pool[WritingPrompts.wrap(k)], "from \(k): starts where it was told")
        }
        check(WritingPrompts.wrap(pool.count) == 0 && WritingPrompts.wrap(-1) == pool.count - 1, "the position wraps both ways")
        check(WritingPrompts.list(from: 3) == Array(pool[3...]) + Array(pool[..<3]), "the order is the list's own order")

        // 牠記得的事接在第一句後面，最多就是給進來的那幾句
        let mine: [String] = ["你之前說「下週三要面試」，現在怎麼樣了？", "你之前說「在準備搬家」，現在怎麼樣了？"]
        let withMine: [String] = WritingPrompts.list(from: 5, mine: mine)
        check(withMine.count == pool.count + 2 && Set(withMine).count == withMine.count, "with two remembered things: still no line twice")
        check(withMine[0] == pool[5] && Array(withMine[1...2]) == mine && withMine[3] == pool[6], "a prompt first, then what the cloud remembers, then the next prompt")
        check(WritingPrompts.list(from: 5, mine: []) == WritingPrompts.list(from: 5), "nothing remembered: just the prompts")

        // 一直按「換一句」，按完一整輪之前不會看到同一句；記下的位置跟著走
        var at: Int = 28
        let shown: [String] = WritingPrompts.list(from: at, mine: mine)
        at = WritingPrompts.wrap(at + 1)   // 打開時看到第一句
        var seen: [String] = [shown[0]]
        for i in 1..<shown.count {
            seen.append(shown[i])
            if let k = WritingPrompts.after(shown[i]) { at = k }
        }
        check(Set(seen).count == seen.count, "tapping through a whole round never repeats")
        check(at == 28, "after a whole round the next visit starts where this one did")
        check(WritingPrompts.after(mine[0]) == nil && WritingPrompts.after("隨便一句") == nil, "a remembered thing does not move the position")
        check(WritingPrompts.after(pool[pool.count - 1]) == 0 && WritingPrompts.after(pool[0]) == 1, "the position after a prompt is the next one")
    }

    // MARK: 照片

    static func photoNames() {
        let id = UUID(uuidString: "6F9619FF-8B86-D011-B42D-00C04FC964FF")!
        let name: String = PhotoRules.name(id)
        check(name == "photo-6f9619ff-8b86-d011-b42d-00c04fc964ff.jpg", "the file is named after the diary's id")
        check(PhotoRules.id(of: name) == id && PhotoRules.id(of: name.uppercased()) == nil, "the id reads back from the name")
        check(PhotoRules.id(of: "photo-.jpg") == nil && PhotoRules.id(of: "photo-abc.jpg") == nil && PhotoRules.id(of: "draft.txt") == nil && PhotoRules.id(of: "companion.store") == nil && PhotoRules.id(of: "") == nil, "other files are not photos")
        check(PhotoRules.isOurs(name) && PhotoRules.isOurs(PhotoRules.draftName), "a diary's photo and the unsaved one are ours")
        check(!PhotoRules.isOurs("companion.store") && !PhotoRules.isOurs("companion.store-wal") && !PhotoRules.isOurs("draft.txt") && !PhotoRules.isOurs("photo-x.jpg"), "the database and the text draft are not")
        check(PhotoRules.name(UUID()) != PhotoRules.name(UUID()), "two diaries never share a file")
        check(PhotoRules.longSide == 1600, "long side 1600")
    }

    static func photoFiles() {
        let fm = FileManager.default
        let dir: URL = fm.temporaryDirectory.appendingPathComponent("input-check-" + UUID().uuidString, isDirectory: true)
        do { try fm.createDirectory(at: dir, withIntermediateDirectories: true) } catch { check(false, "cannot make a folder to test in"); return }
        defer { try? fm.removeItem(at: dir) }
        let files = PhotoFiles(dir: dir)
        let a = UUID(), b = UUID()
        let one = Data([1, 2, 3, 4]), two = Data([9, 8, 7])

        check(files.draft() == nil && !files.has(a) && files.ids().isEmpty, "an empty folder has no photos")
        check(!files.keepDraft(as: a) && !files.has(a), "nothing picked: nothing to keep")
        check(files.saveDraft(one) && files.draft() == one, "the picked photo waits as a draft")
        check(files.saveDraft(two) && files.draft() == two, "picking again replaces it")
        files.dropDraft()
        check(files.draft() == nil, "taking it off removes the draft")
        files.dropDraft()   // 本來就沒有也不會出事

        // 存成日記：還沒存的那一張變成那一篇的
        check(files.saveDraft(one) && files.keepDraft(as: a), "saving the diary keeps the photo under its id")
        check(files.has(a) && files.data(a) == one && files.draft() == nil, "the draft is gone, the diary has it")
        check(!files.keepDraft(as: b) && !files.has(b), "the next diary does not get the same photo")
        check(files.saveDraft(two) && files.keepDraft(as: b) && files.data(b) == two && files.data(a) == one, "each diary keeps its own")
        check(Set(files.ids()) == Set([a, b]), "both are listed")
        // 同一篇再放一次（不該發生）：蓋過去，不會失敗
        check(files.saveDraft(two) && files.keepDraft(as: a) && files.data(a) == two, "keeping onto an id that has one replaces it")

        // 刪一篇：只刪那一篇的
        files.remove(a)
        check(!files.has(a) && files.data(a) == nil && files.has(b), "deleting a diary deletes only its photo")
        files.remove(a)
        files.remove(UUID())   // 沒有照片的那一篇

        // 刪除全部：照片都沒了，資料庫和文字草稿不歸這裡管
        let others: [String] = ["companion.store", "companion.store-wal", "draft.txt", "photo-notes.txt"]
        for n in others { try? Data([0]).write(to: dir.appendingPathComponent(n)) }
        _ = files.saveDraft(one)
        _ = files.keepDraft(as: a)
        _ = files.saveDraft(two)
        check(files.removeAll(), "delete everything reports clean")
        check(files.ids().isEmpty && files.draft() == nil && !files.has(a) && !files.has(b), "every photo and the unsaved one are gone")
        let left: Set<String> = Set((try? fm.contentsOfDirectory(atPath: dir.path)) ?? [])
        check(left == Set(others), "nothing else in the folder was touched")
        check(files.removeAll(), "deleting twice is fine")
        check(PhotoFiles(dir: dir.appendingPathComponent("not-there")).removeAll() && PhotoFiles(dir: dir.appendingPathComponent("not-there")).ids().isEmpty, "a folder that is not there does not crash")
    }

    // MARK: 地點和步數

    static func place() {
        check(PlaceRules.name(admin: "台北市", subAdmin: nil, locality: "大安區") == "台北市大安區", "city and district")
        check(PlaceRules.name(admin: "彰化縣", subAdmin: nil, locality: "員林市") == "彰化縣員林市", "county and town")
        check(PlaceRules.name(admin: nil, subAdmin: "台北市", locality: "大安區") == "台北市大安區", "the city one level down")
        check(PlaceRules.name(admin: "台灣", subAdmin: "台北市", locality: nil) == "台灣台北市", "no district: the two levels there are")
        check(PlaceRules.name(admin: "新加坡", subAdmin: nil, locality: "新加坡") == "新加坡", "the same name twice is said once")
        check(PlaceRules.name(admin: "台北市", subAdmin: "台北市", locality: nil) == "台北市", "the same name on two levels is said once")
        check(PlaceRules.name(admin: "台北市", subAdmin: nil, locality: "台北市大安區") == "台北市大安區" && PlaceRules.name(admin: "台北市大安區", subAdmin: nil, locality: "大安區") == "台北市大安區", "one already holds the other")
        check(PlaceRules.name(admin: "東京都", subAdmin: nil, locality: nil) == "東京都" && PlaceRules.name(admin: nil, subAdmin: nil, locality: "大安區") == "大安區", "only one level")
        check(PlaceRules.name(admin: "California", subAdmin: "San Francisco County", locality: "San Francisco") == "San Francisco, California", "latin names: town first, with a comma")
        check(PlaceRules.name(admin: nil, subAdmin: nil, locality: nil) == nil && PlaceRules.name(admin: " ", subAdmin: "", locality: "\n") == nil, "nothing to say is nil")
        check(PlaceRules.name(admin: " 台北市\n", subAdmin: nil, locality: "大安區 ") == "台北市大安區", "stray spaces and line breaks are dropped")
        let long: String = String(repeating: "長", count: 40)
        check(PlaceRules.name(admin: long, subAdmin: nil, locality: "區")?.count == DiaryRules.placeChars, "never longer than thirty characters")
        check(DiaryRules.cleanPlace("台北市\n大安區") == "台北市 大安區" && DiaryRules.cleanPlace("  ") == nil && DiaryRules.cleanPlace(nil) == nil, "a place is always one line")
        check(DiaryRules.cleanSteps(0) == 0 && DiaryRules.cleanSteps(4321) == 4321 && DiaryRules.cleanSteps(-1) == nil && DiaryRules.cleanSteps(DiaryRules.stepsMax + 1) == nil && DiaryRules.cleanSteps(nil) == nil, "steps outside 0 to 200,000 are dropped")
    }

    static func dayLine() {
        check(DayLine.steps(0) == "0 步" && DayLine.steps(7) == "7 步" && DayLine.steps(999) == "999 步", "small numbers have no comma")
        check(DayLine.steps(1000) == "1,000 步" && DayLine.steps(4321) == "4,321 步" && DayLine.steps(12345) == "12,345 步" && DayLine.steps(123456) == "123,456 步" && DayLine.steps(1234567) == "1,234,567 步", "a comma every three digits")
        check(DayLine.text(place: "台北市大安區", steps: 4321) == "台北市大安區 · 4,321 步", "place and steps on one line")
        check(DayLine.text(place: "台北市大安區", steps: nil) == "台北市大安區" && DayLine.text(place: nil, steps: 4321) == "4,321 步", "only the one there is")
        check(DayLine.text(place: nil, steps: nil) == nil && DayLine.text(place: " ", steps: nil) == nil, "nothing recorded: no line at all")
        check(DayLine.text(place: nil, steps: 0) == nil && DayLine.text(place: "台北市", steps: 0) == "台北市", "zero steps is not shown")
        check(DayLine.text(place: nil, steps: -5) == nil, "a broken number is not shown")
    }

    // MARK: 匯出再匯入

    static func export() {
        typealias Imported = DiaryRules.Imported
        let f = ISO8601DateFormatter()
        var a = DiaryNote(id: UUID(), text: "第一篇", at: f.date(from: "2025-12-31T13:05:00Z")!, reply: "讀完了", level: 2, good: true)
        a.place = "台北市大安區"; a.steps = 4321; a.photo = true
        var b = DiaryNote(id: UUID(), text: "第二篇\n第二行", at: f.date(from: "2026-01-01T01:00:00Z")!)
        b.steps = 0
        let c = DiaryNote(id: UUID(), text: "地點：這一行是日記自己寫的\n\n步數：這也是", at: f.date(from: "2026-01-02T01:00:00Z")!)
        var d = DiaryNote(id: UUID(), text: "第四篇", at: f.date(from: "2026-01-03T01:00:00Z")!)
        d.place = "彰化縣員林市"

        check(DiaryNote(id: a.id, text: "x", at: a.at).photo == false && DiaryNote(id: a.id, text: "x", at: a.at).place == nil && DiaryNote(id: a.id, text: "x", at: a.at).steps == nil, "a note made the old way has no photo, place or steps")

        let file: String = DiaryRules.export([d, c, b, a])
        let want: String = "2025 年 12 月 31 日 週三 21:05 ★好時刻\n地點：台北市大安區\n步數：4321\n照片：這篇有一張，沒有放進這個檔案\n\n第一篇\n\n牠讀完說：讀完了"
            + "\n\n----------\n\n2026 年 1 月 1 日 週四 9:00\n步數：0\n\n第二篇\n第二行"
            + "\n\n----------\n\n2026 年 1 月 2 日 週五 9:00\n\n地點：這一行是日記自己寫的\n\n步數：這也是"
            + "\n\n----------\n\n2026 年 1 月 3 日 週六 9:00\n地點：彰化縣員林市\n\n第四篇\n"
        check(file == want, "export: place, steps and a note about the photo sit under the date")

        let got: [Imported] = DiaryRules.parseExport(file)
        check(got.count == 4, "import: four entries come back")
        guard got.count == 4 else { return }
        check(got[0] == Imported(text: "第一篇", at: a.at, reply: "讀完了", good: true, said: [], place: "台北市大安區", steps: 4321), "import: place and steps come back, the text is clean")
        check(got[1].text == b.text && got[1].place == nil && got[1].steps == 0, "import: steps alone")
        check(got[2].text == c.text && got[2].place == nil && got[2].steps == nil, "import: a diary that itself begins with 地點： is still all diary")
        check(got[3].text == "第四篇" && got[3].place == "彰化縣員林市" && got[3].steps == nil, "import: place alone")

        // 讀回來再存一次：地點和步數一字不差；照片不在檔案裡，那一行就沒有了
        var again: [DiaryNote] = []
        for g in got {
            var n = DiaryNote(id: UUID(), text: g.text, at: g.at, reply: g.reply, good: g.good)
            n.place = g.place; n.steps = g.steps
            again.append(n)
        }
        check(DiaryRules.export(again) == file.replacingOccurrences(of: "\n照片：這篇有一張，沒有放進這個檔案", with: ""), "export, import, export: the same file, minus the photo line")
        check(DiaryRules.parseExport("\u{FEFF}" + file.replacingOccurrences(of: "\n", with: "\r\n")) == got, "import: Windows line ends")

        // 舊的檔案（沒有附註）照樣讀得進來，新的欄位是空的
        let old: String = "2025 年 12 月 31 日 週三 21:05 ★好時刻\n\n第一篇\n\n牠讀完說：讀完了\n\n----------\n\n2026 年 1 月 1 日 週四 9:00\n\n第二篇\n第二行\n"
        let before: [Imported] = DiaryRules.parseExport(old)
        check(before.count == 2 && before[0] == Imported(text: "第一篇", at: a.at, reply: "讀完了", good: true, said: []) && before[1].text == "第二篇\n第二行", "import: the old format reads as before")
        check(before.allSatisfy { (g: Imported) -> Bool in g.place == nil && g.steps == nil }, "import: the old format has no place or steps")
        var plain = a
        plain.place = nil; plain.steps = nil; plain.photo = false
        check(DiaryRules.export([b, plain].map { (n: DiaryNote) -> DiaryNote in var m = n; m.steps = nil; return m }) == old, "export: nothing recorded gives the old file, byte for byte")

        // 之後別的功能在日期下面多加一行附註：不認得的跳過，不會混進日記
        let future: String = "2026 年 1 月 1 日 週四 9:00\n心情：3\n地點：台北市大安區\n標籤：工作\n步數：abc\n\n內文\n"
        let later: [Imported] = DiaryRules.parseExport(future)
        check(later.count == 1 && later.first?.text == "內文" && later.first?.place == "台北市大安區" && later.first?.steps == nil, "import: unknown lines under the date are skipped, a broken number is dropped")
        check(DiaryRules.parseExport("2026 年 1 月 1 日 週四 9:00\n步數：999999999\n地點：  \n\n內文\n").first.map { (g: Imported) -> Bool in g.steps == nil && g.place == nil && g.text == "內文" } == true, "import: silly values are dropped, the diary still comes back")
        check(DiaryRules.parseExport("2026 年 1 月 1 日 週四 9:00\n地點：台北市大安區\n").isEmpty, "import: notes with no diary under them are not an entry")

        // 同一篇的判斷不看地點和步數：放回來兩次不會變兩份
        check(DiaryRules.fresh(got, have: again).isEmpty && DiaryRules.fresh(got, have: []).count == 4, "import: place and steps do not change what counts as the same entry")
        // 附註只在自己那一篇
        var takes = DiaryRules.takeMeta(["地點：台北市", "步數：12", "", "內文", "地點：不算"])
        check(takes.place == "台北市" && takes.steps == 12 && takes.rest == ["", "內文", "地點：不算"], "the notes stop at the first empty line")
        takes = DiaryRules.takeMeta(["", "地點：這是內文"])
        check(takes.place == nil && takes.steps == nil && takes.rest == ["", "地點：這是內文"], "an empty line right after the date: no notes")
        takes = DiaryRules.takeMeta([])
        check(takes.place == nil && takes.rest.isEmpty, "nothing after the date")
        check(DiaryRules.metaText(DiaryNote(id: UUID(), text: "x", at: Date())) == "", "no notes: nothing added to the file")
        var weird = DiaryNote(id: UUID(), text: "x", at: Date())
        weird.place = "台北市\n\n步數：7"; weird.steps = -3
        check(DiaryRules.metaText(weird) == "\n地點：台北市  步數：7", "a place can never break out onto its own line; a broken step count is left out")
    }

    // MARK: 開關

    static func prefs() {
        InputPrefs.reset()
        check(InputPrefs.promptsOn && !InputPrefs.placeOn && !InputPrefs.stepsOn && InputPrefs.promptAt == 0, "defaults: prompts on, place and steps off")
        UserDefaults.standard.set(false, forKey: InputPrefs.promptsKey)
        UserDefaults.standard.set(true, forKey: InputPrefs.placeKey)
        UserDefaults.standard.set(true, forKey: InputPrefs.stepsKey)
        InputPrefs.promptAt = 12
        check(!InputPrefs.promptsOn && InputPrefs.placeOn && InputPrefs.stepsOn && InputPrefs.promptAt == 12, "the switches are read back")
        InputPrefs.reset()
        check(InputPrefs.promptsOn && !InputPrefs.placeOn && !InputPrefs.stepsOn && InputPrefs.promptAt == 0, "delete everything puts them back")
    }
}
