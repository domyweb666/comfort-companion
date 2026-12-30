import SwiftUI
import UIKit

/// 心情打卡畫面上給人看的字。五種心情的名字在 MoodRules.swift 的 Mood.name
enum MoodText {
    /// 主畫面那顆按鈕下面的字；剛寫完日記時換成第二句
    static let door: String = "心情"
    static let nudge: String = "順手選一個"
    static let doorLabel: String = "記一下現在的心情"
    static let ask: String = "現在心情怎麼樣？"
    static let askHint: String = "點一個就記下來了，不用打字。"
    static let saved: String = "記下來了"
    static let linePrompt: String = "想多說一句就寫在這裡"
    static let lineHint: String = "可以不寫。"
    static let redo: String = "選錯了，重選"
    static let title: String = "心情"
    static let addNow: String = "記一筆現在的心情"
    static let none: String = "這個月沒有記心情。"
    static let listHead: String = "這個月記的"
    static let foot: String = "心情只存在這支手機上，牠讀不到，也不會送出去。匯出日記的時候會一起存出來。"
    static let askDelete: String = "刪掉這一筆心情？"

    static func lineLeft(_ raw: String) -> String {
        let n: Int = raw.trimmingCharacters(in: .whitespacesAndNewlines).count
        if n > MoodRules.maxLine { return "太長了，只會留前 \(MoodRules.maxLine) 個字。" }
        return lineHint
    }
    /// 從匯出檔放回來之後跳出來的那一句。diary：日記那邊原本要講的話
    static func broughtBack(_ diary: String, diaries: Int, moods: Int, added: Int) -> String {
        if moods == 0 { return diary }
        let mine: String = added == 0 ? "心情 \(moods) 筆手機上都有了，沒有多放。" : "心情放回來 \(added) 筆。"
        return diaries == 0 ? mine : diary + "\n" + mine
    }
}

/// 五種心情的顏色：晴天的黃到下大雨的深藍。統計頁的色塊和圓點都用這一組
enum MoodLook {
    static func color(_ m: Mood) -> Color {
        switch m {
        case .bright: return Color(uiColor: UIColor(hex: 0xF4C95D))
        case .fine: return Color(uiColor: UIColor(hex: 0xB5D99C))
        case .plain: return Color(uiColor: UIColor(hex: 0xCDD1DE))
        case .low: return Color(uiColor: UIColor(hex: 0x9DB4DE))
        case .rough: return Color(uiColor: UIColor(hex: 0x7C87BD))
        }
    }
}

/// 一顆心情的圓點：底色加天氣小圖示
struct MoodDot: View {
    let mood: Mood
    var size: CGFloat = 48
    var body: some View {
        Image(systemName: mood.symbol).font(.system(size: size * 0.42, weight: .medium)).foregroundStyle(Ink.ink)
            .frame(width: size, height: size)
            .background(Circle().fill(MoodLook.color(mood)))
            .accessibilityHidden(true)
    }
}

/// 主畫面上的入口：那本書右邊的一顆小按鈕，點了選心情。寫完日記十分鐘內，下面的字換成「順手選一個」
struct MoodDoor: View {
    @ObservedObject var model: CompanionModel
    /// 背景是暗的（星空、夜晚的房間）：用白色
    let night: Bool
    var body: some View { MoodDoorBody(model: model, book: MoodBook.shared, night: night) }
}

private struct MoodDoorBody: View {
    @ObservedObject var model: CompanionModel
    @ObservedObject var book: MoodBook
    let night: Bool
    @Environment(\.scenePhase) private var scenePhase
    @State private var picking: Bool = false

    private var nudge: Bool {
        if model.locked || model.safety.showCard || model.safety.inCrisis { return false }
        let last: DiaryNote? = model.diaries.first
        return MoodRules.nudge(lastDiaryAt: last?.at, lastDiaryLevel: last?.level ?? 0, moods: book.notes, now: Date())
    }

    var body: some View {
        let color: Color = night ? Color.white : Palette.ink
        let on: Bool = nudge
        Button { picking = true } label: {
            VStack(spacing: 3) {
                Image(systemName: "cloud.sun").font(.system(size: 21, weight: .regular))
                    .frame(width: 44, height: 44)
                    .overlay(Circle().stroke(color.opacity(on ? 0.9 : 0.35), lineWidth: 1.5))
                Text(on ? MoodText.nudge : MoodText.door).font(.system(size: 12, weight: .medium)).lineLimit(1).fixedSize()
            }
            .foregroundStyle(color)
            .shadow(color: Color.black.opacity(night ? 0.7 : 0), radius: 4, y: 1)
            .frame(minWidth: 56, minHeight: 66).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(MoodText.doorLabel)
        .sheet(isPresented: $picking) {
            MoodSheet(book: book, close: { picking = false })
                .modifier(PrivacyVeil(on: model.lockOn && scenePhase != .active))
        }
    }
}

/// 選心情的那一頁：點一個就存了。存好之後可以多寫一句（不寫也行），或重選
struct MoodSheet: View {
    @ObservedObject var book: MoodBook
    var close: () -> Void
    @State private var saved: UUID?
    @State private var picked: Mood?
    @State private var line: String = ""
    /// 那一句裡有讓人擔心的字：先把專線放出來，再按一次「好」才關
    @State private var worried: Bool = false
    @FocusState private var typing: Bool

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let m = picked { done(m) } else { pick }
                }
                .foregroundStyle(Palette.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(24).padding(.top, 8)
            }
            .scrollDismissesKeyboard(.interactively)
            if picked != nil {
                PageButton(title: "好") { finish() }.padding(.horizontal, 24).padding(.vertical, 14)
            }
        }
        .background(Palette.paper.ignoresSafeArea())
        .presentationDetents([.medium, .large])
        .onDisappear { keepLine() }
    }

    @ViewBuilder private var pick: some View {
        Text(MoodText.ask).font(.soft(.title2, .heavy))
        Text(MoodText.askHint).font(.soft(.callout)).foregroundStyle(Palette.inkSoft)
        HStack(alignment: .top, spacing: 0) {
            ForEach(Mood.allCases, id: \.self) { (m: Mood) in
                Button { choose(m) } label: {
                    VStack(spacing: 6) {
                        MoodDot(mood: m, size: 52)
                        Text(m.name).font(.soft(.footnote, .bold)).foregroundStyle(Palette.ink).lineLimit(1).minimumScaleFactor(0.6)
                    }
                    .frame(maxWidth: .infinity, minHeight: 84).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(m.name)
            }
        }
        .padding(.top, 8)
    }

    @ViewBuilder private func done(_ m: Mood) -> some View {
        HStack(spacing: 12) {
            MoodDot(mood: m, size: 44)
            Text(MoodText.saved + "：" + m.name).font(.soft(.title2, .heavy))
        }
        .accessibilityElement(children: .combine)
        if worried {
            // 句子和卡片都是危機那一套原本就有的，這裡只拿來用
            Text(CrisisText.checkIn).font(.soft(.body))
            CrisisCard(compact: false, close: nil)
        } else {
            TextField(MoodText.linePrompt, text: $line)
                .font(.soft(.body)).foregroundStyle(Palette.ink).tint(Palette.ink)
                .focused($typing).submitLabel(.done).onSubmit { finish() }
                .padding(.horizontal, 14).frame(minHeight: 50)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color.white).overlay(RoundedRectangle(cornerRadius: 12).stroke(Palette.ink, lineWidth: 2)))
            Text(MoodText.lineLeft(line)).font(.soft(.footnote)).foregroundStyle(Palette.inkSoft)
            Button { redo() } label: {
                Text(MoodText.redo).font(.soft(.subheadline)).foregroundStyle(Palette.inkSoft).underline()
                    .frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    private func choose(_ m: Mood) {
        saved = book.add(m)
        picked = m
    }
    private func redo() {
        if let id = saved { book.remove(id) }
        saved = nil; picked = nil; line = ""; typing = false
    }
    /// 那一句寫進剛剛那一筆。往下滑掉這一頁也會走到這裡，打到一半的字不會丟
    private func keepLine() {
        if let id = saved { book.setLine(id, line) }
    }
    private func finish() {
        keepLine()
        typing = false
        if !worried && Risk.local(MoodRules.clean(line)) >= 2 { worried = true; return }
        close()
    }
}

/// 往前、往後翻的那一排：中間是現在看的是哪一段。心情統計和回顧共用
struct PagerRow: View {
    let title: String
    var sub: String = ""
    let canBack: Bool
    let canForward: Bool
    let backLabel: String
    let forwardLabel: String
    var goBack: () -> Void
    var goForward: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            arrow("chevron.left", backLabel, canBack, goBack)
            VStack(spacing: 2) {
                Text(title).font(.serif(20)).foregroundStyle(Ink.ink)
                if !sub.isEmpty { Text(sub).font(.soft(.footnote)).foregroundStyle(Ink.soft) }
            }
            .lineLimit(1).minimumScaleFactor(0.7)
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
            arrow("chevron.right", forwardLabel, canForward, goForward)
        }
    }
    private func arrow(_ icon: String, _ label: String, _ on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 17, weight: .semibold)).foregroundStyle(Ink.ink)
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(!on).opacity(on ? 1 : 0.25).accessibilityLabel(label)
    }
}

/// 心情統計：一個月一格一天的色塊、各種心情各幾次、這個月記的每一筆。只有數字和圖，沒有判讀，也不跟別的月份比
struct MoodStatsPage: View {
    @ObservedObject var model: CompanionModel
    var body: some View { MoodStatsBody(model: model, book: MoodBook.shared) }
}

private struct MoodStatsBody: View {
    @ObservedObject var model: CompanionModel
    @ObservedObject var book: MoodBook
    @Environment(\.scenePhase) private var scenePhase
    /// 往前翻了幾個月
    @State private var back: Int = 0
    @State private var asking: MoodNote?
    @State private var picking: Bool = false

    var body: some View {
        Group {
            if model.locked { LockedView(model: model) } else { content }
        }
        .modifier(SkyPage())
        .navigationTitle(MoodText.title).navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(MoodText.askDelete, isPresented: Binding(get: { asking != nil }, set: { (on: Bool) in if !on { asking = nil } }), titleVisibility: .visible) {
            Button("刪除", role: .destructive) { if let n = asking { book.remove(n.id) } }
            Button("取消", role: .cancel) {}
        }
        .sheet(isPresented: $picking) {
            MoodSheet(book: book, close: { picking = false })
                .modifier(PrivacyVeil(on: model.lockOn && scenePhase != .active))
        }
    }

    private var content: some View {
        let cur = MoodRules.yearMonth(Date())
        let at = MoodRules.shift(year: cur.year, month: cur.month, by: -back)
        let m: MoodRules.Month = MoodRules.month(book.notes, year: at.year, month: at.month)
        let r = MoodRules.monthRange(year: at.year, month: at.month)
        let list: [MoodNote] = MoodRules.within(book.notes, from: r.start, to: r.end)
        let earlier: Bool = book.notes.contains { (n: MoodNote) -> Bool in n.at < r.start }
        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                PagerRow(title: m.title, canBack: earlier, canForward: back > 0, backLabel: "上個月", forwardLabel: "下個月",
                         goBack: { back += 1 }, goForward: { back = max(0, back - 1) })
                grid(m).padding(.top, 14)
                if m.total == 0 {
                    Text(MoodText.none).font(.serif(17)).foregroundStyle(Ink.soft).padding(.top, 22)
                } else {
                    Rectangle().fill(Ink.ink).frame(height: 2).padding(.top, 24)
                    counts(m).padding(.top, 16)
                    Text(MoodText.listHead).font(.soft(.footnote)).foregroundStyle(Ink.soft).padding(.top, 28)
                    Rectangle().fill(Ink.line).frame(height: 1).padding(.top, 8)
                    ForEach(list) { (n: MoodNote) in row(n) }
                }
                if back == 0 {
                    Button { picking = true } label: {
                        Text(MoodText.addNow).font(.soft(.callout, .bold)).padding(.horizontal, 20).frame(minHeight: 48)
                    }
                    .buttonStyle(CoverButton()).padding(.top, 26)
                }
                Text(MoodText.foot).font(.soft(.footnote)).foregroundStyle(Ink.soft).padding(.top, 22).padding(.bottom, 28)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(EdgeInsets(top: 20, leading: 32, bottom: 0, trailing: 26))
        }
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 16))
    }

    /// 月曆：週一排第一格，一格一天。那天選過幾次就分成幾條顏色（最多畫最後四次）
    private func grid(_ m: MoodRules.Month) -> some View {
        let cols: [GridItem] = Array(repeating: GridItem(.flexible(), spacing: 4), count: 7)
        let heads: [String] = ["一", "二", "三", "四", "五", "六", "日"]
        return LazyVGrid(columns: cols, spacing: 8) {
            ForEach(heads, id: \.self) { (h: String) in
                Text(h).font(.system(size: 12)).foregroundStyle(Ink.soft).accessibilityHidden(true)
            }
            ForEach(0..<m.lead, id: \.self) { (_: Int) in Color.clear.frame(height: 1).accessibilityHidden(true) }
            ForEach(0..<m.days.count, id: \.self) { (i: Int) in cell(i + 1, m.days[i]) }
        }
    }

    private func cell(_ day: Int, _ moods: [Mood]) -> some View {
        let shown: [Mood] = Array(moods.suffix(4))
        let said: String = moods.isEmpty ? "沒有記" : moods.map { (m: Mood) -> String in m.name }.joined(separator: "、")
        return VStack(spacing: 3) {
            Text("\(day)").font(.system(size: 12)).foregroundStyle(Ink.soft)
            HStack(spacing: 0) {
                if shown.isEmpty { Ink.line.opacity(0.45) }
                ForEach(shown.indices, id: \.self) { (i: Int) in MoodLook.color(shown[i]) }
            }
            .frame(height: 26).frame(maxWidth: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 6))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(day) 日，" + said)
    }

    /// 各種心情各幾次：一排一種，長條照次數畫
    private func counts(_ m: MoodRules.Month) -> some View {
        let all: [Mood] = Mood.allCases
        let top: Int = max(1, m.counts.max() ?? 1)
        return VStack(alignment: .leading, spacing: 10) {
            ForEach(all.indices, id: \.self) { (i: Int) in
                let n: Int = i < m.counts.count ? m.counts[i] : 0
                HStack(spacing: 8) {
                    MoodDot(mood: all[i], size: 28)
                    Text(all[i].name).font(.soft(.subheadline)).foregroundStyle(Ink.ink).lineLimit(1).minimumScaleFactor(0.7)
                        .frame(width: 62, alignment: .leading)
                    Capsule().fill(MoodLook.color(all[i])).frame(width: 120 * CGFloat(n) / CGFloat(top), height: 10)
                    Text("\(n) 次").font(.soft(.subheadline)).foregroundStyle(n > 0 ? Ink.ink : Ink.soft)
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(all[i].name + " \(n) 次")
            }
        }
    }

    private func row(_ n: MoodNote) -> some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                MoodDot(mood: n.mood, size: 30).padding(.top, 2)
                VStack(alignment: .leading, spacing: 3) {
                    Text(DiaryRules.dayText(n.at) + " " + DiaryRules.timeText(n.at)).font(.soft(.footnote)).foregroundStyle(Ink.soft)
                    Text(n.mood.name).font(.soft(.body, .bold)).foregroundStyle(Ink.ink)
                    if !n.line.isEmpty {
                        Text(n.line).font(.serif(16)).lineSpacing(3).foregroundStyle(Ink.ink).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
                Button { asking = n } label: {
                    Text("刪掉").font(.soft(.footnote)).foregroundStyle(Ink.soft).underline()
                        .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(.vertical, 10)
            Rectangle().fill(Ink.line).frame(height: 1)
        }
    }
}
