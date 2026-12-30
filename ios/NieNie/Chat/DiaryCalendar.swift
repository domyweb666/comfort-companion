import SwiftUI

/// 日記本的月曆：一格一天，有寫的那天下面有一個點（標了好時刻的是書籤的顏色）。
/// 點那天打開那一篇；同一天寫了好幾篇的，先在月曆下面列出來選。可以往前翻到最早那一篇的月份，往後翻到這個月。
/// 哪幾天有寫由 BrowseRules.marks 算；鎖著的時候外面的 DiaryBookView 整頁換成 LockedView，輪不到這裡
struct DiaryCalendar: View {
    @ObservedObject var model: CompanionModel
    /// 已經照本子、標籤、搜尋的字篩過的
    let notes: [DiaryNote]
    var show: (UUID) -> Void
    var talk: ((UUID) -> Void)?
    /// 現在翻到哪個月（BrowseRules.monthIndex）
    @State private var at: Int = BrowseRules.monthIndex(of: Date())
    /// 點了寫好幾篇的那一天：幾號
    @State private var day: Int?

    private static let heads: [String] = ["日", "一", "二", "三", "四", "五", "六"]
    private static let columns: [GridItem] = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)

    var body: some View {
        let ym = BrowseRules.yearMonth(at)
        let page: BrowseRules.MonthPage = BrowseRules.page(year: ym.year, month: ym.month)
        let marks: [Int: BrowseRules.DayMark] = BrowseRules.marks(notes, year: ym.year, month: ym.month)
        let nowIndex: Int = BrowseRules.monthIndex(of: Date())
        let first: Int = min(BrowseRules.firstMonth(notes) ?? nowIndex, nowIndex)
        let today = BrowseRules.ymd(Date())
        let todayDay: Int = (today.year == ym.year && today.month == ym.month) ? today.day : 0
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 8) {
                Text(DiaryDate.monthName(ym.month)).font(.serif(34, bold: true, .title)).foregroundStyle(Ink.ink)
                Text(String(ym.year)).font(.serif(18)).foregroundStyle(Ink.soft)
                Spacer(minLength: 0)
                step("chevron.left", BrowseText.prevMonth, enabled: at > first) { at -= 1; day = nil }
                step("chevron.right", BrowseText.nextMonth, enabled: at < nowIndex) { at += 1; day = nil }
            }
            Rectangle().fill(Ink.ink).frame(height: 2).padding(.top, 8)
            LazyVGrid(columns: DiaryCalendar.columns, spacing: 4) {
                ForEach(0..<7, id: \.self) { (i: Int) in
                    Text(DiaryCalendar.heads[i]).font(.system(size: 12)).foregroundStyle(Ink.soft)
                        .frame(maxWidth: .infinity, minHeight: 28).accessibilityHidden(true)
                }
                ForEach(0..<page.leading, id: \.self) { (_: Int) in
                    Color.clear.frame(height: 48).accessibilityHidden(true)
                }
                ForEach(1...page.days, id: \.self) { (d: Int) in
                    cell(d, marks[d], month: ym.month, today: d == todayDay)
                }
            }
            .padding(.top, 8)
            Text(BrowseText.legend).font(.soft(.footnote)).foregroundStyle(Ink.soft).padding(.top, 12)
            if let d = day, let m = marks[d], m.ids.count > 1 {
                Text(BrowseText.dayHead(month: ym.month, day: d, count: m.ids.count)).font(.soft(.subheadline, .bold)).foregroundStyle(Ink.ink)
                    .padding(.top, 22).accessibilityAddTraits(.isHeader)
                Rectangle().fill(Ink.line).frame(height: 1).padding(.top, 8)
                ForEach(m.ids, id: \.self) { (id: UUID) in
                    if let n = notes.first(where: { $0.id == id }) {
                        NavigationLink { DiaryEntryView(model: model, id: n.id, show: show, talk: talk) } label: { row(n) }.buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func step(_ icon: String, _ label: String, enabled: Bool, _ tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            Image(systemName: icon).font(.system(size: 16, weight: .semibold)).foregroundStyle(Ink.ink)
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(!enabled).opacity(enabled ? 1 : 0.3)
        .accessibilityLabel(label)
    }

    /// 一天。寫一篇的直接打開；寫好幾篇的點了在下面列出來；沒寫的不能點
    @ViewBuilder private func cell(_ d: Int, _ mark: BrowseRules.DayMark?, month: Int, today: Bool) -> some View {
        if let m = mark, m.ids.count == 1 {
            NavigationLink { DiaryEntryView(model: model, id: m.ids[0], show: show, talk: talk) } label: {
                face(d, m, month: month, today: today, picked: false)
            }
            .buttonStyle(.plain)
            .accessibilityHint("點兩下打開這一篇")
        } else if let m = mark {
            Button { day = (day == d) ? nil : d } label: {
                face(d, m, month: month, today: today, picked: day == d)
            }
            .buttonStyle(.plain)
            .accessibilityHint("點兩下在下面列出這幾篇")
        } else {
            face(d, nil, month: month, today: today, picked: false)
        }
    }

    private func face(_ d: Int, _ m: BrowseRules.DayMark?, month: Int, today: Bool, picked: Bool) -> some View {
        var dot: Color = Color.clear
        if let m { dot = m.good ? Ink.rose : Ink.ink }
        return VStack(spacing: 4) {
            Text("\(d)").font(.serifFixed(17)).foregroundStyle(m == nil ? Ink.soft : Ink.ink)
            Circle().fill(dot).frame(width: 7, height: 7)
        }
        .frame(maxWidth: .infinity, minHeight: 48)
        .background(RoundedRectangle(cornerRadius: 8).fill(picked ? Ink.mine : Color.clear))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(today ? Ink.edge : Color.clear, lineWidth: 1.5))
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(BrowseText.dayLabel(month: month, day: d, count: m?.ids.count ?? 0, good: m?.good ?? false) + (today ? "，今天" : ""))
    }

    /// 同一天好幾篇時，下面列的一列：幾點寫的、第一行
    private func row(_ n: DiaryNote) -> some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                Text(DiaryRules.timeText(n.at)).font(.system(size: 13)).foregroundStyle(Ink.soft).frame(width: 50, alignment: .leading).padding(.top, 3)
                Text(DiaryRules.preview(n.text)).font(.serif(16)).lineSpacing(3).lineLimit(2).multilineTextAlignment(.leading)
                    .foregroundStyle(Ink.ink).frame(maxWidth: .infinity, alignment: .leading)
                if n.good { RibbonShape().fill(Ink.rose).frame(width: 11, height: 24).accessibilityLabel(DiaryText.good) }
            }
            .padding(.vertical, 15)
            Rectangle().fill(Ink.line).frame(height: 1)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}
