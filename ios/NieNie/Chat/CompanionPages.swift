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
    static let intro = ["這裡是你的日記本。你寫完的日記我會讀，讀完可以跟我聊，我也會記得你寫過的事。", "懶得打字的時候，按麥克風用講的也可以。", "平常我就飄在這片星空裡。可以捏我、拉我、揉我，什麼都不寫也行。"]
    /// 同意頁上的三行。完整的說明在設定的「你的資料去哪裡」（下面的 consent）
    static let consentShort = [
        "讀日記、回你話的是 AI。你給我看的日記，還有你跟我聊的話，會經過我們的伺服器，送到美國公司 Anthropic 產生回覆。",
        "我們的伺服器不保存內容。Anthropic 不會拿去訓練，最多保留 30 天。",
        "日記、我們聊的話和我記下的事都存在這支手機上，隨時可以刪。細節在設定的「你的資料去哪裡」。",
    ]
    /// Anthropic 的條款查核日期 2026-12-25：https://platform.claude.com/docs/en/manage-claude/api-and-data-retention 和 https://privacy.claude.com/en/articles/7996866-how-long-do-you-store-my-organization-s-data 。上架前要再查一次
    struct Item: Identifiable { let title: String; let body: String; var id: String { title } }
    static let consent: [Item] = [
        Item(title: "會送出去的", body: "你給我看的那篇日記，還有我之前記下的事（最多 40 筆）。讀完之後你跟我聊，會送出那篇日記、我的回覆和我們聊那一篇的話，這樣我才接得下去。日記預設會給我讀；寫的時候點一下小鎖，那一篇就只存在手機上，不會送出去。這些會經過我們的伺服器，送到美國公司 Anthropic 產生回覆。回你話的是 AI。"),
        Item(title: "我們的伺服器", body: "只轉送，不保存你寫的內容。只留一個跟你身分無關的裝置代號，用來算每天的則數。"),
        Item(title: "Anthropic", body: "回覆用的是 Anthropic 的 Claude。照 Anthropic 的 API 條款，這些內容不會拿去訓練模型，他們最多保留 30 天。被他們的系統判定違反使用政策的內容最長會留 2 年，法律要求時也可能更久。"),
        Item(title: "留在你手機上的", body: "日記、我們聊的話和記下的事存在這支手機，會留到你自己刪。你的 iPhone 有開 iCloud 備份或備份到電腦的話，它們會跟著備份走，換手機還原時會回來。聊的話跟著那篇日記，刪掉那篇，聊的也一起刪。你也可以隨時在設定裡全部刪掉。"),
        Item(title: "照片、地點和步數", body: "日記裡放的照片只存在這支手機上，我看不到，也不會送出去。地點和步數要你自己到設定裡打開才會記。地點只記到「台北市大安區」這麼粗，不存經緯度；查地名的時候，iPhone 會把你的位置交給 Apple 查，我們的伺服器收不到。步數是 iPhone 自己數的。這三樣都不會給 AI。從手機存出來的那一份文字檔裡有地點和步數，沒有照片。"),
        Item(title: "用講的", body: "按麥克風講話時，聲音由 iPhone 內建的語音辨識轉成字。手機自己轉得了的，聲音不會離開手機；轉不了的時候，聲音會送到 Apple 轉成字。我們的伺服器收不到你的聲音，App 也不存錄音。"),
    ]
    static let consentSaved = "日記已經存好了。"
    static let consentNo = "不同意也沒關係，日記照樣可以寫，只是我讀不到。"
}

/// 第一次打開
struct IntroView: View {
    var done: () -> Void
    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("嗨，我是雲朵").font(.soft(.largeTitle, .heavy))
                    ForEach(PageText.intro, id: \.self) { Text($0).font(.soft(.title3)) }
                }
                .foregroundStyle(Palette.ink).padding(24).padding(.top, 24)
            }
            PageButton(title: "好", action: done).padding(24)
        }
        .background(Palette.paper.ignoresSafeArea()).interactiveDismissDisabled()
    }
}

/// 第一次把日記給牠看之前。按同意才會送出去
struct ConsentView: View {
    let fake: Bool
    /// 是存了日記才跳出來的：最上面先講日記已經存好，不然會以為不同意就存不了
    var saved: Bool = false
    var agree: () -> Void
    var decline: () -> Void
    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if saved { Text(PageText.consentSaved).font(.soft(.body, .bold)).foregroundStyle(Palette.inkSoft) }
                    Text("先讓你知道").font(.soft(.title, .heavy))
                    ForEach(PageText.consentShort, id: \.self) { Text($0).font(.soft(.body)) }
                    if fake { Text("你現在用的是試用版：回覆是固定的，什麼都還不會送出去。").font(.soft(.footnote)).foregroundStyle(Palette.inkSoft) }
                    Text(PageText.consentNo).font(.soft(.callout)).foregroundStyle(Palette.inkSoft)
                }
                .foregroundStyle(Palette.ink).padding(24).padding(.top, 12)
            }
            VStack(spacing: 10) {
                PageButton(title: "同意", action: agree)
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
    /// 截圖用：打開後自己走到哪裡。settingsfoot 捲到頁尾，settingshelp、settingsnews 直接開那一頁。平常是空的
    var demoShow: String = ""
    @EnvironmentObject var controller: SlimeController
    @Environment(\.dismiss) private var dismiss
    @State private var notice: String?
    /// 選之前存出來的那個檔案（DiaryImporter，SettingsExtras.swift）
    @State private var picking: Bool = false
    @State private var demoHelp: Bool = false
    @State private var demoNews: Bool = false
    @State private var lockSwitch: Bool = false
    @State private var lockBusy: Bool = false
    @State private var remindSwitch: Bool = false
    @State private var remindTime: Date = Date()
    @State private var remindBusy: Bool = false

    var body: some View {
        NavigationStack {
            // ScrollViewReader 只給截圖的示範用（demoBottom），平常不會捲
            ScrollViewReader { (proxy: ScrollViewProxy) in
            List {
                Section("日記") {
                    NavigationLink("日記本") { DiaryBookView(model: model, show: showDiary) }
                    NavigationLink { MemoryPage(model: model) } label: { LabeledContent("牠記得的事", value: model.memoryOn ? "\(model.memories.count) 筆" : "關閉") }
                    SettingsRecapRows(model: model, show: showDiary)   // 回顧、心情（RecapViews.swift）
                    Toggle("上方的問候", isOn: $model.greetingOn)
                }
                InputSettings()
                Section("提醒") {
                    Toggle("每天提醒我寫日記", isOn: Binding(get: { remindSwitch }, set: { (on: Bool) in changeRemind(on, RemindPage.minutes(remindTime)) }))
                        .disabled(remindBusy)
                    if remindSwitch {
                        DatePicker("時間", selection: Binding(get: { remindTime }, set: { (d: Date) in remindTime = d; changeRemind(true, RemindPage.minutes(d)) }), displayedComponents: .hourAndMinute)
                    }
                }
                Section("聲音和震動") {
                    Picker("聲音", selection: $controller.soundMode) { Text("背景聲和音效").tag(0); Text("只有捏的聲音").tag(1); Text("靜音").tag(2) }
                    // 只有「背景聲和音效」時才有背景聲可以選
                    if controller.soundMode == 0 {
                        Picker("背景聲音", selection: $controller.ambience) { Text("lofi 音樂").tag("lofi"); Text("雨").tag("rain"); Text("柴火").tag("fire") }
                    }
                    Toggle("震動", isOn: $controller.hapticsOn)
                }
                Section("隱私") {
                    Toggle("用 Face ID 鎖住日記", isOn: Binding(get: { lockSwitch }, set: { (on: Bool) in changeLock(on) }))
                        .disabled(lockBusy)
                    NavigationLink("你的資料去哪裡") { PrivacyPage(model: model) }
                }
                SettingsDataSection(model: model, picking: $picking)   // 存一份出來、放回來（SettingsExtras.swift）
                Section {
                    NavigationLink("試用數字") { UsePage(model: model) }
                } footer: { Text("寫了幾天、牠讀了幾篇這類次數。只在這支手機上算，沒有日記內容。") }
                SettingsAboutSection()   // 使用說明、新功能、開源授權
                Section {
                    // 點進去先講會刪掉什麼、勸人先存一份，那一頁最下面再問一次才真的刪（WipePage）
                    NavigationLink { WipePage(model: model, wipe: { wipeAll() }) } label: { Text(WipeText.title).foregroundStyle(Color.red) }.id("bottom")
                } footer: { Text("日記、心情、你跟牠聊的話、記憶和設定會從這支手機刪掉，救不回來。點進去會先跟你說清楚，還不會刪。") }
                Section {
                    SettingsFooter().listRowBackground(Color.clear).listRowInsets(EdgeInsets()).id("foot")
                }
            }
            .font(.soft(.body)).navigationTitle("設定").navigationBarTitleDisplayMode(.inline)
            .scrollContentBackground(.hidden).background(Palette.paper.ignoresSafeArea())   // 底色跟日記本一樣
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
            .modifier(DiaryImporter(model: model, picking: $picking, said: { (line: String) in notice = line }))
            .navigationDestination(isPresented: $demoHelp) { HelpPage() }
            .navigationDestination(isPresented: $demoNews) { WhatsNewPage() }
            .alert(notice ?? "", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) { Button("好") {} }
            .onAppear {
                lockSwitch = model.lockOn
                remindSwitch = model.remindOn
                remindTime = RemindPage.date(model.remindAt)
                if demoBottom {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { proxy.scrollTo("bottom", anchor: UnitPoint.bottom) }
                }
                if demoShow == "settingsfoot" {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { proxy.scrollTo("foot", anchor: UnitPoint.bottom) }
                }
                if demoShow == "settingshelp" { DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { demoHelp = true } }
                if demoShow == "settingsnews" { DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { demoNews = true } }
            }
            .onChange(of: model.lockOn) { _, on in lockSwitch = on }
            .onChange(of: model.remindOn) { _, on in remindSwitch = on }
            }
        }
    }

    /// 真的刪。結果由 WipePage 自己講（刪好了、沒刪乾淨）
    private func wipeAll() -> Bool {
        let ok: Bool = model.wipe()
        onWipe()
        return ok
    }

    /// 開、關、換時間都走這裡。開的時候系統會問通知權限，沒給就彈回去
    private func changeRemind(_ on: Bool, _ minutes: Int) {
        // 換時間時不擋：轉輪每停一次就重排一次，同一個代號後排的會蓋掉先排的
        remindBusy = true
        remindSwitch = on
        Task {
            let ok: Bool = await model.setReminder(on: on, minutes: minutes)
            remindSwitch = model.remindOn
            remindBusy = false
            if !ok { notice = "通知沒有打開。到 iPhone 的「設定」裡允許通知，再回來開。" }
        }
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

struct MemoryPage: View {
    @ObservedObject var model: CompanionModel
    @State private var editing: MemoryNote?
    @State private var text = ""
    @State private var askAll = false
    var body: some View {
        Group {
            // 記的事是從日記來的，鎖著的時候一樣不給看
            if model.locked { LockedView(model: model).background(Palette.paper.ignoresSafeArea()) } else { notes }
        }
        .font(.soft(.body)).navigationTitle("牠記得的事")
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
        if MemoryRules.isExpired(n, now: Date()) { return "\(end)自動忘記" }
        return "\(MemoryPage.dayText(e))前後應該有結果，\(end)自動忘記"
    }
    private static func footer(_ c: MemoryCategory) -> String? {
        switch c {
        case .ongoing: return "你按「給我一句開頭」的時候，牠會拿這裡最新的一兩件來問你後來怎麼樣。日期過了再留 \(MemoryRules.waitDays) 天就自動忘記。"
        case .recap: return "以前聊天留下的摘要，留到你自己刪。"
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
            Section { Toggle("讓牠記事情", isOn: $model.memoryOn) } footer: { Text("牠讀日記、跟你聊的時候會記下重點，點一筆可以改或刪。關掉之後不再記新的，下面這些牠也不會拿出來用。你的心情不會被記下來。") }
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
            if model.consented { Section { Button("收回同意，不再給牠看", role: .destructive) { model.withdrawConsent() } } footer: { Text("收回之後不會再送出任何日記，也不能跟牠聊。手機上的資料要刪，請用設定最下面那顆按鈕。") } }
        }
        .font(.soft(.callout)).navigationTitle("你的資料去哪裡")
        .scrollContentBackground(.hidden).background(Palette.paper.ignoresSafeArea())   // 底色跟日記本一樣
    }
}

/// 試用數字：第三天還有沒有寫、牠回的話有沒有讓人想接著講。只有次數，沒有任何一個字的內容；按了分享才會離開手機
struct UsePage: View {
    @ObservedObject var model: CompanionModel
    var body: some View {
        let u: DiaryRules.Use = model.useNumbers()
        List {
            if model.locked {
                Section { Text(DiaryText.locked) }
            } else if u.notes == 0 {
                Section { Text("還沒有寫過日記。") }
            } else {
                Section("有沒有回來寫") {
                    LabeledContent("第一篇到今天", value: "\(u.span) 天")
                    LabeledContent("其中有寫的", value: "\(u.days) 天")
                    LabeledContent("前七天", value: u.week.map { (w: Bool) -> String in w ? "寫" : "沒" }.joined(separator: " "))
                }
                Section("牠回的話") {
                    LabeledContent("日記", value: "\(u.notes) 篇")
                    LabeledContent("牠讀過", value: "\(u.read) 篇")
                    LabeledContent("讀完接著聊的", value: "\(u.talked) 篇")
                    LabeledContent("接著聊時你說了", value: "\(u.lines) 句")
                    LabeledContent("標成好時刻", value: "\(u.good) 篇")
                }
                Section {
                    ShareLink(item: DiaryRules.useText(u)) { Text("把這幾個數字傳出去") }
                } footer: { Text("傳出去的只有上面這幾個數字，沒有日記裡的任何一個字。不按就不會離開這支手機。") }
            }
        }
        .font(.soft(.callout)).navigationTitle("試用數字")
        .scrollContentBackground(.hidden).background(Palette.paper.ignoresSafeArea())
    }
}
