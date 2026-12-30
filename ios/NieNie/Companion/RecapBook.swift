import Foundation
import SwiftUI

/// 牠整理過的回顧存在哪：跟日記同一個資料夾的一個檔案（recaps.json），一樣的保護、一樣跟著備份走，「刪除全部資料」時一起刪。
/// 一段期間（一週、一個月）只留最新的一份。規則都在 RecapAI.swift
@MainActor final class RecapBook: ObservableObject {
    static let shared = RecapBook()

    @Published private(set) var saved: [RecapAI.Saved] = []
    /// 檔案讀進來了沒。讀不到（手機鎖著時檔案打不開）就先不讀，也不拿記憶體裡的去蓋掉檔案
    private var ready: Bool = false

    private init() { load() }

    private static func url() -> URL? { CompanionStore.sideURL("recaps.json") }

    /// 把檔案讀進來。還沒讀成之前先記在記憶體裡的那幾份比較新，同一段期間的用記憶體裡的
    private func load() {
        guard !ready, let u = RecapBook.url() else { return }
        if !FileManager.default.fileExists(atPath: u.path) { ready = true; return }
        guard let data = try? Data(contentsOf: u), let old = RecapAI.decode(data) else { return }
        let waiting: [RecapAI.Saved] = saved
        let have: Set<String> = Set(waiting.map { (s: RecapAI.Saved) -> String in s.key })
        saved = old.filter { (s: RecapAI.Saved) -> Bool in !have.contains(s.key) } + waiting
        ready = true
        if !waiting.isEmpty { _ = save() }
    }

    /// 回 false 是沒寫進手機（這次只在記憶體裡，下次讀得到檔案時會補寫）
    @discardableResult private func save() -> Bool {
        load()
        guard ready, let u = RecapBook.url() else { return false }
        do {
            try RecapAI.encode(saved).write(to: u, options: [.atomic, .completeFileProtection])
            return true
        } catch { return false }
    }

    /// 這段期間存的那一份。沒有就是 nil
    func find(_ key: String) -> RecapAI.Saved? {
        saved.first { (s: RecapAI.Saved) -> Bool in s.key == key }
    }

    /// 存一份。同一段期間舊的那一份換掉
    func put(_ s: RecapAI.Saved) {
        load()
        saved.removeAll { (x: RecapAI.Saved) -> Bool in x.key == s.key }
        saved.append(s)
        save()
    }

    /// 刪掉一篇日記之後：牠整理那一篇的字也拿掉，整份空了就整份拿掉
    func forget(diary id: UUID) {
        load()
        let next: [RecapAI.Saved] = saved.map { (s: RecapAI.Saved) -> RecapAI.Saved in RecapAI.forget(s, diary: id) }
            .filter { (s: RecapAI.Saved) -> Bool in !s.items.isEmpty }
        guard next != saved else { return }
        saved = next
        save()
    }

    /// 一鍵刪除：檔案刪掉。回 false 是沒刪乾淨
    func wipe() -> Bool {
        saved = []
        ready = true
        guard let u = RecapBook.url() else { return true }
        if !FileManager.default.fileExists(atPath: u.path) { return true }
        do { try FileManager.default.removeItem(at: u) } catch { return false }
        return true
    }
}
