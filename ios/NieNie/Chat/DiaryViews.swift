import LocalAuthentication
import SwiftUI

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
    static let bookFoot: String = "日記只存在這支手機上，換手機不會跟著走。"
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
    var demoKeep: Bool = false          // 截圖用：打開後自己點小鎖、再存一次
    var close: () -> Void
    var kept: () -> Void                // 存好了、沒有要給牠看：關頁
    var sent: () -> Void                // 給牠看而且送出去了：關頁、打開聊天
    var needConsent: (UUID) -> Void     // 存好了，但還沒同意過
    var show: (UUID) -> Void            // 從日記本裡把舊的一篇給牠看

    @FocusState private var typing: Bool
    /// 小鎖：這一篇不給牠看。沒同意過的人預設鎖著，不會每存一篇就跳一次同意頁
    @State private var onlyMe: Bool = false
    /// 星星：這篇標成好時刻
    @State private var good: Bool = false
    @State private var today: Date = Date()
    @State private var savedId: UUID?
    @State private var askToss: Bool = false
    @State private var failed: Bool = false
    @State private var showBook: Bool = false

    var body: some View {
        NavigationStack {
            Group {
                if let id = savedId { savedPage(id) } else { editor }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Palette.paper.ignoresSafeArea())
            .navigationTitle(DiaryRules.dayText(today))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("關閉") { close() } }
                // 打字時右上角是「存起來」（下面那顆大的收起來了）；沒在打字時是「日記本」
                ToolbarItem(placement: .primaryAction) {
                    if typing && savedId == nil {
                        Button("存起來") { save() }.fontWeight(.bold).disabled(!canSave)
                    } else {
                        Button("日記本") { typing = false; showBook = true }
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
        .task {
            onlyMe = model.declined
            // 打開就能寫：等這一頁升上來再叫鍵盤，兩段動畫才不會疊在一起
            if !demoKeep {
                try? await Task.sleep(nanoseconds: 350_000_000)
                if savedId == nil && !showBook { typing = true }
                return
            }
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            onlyMe = true
            save()
        }
    }

    // MARK: 寫

    private var canSave: Bool { DiaryRules.count(draft) > 0 && DiaryRules.over(draft) == 0 }
    private var counter: String? {
        let over: Int = DiaryRules.over(draft)
        if over > 0 { return "超過 \(over) 個字，刪掉一些才能存" }
        let left: Int = DiaryRules.maxChars - DiaryRules.count(draft)
        if left <= DiaryText.nearLimit { return "還可以寫 \(left) 個字" }
        return nil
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
            ZStack(alignment: .topLeading) {
                // TextEditor 自己左右各有 5pt、上面 8pt 的內距：這裡補到左右 20、上面 12，提示字照同一個位置放
                TextEditor(text: $draft)
                    .font(.soft(.body)).foregroundColor(Palette.ink)
                    .lineSpacing(DiaryText.lineGap)
                    .scrollContentBackground(.hidden)
                    .scrollDismissesKeyboard(.interactively)
                    .focused($typing)
                    .padding(.horizontal, 15).padding(.top, 4)
                    .accessibilityLabel("日記")
                    .accessibilityHint(DiaryText.prompt)
                if draft.isEmpty {
                    Text(DiaryText.prompt).font(.soft(.body)).foregroundStyle(Palette.inkSoft)
                        .padding(.horizontal, 20).padding(.top, 12)
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            if let c = counter {
                Text(c).font(.soft(.footnote, .bold)).foregroundStyle(Palette.inkSoft)
                    .frame(maxWidth: .infinity, alignment: .trailing).padding(.horizontal, 20)
            }
            HStack(spacing: 10) {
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
                Button { toss() } label: {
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
        if model.bubbles.contains(where: { $0.diary == id }) { sent(); return }      // 送出去了，回覆在聊天裡
        if model.needsConsent && level(id) < 2 { needConsent(id); return }
        savedId = id    // 沒送：這篇讓人擔心（先給專線），或牠剛好在回別的話。之後可以從日記本再給牠看
    }

    /// 存成之後：草稿清掉
    private func stored() { draft = ""; typing = false; good = false }

    private func level(_ id: UUID) -> Int {
        guard let n = model.diaries.first(where: { $0.id == id }) else { return 0 }
        return n.level
    }

    private func toss() {
        if draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { draft = ""; close() } else { askToss = true }
    }

    // MARK: 存好之後

    /// 只有兩種情況會停在這一頁：這篇碰到危機等級 2 以上（放專線），或牠正在回別的話、這篇還沒讀到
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

/// 一篇日記：全文、牠的回覆，還沒給牠看過的可以現在給，可以刪
struct DiaryEntryView: View {
    @ObservedObject var model: CompanionModel
    let id: UUID
    var show: (UUID) -> Void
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
    }

    /// 還沒同意的可以按，會先去同意頁；同意過但牠正在回別的話就先不能按
    private var canShow: Bool { model.needsConsent || model.canRead }

    private func page(_ n: DiaryNote) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text(DiaryRules.dayText(n.at) + "　" + DiaryRules.timeText(n.at)).font(.soft(.footnote, .bold)).foregroundStyle(Palette.inkSoft)
                    Spacer(minLength: 0)
                    GoodStar(on: n.good) { model.setGood(n.id, !n.good) }
                }
                Text(n.text).font(.soft(.body)).foregroundStyle(Palette.ink).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let r = n.reply {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("牠讀完說").font(.soft(.footnote, .bold)).foregroundStyle(Palette.inkSoft)
                        Text(r).font(.soft(.body)).foregroundStyle(Palette.ink).textSelection(.enabled)
                            .padding(.horizontal, 14).padding(.vertical, 10)
                            .background(RoundedRectangle(cornerRadius: 18).fill(.white))
                    }
                } else {
                    PageButton(title: "給牠看") { show(n.id) }
                        .disabled(!canShow).opacity(canShow ? 1 : 0.45)
                }
                Button(role: .destructive) { askDelete = true } label: {
                    Text("刪掉這一篇").font(.soft(.body, .bold)).frame(maxWidth: .infinity, minHeight: 44)
                }
            }
            .padding(24)
        }
    }
}
