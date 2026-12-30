import Foundation
import SwiftData

/// 對話、記憶和日記，只在這支手機上。檔案用最嚴格的保護（鎖定時讀不到）。2026-12-31 起會跟著 iPhone 的備份走（iCloud 備份或電腦備份），不做多裝置同步
@Model final class SavedMessage {
    @Attribute(.unique) var id: UUID
    var role: String
    var text: String
    var at: Date
    /// 這一則是哪一篇日記的：那篇在對話裡的那一則、牠回那一篇的話，或你們接著聊的。一般聊天是 nil；加這一欄之前存的也是 nil
    var diary: UUID?
    /// 牠問後續的那一句在問哪一筆記憶（句子裡有引用內容，忘掉那筆時靠它一起刪）。其他都是 nil
    var memory: UUID?
    init(id: UUID, role: String, text: String, at: Date, diary: UUID? = nil, memory: UUID? = nil) {
        self.id = id; self.role = role; self.text = text; self.at = at; self.diary = diary; self.memory = memory
    }
}

@Model final class SavedMemory {
    @Attribute(.unique) var id: UUID
    var category: String
    var content: String
    var created: Date
    var expires: Date?
    /// 問過後續、提過摘要了沒（MemoryNote.told）。後來才加的，預設值要寫在這裡，舊的資料庫才升得上來
    var told: Bool = false
    init(_ n: MemoryNote) { id = n.id; category = n.category.rawValue; content = n.content; created = n.created; expires = n.expires; told = n.told }
    var note: MemoryNote { MemoryNote(id: id, category: MemoryCategory(rawValue: category) ?? .remember, content: content, created: created, expires: expires, told: told) }
}

/// 日記。不跟著對話的天數刪，留到使用者自己刪。接著聊的那幾則在 SavedMessage，靠 diary 找
@Model final class SavedDiary {
    @Attribute(.unique) var id: UUID
    var text: String
    var at: Date
    var reply: String?
    var level: Int
    var after: Int?
    /// 好時刻。後來才加的欄位，要有預設值，舊資料才讀得進來
    var good: Bool = false
    /// 標籤（一行一個，BrowseRules.packTags）和放在哪一本（空字串是預設那一本）。後來才加的欄位，要有預設值
    var tagLine: String = ""
    var book: String = ""
    /// 照片、地點、步數（DiaryNote 同名的三欄）。後來才加的，一樣要有預設值
    var photo: Bool = false
    var place: String? = nil
    var steps: Int? = nil
    init(_ n: DiaryNote) {
        id = n.id; text = n.text; at = n.at; reply = n.reply; level = n.level; after = n.after; good = n.good
        tagLine = BrowseRules.packTags(n.tags); book = n.book
        photo = n.photo; place = n.place; steps = n.steps
    }
    var note: DiaryNote {
        var n = DiaryNote(id: id, text: text, at: at, reply: reply, level: level, after: after, good: good, tags: BrowseRules.unpackTags(tagLine), book: book)
        n.photo = photo; n.place = place; n.steps = steps
        return n
    }
}

@MainActor final class CompanionStore {
    private let context: ModelContext
    /// false：檔案打不開，這次只放記憶體，關掉 App 就沒了
    let onDisk: Bool
    /// true：本來該存進手機，但檔案打不開。畫面上要講，不能讓人以為寫的東西留得住。測試和示範自己要的記憶體版不算
    let broken: Bool

    // MARK: 還沒存的日記草稿

    /// 草稿放在同一個資料夾的一個檔案裡（一樣的保護、一樣跟著備份走）。App 被系統收掉再打開，字還在
    private static func draftURL() -> URL? { fileURL()?.deletingLastPathComponent().appendingPathComponent("draft.txt") }
    /// 同一個資料夾裡的另一個檔案（一樣的保護、一樣跟著備份走）。心情打卡存在這裡（MoodBook.swift）
    static func sideURL(_ name: String) -> URL? { fileURL()?.deletingLastPathComponent().appendingPathComponent(name) }
    static func draft() -> String {
        guard let u = draftURL(), let d = try? Data(contentsOf: u) else { return "" }
        return String(data: d, encoding: .utf8) ?? ""
    }
    /// 空的就把檔案刪掉
    static func setDraft(_ text: String) {
        guard let u = draftURL() else { return }
        if text.isEmpty { try? FileManager.default.removeItem(at: u); return }
        try? Data(text.utf8).write(to: u, options: [.atomic, .completeFileProtection])
    }

    // MARK: 書架（開了哪幾本、現在看哪一本）

    /// 跟草稿一樣放在同一個資料夾的一個小檔案裡。哪一篇在哪一本記在日記自己身上，這個檔案不見了也拼得回來（BrowseRules.tidy）
    private static func shelfURL() -> URL? { fileURL()?.deletingLastPathComponent().appendingPathComponent("books.json") }
    static func shelf() -> BrowseRules.Shelf {
        guard let u = shelfURL(), let d = try? Data(contentsOf: u), let s = try? JSONDecoder().decode(BrowseRules.Shelf.self, from: d) else { return BrowseRules.Shelf() }
        return s
    }
    /// 沒開別本、也在看全部的時候不留檔案
    static func setShelf(_ s: BrowseRules.Shelf) {
        guard let u = shelfURL() else { return }
        if s == BrowseRules.Shelf() { try? FileManager.default.removeItem(at: u); return }
        guard let d = try? JSONEncoder().encode(s) else { return }
        try? d.write(to: u, options: [.atomic, .completeFileProtection])
    }

    /// 日記的照片：放在同一個資料夾（一樣的保護、一樣跟著備份走），檔名是日記的 id。拿不到資料夾就是 nil
    static func photos() -> PhotoFiles? {
        guard let dir = fileURL()?.deletingLastPathComponent() else { return nil }
        return PhotoFiles(dir: dir)
    }

    init(inMemory: Bool = false) {
        let schema = Schema([SavedMessage.self, SavedMemory.self, SavedDiary.self])
        var made: ModelContainer?
        if !inMemory, let url = Self.fileURL() {
            made = try? ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)])
        }
        onDisk = made != nil
        broken = !inMemory && made == nil
        // 記憶體版只有結構寫錯才會失敗，那是寫程式時就會看到的錯
        let c = made ?? (try! ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)]))
        context = ModelContext(c)
        context.autosaveEnabled = false
        if onDisk { Self.protect() }
    }

    private static func folder() -> URL? {
        guard let base = try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true) else { return nil }
        return base.appendingPathComponent("Companion", isDirectory: true)
    }
    private static func fileURL() -> URL? {
        guard var dir = folder() else { return nil }
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.protectionKey: FileProtectionType.complete])
            var v = URLResourceValues(); v.isExcludedFromBackup = false   // 多米 2026-12-31 決定：跟著 iPhone 的備份走，換手機還原得回來。舊版設過 true，所以要明寫 false 蓋掉
            try dir.setResourceValues(v)
        } catch { return nil }
        return dir.appendingPathComponent("companion.store")
    }
    /// 資料庫旁邊的 -wal、-shm 也要一樣的保護
    private static func protect() {
        guard let dir = folder(), let files = try? FileManager.default.contentsOfDirectory(atPath: dir.path) else { return }
        for f in files { try? FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: dir.appendingPathComponent(f).path) }
    }
    private func save() { do { try context.save() } catch { context.rollback() }; if onDisk { Self.protect() } }

    func messages() -> [SavedMessage] { (try? context.fetch(FetchDescriptor<SavedMessage>(sortBy: [SortDescriptor(\.at)]))) ?? [] }
    /// diary：這一則是哪一篇日記的（刪那篇時靠它找），一般聊天不用給。memory：這一則在問哪一筆記憶
    func add(id: UUID, role: String, text: String, at: Date, diary: UUID? = nil, memory: UUID? = nil) {
        context.insert(SavedMessage(id: id, role: role, text: text, at: at, diary: diary, memory: memory))
        save()
    }
    /// 對話裡的一則（日記刪掉時，連它在對話裡的那一則一起拿掉）
    func removeMessage(_ id: UUID) {
        let found: [SavedMessage] = (try? context.fetch(FetchDescriptor<SavedMessage>(predicate: #Predicate<SavedMessage> { $0.id == id }))) ?? []
        for m in found { context.delete(m) }
        save()
    }
    func memories() -> [MemoryNote] { ((try? context.fetch(FetchDescriptor<SavedMemory>(sortBy: [SortDescriptor(\.created, order: .reverse)]))) ?? []).map { $0.note } }
    func add(_ n: MemoryNote) { context.insert(SavedMemory(n)); save() }
    /// 整筆照給的樣子蓋過去。那筆已經刪掉的話什麼都不做，不會補回來
    func put(_ n: MemoryNote) {
        for m in fetch(n.id) {
            m.category = n.category.rawValue
            m.content = n.content
            m.created = n.created
            m.expires = n.expires
            m.told = n.told
        }
        save()
    }
    /// 忘掉一筆。對話裡問它後續的那幾句一起刪
    func remove(_ id: UUID) {
        for m in fetch(id) { context.delete(m) }
        for s in messages() where s.memory == id { context.delete(s) }
        save()
    }
    func removeAllMemories() {
        for m in (try? context.fetch(FetchDescriptor<SavedMemory>())) ?? [] { context.delete(m) }
        for s in messages() where s.memory != nil { context.delete(s) }
        save()
    }
    private func fetch(_ id: UUID) -> [SavedMemory] { (try? context.fetch(FetchDescriptor<SavedMemory>(predicate: #Predicate<SavedMemory> { $0.id == id }))) ?? [] }

    // MARK: 日記

    private func savedDiaries() -> [SavedDiary] { (try? context.fetch(FetchDescriptor<SavedDiary>(sortBy: [SortDescriptor(\SavedDiary.at, order: .reverse)]))) ?? [] }
    private func fetchDiary(_ id: UUID) -> [SavedDiary] { (try? context.fetch(FetchDescriptor<SavedDiary>(predicate: #Predicate<SavedDiary> { $0.id == id }))) ?? [] }
    /// 新的在前
    func diaries() -> [DiaryNote] { savedDiaries().map { (d: SavedDiary) -> DiaryNote in d.note } }
    /// 回 false 是沒存成，這篇不在資料庫裡
    func addDiary(_ n: DiaryNote) -> Bool {
        context.insert(SavedDiary(n))
        do { try context.save() } catch { context.rollback(); return false }
        if onDisk { Self.protect() }
        return true
    }
    /// 牠讀完的回覆和危機等級。reply 給 nil 就只更新等級；等級只會往上
    func updateDiary(_ id: UUID, reply: String?, level: Int) {
        for d in fetchDiary(id) {
            if let r = reply { d.reply = r }
            if level > d.level { d.level = level }
        }
        save()
    }
    /// 改一篇的字。對話裡那一則（日記的前 1000 字）跟著改。等級只會往上。回 false 是沒存成，原本的字還在
    func editDiary(_ id: UUID, text: String, chat: String, level: Int) -> Bool {
        let found: [SavedDiary] = fetchDiary(id)
        guard !found.isEmpty else { return false }
        for d in found {
            d.text = text
            if level > d.level { d.level = level }
        }
        for m in messages() where m.id == id { m.text = chat }
        do { try context.save() } catch { context.rollback(); return false }
        if onDisk { Self.protect() }
        return true
    }
    /// 標成好時刻，或拿掉
    func setDiaryGood(_ id: UUID, _ on: Bool) {
        for d in fetchDiary(id) { d.good = on }
        save()
    }
    /// 寫完感覺如何
    func setDiaryAfter(_ id: UUID, _ value: Int?) {
        for d in fetchDiary(id) { d.after = value }
        save()
    }
    /// 照片、地點、步數。給 nil 的那一樣不動
    func setDiaryExtras(_ id: UUID, photo: Bool?, place: String?, steps: Int?) {
        for d in fetchDiary(id) {
            if let p = photo { d.photo = p }
            if let p = place { d.place = p }
            if let s = steps { d.steps = s }
        }
        save()
    }
    func removeDiary(_ id: UUID) {
        for d in fetchDiary(id) { context.delete(d) }
        save()
        Self.photos()?.remove(id)   // 那篇的照片一起刪
    }
    /// 一篇的標籤整組換掉
    func setDiaryTags(_ id: UUID, _ tags: [String]) {
        for d in fetchDiary(id) { d.tagLine = BrowseRules.packTags(tags) }
        save()
    }
    /// 一篇換到另一本。空字串是預設那一本
    func setDiaryBook(_ id: UUID, _ book: String) {
        for d in fetchDiary(id) { d.book = book }
        save()
    }
    /// 一本改名或刪掉：裡面的日記整批換到另一本（空字串是預設那一本），日記一篇都不刪。回 false 是沒存成，全部維持原樣
    func moveDiaries(from: String, to: String) -> Bool {
        for d in savedDiaries() where d.book == from { d.book = to }
        do { try context.save() } catch { context.rollback(); return false }
        if onDisk { Self.protect() }
        return true
    }

    /// 打開 App 和回到前景時跑：超過天數的對話、到期又過了等待期的記憶（MemoryRules.shouldDelete）。
    /// 日記不在這裡刪，記著日記 id 的對話（牠的回覆、你們接著聊的）也不刪，那篇在就在
    func sweep(now: Date, keepDays: Int) {
        let cut = MemoryRules.chatCutoff(now: now, days: keepDays)
        let kept: Set<UUID> = Set(savedDiaries().map { (d: SavedDiary) -> UUID in d.id })
        for m in messages() where m.at < cut && !kept.contains(m.id) && !(m.diary.map { kept.contains($0) } ?? false) { context.delete(m) }
        for m in (try? context.fetch(FetchDescriptor<SavedMemory>())) ?? [] where MemoryRules.shouldDelete(m.note, now: now) { context.delete(m) }
        save()
    }
    /// 一鍵刪除：對話、記憶、日記全部。回 false 是沒刪乾淨
    func wipe() -> Bool {
        for m in messages() { context.delete(m) }
        for m in (try? context.fetch(FetchDescriptor<SavedMemory>())) ?? [] { context.delete(m) }
        for d in savedDiaries() { context.delete(d) }
        Self.setDraft("")
        Self.setShelf(BrowseRules.Shelf())
        do { try context.save() } catch { context.rollback(); return false }
        let photosGone: Bool = Self.photos()?.removeAll() ?? true   // 每一篇的照片，和還沒存的那一張
        return messages().isEmpty && memories().isEmpty && savedDiaries().isEmpty && photosGone
    }
}
