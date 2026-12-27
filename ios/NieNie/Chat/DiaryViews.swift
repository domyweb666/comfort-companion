import LocalAuthentication
import SwiftUI
import UniformTypeIdentifiers

/// 日記畫面上給人看的字都放這裡。危機的句子不在這裡，只引用 CrisisText
enum DiaryText {
    static let prompt: String = "今天發生了什麼？"
    static let saved: String = "收好了。"
    /// 小鎖的兩種狀態
    static let shared: String = "牠會讀這篇"
    static let onlyMe: String = "這篇只有你看得到"
    /// 關掉寫日記頁之後，主畫面上方那一行
    static let keptHint: String = "日記收好了"
    static let good: String = "好時刻"
    static let remindAsk: String = "要我每天提醒你寫嗎？"
    static let bookFoot: String = "日記只存在這支手機上。換手機之前，按右上角存一份出來。"
    /// 空白頁上那顆小字，按了才給一句（DiaryStarter）
    static let start: String = "給我一句開頭"
    static let another: String = "換一句"
    static let reading: String = "牠在讀…"
    /// 麥克風旁邊的字，和在聽、還沒聽到字的時候那一行
    static let mic: String = "用講的"
    static let micOn: String = "在聽"
    static let micWait: String = "講吧，我在聽。"
    static let empty: String = "還沒有日記。"
    static let locked: String = "解鎖才看得到"
    static let notFound: String = "找不到。"
    /// 資料庫打不開（CompanionStore.broken）時，寫日記頁上面那一行
    static let broken: String = "現在存不進手機，關掉 App 這篇就會不見。先把字複製到別的地方，再把 App 整個關掉重開。"
    static let noPasscode: String = "這支手機沒有設密碼，沒辦法上鎖。"
    /// 剩不到這麼多字才顯示還能寫幾個字
    static let nearLimit: Int = 200
    /// 寫日記頁的行距：17pt 的字，行跟行之間多留這麼多，長的一篇才不會擠成一塊
    static let lineGap: CGFloat = 6
}

/// 鎖是因為裝置沒設密碼才開不了嗎
enum DiaryLock {
    static func noPasscode() -> Bool {
        let context = LAContext()
        var problem: NSError?
        let can: Bool = context.canEvaluatePolicy(LAPolicy.deviceOwnerAuthentication, error: &problem)
        if can { return false }
        guard let e = problem else { return false }
        return e.code == LAError.Code.passcodeNotSet.rawValue
    }
}

/// 開著鎖而且 App 不在前景時，把內容蓋住（多工切換的縮圖看不到字）
struct PrivacyVeil: ViewModifier {
    let on: Bool
    var top: CGFloat = 0
    func body(content: Content) -> some View {
        content.overlay {
            if on {
                Palette.paper
                    .clipShape(UnevenRoundedRectangle(topLeadingRadius: top, topTrailingRadius: top))
                    .ignoresSafeArea()
                    .overlay(Image(systemName: "lock.fill").font(.system(size: 28, weight: .bold)).foregroundStyle(Palette.inkSoft))
                    .accessibilityHidden(true)
            }
        }
    }
}

/// 鎖著的時候，聊天內容、日記本、單篇都換成這個
struct LockedView: View {
    @ObservedObject var model: CompanionModel
    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "lock.fill").font(.system(size: 28, weight: .bold)).foregroundStyle(Palette.inkSoft).accessibilityHidden(true)
            Text(DiaryText.locked).font(.soft(.headline, .bold)).foregroundStyle(Palette.ink)
            Button { Task { await model.unlock() } } label: {
                Text("解鎖").font(.soft(.headline, .bold)).padding(.horizontal, 32).frame(minHeight: 52)
            }
            .buttonStyle(ChipStyle())
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// 好時刻的星星。寫日記頁和單篇那一頁共用。點了就標，不問原因
struct GoodStar: View {
    let on: Bool
    var tap: () -> Void
    var body: some View {
        Button(action: tap) {
            HStack(spacing: 5) {
                Image(systemName: on ? "star.fill" : "star").font(.system(size: 14, weight: .bold))
                Text(DiaryText.good).font(.soft(.footnote, .bold)).lineLimit(1)
            }
            .foregroundStyle(on ? Palette.ink : Palette.inkSoft)
            .frame(minHeight: 44).contentShape(Rectangle())
        }
        .accessibilityLabel(DiaryText.good)
        .accessibilityValue(on ? "已標記" : "沒有標記")
        .accessibilityHint("點兩下切換")
    }
}

/// 寫完第一篇日記後，主畫面下排問一次要不要每天提醒。放在下排中間，不多佔一排的高度
struct RemindRow: View {
    var yes: () -> Void
    var no: () -> Void
    var body: some View {
        HStack(spacing: 4) {
            Text(DiaryText.remindAsk).font(.soft(.subheadline, .bold)).foregroundStyle(Palette.ink).lineLimit(1).minimumScaleFactor(0.7)
            Spacer(minLength: 0)
            Button(action: yes) {
                Text("好").font(.soft(.subheadline, .heavy)).foregroundStyle(Palette.ink).lineLimit(1)
                    .padding(.horizontal, 14).frame(minHeight: 34)
                    .background(Capsule().fill(Palette.mine))
                    .frame(minWidth: 44, minHeight: 44)
            }
            .accessibilityLabel("好，選提醒的時間")
            Button(action: no) {
                Image(systemName: "xmark").font(.system(size: 12, weight: .bold)).foregroundStyle(Palette.inkSoft).frame(width: 36, height: 44)
            }
            .accessibilityLabel("不用提醒")
        }
        .padding(.leading, 16).padding(.trailing, 4)
        .frame(maxWidth: .infinity, minHeight: 46)
        .background(Capsule().fill(Palette.chip).overlay(Capsule().stroke(Palette.ink, lineWidth: 2.5)))
    }
}

/// 選每天幾點提醒。第一次從主畫面那一排進來；之後在設定裡改
struct RemindPage: View {
    @ObservedObject var model: CompanionModel
    var close: () -> Void
    @State private var time: Date = Date()
    @State private var busy: Bool = false
    @State private var denied: Bool = false

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                Text("每天幾點叫你？").font(.soft(.title, .heavy))
                Text("時間到了我會傳一句「\(ReminderRules.body)」。隨時可以在設定裡關掉。").font(.soft(.body))
            }
            .foregroundStyle(Palette.ink).frame(maxWidth: .infinity, alignment: .leading)
            .padding(24).padding(.top, 12)
            DatePicker("提醒時間", selection: $time, displayedComponents: .hourAndMinute)
                .datePickerStyle(.wheel).labelsHidden()
            Spacer(minLength: 0)
            VStack(spacing: 10) {
                PageButton(title: "就這個時間") { confirm() }.disabled(busy)
                Button { model.remindAnswered(); close() } label: {
                    Text("先不要").font(.soft(.body, .bold)).foregroundStyle(Palette.inkSoft).frame(maxWidth: .infinity, minHeight: 44)
                }
            }
            .padding(.horizontal, 24).padding(.vertical, 14)
        }
        .background(Palette.paper.ignoresSafeArea())
        .onAppear { time = RemindPage.date(model.remindAt) }
        .alert("通知沒有打開。到 iPhone 的「設定」裡允許通知，再回來開。", isPresented: $denied) { Button("好") { close() } }
    }

    static func date(_ minutes: Int) -> Date {
        let p = ReminderRules.parts(minutes)
        return Calendar.current.date(bySettingHour: p.hour, minute: p.minute, second: 0, of: Date()) ?? Date()
    }
    static func minutes(_ d: Date) -> Int {
        let p: DateComponents = Calendar.current.dateComponents([.hour, .minute], from: d)
        return ReminderRules.minutes(hour: p.hour ?? 21, minute: p.minute ?? 0)
    }

    private func confirm() {
        guard !busy else { return }
        busy = true
        let m: Int = RemindPage.minutes(time)
        Task {
            let ok: Bool = await model.setReminder(on: true, minutes: m)
            busy = false
            if ok { close() } else { denied = true }
        }
    }
}

/// 聊天裡的日記那一則：日期加第一行，點了開那一篇
struct DiaryCard: View {
    @ObservedObject var model: CompanionModel
    let id: UUID
    let fallback: String    // 那篇找不到時，用泡泡裡存的字
    let at: Date
    var open: (UUID) -> Void

    private var note: DiaryNote? { model.diaries.first(where: { $0.id == id }) }
    private var title: String { "日記 · " + DiaryRules.dayText(note?.at ?? at) }
    private var preview: String { DiaryRules.preview(note?.text ?? fallback) }

    var body: some View {
        Button { open(id) } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Image(systemName: "book.closed.fill").font(.system(size: 12, weight: .bold))
                    Text(title).font(.soft(.footnote, .bold)).lineLimit(1)
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold))
                }
                .foregroundStyle(Palette.inkSoft)
                Text(preview).font(.soft(.body)).foregroundStyle(Palette.ink).multilineTextAlignment(.leading)
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 18).fill(Palette.mine).overlay(RoundedRectangle(cornerRadius: 18).stroke(Palette.ink, lineWidth: 2)))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title + "，" + preview)
        .accessibilityHint("點兩下打開這篇日記")
    }
}

/// 寫日記。草稿放在外面（ContentView），每個字都寫進手機，關掉這頁、App 被收掉再打開都還在；按「存起來」才變成一篇日記。
/// 預設牠會讀；點一下小鎖，這一篇就只存在手機上
struct DiaryWriteView: View {
    @ObservedObject var model: CompanionModel
    @Binding var draft: String
    var demo: String = ""               // 截圖用：keep 自己點小鎖再存、send 直接存、start 按一下「給我一句開頭」
    var close: () -> Void
    var kept: () -> Void                // 存好了、沒有要給牠看：關頁
    var sent: () -> Void                // 給牠看而且送出去了：這一頁縮成下半截，把雲朵露出來
    var needConsent: (UUID) -> Void     // 存好了，但還沒同意過
    var show: (UUID) -> Void            // 從日記本裡把舊的一篇給牠看
    var listening: (Bool) -> Void = { _ in }   // 開始、停止用講的：外面把 App 自己的聲音關掉再開回來

    /// 用講的（Dictation.swift）。講的字接在草稿後面
    @StateObject private var voice = Dictation()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var typing: Bool
    /// 小鎖：這一篇不給牠看。沒同意過的人預設鎖著，不會每存一篇就跳一次同意頁
    @State private var onlyMe: Bool = false
    /// 星星：這篇標成好時刻
    @State private var good: Bool = false
    @State private var today: Date = Date()
    @State private var savedId: UUID?
    /// 存好、牠正在讀或讀完的那一篇
    @State private var readId: UUID?
    /// 空白頁按「給我一句開頭」拿到的那幾句，和現在是第幾句。nil 是沒按過
    @State private var starters: [String] = []
    @State private var starter: Int?
    @State private var askToss: Bool = false
    @State private var failed: Bool = false
    @State private var showBook: Bool = false

    var body: some View {
        NavigationStack {
            Group {
                if let id = readId { readPage(id) } else if let id = savedId { savedPage(id) } else { editor }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Palette.paper.ignoresSafeArea())
            .navigationTitle(DiaryRules.dayText(today))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("關閉") { voice.stop(); close() } }
                // 打字時右上角是「存起來」（下面那顆大的收起來了）；沒在打字時是「日記本」；牠在讀的時候不放
                if readId == nil {
                    ToolbarItem(placement: .primaryAction) {
                        if typing && savedId == nil {
                            Button("存起來") { save() }.fontWeight(.bold).disabled(!canSave)
                        } else {
                            Button("日記本") { voice.stop(); typing = false; showBook = true }
                        }
                    }
                }
            }
            .navigationDestination(isPresented: $showBook) { DiaryBookView(model: model, show: show) }
        }
        .confirmationDialog("丟掉這篇？寫的字不會留下來。", isPresented: $askToss, titleVisibility: .visible) {
            Button("丟掉", role: .destructive) { draft = ""; close() }
            Button("繼續寫", role: .cancel) {}
        }
        .alert("沒有存成。字還在，再按一次。", isPresented: $failed) { Button("好") {} }
        .alert(voice.problem?.text ?? "", isPresented: Binding(get: { voice.problem != nil }, set: { if !$0 { voice.problem = nil } })) { Button("好") {} }
        .onAppear {
            let paper: Binding<String> = $draft
            voice.read = { paper.wrappedValue }
            voice.write = { (text: String) in paper.wrappedValue = text }
            voice.listening = listening
        }
        .onDisappear { voice.stop() }
        .onChange(of: draft) { _, text in voice.edited(text) }
        .task {
            onlyMe = model.declined
            // 打開就能寫：等這一頁升上來再叫鍵盤，兩段動畫才不會疊在一起
            if demo.isEmpty || demo == "start" {
                try? await Task.sleep(nanoseconds: 350_000_000)
                if savedId == nil && readId == nil && !showBook { typing = true }
                if demo == "start" { nextStarter() }
                return
            }
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            if demo == "keep" { onlyMe = true }
            save()
        }
    }

    // MARK: 寫

    private var canSave: Bool { DiaryCounter.canSave(draft) }

    /// 給一句開頭，或換下一句。鎖著、沒開記憶、最近寫過讓人擔心的話時，不拿牠記得的事來問
    private func nextStarter() {
        if let i = starter, !starters.isEmpty { starter = (i + 1) % starters.count; return }
        let useMemory: Bool = model.memoryOn && !model.locked && !model.safety.showCard
        starters = DiaryStarter.list(useMemory ? model.memories : [], now: Date())
        starter = 0
    }
    private var question: String? {
        guard let i = starter, starters.indices.contains(i) else { return nil }
        return starters[i]
    }
    private func starterButton(_ title: String) -> some View {
        Button { nextStarter() } label: {
            Text(title).font(.soft(.footnote, .bold)).foregroundStyle(Palette.ink).fixedSize()
                .padding(.horizontal, 12).frame(minHeight: 32).background(Capsule().fill(Palette.mine))
                .frame(minHeight: 44).contentShape(Rectangle())
        }
    }

    /// 整頁就是紙：沒有框，字從左邊 20pt 寫到右邊 20pt。打開游標就在裡面。
    /// 鍵盤升起時，下面只留小鎖和星星那一排，「存起來」搬到右上角，大按鈕和「不留，丟掉」收起來，把高度讓給字。
    /// 往下拖可以把鍵盤收掉
    private var editor: some View {
        VStack(spacing: 0) {
            if model.store.broken {
                Text(DiaryText.broken).font(.soft(.footnote, .bold)).foregroundStyle(Palette.ink)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 20).padding(.top, 8)
            }
            // 要了一句開頭：問的那句留在紙的上面，寫的時候還看得到，不會存進日記
            if let q = question {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(q).font(.soft(.body, .bold)).foregroundStyle(Palette.inkSoft).frame(maxWidth: .infinity, alignment: .leading)
                    if draft.isEmpty { starterButton(DiaryText.another) }
                }
                .padding(.horizontal, 20).padding(.top, 8)
            }
            ZStack(alignment: .topLeading) {
                DiaryPaper(text: $draft, typing: $typing).accessibilityHint(question ?? DiaryText.prompt)
                if draft.isEmpty && question == nil {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(DiaryText.prompt).font(.soft(.body)).foregroundStyle(Palette.inkSoft)
                            .allowsHitTesting(false).accessibilityHidden(true)
                        starterButton(DiaryText.start)
                    }
                    .padding(.horizontal, 20).padding(.top, 12)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            if let c = DiaryCounter.text(draft) {
                Text(c).font(.soft(.footnote, .bold)).foregroundStyle(Palette.inkSoft)
                    .frame(maxWidth: .infinity, alignment: .trailing).padding(.horizontal, 20)
            }
            // 在聽的時候：最新聽到的那一句放在這裡（最多兩行，長了留後面）。日記很長、新的字在畫面外面時，也看得到字有進來
            if voice.on {
                Text(voice.live.isEmpty ? DiaryText.micWait : voice.live)
                    .font(.soft(.footnote)).foregroundStyle(Palette.inkSoft)
                    .lineLimit(2).truncationMode(.head)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Palette.mine))
                    .padding(.horizontal, 20).padding(.bottom, 2)
                    .accessibilityHidden(true)
            }
            HStack(spacing: 10) {
                MicButton(on: voice.on, reduceMotion: reduceMotion) { voice.toggle() }
                Button { onlyMe.toggle() } label: {
                    HStack(spacing: 6) {
                        Image(systemName: onlyMe ? "lock.fill" : "cloud.fill").font(.system(size: 14, weight: .bold))
                        Text(onlyMe ? DiaryText.onlyMe : DiaryText.shared).font(.soft(.footnote, .bold)).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .foregroundStyle(onlyMe ? Palette.ink : Palette.inkSoft)
                    .frame(minHeight: 44).contentShape(Rectangle())
                }
                .accessibilityLabel(onlyMe ? DiaryText.onlyMe : DiaryText.shared)
                .accessibilityHint("點兩下切換這一篇要不要給牠看")
                Spacer(minLength: 0)
                GoodStar(on: good) { good.toggle() }
            }
            .padding(.horizontal, 20)
            if !typing {
                PageButton(title: "存起來") { save() }
                    .disabled(!canSave).opacity(canSave ? 1 : 0.45)
                    .padding(.horizontal, 20).padding(.top, 6)
                Button { voice.stop(); toss() } label: {
                    Text("不留，丟掉").font(.soft(.footnote, .bold)).foregroundStyle(Palette.inkSoft).frame(maxWidth: .infinity, minHeight: 44)
                }
                .padding(.bottom, 6)
            }
        }
    }

    private func save() { if onlyMe { keep() } else { showToCloud() } }

    /// 只存，不給牠看。寫了讓人擔心的話就留在這頁放專線，其他直接關
    private func keep() {
        guard canSave else { return }
        guard let id = model.writeDiary(draft, show: false, good: good) else { failed = true; return }
        stored()
        if level(id) >= 2 { savedId = id } else { kept() }
    }

    private func showToCloud() {
        guard canSave else { return }
        guard let id = model.writeDiary(draft, show: true, good: good) else { failed = true; return }
        stored()
        if model.bubbles.contains(where: { $0.diary == id }) { readId = id; sent(); return }      // 送出去了，回覆出在這一頁
        if model.needsConsent && level(id) < 2 { needConsent(id); return }
        savedId = id    // 沒送：這篇讓人擔心（先給專線），或牠剛好在回別的話。之後可以從日記本再給牠看
    }

    /// 存成之後：草稿清掉
    private func stored() { voice.stop(); draft = ""; typing = false; good = false }

    private func level(_ id: UUID) -> Int {
        guard let n = model.diaries.first(where: { $0.id == id }) else { return 0 }
        return n.level
    }

    private func toss() {
        if draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { draft = ""; close() } else { askToss = true }
    }

    // MARK: 存好之後

    /// 兩種情況會停在這一頁：這篇碰到危機等級 2 以上又不能給牠看（放專線），或牠正在回別的話、這篇還沒讀到
    private func savedPage(_ id: UUID) -> some View {
        let worried: Bool = level(id) >= 2
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(DiaryText.saved).font(.soft(.title, .heavy)).foregroundStyle(Palette.ink)
                if worried { Text(CrisisText.checkIn).font(.soft(.body)).foregroundStyle(Palette.ink) }
                if worried || model.safety.showCard { CrisisCard(compact: false, close: nil) }
                PageButton(title: "好") { close() }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(24).padding(.top, 12)
        }
    }

    /// 存好、給牠看了：這一頁縮成下半截，雲朵在上面讀，回覆出在日記的下面。
    /// 開著鎖的話，日記和回覆要先解鎖才看得到，專線卡片不受影響
    private func readPage(_ id: UUID) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if model.safety.showCard { CrisisCard(compact: false, close: nil) }
                if model.locked {
                    LockedView(model: model)
                } else {
                    if let n = model.diaries.first(where: { $0.id == id }) {
                        Text(DiaryRules.preview(n.text)).font(.soft(.footnote)).foregroundStyle(Palette.inkSoft).lineLimit(1)
                    }
                    ReplyPart(model: model, id: id, show: show)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 24).padding(.vertical, 12)
        }
        .safeAreaInset(edge: .bottom) {
            PageButton(title: "好") { close() }.padding(.horizontal, 24).padding(.vertical, 10).background(Palette.paper)
        }
    }
}

/// 寫字的紙。寫日記頁和改日記頁共用
struct DiaryPaper: View {
    @Binding var text: String
    var typing: FocusState<Bool>.Binding
    var body: some View {
        // TextEditor 自己左右各有 5pt、上面 8pt 的內距：這裡補到左右 20、上面 12，提示字照同一個位置放
        TextEditor(text: $text)
            .font(.soft(.body)).foregroundColor(Palette.ink)
            .lineSpacing(DiaryText.lineGap)
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .focused(typing)
            .padding(.horizontal, 15).padding(.top, 4)
            .accessibilityLabel("日記")
    }
}

/// 剩不多字或超過了才有字
enum DiaryCounter {
    static func text(_ raw: String) -> String? {
        let over: Int = DiaryRules.over(raw)
        if over > 0 { return "超過 \(over) 個字，刪掉一些才能存" }
        let left: Int = DiaryRules.maxChars - DiaryRules.count(raw)
        return left <= DiaryText.nearLimit ? "還可以寫 \(left) 個字" : nil
    }
    static func canSave(_ raw: String) -> Bool { DiaryRules.count(raw) > 0 && DiaryRules.over(raw) == 0 }
}

/// 牠讀一篇日記的樣子：在讀、一個字一個字出來、讀完，或沒讀成可以再來一次。寫完那一頁和單篇那一頁共用
struct ReplyPart: View {
    @ObservedObject var model: CompanionModel
    let id: UUID
    var show: (UUID) -> Void

    /// 還沒同意的可以按，會先去同意頁；同意過但牠正在回別的話就先不能按
    private var canShow: Bool { model.needsConsent || model.canRead }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch model.reading(id) {
            case .none:
                ask("給牠看")
            case .waiting:
                HStack(spacing: 8) {
                    ProgressView()
                    Text(DiaryText.reading).font(.soft(.body)).foregroundStyle(Palette.inkSoft)
                }
                .frame(minHeight: 44)
            case .talking(let t):
                said(t)
            case .done(let t):
                Text("牠讀完說").font(.soft(.footnote, .bold)).foregroundStyle(Palette.inkSoft)
                said(t)
            case .failed(let why, let t):
                if let t { said(t) }
                Text(why).font(.soft(.footnote)).foregroundStyle(Palette.inkSoft)
                ask("再讓牠讀一次")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    private func ask(_ title: String) -> some View {
        PageButton(title: title) { show(id) }.disabled(!canShow).opacity(canShow ? 1 : 0.45)
    }
    private func said(_ t: String) -> some View {
        Text(t).font(.soft(.body)).foregroundStyle(Palette.ink).textSelection(.enabled)
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 18).fill(.white))
    }
}

/// 改一篇存好的日記。改完不會重新給牠看，牠回過的話留著
struct DiaryEditView: View {
    @ObservedObject var model: CompanionModel
    let id: UUID
    let old: String
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @FocusState private var typing: Bool
    @State private var text: String
    @State private var askDrop: Bool = false
    @State private var failed: Bool = false

    init(model: CompanionModel, id: UUID, old: String) {
        self.model = model; self.id = id; self.old = old
        _text = State(initialValue: old)
    }
    private var changed: Bool { text != old }

    var body: some View {
        NavigationStack {
            Group {
                if model.locked {
                    LockedView(model: model)
                } else {
                    VStack(spacing: 0) {
                        DiaryPaper(text: $text, typing: $typing)
                        if let c = DiaryCounter.text(text) {
                            Text(c).font(.soft(.footnote, .bold)).foregroundStyle(Palette.inkSoft)
                                .frame(maxWidth: .infinity, alignment: .trailing).padding(.horizontal, 20).padding(.bottom, 8)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Palette.paper.ignoresSafeArea())
            .navigationTitle("改這一篇").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { if changed { askDrop = true } else { dismiss() } } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("存起來") { if model.editDiary(id, text) { dismiss() } else { failed = true } }
                        .fontWeight(.bold).disabled(!changed || !DiaryCounter.canSave(text) || model.locked)
                }
            }
        }
        // 蓋在別的頁上面的這一頁，外層的遮罩蓋不到，自己再放一次
        .modifier(PrivacyVeil(on: model.lockOn && scenePhase != .active))
        .interactiveDismissDisabled(changed)   // 改到一半往下滑不會關掉
        .confirmationDialog("不要這次改的？原本那篇還在。", isPresented: $askDrop, titleVisibility: .visible) {
            Button("不要了", role: .destructive) { dismiss() }
            Button("繼續改", role: .cancel) {}
        }
        .alert("沒有存成。字還在，再按一次。", isPresented: $failed) { Button("好") {} }
        .task {
            try? await Task.sleep(nanoseconds: 350_000_000)
            typing = true
        }
    }
}

/// 匯出用的檔案：全部日記一份純文字。按了分享才產生，不會在手機上多留一份
struct DiaryFile: Transferable {
    let notes: [DiaryNote]
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .plainText) { (f: DiaryFile) -> Data in Data(DiaryRules.export(f.notes).utf8) }
            .suggestedFileName("雲朵日記.txt")
    }
}

/// 日記本：這個月寫了幾天、依月份排
struct DiaryBookView: View {
    @ObservedObject var model: CompanionModel
    var show: (UUID) -> Void
    /// 搜尋列打的字。比對日記的內文
    @State private var query: String = ""

    var body: some View {
        Group {
            if model.locked { LockedView(model: model).background(Palette.paper.ignoresSafeArea()) } else { list }
        }
        .navigationTitle("日記本").navigationBarTitleDisplayMode(.inline)
    }

    private var list: some View {
        let word: String = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let found: [DiaryNote] = word.isEmpty ? model.diaries : model.diaries.filter { (n: DiaryNote) -> Bool in n.text.localizedCaseInsensitiveContains(word) }
        let days: Int = DiaryRules.daysThisMonth(model.diaries, now: Date())
        let months: [DiaryRules.Month] = DiaryRules.byMonth(found)
        return List {
            // 這個月還沒寫就不顯示，不擺一個 0 在那裡。在搜尋時也不顯示
            if days > 0 && word.isEmpty { Section { Text("這個月寫了 \(days) 天").font(.soft(.subheadline, .bold)).foregroundStyle(Palette.ink) } }
            if model.diaries.isEmpty { Text(DiaryText.empty).foregroundStyle(Palette.inkSoft) }
            else if found.isEmpty { Text(DiaryText.notFound).foregroundStyle(Palette.inkSoft) }
            ForEach(months) { (m: DiaryRules.Month) in
                Section(m.title) {
                    ForEach(m.notes) { (n: DiaryNote) in
                        NavigationLink { DiaryEntryView(model: model, id: n.id, show: show) } label: { row(n) }
                    }
                }
            }
        }
        .font(.soft(.body))
        .scrollContentBackground(.hidden)
        .background(Palette.paper.ignoresSafeArea())
        .toolbar {
            if !model.diaries.isEmpty {
                ToolbarItem(placement: .primaryAction) {
                    ShareLink(item: DiaryFile(notes: model.diaries), preview: SharePreview("雲朵日記")) { Image(systemName: "square.and.arrow.up") }
                        .accessibilityLabel("匯出全部日記")
                }
            }
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "找日記裡的字")
        // 那行說明字固定在最下面，用 safeAreaInset 放：清單捲到底時，最後一列會停在它上面，不會被蓋住。
        // 上面多一段 16pt 的淡出：清單比畫面長、還沒捲到底時，壓在下面的那一列是慢慢淡掉，不是被切一刀；捲到底時也多留這 16pt
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 0) {
                LinearGradient(colors: [Palette.paper.opacity(0), Palette.paper], startPoint: .top, endPoint: .bottom)
                    .frame(height: 16)
                    .allowsHitTesting(false)
                Text(DiaryText.bookFoot).font(.soft(.footnote)).foregroundStyle(Palette.inkSoft).multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity).padding(.horizontal, 24).padding(.vertical, 10)
                    .background(Palette.paper.ignoresSafeArea(edges: .bottom))
            }
        }
    }

    private func row(_ n: DiaryNote) -> some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(DiaryRules.dayText(n.at)).font(.soft(.subheadline, .bold)).foregroundStyle(Palette.ink)
                    Text(DiaryRules.timeText(n.at)).font(.soft(.footnote)).foregroundStyle(Palette.inkSoft)
                }
                Text(DiaryRules.preview(n.text)).font(.soft(.body)).foregroundStyle(Palette.ink).lineLimit(2)
            }
            Spacer(minLength: 0)
            if n.good {
                Image(systemName: "star.fill").font(.system(size: 13, weight: .bold)).foregroundStyle(Palette.inkSoft).accessibilityLabel(DiaryText.good)
            }
            if n.reply != nil {
                Image(systemName: "cloud.fill").font(.system(size: 13, weight: .bold)).foregroundStyle(Palette.inkSoft).accessibilityLabel("牠讀過")
            }
        }
    }
}

/// 一篇日記：全文、牠的回覆，還沒給牠看過的可以現在給（回覆就出在下面），可以改、可以刪
struct DiaryEntryView: View {
    @ObservedObject var model: CompanionModel
    let id: UUID
    var show: (UUID) -> Void
    var demoEdit: Bool = false      // 截圖用：打開後自己按「改」
    @State private var editing: Bool = false
    @Environment(\.dismiss) private var dismiss
    @State private var askDelete: Bool = false

    var body: some View {
        Group {
            if model.locked {
                LockedView(model: model)
            } else if let n = model.diaries.first(where: { $0.id == id }) {
                page(n)
            } else {
                Text("這篇已經刪掉了。").font(.soft(.body)).foregroundStyle(Palette.inkSoft).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Palette.paper.ignoresSafeArea())
        .navigationTitle("日記").navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("刪掉這一篇？牠在對話裡回這篇的話也會一起刪，救不回來。", isPresented: $askDelete, titleVisibility: .visible) {
            Button("刪除", role: .destructive) { model.deleteDiary(id); dismiss() }
            Button("取消", role: .cancel) {}
        }
        .toolbar {
            if !model.locked && model.diaries.contains(where: { $0.id == id }) {
                ToolbarItem(placement: .primaryAction) { Button("改") { editing = true }.disabled(model.isReading(id)) }
            }
        }
        .sheet(isPresented: $editing) {
            DiaryEditView(model: model, id: id, old: model.diaries.first(where: { $0.id == id })?.text ?? "")
        }
        .task {
            guard demoEdit else { return }
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            editing = true
        }
    }

    /// 剛給牠看、或剛改成讓人擔心的內容：專線卡片放在最上面
    private func needsCard(_ n: DiaryNote) -> Bool { model.safety.showCard && (n.level >= 2 || model.isLastTurn(n.id)) }

    private func page(_ n: DiaryNote) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if needsCard(n) { CrisisCard(compact: false, close: nil) }
                HStack {
                    Text(DiaryRules.dayText(n.at) + "　" + DiaryRules.timeText(n.at)).font(.soft(.footnote, .bold)).foregroundStyle(Palette.inkSoft)
                    Spacer(minLength: 0)
                    GoodStar(on: n.good) { model.setGood(n.id, !n.good) }
                }
                Text(n.text).font(.soft(.body)).foregroundStyle(Palette.ink).lineSpacing(DiaryText.lineGap).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                ReplyPart(model: model, id: n.id, show: show)
                Button(role: .destructive) { askDelete = true } label: {
                    Text("刪掉這一篇").font(.soft(.body, .bold)).frame(maxWidth: .infinity, minHeight: 44)
                }
            }
            .padding(24)
        }
    }
}
