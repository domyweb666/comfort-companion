import SwiftUI

/// 回顧頁上給人看的字。只講次數和日期，不評這段過得怎麼樣
enum RecapText {
    static let title: String = "回顧"
    static let week: String = "每週"
    static let month: String = "每月"
    static let goodMark: String = "好時刻"
    static let foot: String = "這一頁是手機自己排的：把你寫過的字照日期列出來，沒有送出去，也沒有經過 AI。"
    /// 牠整理過的那一版（AI 版）用的字
    static let cost: String = "會算今天的 1 則"
    static let busy: String = "牠在整理…"
    static let again: String = "重新整理（算 1 則）"
    static let restHead: String = "其他幾篇"
    static let unseen: String = "沒給牠看"
    static func ask(_ p: RecapRules.Period) -> String { "請牠整理" + RecapRules.name(p) }
    static func footAI(_ made: Date) -> String {
        "上面那幾項是牠讀過你給牠看的日記之後整理的，整理的時間是 " + DiaryRules.dayText(made) + " " + DiaryRules.timeText(made)
            + "。沒給牠看的那幾篇沒有送出去，「其他幾篇」是手機自己照你寫的字排的。"
    }
    static let seeMoods: String = "看心情的月曆"
    static let seeMemories: String = "看牠記得的全部"
    static func goodLine(_ n: Int) -> String { "其中 \(n) 篇標了好時刻。" }
    static func moodHead(_ n: Int) -> String { "心情記了 \(n) 次" }
    static func memoryHead(_ p: RecapRules.Period) -> String { RecapRules.name(p) + "牠記下的事" }
}

/// 日記本最上面的兩個入口：回顧、心情
struct DiaryBookLinks: View {
    @ObservedObject var model: CompanionModel
    var show: (UUID) -> Void
    var talk: ((UUID) -> Void)?
    var body: some View {
        HStack(spacing: 10) {
            NavigationLink { RecapPage(model: model, show: show, talk: talk) } label: { chip("calendar", "每週、每月回顧") }.buttonStyle(.plain)
            NavigationLink { MoodStatsPage(model: model) } label: { chip("cloud.sun", MoodText.title) }.buttonStyle(.plain)
            Spacer(minLength: 0)
        }
        .padding(.bottom, 24)
    }
    private func chip(_ icon: String, _ title: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon).font(.system(size: 14, weight: .medium)).accessibilityHidden(true)
            Text(title).font(.soft(.subheadline)).lineLimit(1).minimumScaleFactor(0.7)
        }
        .foregroundStyle(Ink.ink)
        .padding(.horizontal, 14).frame(minHeight: 44)
        .overlay(Capsule().stroke(Ink.edge, lineWidth: 1.5)).contentShape(Capsule())
    }
}

/// 設定裡「日記」那一段多的兩列：回顧、心情
struct SettingsRecapRows: View {
    @ObservedObject var model: CompanionModel
    var show: (UUID) -> Void
    var body: some View {
        NavigationLink("每週、每月回顧") { RecapPage(model: model, show: show, talk: nil) }
        NavigationLink(MoodText.title) { MoodStatsPage(model: model) }
    }
}

/// 每週、每月回顧：最上面一句只講次數，下面一項一項是那幾篇日記自己的字，點了打開那一篇。規則在 RecapRules.swift。
/// 按了「請牠整理」之後，項目換成牠整理的（規則在 RecapAI.swift）；沒按、沒整理成、這段期間有讓人擔心的日記，都是手機自己排的那一版
struct RecapPage: View {
    @ObservedObject var model: CompanionModel
    /// 打開的那一篇裡按「給牠看」
    var show: (UUID) -> Void
    var talk: ((UUID) -> Void)?
    var body: some View { RecapBody(model: model, book: MoodBook.shared, recaps: RecapBook.shared, show: show, talk: talk) }
}

private struct RecapBody: View {
    @ObservedObject var model: CompanionModel
    @ObservedObject var book: MoodBook
    @ObservedObject var recaps: RecapBook
    var show: (UUID) -> Void
    var talk: ((UUID) -> Void)?
    @State private var span: RecapRules.Span = RecapRules.Span.week
    /// 每週、每月各自往前翻了幾格
    @State private var backWeek: Int = 0
    @State private var backMonth: Int = 0

    var body: some View {
        Group {
            if model.locked { LockedView(model: model) } else { content }
        }
        .modifier(SkyPage())
        .navigationTitle(RecapText.title).navigationBarTitleDisplayMode(.inline)
    }

    private func turn(_ by: Int) {
        if span == RecapRules.Span.week { backWeek = max(0, backWeek + by) } else { backMonth = max(0, backMonth + by) }
    }

    private var content: some View {
        let week: Bool = span == RecapRules.Span.week
        let back: Int = week ? backWeek : backMonth
        let p: RecapRules.Period = RecapRules.period(span, now: Date(), back: back)
        let page: RecapRules.Page = RecapRules.page(p, diaries: model.diaries, memories: model.memories, moods: book.notes, memoryOn: model.memoryOn)
        let earlier: Bool = RecapRules.hasEarlier(p, diaries: model.diaries, memories: model.memories, moods: book.notes, memoryOn: model.memoryOn)
        // 牠整理過、現在還能顯示的那一份。沒有就是 nil，整頁用手機自己排的
        let key: String = RecapAI.key(p)
        let ai: RecapAI.Saved? = recaps.find(key).flatMap { (s: RecapAI.Saved) -> RecapAI.Saved? in RecapAI.shown(s, p, model.diaries) }
        let stale: Bool = ai.map { (a: RecapAI.Saved) -> Bool in RecapAI.isStale(a, RecapAI.sendable(p, model.diaries)) } ?? false
        let busy: Bool = model.recapBusy == key
        let note: String? = model.recapNoteKey == key ? model.recapNote : nil
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                Picker("看哪一段", selection: $span) {
                    Text(RecapText.week).tag(RecapRules.Span.week)
                    Text(RecapText.month).tag(RecapRules.Span.month)
                }
                .pickerStyle(.segmented).padding(.bottom, 12)
                PagerRow(title: RecapRules.name(p), sub: RecapRules.rangeText(p), canBack: earlier, canForward: back > 0,
                         backLabel: week ? "前一週" : "前一個月", forwardLabel: week ? "後一週" : "後一個月",
                         goBack: { turn(1) }, goForward: { turn(-1) })
                Text(page.lead).font(.serif(19)).lineSpacing(4).foregroundStyle(Ink.ink)
                    .fixedSize(horizontal: false, vertical: true).padding(.top, 18)
                if page.good > 0 {
                    Text(RecapText.goodLine(page.good)).font(.soft(.subheadline)).foregroundStyle(Ink.soft).padding(.top, 6)
                }
                askBlock(p, ai: ai, stale: stale, busy: busy, note: note)
                if let a = ai { aiList(a, page) } else { plainList(page.entries) }
                if page.moodTotal > 0 { moodBlock(page) }
                if !page.memories.isEmpty { memoryBlock(page.memories, p) }
                Text(foot(ai)).font(.soft(.footnote)).foregroundStyle(Ink.soft).padding(.top, 30).padding(.bottom, 28)
            }
            .padding(EdgeInsets(top: 20, leading: 32, bottom: 0, trailing: 26))
        }
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 16))
    }

    private func foot(_ ai: RecapAI.Saved?) -> String {
        if let a = ai { return RecapText.footAI(a.made) }
        return RecapText.foot
    }

    /// 開頭那一句下面：牠的那一句、「請牠整理」的按鈕（按了才送）、整理中、沒整理成的那一行字。
    /// 專線卡片開著的時候不放按鈕，放那張卡片（卡片是危機那一套原本就有的，這裡只拿來用）
    @ViewBuilder private func askBlock(_ p: RecapRules.Period, ai: RecapAI.Saved?, stale: Bool, busy: Bool, note: String?) -> some View {
        if let a = ai, !a.lead.isEmpty {
            Text(a.lead).font(.serif(17)).lineSpacing(4).foregroundStyle(Ink.ink)
                .fixedSize(horizontal: false, vertical: true).padding(.top, 10)
        }
        if busy {
            HStack(spacing: 10) {
                ProgressView()
                Text(RecapText.busy).font(.serif(17)).foregroundStyle(Ink.soft)
            }
            .frame(minHeight: 44).padding(.top, 12)
            .accessibilityElement(children: .combine)
        } else if model.safety.showCard {
            CrisisCard(compact: false, close: nil).padding(.top, 16)
        } else if model.canRecap(p) {
            if ai == nil { askButton(p) } else if stale { againButton(p) }
        }
        if let line = note, !busy {
            Text(line).font(.soft(.footnote)).foregroundStyle(Ink.soft)
                .fixedSize(horizontal: false, vertical: true).padding(.top, 10)
        }
    }

    private func askButton(_ p: RecapRules.Period) -> some View {
        HStack(spacing: 12) {
            Button { model.makeRecap(p) } label: {
                Text(RecapText.ask(p)).font(.soft(.subheadline, .bold)).lineLimit(1).minimumScaleFactor(0.7)
                    .padding(.horizontal, 18).frame(minHeight: 44)
            }
            .buttonStyle(CoverButton())
            Text(RecapText.cost).font(.soft(.footnote)).foregroundStyle(Ink.soft)
            Spacer(minLength: 0)
        }
        .padding(.top, 14)
    }

    private func againButton(_ p: RecapRules.Period) -> some View {
        Button { model.makeRecap(p) } label: { more(RecapText.again) }.buttonStyle(.plain).padding(.top, 4)
    }

    /// 手機自己排的那一版
    private func plainList(_ entries: [RecapRules.Entry]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if !entries.isEmpty { Rectangle().fill(Ink.ink).frame(height: 2).padding(.top, 16) }
            ForEach(entries) { (e: RecapRules.Entry) in
                NavigationLink { DiaryEntryView(model: model, id: e.id, show: show, talk: talk) } label: { row(e, tag: "") }.buttonStyle(.plain)
            }
        }
    }

    /// 牠整理的那一版：上面是牠的項目，下面「其他幾篇」是牠沒整理到的（沒給牠看的、牠沒列的），用手機自己排的節錄
    private func aiList(_ a: RecapAI.Saved, _ page: RecapRules.Page) -> some View {
        let rows = RecapAI.rows(a, page.entries)
        let unseen: Set<UUID> = Set(model.diaries.filter { (n: DiaryNote) -> Bool in n.reply == nil }.map { (n: DiaryNote) -> UUID in n.id })
        return VStack(alignment: .leading, spacing: 0) {
            Rectangle().fill(Ink.ink).frame(height: 2).padding(.top, 16)
            ForEach(rows.items) { (r: RecapAI.Row) in
                NavigationLink { DiaryEntryView(model: model, id: r.diary, show: show, talk: talk) } label: { aiRow(r) }.buttonStyle(.plain)
            }
            if !rows.rest.isEmpty { head(RecapText.restHead) }
            ForEach(rows.rest) { (e: RecapRules.Entry) in
                NavigationLink { DiaryEntryView(model: model, id: e.id, show: show, talk: talk) } label: {
                    row(e, tag: unseen.contains(e.id) ? RecapText.unseen : "")
                }
                .buttonStyle(.plain)
            }
        }
    }

    /// 牠整理的一項：底下畫線的標題、一兩行、那篇日記的日期
    private func aiRow(_ r: RecapAI.Row) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(r.title).font(.serif(18)).foregroundStyle(Ink.ink).underline(true, color: Ink.edge)
                        .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(Ink.soft).accessibilityHidden(true)
                }
                Text(r.body).font(.serif(15)).lineSpacing(4).foregroundStyle(Ink.ink).multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Text(r.day).font(.soft(.footnote)).foregroundStyle(Ink.soft)
            }
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            Rectangle().fill(Ink.line).frame(height: 1)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("點兩下打開這篇日記")
    }

    /// 一篇：日期、底下畫線的標題（那篇的第一句）、接在後面的一兩行。讓人擔心的那一篇只有「這天有寫」。
    /// tag：日期旁邊多一個小字（「沒給牠看」），空的就不放
    private func row(_ e: RecapRules.Entry, tag: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text(e.day).font(.soft(.footnote)).foregroundStyle(Ink.soft)
                    if e.good {
                        RibbonShape().fill(Ink.rose).frame(width: 8, height: 16).accessibilityHidden(true)
                        Text(RecapText.goodMark).font(.soft(.footnote)).foregroundStyle(Ink.soft)
                    }
                    if !tag.isEmpty { Text(tag).font(.soft(.footnote)).foregroundStyle(Ink.soft) }
                }
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(e.title).font(.serif(18)).foregroundStyle(e.quiet ? Ink.soft : Ink.ink).underline(!e.quiet, color: Ink.edge)
                        .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(Ink.soft).accessibilityHidden(true)
                }
                if !e.body.isEmpty {
                    Text(e.body).font(.serif(15)).lineSpacing(4).foregroundStyle(Ink.ink).multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            Rectangle().fill(Ink.line).frame(height: 1)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("點兩下打開這篇日記")
    }

    private func head(_ title: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.serif(18)).foregroundStyle(Ink.ink)
            Rectangle().fill(Ink.ink).frame(height: 2)
        }
        .padding(.top, 34)
        .accessibilityAddTraits(.isHeader)
    }
    private func more(_ title: String) -> some View {
        Text(title).font(.soft(.subheadline)).foregroundStyle(Ink.ink).underline(true, color: Ink.edge)
            .frame(minHeight: 44).contentShape(Rectangle())
    }

    /// 心情打卡：只有各幾次
    private func moodBlock(_ page: RecapRules.Page) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            head(RecapText.moodHead(page.moodTotal))
            Text(MoodRules.countsText(page.moodCounts)).font(.serif(16)).lineSpacing(4).foregroundStyle(Ink.ink)
                .fixedSize(horizontal: false, vertical: true).padding(.top, 12)
            NavigationLink { MoodStatsPage(model: model) } label: { more(RecapText.seeMoods) }.buttonStyle(.plain).padding(.top, 2)
        }
    }

    /// 牠這段期間記下的事：照牠記的原樣列出來
    private func memoryBlock(_ notes: [MemoryNote], _ p: RecapRules.Period) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            head(RecapText.memoryHead(p))
            ForEach(notes, id: \.id) { (n: MemoryNote) in
                VStack(alignment: .leading, spacing: 3) {
                    Text(n.content).font(.serif(16)).lineSpacing(3).foregroundStyle(Ink.ink).fixedSize(horizontal: false, vertical: true)
                    Text(n.category.name).font(.soft(.footnote)).foregroundStyle(Ink.soft)
                }
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
                Rectangle().fill(Ink.line).frame(height: 1)
            }
            NavigationLink { MemoryPage(model: model) } label: { more(RecapText.seeMemories) }.buttonStyle(.plain).padding(.top, 2)
        }
    }
}
