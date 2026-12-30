import LocalAuthentication
import SwiftUI
import UniformTypeIdentifiers

/// 日記畫面上給人看的字都放這裡。危機的句子不在這裡，只引用 CrisisText
enum DiaryText {
    static let prompt: String = "今天發生了什麼？"
    static let saved: String = "收好了。"
    /// 小鎖的兩種狀態
    static let shared: String = "牠會讀這篇"
    static let onlyMe: String = "只有你看得到"
    /// 關掉寫日記頁之後，主畫面上方那一行
    static let keptHint: String = "日記收好了"
    static let good: String = "好時刻"
    static let remindAsk: String = "要我每天提醒你寫嗎？"
    static let bookFoot: String = "日記存在這支手機上，會跟著 iPhone 的備份走。沒有開備份的話，換手機之前按右上角存一份出來；到了新手機，按下面這一行放回來。"
    static let bringBack: String = "把存出來的那一份放回來"
    static let cantRead: String = "這個檔案讀不了。"
    static let notOurs: String = "這一份裡面找不到日記。要選從雲朵日記存出來的那個檔案。"
    /// 放回來之後跳出來的那一句
    static func broughtBack(added: Int, total: Int) -> String {
        if total == 0 { return notOurs }
        if added == 0 { return "這 \(total) 篇手機上都有了，沒有多放。" }
        if added == total { return "放回來 \(added) 篇。" }
        return "放回來 \(added) 篇。另外 \(total - added) 篇手機上已經有了。"
    }
    /// 空白頁上那顆小字，按了才給一句（DiaryStarter）
    static let start: String = "給我一句開頭"
    static let another: String = "換一句"
    static let reading: String = "牠在讀…"
    /// 在聽、還沒聽到字的時候那一行
    static let micWait: String = "講吧，我在聽。"
    static let empty: String = "還沒有日記。"
    static let locked: String = "解鎖才看得到"
    static let notFound: String = "找不到。"
    /// 資料庫打不開（CompanionStore.broken）時，寫日記頁上面那一行
    static let broken: String = "現在存不進手機，關掉 App 這篇就會不見。先把字複製到別的地方，再把 App 整個關掉重開。"
    static let noPasscode: String = "這支手機沒有設密碼，沒辦法上鎖。"
    /// 剩不到這麼多字才顯示還能寫幾個字
    static let nearLimit: Int = 200
    /// 聊天那一頁上面的小字，和三句開頭
    static let talkHint: String = "牠讀完了，想聊就回牠"
    static let openers: [String] = ["我還想講", "幫我想辦法", "聽我抱怨就好"]
    static let say: String = "跟牠說…"
    static let done: String = "收進日記本"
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

/// 寫完第一篇日記後，主畫面標題下面問一次要不要每天提醒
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
/// 預設牠會讀；點一下小鎖，這一篇就只存在手機上。
/// 這一頁蓋在翻開的書上（BookStage），紙的位置跟書放到最大時一樣。存好之後的畫面在 DiaryTalkView
struct DiaryWriteView: View {
    @ObservedObject var model: CompanionModel
    @Binding var draft: String
    var places: DiaryPlaces
    var demo: String = ""               // 截圖用：keep 自己點小鎖再存、send 直接存、start 按一下「給我一句開頭」
    var close: () -> Void
    var kept: () -> Void                // 存好了、沒有要給牠看：回主畫面
    var sent: (UUID) -> Void            // 給牠看而且送出去了
    var worried: (UUID) -> Void         // 存好了，但沒送：這篇讓人擔心（要放專線），或牠剛好在回別的話
    var needConsent: (UUID) -> Void     // 存好了，但還沒同意過
    var listening: (Bool) -> Void = { _ in }   // 開始、停止用講的：外面把 App 自己的聲音關掉再開回來

    /// 用講的（Dictation.swift）。講的字接在草稿後面
    @StateObject private var voice = Dictation()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var typing: Bool = false
    /// 小鎖：這一篇不給牠看。沒同意過的人預設鎖著，不會每存一篇就跳一次同意頁
    @State private var onlyMe: Bool = false
    /// 書籤：這篇標成好時刻
    @State private var good: Bool = false
    @State private var today: Date = Date()
    /// 空白頁按「給我一句開頭」拿到的那幾句，和現在是第幾句。nil 是沒按過
    @State private var starters: [String] = []
    @State private var starter: Int?
    /// 紙最上面那一句是牠在問哪一筆記憶的後續。nil：不是牠問的，或已經換掉了
    @State private var follow: UUID?
    @State private var failed: Bool = false
    /// 這一篇要放的那一張照片（DiaryPhoto.swift）。只留在手機上，不會給牠看
    @StateObject private var photo = DraftPhoto()

    var body: some View {
        ZStack(alignment: .topLeading) {
            Button { voice.stop(); endTyping(); close() } label: {
                Image(systemName: "xmark").font(.system(size: 20, weight: .medium)).foregroundStyle(Color.white)
                    .frame(width: 48, height: 48).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel("關閉")
            .padding(.leading, 8)
            page.padding(.top, places.pageTop - places.safeTop)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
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
            DiaryExtras.warm()
            // 打開就能寫：等紙鋪好再叫鍵盤，兩段動畫才不會疊在一起
            if demo.isEmpty || demo == "start" || demo == "follow" {
                if demo != "start" { askFollowUp() }
                if demo.isEmpty { askPrompt() }   // 截圖的示範不放題目，畫面跟以前一樣
                try? await Task.sleep(nanoseconds: 800_000_000)
                guard !Task.isCancelled else { return }
                typing = true
                if demo == "start" { nextStarter() }
                return
            }
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard !Task.isCancelled else { return }
            if demo == "keep" { onlyMe = true }
            save()
        }
    }

    // MARK: 寫

    private var canSave: Bool { DiaryCounter.canSave(draft) }

    /// 給一句開頭，或換下一句。鎖著、沒開記憶、最近寫過讓人擔心的話時，不拿牠記得的事來問
    private func nextStarter() {
        if let i = starter, !starters.isEmpty {
            // 牠問的那件事被換掉：算問過了，不會每次打開都再問同一件
            if let f = follow { model.followedUp(f); follow = nil; starters.removeFirst(); starter = 0; return }
            starter = (i + 1) % starters.count
            if let q = question, let k = WritingPrompts.after(q) { InputPrefs.promptAt = k }   // 題目看到哪一句了，下次從下一句開始
            return
        }
        starters = starterList(skip: nil)
        starter = 0
    }
    private func starterList(skip: UUID?) -> [String] {
        let useMemory: Bool = model.memoryOn && !model.locked && !model.safety.showCard
        let notes: [MemoryNote] = useMemory ? model.memories.filter { (n: MemoryNote) -> Bool in n.id != skip } : []
        return DiaryStarter.list(notes, now: Date())
    }
    /// 紙是空的、牠有一件到期的事：不用按，問的那一句直接在紙的最上面。已經有草稿就不問，免得問的跟寫的對不上
    private func askFollowUp() {
        guard draft.isEmpty, starter == nil, let n = model.followUp() else { return }
        follow = n.id
        starters = [CompanionModel.followLine(n)] + starterList(skip: n.id)
        starter = 0
    }
    /// 紙是空的、牠也沒有事要問：不用按，放一句題目（WritingPrompts，手機上的固定清單）。設定裡可以關，關了就是原本的「給我一句開頭」。
    /// 「換一句」先給牠記得的事（最多兩件），再往下一句題目走
    private func askPrompt() {
        guard WritingPrompts.shows(on: InputPrefs.promptsOn, draftEmpty: draft.isEmpty, asking: starter != nil, locked: model.locked, card: model.safety.showCard) else { return }
        let old: [String] = starterList(skip: nil)
        let mine: [String] = Array(old.prefix(max(0, old.count - DiaryStarter.pool.count)))
        starters = WritingPrompts.list(from: InputPrefs.promptAt, mine: mine)
        starter = 0
        InputPrefs.promptAt = WritingPrompts.wrap(InputPrefs.promptAt + 1)
    }
    private var question: String? {
        guard let i = starter, starters.indices.contains(i) else { return nil }
        return starters[i]
    }
    private func starterButton(_ title: String) -> some View {
        Button { nextStarter() } label: {
            Text(title).font(.soft(.subheadline)).foregroundStyle(Ink.ink).underline(true, color: Ink.edge).fixedSize()
                .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// 一整頁紙：日期、有線的地方、下面一排。鍵盤升起來時那一排跟著上來，隨時都能存
    private var page: some View {
        VStack(alignment: .leading, spacing: 0) {
            DateBlock(date: today)
            if model.store.broken {
                Text(DiaryText.broken).font(.soft(.footnote, .bold)).foregroundStyle(Ink.danger).padding(.top, 10)
            }
            // 要了一句開頭：問的那句留在紙的上面，寫的時候還看得到，不會存進日記
            if let q = question {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(q).font(.serif(16, bold: false)).foregroundStyle(Ink.soft).frame(maxWidth: .infinity, alignment: .leading)
                    if draft.isEmpty { starterButton(DiaryText.another) }
                }
                .padding(.top, 10)
            }
            ZStack(alignment: .topLeading) {
                DiaryPaper(text: $draft, typing: $typing, hint: question ?? DiaryText.prompt)
                if draft.isEmpty && question == nil {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(DiaryText.prompt).font(.serif(18)).foregroundStyle(Ink.soft)
                            .frame(minHeight: RuledTextView.baseLine)
                            .allowsHitTesting(false).accessibilityHidden(true)
                        starterButton(DiaryText.start)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.top, 20)
            if let c = DiaryCounter.text(draft) {
                Text(c).font(.soft(.footnote, .bold)).foregroundStyle(Ink.soft)
                    .frame(maxWidth: .infinity, alignment: .trailing).padding(.top, 4)
            }
            if voice.on { VoiceLine(live: voice.live).padding(.top, 6) }
            DraftPhotoChip(photo: photo, locked: model.locked)
            tools.padding(.top, 10).padding(.bottom, 12)
        }
        .padding(EdgeInsets(top: 28, leading: 32, bottom: 0, trailing: 26))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .overlay(alignment: .topTrailing) { Ribbon(on: good) { good.toggle() }.padding(.trailing, 20) }
        .background {
            UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 16).fill(Ink.paper)
                .overlay { Gutter() }.ignoresSafeArea()
        }
    }

    private var tools: some View {
        HStack(spacing: 10) {
            MicButton(on: voice.on, reduceMotion: reduceMotion) { voice.toggle() }
            DraftPhotoButton(photo: photo)
            Button { onlyMe.toggle() } label: {
                HStack(spacing: 6) {
                    Image(systemName: onlyMe ? "lock" : "cloud").font(.system(size: 16, weight: .medium))
                    Text(onlyMe ? DiaryText.onlyMe : DiaryText.shared).font(.soft(.subheadline)).lineLimit(1).minimumScaleFactor(0.6)
                }
                .foregroundStyle(Ink.ink)
                .frame(minHeight: 50).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(onlyMe ? DiaryText.onlyMe : DiaryText.shared)
            .accessibilityHint("點兩下切換這一篇要不要給牠看")
            Spacer(minLength: 0)
            Button { save() } label: {
                Text("存起來").font(.serif(17, bold: true)).lineLimit(1).fixedSize().padding(.horizontal, 24).frame(minHeight: 50)
            }
            .buttonStyle(CoverButton()).disabled(!canSave || photo.busy)   // 照片還在放進來的那一兩秒先不能存，不然會漏掉
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private func save() {
        endTyping()     // 注音還在選的字先落下來
        if onlyMe { keep() } else { showToCloud() }
    }

    /// 只存，不給牠看。寫了讓人擔心的話要放專線，其他直接收起來
    private func keep() {
        guard canSave else { return }
        guard let id = model.writeDiary(draft, show: false, good: good) else { failed = true; return }
        stored(id)
        if level(id) >= 2 { worried(id) } else { kept() }
    }

    private func showToCloud() {
        guard canSave else { return }
        guard let id = model.writeDiary(draft, show: true, good: good) else { failed = true; return }
        stored(id)
        if model.bubbles.contains(where: { $0.id == id }) { sent(id); return }      // 送出去了
        if model.needsConsent && level(id) < 2 { needConsent(id); return }
        worried(id)
    }

    /// 存成之後：草稿清掉，照片、地點、步數補到這一篇上
    private func stored(_ id: UUID) {
        voice.stop(); draft = ""; typing = false
        if let f = follow { model.followedUp(f); follow = nil }   // 看著牠問的那一句寫完的：算問過了
        DiaryExtras.attach(to: id, photo: photo, model: model)
    }

    private func level(_ id: UUID) -> Int { model.diaries.first(where: { $0.id == id })?.level ?? 0 }
}

/// 用講的時候，最新聽到的那一句（最多兩行，長了留後面）。寫日記頁和聊天共用
struct VoiceLine: View {
    let live: String
    var body: some View {
        Text(live.isEmpty ? DiaryText.micWait : live)
            .font(.soft(.footnote)).foregroundStyle(Ink.soft)
            .lineLimit(2).truncationMode(.head)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12).padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 8).fill(Ink.mine))
            .accessibilityHidden(true)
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

/// 牠讀一篇日記的樣子：在讀、一個字一個字出來、讀完，或沒讀成可以再來一次。聊天那一頁和單篇那一頁共用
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
                    Text(DiaryText.reading).font(.serif(17)).foregroundStyle(Ink.soft)
                }
                .frame(minHeight: 44)
            case .talking(let t):
                said(t)
            case .done(let t):
                said(t)
            case .failed(let why, let t):
                if let t { said(t) }
                Text(why).font(.soft(.footnote)).foregroundStyle(Ink.soft)
                ask("再讓牠讀一次")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    private func ask(_ title: String) -> some View {
        Button { show(id) } label: { Text(title).font(.serif(17, bold: true)).padding(.horizontal, 24).frame(minHeight: 48) }
            .buttonStyle(CoverButton()).disabled(!canShow)
    }
    private func said(_ t: String) -> some View {
        Text(t).font(.serif(18)).lineSpacing(5).foregroundStyle(Ink.ink).textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// 改一篇存好的日記。改完不會重新給牠看，牠回過的話留著
struct DiaryEditView: View {
    @ObservedObject var model: CompanionModel
    let id: UUID
    let old: String
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var typing: Bool = false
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
                        DiaryPaper(text: $text, typing: $typing).padding(EdgeInsets(top: 16, leading: 32, bottom: 0, trailing: 26))
                        if let c = DiaryCounter.text(text) {
                            Text(c).font(.soft(.footnote, .bold)).foregroundStyle(Palette.inkSoft)
                                .frame(maxWidth: .infinity, alignment: .trailing).padding(.horizontal, 20).padding(.bottom, 8)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { ZStack { Ink.paper; Gutter() }.ignoresSafeArea() }
            .navigationTitle("改這一篇").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { if changed { askDrop = true } else { dismiss() } } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("存起來") { endTyping(); if model.editDiary(id, text) { dismiss() } else { failed = true } }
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
    let talks: [UUID: [DiaryRules.Said]]
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .plainText) { (f: DiaryFile) -> Data in
            // 心情打卡接在最後面（MoodRules.exportFile）。按下去的當下才讀，剛記的也會在裡面
            let moods: [MoodNote] = await MainActor.run { MoodBook.shared.notes }
            return Data(MoodRules.exportFile(diary: DiaryRules.export(f.notes, talks: f.talks), moods: moods).utf8)
        }
            .suggestedFileName("雲朵日記.txt")
    }
}

/// 日記本：依月份排，一天一列。搜尋收在右上角
struct DiaryBookView: View {
    @ObservedObject var model: CompanionModel
    var show: (UUID) -> Void
    /// 接著跟牠聊某一篇：外面把日記本關掉，換到聊天那一頁
    var talk: ((UUID) -> Void)?
    /// 搜尋列打的字。比對日記的內文
    @State private var query: String = ""
    @State private var searching: Bool = false
    @FocusState private var typing: Bool
    /// 換手機：選之前存出來的那個檔案
    @State private var picking: Bool = false
    @State private var notice: String?
    /// 清單還是月曆（DiaryCalendar.swift）；現在只看哪個標籤（DiaryBrowse.swift）。看哪一本記在 model.shelf
    @State private var calendar: Bool = false
    @State private var tag: String?

    var body: some View {
        Group {
            if model.locked { LockedView(model: model) } else { list }
        }
        .modifier(SkyPage())
        .onAppear { model.loadShelf() }
        .navigationTitle("日記本").navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: $picking, allowedContentTypes: [UTType.plainText]) { (r: Result<URL, Error>) in bringBack(r) }
        .alert(notice ?? "", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) { Button("好") {} }
        .toolbar {
            if !model.diaries.isEmpty && !model.locked {
                ToolbarItemGroup(placement: .primaryAction) {
                    Button { calendar.toggle() } label: { Image(systemName: calendar ? "list.bullet" : "calendar").foregroundStyle(Color.white) }
                        .accessibilityLabel(calendar ? BrowseText.toList : BrowseText.toCalendar)
                    Button { searching.toggle(); query = ""; typing = searching } label: { Image(systemName: "magnifyingglass").foregroundStyle(Color.white) }
                        .accessibilityLabel("找日記裡的字")
                    ShareLink(item: DiaryFile(notes: model.diaries, talks: model.talks()), preview: SharePreview("雲朵日記")) { Image(systemName: "square.and.arrow.up").foregroundStyle(Color.white) }
                        .accessibilityLabel("匯出全部日記")
                }
            }
        }
    }

    private var list: some View {
        let word: String = query.trimmingCharacters(in: .whitespacesAndNewlines)
        // 先照看哪一本、哪個標籤篩，再比對搜尋的字（內文和標籤都算）
        let tagCounts: [BrowseRules.TagCount] = BrowseRules.tagCounts(BrowseRules.find(model.diaries, book: model.shelf.now, tag: nil, word: ""))
        let picked: String? = BrowseRules.live(tag, in: tagCounts)
        let found: [DiaryNote] = BrowseRules.find(model.diaries, book: model.shelf.now, tag: picked, word: word)
        let days: Int = DiaryRules.daysThisMonth(model.diaries, now: Date())
        let months: [DiaryRules.Month] = DiaryRules.byMonth(found)
        let thisYear: Int = DiaryRules.year(Date())
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if searching {
                    TextField("找日記裡的字", text: $query).font(.serif(17)).foregroundStyle(Ink.ink).tint(Ink.ink).focused($typing).submitLabel(.search)
                        .padding(.horizontal, 14).frame(minHeight: 48)
                        .background(RoundedRectangle(cornerRadius: 8).fill(.white).overlay(RoundedRectangle(cornerRadius: 8).stroke(Ink.edge, lineWidth: 1.5)))
                        .padding(.bottom, 22)
                }
                if !model.diaries.isEmpty || !model.shelf.books.isEmpty { BookBar(model: model).padding(.bottom, 14) }
                if word.isEmpty && picked == nil { OnThisDayCard(model: model, show: show, talk: talk).padding(.bottom, 22) }
                TagBar(counts: tagCounts, picked: picked, tag: $tag).padding(.bottom, 14)
                if word.isEmpty { DiaryBookLinks(model: model, show: show, talk: talk) }   // 回顧、心情（RecapViews.swift）
                if model.diaries.isEmpty { Text(DiaryText.empty).font(.serif(18)).foregroundStyle(Ink.soft) }
                else if found.isEmpty { Text(word.isEmpty && picked == nil ? BrowseText.emptyBook : DiaryText.notFound).font(.serif(18)).foregroundStyle(Ink.soft).padding(.bottom, 22) }
                if calendar && !model.diaries.isEmpty { DiaryCalendar(model: model, notes: found, show: show, talk: talk).padding(.bottom, 34) }
                ForEach(calendar ? [] : months) { (m: DiaryRules.Month) in
                    HStack(alignment: .lastTextBaseline, spacing: 8) {
                        Text(DiaryDate.monthName(m.month)).font(.serif(34, bold: true, .title)).foregroundStyle(Ink.ink)
                        if m.year != thisYear { Text(String(m.year)).font(.serif(18)).foregroundStyle(Ink.soft) }
                        Spacer(minLength: 0)
                        // 這個月還沒寫就不顯示，不擺一個 0 在那裡。在搜尋時也不顯示
                        if m.id == months.first?.id && days > 0 && word.isEmpty {
                            Text("這個月寫了 \(days) 天").font(.soft(.footnote)).foregroundStyle(Ink.soft)
                        }
                    }
                    .accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
                    Rectangle().fill(Ink.ink).frame(height: 2).padding(.top, 8)
                    ForEach(m.notes) { (n: DiaryNote) in
                        NavigationLink { DiaryEntryView(model: model, id: n.id, show: show, talk: talk) } label: { row(n) }.buttonStyle(.plain)
                    }
                    Color.clear.frame(height: 34)
                }
                if !model.diaries.isEmpty {
                    Text(DiaryText.bookFoot).font(.soft(.footnote)).foregroundStyle(Ink.soft)
                }
                if model.diaries.contains(where: { (n: DiaryNote) -> Bool in n.photo }) {
                    Text(InputText.exportNoPhoto).font(.soft(.footnote)).foregroundStyle(Ink.soft).padding(.top, 4)
                }
                // 還沒有日記的新手機也要看得到這一行
                if word.isEmpty {
                    Button { picking = true } label: {
                        Text(DiaryText.bringBack).font(.soft(.footnote)).foregroundStyle(Ink.ink).underline(true, color: Ink.edge)
                            .frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).padding(.bottom, 24)
                }
            }
            .padding(EdgeInsets(top: 26, leading: 32, bottom: 0, trailing: 26))
        }
        .scrollDismissesKeyboard(.interactively)
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 16))
    }

    /// 選好檔案：讀進來、放回日記本。檔案在 App 外面，要先跟系統借讀的權限
    private func bringBack(_ r: Result<URL, Error>) {
        guard case .success(let url) = r else { return }   // 按了取消
        let scoped: Bool = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url), let text = String(data: data, encoding: .utf8) else { notice = DiaryText.cantRead; return }
        // 檔案最後面可能有心情打卡那一段：先拆開，日記照舊讀（舊的匯出檔沒有那一段，整份都是日記）
        let cut = MoodRules.split(text)
        let got = model.importDiaries(cut.diary)
        let moods: Int = model.locked ? 0 : MoodBook.shared.bringBack(cut.moods)
        notice = MoodText.broughtBack(DiaryText.broughtBack(added: got.added, total: got.total), diaries: got.total, moods: cut.moods.count, added: moods)
    }

    private func row(_ n: DiaryNote) -> some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(DiaryDate.day(n.at)).font(.serifFixed(32)).frame(height: 32)
                    Text(DiaryDate.weekday(n.at)).font(.system(size: 12)).foregroundStyle(Ink.soft).padding(.top, 5)
                }
                .frame(width: 50, alignment: .leading)
                Text(DiaryRules.preview(n.text)).font(.serif(16)).lineSpacing(3).lineLimit(2).multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 8) {
                    if n.photo { PhotoMark() }
                    if n.good { RibbonShape().fill(Ink.rose).frame(width: 11, height: 24).accessibilityLabel(DiaryText.good) }
                    Image(systemName: n.reply != nil ? "cloud" : "lock").font(.system(size: 14, weight: .medium)).foregroundStyle(Ink.soft)
                        .opacity(n.reply != nil || model.declined || !model.consented ? 1 : 0.6)
                        .accessibilityLabel(n.reply != nil ? "牠讀過" : "牠沒讀過")
                }
                .padding(.top, 3)
            }
            .foregroundStyle(Ink.ink)
            .padding(.vertical, 15)
            Rectangle().fill(Ink.line).frame(height: 1)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

/// 一篇日記：全文、牠的回覆夾在下面一張紙條上，還沒給牠看過的可以現在給，可以接著聊、可以改、可以刪
struct DiaryEntryView: View {
    @ObservedObject var model: CompanionModel
    let id: UUID
    var show: (UUID) -> Void
    var talk: ((UUID) -> Void)?
    var demoEdit: Bool = false      // 截圖用：打開後自己按「改」
    @State private var editing: Bool = false
    /// 後來聊的那幾句，點了才攤開
    @State private var unfolded: Bool = false
    @Environment(\.dismiss) private var dismiss
    @State private var askDelete: Bool = false

    var body: some View {
        Group {
            if model.locked {
                LockedView(model: model)
            } else if let n = model.diaries.first(where: { $0.id == id }) {
                page(n)
            } else {
                Text("這篇已經刪掉了。").font(.serif(18)).foregroundStyle(Ink.soft).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .modifier(SkyPage())
        .navigationTitle("日記").navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("刪掉這一篇？牠回的話和後來聊的也會一起刪，救不回來。", isPresented: $askDelete, titleVisibility: .visible) {
            Button("刪除", role: .destructive) { model.deleteDiary(id); dismiss() }
            Button("取消", role: .cancel) {}
        }
        .toolbar {
            if !model.locked && model.diaries.contains(where: { $0.id == id }) {
                ToolbarItem(placement: .primaryAction) { Button { editing = true } label: { Text("改").foregroundStyle(Color.white) }.disabled(model.isReading(id)) }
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
            VStack(alignment: .leading, spacing: 0) {
                if needsCard(n) { CrisisCard(compact: false, close: nil).padding(.bottom, 20).padding(.trailing, 60) }
                DateBlock(date: n.at)
                EntryDayLine(note: n)
                RuledText(text: n.text).padding(.top, 20)
                if n.photo { EntryPhoto(model: model, id: n.id).padding(.top, 20) }
                EntryBrowsePart(model: model, note: n).padding(.top, 14)   // 標籤、放在哪一本
                slip(n).padding(.leading, 20).padding(.top, 32)
                Button(role: .destructive) { askDelete = true } label: {
                    Text("刪掉這一篇").font(.soft(.subheadline)).foregroundStyle(Ink.danger).frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain).padding(.top, 28).padding(.bottom, 24)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(EdgeInsets(top: 28, leading: 32, bottom: 0, trailing: 26))
            .overlay(alignment: .topTrailing) { Ribbon(on: n.good) { model.setGood(n.id, !n.good) }.padding(.trailing, 20) }
        }
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 16))
    }

    /// 牠回的話：夾在日記下面的一張白紙條
    private func slip(_ n: DiaryNote) -> some View {
        let count: Int = model.talkCount(n.id)
        return VStack(alignment: .leading, spacing: 10) {
            if n.reply != nil {
                Label("牠讀完說", systemImage: "cloud").font(.soft(.footnote)).foregroundStyle(Ink.soft)
            }
            ReplyPart(model: model, id: n.id, show: show)
            if n.reply != nil && (count > 0 || talk != nil) {
                Rectangle().fill(Ink.line).frame(height: 1).padding(.top, 4)
                if count > 0 {
                    Button { unfolded.toggle() } label: {
                        HStack(spacing: 6) {
                            Text("後來又聊了 \(count) 句").font(.soft(.subheadline))
                            Image(systemName: unfolded ? "chevron.up" : "chevron.down").font(.system(size: 11, weight: .semibold)).accessibilityHidden(true)
                        }
                        .foregroundStyle(Ink.ink).frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityHint(unfolded ? "點兩下收起來" : "點兩下看聊了什麼")
                    if unfolded {
                        VStack(spacing: 14) { ForEach(model.talk(n.id)) { b in TalkLine(b: b, model: model) } }.padding(.bottom, 6)
                    }
                }
                if let talk {
                    Button { talk(n.id) } label: {
                        Text("跟牠聊這篇").font(.serif(16, bold: true)).padding(.horizontal, 20).frame(minHeight: 46)
                    }
                    .buttonStyle(CoverButton())
                }
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 4).fill(.white).shadow(color: Ink.ink.opacity(0.14), radius: 8, y: 4))
    }
}
