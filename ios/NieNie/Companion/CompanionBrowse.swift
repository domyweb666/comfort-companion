import Foundation

/// 標籤和分本：畫面按了之後要做的事。規則在 BrowseRules，存在 CompanionStore。
/// 這裡的東西都不經過 AI、不連網；鎖著的時候一律不動
extension CompanionModel {
    /// 新寫的一篇放哪一本（空字串是預設那一本）
    var writeBook: String { BrowseRules.writeBook(shelf) }

    /// 打開日記本、放回一份備份之後對一次帳：日記用到、書架上沒有的本子補上去
    func loadShelf() {
        let had: BrowseRules.Shelf = CompanionStore.shelf()
        let s: BrowseRules.Shelf = BrowseRules.tidy(had, notes: diaries)
        if s != had { CompanionStore.setShelf(s) }
        if s != shelf { shelf = s }
    }
    private func keepShelf(_ s: BrowseRules.Shelf) {
        shelf = s
        CompanionStore.setShelf(s)
    }

    /// 換看哪一本。nil 是全部、空字串是預設那一本
    func pickBook(_ book: String?) {
        guard !locked else { return }
        var s: BrowseRules.Shelf = shelf
        s.now = book
        keepShelf(BrowseRules.tidy(s, notes: diaries))
    }
    /// 開一本，順便切過去。回 nil 是開好了。已經有同名的那一本：直接切過去看它，也回 nil
    func addBook(_ raw: String) -> BrowseRules.BookProblem? {
        guard !locked else { return .notSaved }
        if let name = BrowseRules.cleanBook(raw), let same = shelf.books.first(where: { (b: String) -> Bool in BrowseRules.sameBook(b, name) }) {
            pickBook(same)
            return nil
        }
        if let p = BrowseRules.bookProblem(raw, in: shelf) { return p }
        guard let s = BrowseRules.adding(book: raw, to: shelf) else { return .notSaved }
        keepShelf(s)
        return nil
    }
    /// 改名：裡面的日記跟著換。回 nil 是改好了
    func renameBook(_ old: String, to raw: String) -> BrowseRules.BookProblem? {
        guard !locked else { return .notSaved }
        if let p = BrowseRules.bookProblem(raw, in: shelf, renaming: old) { return p }
        guard let s = BrowseRules.renaming(book: old, to: raw, in: shelf), let name = BrowseRules.cleanBook(raw) else { return .notSaved }
        if name == old { return nil }
        guard store.moveDiaries(from: old, to: name) else { return .notSaved }
        keepShelf(s)
        reloadDiaries()
        return nil
    }
    /// 刪掉一本：裡面的日記搬回預設那一本，一篇都不刪。回 false 是沒搬成，那一本還在
    @discardableResult
    func deleteBook(_ book: String) -> Bool {
        guard !locked, !book.isEmpty else { return false }
        guard store.moveDiaries(from: book, to: "") else { return false }
        keepShelf(BrowseRules.removing(book: book, from: shelf))
        reloadDiaries()
        return true
    }
    /// 一篇換到另一本。空字串是預設那一本
    func moveDiary(_ id: UUID, to book: String) {
        guard !locked, let n = diaries.first(where: { $0.id == id }), n.book != book else { return }
        guard book.isEmpty || shelf.books.contains(book) else { return }
        store.setDiaryBook(id, book)
        reloadDiaries()
    }
    /// 一篇的標籤整組換掉（加、改、拿掉都走這裡）。會照 BrowseRules.cleanTags 整理
    func setTags(_ id: UUID, _ tags: [String]) {
        guard !locked, let n = diaries.first(where: { $0.id == id }) else { return }
        let clean: [String] = BrowseRules.cleanTags(tags)
        guard clean != n.tags else { return }
        store.setDiaryTags(id, clean)
        reloadDiaries()
    }
}
