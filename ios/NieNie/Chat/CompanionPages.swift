import SwiftUI

/// 整頁最下面的大按鈕。日記的畫面（DiaryViews.swift）也用
struct PageButton: View {
    let title: String, action: () -> Void
    var body: some View {
        Button(action: action) { Text(title).font(.soft(.headline, .bold)).frame(maxWidth: .infinity, minHeight: 52) }.buttonStyle(ChipStyle())
    }
}

/// 給人看的長句子都放這裡
enum PageText {
    static let ai = "我是一隻 AI 雲朵，可以陪你聊聊，但我沒有心理師執照，也不能取代專業協助。"
    static let intro = ["你可以捏我、拉我、揉我，什麼都不說也行。", "想說話的時候，點下面那一條。"]
    static let emergency = "如果你現在有危險，請直接打 119 或 110。想找人說話，1925 隨時有人接。設定裡一直找得到這些電話。"
    /// OpenAI 的條款查核日期 2026-12-23：https://developers.openai.com/api/docs/guides/your-data 。上架前要再查一次
    struct Item: Identifiable { let title: String; let body: String; var id: String { title } }
    static let consent: [Item] = [
        Item(title: "會送出去的", body: "你打的字、這段對話最近的內容，還有我記下的事和之前聊天的摘要（合起來最多 40 筆）。日記只有你按「給牠看」的那一篇會送出去，按「收起來就好」的不會。這些會經過我們的伺服器，送到美國公司 OpenAI 產生回覆，也會送去檢查有沒有危險的訊號。"),
        Item(title: "我們的伺服器", body: "只轉送，不保存你說的話。只留一個跟你身分無關的裝置代號，用來算每天的則數。"),
        Item(title: "OpenAI", body: "照 OpenAI 的 API 條款，這些內容預設不會拿去訓練模型。為了防止濫用，他們最多會保留 30 天，法律要求時可能更久。"),
        Item(title: "留在你手機上的", body: "對話、記憶和日記存在這支手機，不會進 iCloud 備份。對話預設 30 天後自動刪。每次聊完我會留一句摘要，摘要和日記會留到你自己刪。你也可以隨時在設定裡全部刪掉。"),
    ]
    static let consentNo = "不同意也沒關係，捏我、一起呼吸都照常可以用。"
}

/// 第一次打開
struct IntroView: View {
    var done: () -> Void
    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("嗨，我是雲朵").font(.soft(.largeTitle, .heavy))
                    Text(PageText.ai).font(.soft(.title3))
                    ForEach(PageText.intro, id: \.self) { Text($0).font(.soft(.body)) }
                    Text(PageText.emergency).font(.soft(.callout)).padding(14).frame(maxWidth: .infinity, alignment: .leading).background(RoundedRectangle(cornerRadius: 16).fill(Palette.care))
                }
                .foregroundStyle(Palette.ink).padding(24).padding(.top, 24)
            }
            PageButton(title: "好", action: done).padding(24)
        }
        .background(Palette.paper.ignoresSafeArea()).interactiveDismissDisabled()
    }
}

/// 第一次聊天之前。按同意才開聊天
struct ConsentView: View {
    let fake: Bool
    var agree: () -> Void
    var decline: () -> Void
    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("聊天之前，先讓你知道").font(.soft(.title, .heavy))
                    Text("回你話的是 AI。" + PageText.ai).font(.soft(.body))
                    ForEach(PageText.consent) { i in
                        VStack(alignment: .leading, spacing: 4) { Text(i.title).font(.soft(.headline, .bold)); Text(i.body).font(.soft(.callout)) }
                    }
                    if fake { Text("你現在用的是試用版：回覆是固定的，什麼都還不會送出去。").font(.soft(.footnote)).foregroundStyle(Palette.inkSoft) }
                    Text(PageText.consentNo).font(.soft(.callout))
                }
                .foregroundStyle(Palette.ink).padding(24).padding(.top, 12)
            }
            VStack(spacing: 10) {
                PageButton(title: "同意，開始聊天", action: agree)
                Button(action: decline) { Text("先不要").font(.soft(.body, .bold)).foregroundStyle(Palette.inkSoft).frame(maxWidth: .infinity, minHeight: 44) }
            }
            .padding(.horizontal, 24).padding(.vertical, 14)
        }
        .background(Palette.paper.ignoresSafeArea())
    }
}

struct SettingsView: View {
    @ObservedObject var model: CompanionModel
    /// 日記本裡按「給牠看」
    var showDiary: (UUID) -> Void
    /// 全部刪除之後（還沒存的日記草稿也要清掉）
    var onWipe: () -> Void
    /// 截圖用：打開後自己捲到最下面（Face ID 鎖的開關在那裡）。只有開發版的示範會給 true
    var demoBottom: Bool = false
    @EnvironmentObject var controller: SlimeController
    @Environment(\.dismiss) private var dismiss
    @State private var askWipe = false
    @State private var notice: String?
    @State private var lockSwitch: Bool = false
    @State private var lockBusy: Bool = false

    var body: some View {
        NavigationStack {
            // ScrollViewReader 只給截圖的示範用（demoBottom），平常不會捲
            ScrollViewReader { (proxy: ScrollViewProxy) in
            List {
                Section("求助專線") {
                    ForEach(CrisisText.lines + CrisisText.urgent) { HotlineRow(l: $0) }
                }
                Section("聊天和日記") {
                    NavigationLink { MemoryPage(model: model) } label: { LabeledContent("我記得的事", value: model.memoryOn ? "\(model.memories.count) 筆" : "關閉") }
                    NavigationLink("日記本") { DiaryBookView(model: model, show: showDiary) }
                    Picker("對話留在手機上", selection: $model.keepDays) { ForEach(MemoryRules.keepChoices, id: \.self) { Text("\($0) 天").tag($0) } }
                    Toggle("上方的問候", isOn: $model.greetingOn)
                }
                Section("聲音和震動") {
                    Picker("聲音", selection: $controller.soundMode) { Text("背景聲和音效").tag(0); Text("只有捏的聲音").tag(1); Text("靜音").tag(2) }
                    Toggle("震動", isOn: $controller.hapticsOn)
                }
                Section("隱私和說明") {
                    Toggle("用 Face ID 鎖住聊天和日記", isOn: Binding(get: { lockSwitch }, set: { (on: Bool) in changeLock(on) }))
                        .disabled(lockBusy)
                    NavigationLink("你的資料去哪裡") { PrivacyPage(model: model) }
                    Text(PageText.ai).font(.soft(.footnote)).foregroundStyle(Palette.inkSoft)
                    Text("有被聽懂：有 \(model.heardLog.yes)、不太有 \(model.heardLog.notReally)、略過 \(model.heardLog.skipped)").font(.soft(.footnote)).foregroundStyle(Palette.inkSoft)
                }
                Section {
                    Button("刪除全部資料", role: .destructive) { askWipe = true }.id("bottom")
                } footer: { Text("對話、記憶、日記和設定會從這支手機刪掉，救不回來。每天的則數不會重算。") }
            }
            .font(.soft(.body)).navigationTitle("設定").navigationBarTitleDisplayMode(.inline)
            .scrollContentBackground(.hidden).background(Palette.paper.ignoresSafeArea())   // 底色跟日記本一樣
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
            .confirmationDialog("全部刪掉？對話、記憶和日記都救不回來。", isPresented: $askWipe, titleVisibility: .visible) {
                Button("全部刪除", role: .destructive) { wipeAll() }
                Button("取消", role: .cancel) {}
            }
            .alert(notice ?? "", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) { Button("好") {} }
            .onAppear {
                lockSwitch = model.lockOn
                if demoBottom {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { proxy.scrollTo("bottom", anchor: UnitPoint.bottom) }
                }
            }
            .onChange(of: model.lockOn) { _, on in lockSwitch = on }
            }
        }
    }

    private func wipeAll() {
        let ok: Bool = model.wipe()
        onWipe()
        if ok { notice = "刪好了。" } else { notice = "沒有刪乾淨，請再按一次。" }
    }

    /// 開關先照手指的方向動，驗完再照結果擺：沒過就彈回去
    private func changeLock(_ on: Bool) {
        guard !lockBusy, on != model.lockOn else { return }
        lockBusy = true
        lockSwitch = on
        Task {
            let ok: Bool = await model.setLock(on)
            lockSwitch = model.lockOn
            lockBusy = false
            if !ok && on && DiaryLock.noPasscode() { notice = DiaryText.noPasscode }
        }
    }
}

struct HotlineRow: View {
    let l: CrisisText.Line
    @Environment(\.openURL) private var openURL
    @State private var failed = false
    var body: some View {
        Button { if let u = URL(string: "tel:\(l.number)") { openURL(u) { if !$0 { failed = true } } } } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) { Text(l.name).font(.soft(.body, .bold)); Text(l.hours).font(.soft(.footnote)).foregroundStyle(Palette.inkSoft) }
                Spacer()
                Text(l.number).font(.soft(.title3, .heavy))
                Image(systemName: "phone.fill")
            }
            .foregroundStyle(Palette.ink)
        }
        .accessibilityLabel("打 \(l.number)，\(l.name)，\(l.hours)")
        .alert(CrisisText.cannotCall(l.number), isPresented: $failed) { Button("好") {} }
    }
}

struct MemoryPage: View {
    @ObservedObject var model: CompanionModel
    @State private var editing: MemoryNote?
    @State private var text = ""
    @State private var askAll = false
    var body: some View {
        Group {
            // 記的事是從聊天來的，鎖著的時候一樣不給看
            if model.locked { LockedView(model: model).background(Palette.paper.ignoresSafeArea()) } else { notes }
        }
        .font(.soft(.body)).navigationTitle("我記得的事")
        .alert("改成", isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } })) {
            TextField("內容", text: $text)
            Button("存") { if let e = editing { model.edit(e.id, text) } }
            Button("刪掉這筆", role: .destructive) { if let e = editing { model.forget(e.id) } }
            Button("取消", role: .cancel) {}
        }
        .confirmationDialog("全部忘記？", isPresented: $askAll, titleVisibility: .visible) { Button("全部清除", role: .destructive) { model.forgetAll() }; Button("取消", role: .cancel) {} }
    }

    /// 「1 月 6 日」：數字和字中間留空格，跟日記的日期寫法一樣
    private static func dayText(_ d: Date) -> String {
        let p: DateComponents = Calendar(identifier: .gregorian).dateComponents([.month, .day], from: d)
        return "\(p.month ?? 0) 月 \(p.day ?? 0) 日"
    }

    /// 正在發生的事下面那行小字。日期跟著 MemoryRules 算：到期先問後續，問過了、等不到機會問的才忘記
    private func dueText(_ n: MemoryNote) -> String? {
        guard let e = n.expires, let last = MemoryRules.forgetDate(n) else { return nil }
        let end: String = MemoryPage.dayText(last)
        if n.told { return "問過你了，\(end)自動忘記" }
        // 關著的時候不會問；自己改成有危險字眼的，牠也不會唸出來問
        if !model.memoryOn || Risk.local(n.content) > 0 { return "\(end)自動忘記" }
        if MemoryRules.isExpired(n, now: Date()) { return "會找機會問你後來怎麼樣，到 \(end)都沒問到就自動忘記" }
        return "\(MemoryPage.dayText(e))之後，會先問你後來怎麼樣"
    }
    private static func footer(_ c: MemoryCategory) -> String? {
        switch c {
        case .ongoing: return "日期到了不會馬上忘記，下次聊天牠會先問你後來怎麼樣。問過再留 \(MemoryRules.askedDays) 天，一直沒問到就留 \(MemoryRules.waitDays) 天。"
        case .recap: return "每次聊完記一句，留到你自己刪。下次聊天，牠會在開頭提一次。"
        case .preferences, .people, .remember: return nil
        }
    }
    private func row(_ n: MemoryNote) -> some View {
        let due: String? = dueText(n)
        return Button { text = n.content; editing = n } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(n.content).foregroundStyle(Palette.ink)
                if let d = due { Text(d).font(.soft(.caption)).foregroundStyle(Palette.inkSoft) }
            }
        }
    }

    private var notes: some View {
        List {
            Section { Toggle("讓牠記事情", isOn: $model.memoryOn) } footer: { Text("關掉之後不再記新的，也不會把下面這些帶進聊天。除了「正在發生的事」，已經記的要自己刪。你的心情不會被記下來。") }
            if model.memories.isEmpty { Text("還沒有記任何事。").foregroundStyle(Palette.inkSoft) }
            ForEach(MemoryCategory.allCases, id: \.self) { c in
                let list = model.memories.filter { $0.category == c }
                if !list.isEmpty {
                    Section {
                        ForEach(list, id: \.id) { n in row(n) }
                            .onDelete { for i in $0.map({ list[$0].id }) { model.forget(i) } }
                    } header: { Text(c.name) } footer: { if let f = MemoryPage.footer(c) { Text(f) } }
                }
            }
            if !model.memories.isEmpty { Section { Button("全部清除", role: .destructive) { askAll = true } } }
        }
        .scrollContentBackground(.hidden).background(Palette.paper.ignoresSafeArea())   // 底色跟日記本一樣
    }
}

struct PrivacyPage: View {
    @ObservedObject var model: CompanionModel
    var body: some View {
        List {
            ForEach(PageText.consent) { i in Section(i.title) { Text(i.body) } }
            if model.consented { Section { Button("收回同意，關掉聊天", role: .destructive) { model.withdrawConsent() } } footer: { Text("收回之後不會再送出任何訊息。手機上的對話要刪，請用設定最下面那顆按鈕。") } }
        }
        .font(.soft(.callout)).navigationTitle("你的資料去哪裡")
        .scrollContentBackground(.hidden).background(Palette.paper.ignoresSafeArea())   // 底色跟日記本一樣
    }
}
