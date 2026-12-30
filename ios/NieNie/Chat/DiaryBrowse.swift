import SwiftUI

/// 日記本上面那幾樣：換看哪一本、那年今天、標籤；和單篇頁上的標籤、放在哪一本。月曆在 DiaryCalendar.swift。
/// 規則都在 BrowseRules，這裡只管畫。全部只用手機上的資料，不經過 AI
enum BrowseText {
    static let newBook: String = "＋ 開一本"
    static let firstBook: String = "＋ 開另一本日記"
    static let newBookAsk: String = "新的一本叫什麼？"
    static let bookHint: String = "例如：工作"
    static let bookLimit: String = "名字最多 \(BrowseRules.bookChars) 個字。"
    static let renameAsk: String = "這一本要改叫什麼？"
    static let rename: String = "改名"
    static let remove: String = "刪掉這一本"
    static let taken: String = "已經有一本叫這個名字了。"
    static let notSaved: String = "沒有存成，再試一次。"
    static let emptyBook: String = "這一本還沒有日記。"
    static let toList: String = "換成清單"
    static let toCalendar: String = "換成月曆"
    static let addTag: String = "＋ 加標籤"
    static let tagAsk: String = "這篇要貼什麼標籤？"
    static let tagEdit: String = "改這個標籤"
    static let tagHint: String = "例如：家人"
    static let tagLimit: String = "一篇最多 \(BrowseRules.maxTags) 個，每個 \(BrowseRules.tagChars) 個字以內。"
    static let dropTag: String = "拿掉這個標籤"
    static let prevMonth: String = "上個月"
    static let nextMonth: String = "下個月"
    static let legend: String = "有點的那天有寫。粉紅色的點是標了好時刻的那天。"

    /// 新寫的日記會放進哪一本
    static func goesTo(_ title: String) -> String { "新寫的日記會放進「\(title)」。" }
    static func removeAsk(_ book: String, count: Int) -> String {
        if count == 0 { return "刪掉「\(book)」這一本？裡面沒有日記。" }
        return "刪掉「\(book)」這一本？裡面的 \(count) 篇會搬回「\(BrowseRules.mainBook)」，日記不會刪。"
    }
    static func inBook(_ title: String) -> String { "放在「\(title)」" }
    static func dayHead(month: Int, day: Int, count: Int) -> String { "\(month) 月 \(day) 日寫了 \(count) 篇" }
    static func dayLabel(month: Int, day: Int, count: Int, good: Bool) -> String {
        var s: String = "\(month) 月 \(day) 日"
        if count == 0 { return s + "，沒有寫" }
        s += "，\(count) 篇"
        if good { s += "，有好時刻" }
        return s
    }
    static func thatDay(_ years: Int) -> String { BrowseRules.yearsText(years) + "你寫了" }
}

/// 可以按的小藥丸：選著的是深色底
struct BrowseChip: View {
    let title: String
    let on: Bool
    var tap: () -> Void
    var body: some View {
        Button(action: tap) {
            Text(title).font(.soft(.subheadline, on ? .bold : .medium)).lineLimit(1)
                .foregroundStyle(on ? Color.white : Ink.ink)
                .padding(.horizontal, 14).frame(minHeight: 34)
                .background(Capsule().fill(on ? Ink.cover : Color.white).overlay(Capsule().stroke(on ? Ink.cover : Ink.edge, lineWidth: 1.5)))
                .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? AccessibilityTraits.isSelected : AccessibilityTraits())
    }
}

/// 日記本最上面：看哪一本。還沒開過別本的時候只有一行小字，不佔地方
struct BookBar: View {
    @ObservedObject var model: CompanionModel
    @State private var naming: Bool = false
    @State private var renaming: Bool = false
    @State private var askRemove: Bool = false
    /// 正在改名、要刪的是哪一本
    @State private var target: String = ""
    @State private var name: String = ""
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if model.shelf.books.isEmpty {
                first
            } else {
                chips
                under
            }
        }
        .alert(BrowseText.newBookAsk, isPresented: $naming) {
            TextField(BrowseText.bookHint, text: $name)
            Button("好") { add() }
            Button("取消", role: .cancel) {}
        } message: { Text(BrowseText.bookLimit) }
        .alert(BrowseText.renameAsk, isPresented: $renaming) {
            TextField(BrowseText.bookHint, text: $name)
            Button("好") { rename() }
            Button("取消", role: .cancel) {}
        } message: { Text(BrowseText.bookLimit) }
        .alert(problem ?? "", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) { Button("好") {} }
        .confirmationDialog(BrowseText.removeAsk(target, count: BrowseRules.count(model.diaries, book: target)), isPresented: $askRemove, titleVisibility: .visible) {
            Button(BrowseText.remove, role: .destructive) { if !model.deleteBook(target) { say(BrowseText.notSaved) } }
            Button("取消", role: .cancel) {}
        }
    }

    private var first: some View {
        Button { name = ""; naming = true } label: {
            Text(BrowseText.firstBook).font(.soft(.footnote)).foregroundStyle(Ink.ink).underline(true, color: Ink.edge)
                .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                BrowseChip(title: BrowseRules.allBooks, on: model.shelf.now == nil) { model.pickBook(nil) }
                BrowseChip(title: BrowseRules.mainBook, on: model.shelf.now == "") { model.pickBook("") }
                ForEach(model.shelf.books, id: \.self) { (b: String) in
                    BrowseChip(title: b, on: model.shelf.now == b) { model.pickBook(b) }
                }
                if model.shelf.books.count < BrowseRules.maxBooks {
                    BrowseChip(title: BrowseText.newBook, on: false) { name = ""; naming = true }
                }
            }
        }
    }

    /// 藥丸下面那一行：新寫的放哪一本；選著自己開的那一本時，右邊可以改名、刪掉
    private var under: some View {
        HStack(spacing: 16) {
            Text(BrowseText.goesTo(BrowseRules.title(model.writeBook))).font(.soft(.footnote)).foregroundStyle(Ink.soft)
                .lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
            if let b = model.shelf.now, model.shelf.books.contains(b) {
                small(BrowseText.rename, Ink.ink) { target = b; name = b; renaming = true }
                small(BrowseText.remove, Ink.danger) { target = b; askRemove = true }
            }
        }
    }
    private func small(_ title: String, _ color: Color, _ tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            Text(title).font(.soft(.footnote)).foregroundStyle(color).underline(true, color: Ink.edge).fixedSize()
                .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func add() {
        guard let p = model.addBook(name) else { return }
        if p == .notSaved { say(BrowseText.notSaved) }   // 沒打字就當作沒按；同名的那一本 addBook 已經直接切過去了
    }
    private func rename() {
        guard let p = model.renameBook(target, to: name) else { return }
        if p == .taken { say(BrowseText.taken) } else if p == .notSaved { say(BrowseText.notSaved) }
    }
    /// 上一個對話框收起來之後才跳得出下一個，晚一點再說
    private func say(_ text: String) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { problem = text }
    }
}

/// 那年今天：以前的今天有寫，才有這張小卡；點了打開那一篇。專線卡片開著、或最近寫過讓人擔心的話時不出現
struct OnThisDayCard: View {
    @ObservedObject var model: CompanionModel
    var show: (UUID) -> Void
    var talk: ((UUID) -> Void)?

    var body: some View {
        if !model.safety.showCard, !model.safety.inCrisis, let m = BrowseRules.onThisDay(model.diaries, now: Date()) {
            NavigationLink { DiaryEntryView(model: model, id: m.note.id, show: show, talk: talk) } label: {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Image(systemName: "clock.arrow.circlepath").font(.system(size: 12, weight: .medium)).accessibilityHidden(true)
                        Text(BrowseText.thatDay(m.years)).font(.soft(.footnote))
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold)).accessibilityHidden(true)
                    }
                    .foregroundStyle(Ink.soft)
                    Text(DiaryRules.preview(m.note.text)).font(.serif(16)).lineSpacing(3).lineLimit(2).multilineTextAlignment(.leading)
                        .foregroundStyle(Ink.ink).frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 16).padding(.vertical, 14)
                .background(RoundedRectangle(cornerRadius: 4).fill(Color.white).shadow(color: Ink.ink.opacity(0.14), radius: 8, y: 4))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityHint("點兩下打開那一篇")
        }
    }
}

/// 這一本用過的標籤，點一個只看那個標籤的日記，再點一次看回全部
struct TagBar: View {
    let counts: [BrowseRules.TagCount]
    /// 現在選著的（已經確認過還有人在用）
    let picked: String?
    @Binding var tag: String?

    var body: some View {
        if !counts.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(counts) { (c: BrowseRules.TagCount) in
                        BrowseChip(title: "#\(c.tag) \(c.count)", on: isOn(c)) { tag = isOn(c) ? nil : c.tag }
                            .accessibilityLabel("標籤 \(c.tag)，\(c.count) 篇")
                    }
                }
            }
        }
    }
    private func isOn(_ c: BrowseRules.TagCount) -> Bool {
        guard let p = picked else { return false }
        return BrowseRules.sameTag(p, c.tag)
    }
}

/// 單篇頁，日記的字下面：這篇的標籤（點一個可以改或拿掉）、加標籤、放在哪一本
struct EntryBrowsePart: View {
    @ObservedObject var model: CompanionModel
    let note: DiaryNote
    @State private var adding: Bool = false
    @State private var editing: Bool = false
    /// 正在改的是哪一個標籤
    @State private var target: String = ""
    @State private var name: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(note.tags, id: \.self) { (t: String) in
                        BrowseChip(title: "#" + t, on: false) { target = t; name = t; editing = true }
                            .accessibilityHint("點兩下改這個標籤，或拿掉")
                    }
                    if note.tags.count < BrowseRules.maxTags {
                        Button { name = ""; adding = true } label: {
                            Text(BrowseText.addTag).font(.soft(.subheadline)).foregroundStyle(Ink.soft).fixedSize()
                                .frame(minHeight: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            if !model.shelf.books.isEmpty { bookMenu }
        }
        .alert(BrowseText.tagAsk, isPresented: $adding) {
            TextField(BrowseText.tagHint, text: $name)
            Button("好") { if let next = BrowseRules.adding(name, to: note.tags) { model.setTags(note.id, next) } }
            Button("取消", role: .cancel) {}
        } message: { Text(BrowseText.tagLimit) }
        .alert(BrowseText.tagEdit, isPresented: $editing) {
            TextField(BrowseText.tagHint, text: $name)
            Button("存起來") { model.setTags(note.id, BrowseRules.renaming(target, to: name, in: note.tags)) }
            Button(BrowseText.dropTag, role: .destructive) { model.setTags(note.id, BrowseRules.removing(target, from: note.tags)) }
            Button("取消", role: .cancel) {}
        }
    }

    private var bookMenu: some View {
        Menu {
            Button(BrowseRules.mainBook) { model.moveDiary(note.id, to: "") }
            ForEach(model.shelf.books, id: \.self) { (b: String) in
                Button(b) { model.moveDiary(note.id, to: b) }
            }
        } label: {
            HStack(spacing: 4) {
                Text(BrowseText.inBook(BrowseRules.title(note.book))).font(.soft(.footnote))
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 10, weight: .medium)).accessibilityHidden(true)
            }
            .foregroundStyle(Ink.soft).frame(minHeight: 44).contentShape(Rectangle())
        }
        .accessibilityHint("點兩下換到另一本")
    }
}
