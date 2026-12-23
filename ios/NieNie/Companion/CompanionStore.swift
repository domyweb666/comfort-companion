import Foundation
import SwiftData

/// 對話和記憶，只在這支手機上。檔案用最嚴格的保護（鎖定時讀不到），也不進 iCloud 備份
@Model final class SavedMessage {
    @Attribute(.unique) var id: UUID
    var role: String
    var text: String
    var at: Date
    init(id: UUID, role: String, text: String, at: Date) { self.id = id; self.role = role; self.text = text; self.at = at }
}

@Model final class SavedMemory {
    @Attribute(.unique) var id: UUID
    var category: String
    var content: String
    var created: Date
    var expires: Date?
    init(_ n: MemoryNote) { id = n.id; category = n.category.rawValue; content = n.content; created = n.created; expires = n.expires }
    var note: MemoryNote { MemoryNote(id: id, category: MemoryCategory(rawValue: category) ?? .remember, content: content, created: created, expires: expires) }
}

@MainActor final class CompanionStore {
    private let context: ModelContext
    /// false：檔案打不開，這次只放記憶體，關掉 App 就沒了
    let onDisk: Bool

    init(inMemory: Bool = false) {
        let schema = Schema([SavedMessage.self, SavedMemory.self])
        var made: ModelContainer?
        if !inMemory, let url = Self.fileURL() {
            made = try? ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none))
        }
        onDisk = made != nil
        // 記憶體版只有結構寫錯才會失敗，那是寫程式時就會看到的錯
        let c = made ?? (try! ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)))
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
            var v = URLResourceValues(); v.isExcludedFromBackup = true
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
    func add(id: UUID, role: String, text: String, at: Date) { context.insert(SavedMessage(id: id, role: role, text: text, at: at)); save() }
    func memories() -> [MemoryNote] { ((try? context.fetch(FetchDescriptor<SavedMemory>(sortBy: [SortDescriptor(\.created, order: .reverse)]))) ?? []).map { $0.note } }
    func add(_ n: MemoryNote) { context.insert(SavedMemory(n)); save() }
    func update(_ id: UUID, content: String) {
        for m in fetch(id) { m.content = content }
        save()
    }
    func remove(_ id: UUID) { for m in fetch(id) { context.delete(m) }; save() }
    func removeAllMemories() { for m in (try? context.fetch(FetchDescriptor<SavedMemory>())) ?? [] { context.delete(m) }; save() }
    private func fetch(_ id: UUID) -> [SavedMemory] { (try? context.fetch(FetchDescriptor<SavedMemory>(predicate: #Predicate { $0.id == id }))) ?? [] }

    /// 打開 App 和回到前景時跑：超過天數的對話、過期的記憶
    func sweep(now: Date, keepDays: Int) {
        let cut = MemoryRules.chatCutoff(now: now, days: keepDays)
        for m in messages() where m.at < cut { context.delete(m) }
        for m in (try? context.fetch(FetchDescriptor<SavedMemory>())) ?? [] where MemoryRules.isExpired(m.note, now: now) { context.delete(m) }
        save()
    }
    /// 一鍵刪除：對話和記憶全部。回 false 是沒刪乾淨
    func wipe() -> Bool {
        for m in messages() { context.delete(m) }
        for m in (try? context.fetch(FetchDescriptor<SavedMemory>())) ?? [] { context.delete(m) }
        do { try context.save() } catch { context.rollback(); return false }
        return messages().isEmpty && memories().isEmpty
    }
}
