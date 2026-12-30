import SwiftUI

/// 回顧頁上給人看的字。只講次數和日期，不評這段過得怎麼樣
enum RecapText {
    static let title: String = "回顧"
    static let week: String = "每週"
    static let month: String = "每月"
    static let goodMark: String = "好時刻"
    static let foot: String = "這一頁是手機自己排的：把你寫過的字照日期列出來，沒有送出去，也沒有經過 AI。"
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

/// 每週、每月回顧：最上面一句只講次數，下面一項一項是那幾篇日記自己的字，點了打開那一篇。規則在 RecapRules.swift
struct RecapPage: View {
    @ObservedObject var model: CompanionModel
    /// 打開的那一篇裡按「給牠看」
    var show: (UUID) -> Void
    var talk: ((UUID) -> Void)?
    var body: some View { RecapBody(model: model, book: MoodBook.shared, show: show, talk: talk) }
}

private struct RecapBody: View {
    @ObservedObject var model: CompanionModel
    @ObservedObject var book: MoodBook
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
                if !page.entries.isEmpty { Rectangle().fill(Ink.ink).frame(height: 2).padding(.top, 16) }
                ForEach(page.entries) { (e: RecapRules.Entry) in
                    NavigationLink { DiaryEntryView(model: model, id: e.id, show: show, talk: talk) } label: { row(e) }.buttonStyle(.plain)
                }
                if page.moodTotal > 0 { moodBlock(page) }
                if !page.memories.isEmpty { memoryBlock(page.memories, p) }
                Text(RecapText.foot).font(.soft(.footnote)).foregroundStyle(Ink.soft).padding(.top, 30).padding(.bottom, 28)
            }
            .padding(EdgeInsets(top: 20, leading: 32, bottom: 0, trailing: 26))
        }
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 16))
    }

    /// 一篇：日期、底下畫線的標題（那篇的第一句）、接在後面的一兩行。讓人擔心的那一篇只有「這天有寫」
    private func row(_ e: RecapRules.Entry) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text(e.day).font(.soft(.footnote)).foregroundStyle(Ink.soft)
                    if e.good {
                        RibbonShape().fill(Ink.rose).frame(width: 8, height: 16).accessibilityHidden(true)
                        Text(RecapText.goodMark).font(.soft(.footnote)).foregroundStyle(Ink.soft)
                    }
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
