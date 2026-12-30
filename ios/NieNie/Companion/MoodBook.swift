import Foundation
import SwiftUI

/// 心情打卡存在哪：跟日記同一個資料夾的一個檔案（moods.json），一樣的保護、一樣跟著備份走，「刪除全部資料」時一起刪。
/// 不進資料庫，所以不用動資料庫的結構。不送給 AI。規則都在 MoodRules.swift
@MainActor final class MoodBook: ObservableObject {
    static let shared = MoodBook()

    /// 新的在前
    @Published private(set) var notes: [MoodNote] = []
    /// 檔案讀進來了沒。讀不到（手機鎖著時檔案打不開）就先不讀，也不拿記憶體裡的去蓋掉檔案
    private var ready: Bool = false

    private init() { load() }

    private static func url() -> URL? { CompanionStore.sideURL("moods.json") }
    private static func sorted(_ list: [MoodNote]) -> [MoodNote] { list.sorted { (a: MoodNote, b: MoodNote) -> Bool in a.at > b.at } }

    /// 把檔案讀進來。還沒讀成之前先記在記憶體裡的那幾筆會併進去
    private func load() {
        guard !ready, let u = MoodBook.url() else { return }
        if !FileManager.default.fileExists(atPath: u.path) { ready = true; return }
        guard let data = try? Data(contentsOf: u), let saved = MoodRules.decode(data) else { return }
        let have: Set<UUID> = Set(saved.map { (n: MoodNote) -> UUID in n.id })
        let waiting: [MoodNote] = notes.filter { (n: MoodNote) -> Bool in !have.contains(n.id) }
        notes = MoodBook.sorted(saved + waiting)
        ready = true
        if !waiting.isEmpty { _ = save() }
    }

    /// 回 false 是沒寫進手機（這次只在記憶體裡，下次讀得到檔案時會補寫）
    @discardableResult private func save() -> Bool {
        load()
        guard ready, let u = MoodBook.url() else { return false }
        do {
            try MoodRules.encode(notes).write(to: u, options: [.atomic, .completeFileProtection])
            return true
        } catch { return false }
    }

    /// 記一筆。回那一筆的 id
    @discardableResult func add(_ mood: Mood, line: String = "", at: Date = Date()) -> UUID {
        let n = MoodNote(id: UUID(), at: at, mood: mood, line: MoodRules.clean(line))
        notes = MoodBook.sorted(notes + [n])
        save()
        return n.id
    }

    /// 補上或改掉那一句
    func setLine(_ id: UUID, _ line: String) {
        let text: String = MoodRules.clean(line)
        guard let i = notes.firstIndex(where: { (n: MoodNote) -> Bool in n.id == id }), notes[i].line != text else { return }
        notes[i].line = text
        save()
    }

    func remove(_ id: UUID) {
        guard notes.contains(where: { (n: MoodNote) -> Bool in n.id == id }) else { return }
        notes.removeAll { (n: MoodNote) -> Bool in n.id == id }
        save()
    }

    /// 把匯出檔裡的心情放回來。手機上已經有的跳過。回這次放進來幾筆
    func bringBack(_ got: [MoodRules.Imported]) -> Int {
        load()
        let fresh: [MoodRules.Imported] = MoodRules.fresh(got, have: notes)
        guard !fresh.isEmpty else { return 0 }
        // 檔案裡的時間只到分鐘。同一分鐘的好幾筆各差一秒，順序才跟原本一樣
        var perMinute: [Int: Int] = [:]
        var added: [MoodNote] = []
        for g in fresh {
            let minute: Int = Int((g.at.timeIntervalSince1970 / 60).rounded(.down))
            let k: Int = perMinute[minute, default: 0]
            perMinute[minute] = k + 1
            added.append(MoodNote(id: UUID(), at: g.at.addingTimeInterval(Double(min(k, 59))), mood: g.mood, line: g.line))
        }
        notes = MoodBook.sorted(notes + added)
        save()
        return added.count
    }

    /// 一鍵刪除：檔案刪掉。回 false 是沒刪乾淨
    func wipe() -> Bool {
        notes = []
        ready = true
        guard let u = MoodBook.url() else { return true }
        if !FileManager.default.fileExists(atPath: u.path) { return true }
        do { try FileManager.default.removeItem(at: u) } catch { return false }
        return true
    }
}
