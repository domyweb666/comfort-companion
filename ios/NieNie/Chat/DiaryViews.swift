import LocalAuthentication
import SwiftUI

/// 日記畫面上給人看的字都放這裡。危機的句子不在這裡，只引用 CrisisText
enum DiaryText {
    static let prompt: String = "今天發生了什麼？你感覺到什麼？腦中冒出什麼話？"
    static let firstNote: String = "寫完當下可能更難受，這是常有的事。"
    static let saved: String = "收好了。"
    static let feltAsk: String = "寫完感覺怎麼樣？"
    static let feltWorse: String = "寫完當下更難受是常有的事。"
    static let bookFoot: String = "日記只存在這支手機上，換手機不會跟著走。"
    static let empty: String = "還沒有日記。"
    static let locked: String = "解鎖才看得到"
    static let heardAsk: String = "剛剛有被聽懂嗎？"
    static let noPasscode: String = "這支手機沒有設密碼，沒辦法上鎖。"
    /// 剩不到這麼多字才顯示還能寫幾個字
    static let nearLimit: Int = 200
    /// 第一次那行小字關掉了沒（CompanionModel.demo 的 diaryfirst 會清掉這個）
    static let hintKey: String = "diary.hint.done"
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

/// 「寫完感覺怎麼樣？」三個選項和略過。寫日記頁和聊天抽屜共用
struct DiaryFeltRow: View {
    var pick: (Int) -> Void
    var skip: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(DiaryText.feltAsk).font(.soft(.subheadline, .bold)).foregroundStyle(Palette.ink)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { choices }
                VStack(alignment: .leading, spacing: 8) { choices }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    @ViewBuilder private var choices: some View {
        choice("好一點", 1)
        choice("差不多", 0)
        choice("更難受", -1)
        Button(action: skip) {
            Text("略過").font(.soft(.subheadline, .bold)).foregroundStyle(Palette.inkSoft).lineLimit(1).frame(minWidth: 44, minHeight: 44)
        }
        .accessibilityLabel("略過這一題")
    }
    private func choice(_ title: String, _ value: Int) -> some View {
        Button { pick(value) } label: {
            Text(title).font(.soft(.subheadline, .bold)).lineLimit(1).padding(.horizontal, 14).frame(minHeight: 40)
        }
        .buttonStyle(ChipStyle())
    }
}

/// 聊天收起來之後偶爾問一次。放在下排輸入列上面那一排，不多佔高度
struct HeardRow: View {
    @ObservedObject var model: CompanionModel
    var body: some View {
        HStack(spacing: 4) {
            Text(DiaryText.heardAsk).font(.soft(.subheadline, .bold)).foregroundStyle(Palette.ink).lineLimit(1).minimumScaleFactor(0.7)
            Spacer(minLength: 0)
            answer("有", HeardAsk.Answer.yes)
            answer("不太有", HeardAsk.Answer.notReally)
            Button { model.heard(HeardAsk.Answer.skipped) } label: {
                Image(systemName: "xmark").font(.system(size: 12, weight: .bold)).foregroundStyle(Palette.inkSoft).frame(width: 36, height: 44)
            }
            .accessibilityLabel("不回答")
        }
        .padding(.leading, 16).padding(.trailing, 4)
        .frame(maxWidth: .infinity, minHeight: 46)
        .background(Capsule().fill(Palette.chip).overlay(Capsule().stroke(Palette.ink, lineWidth: 2.5)))
    }
    private func answer(_ title: String, _ value: HeardAsk.Answer) -> some View {
        Button { model.heard(value) } label: {
            Text(title).font(.soft(.subheadline, .heavy)).foregroundStyle(Palette.ink).lineLimit(1)
                .padding(.horizontal, 12).frame(minHeight: 34)
                .background(Capsule().fill(Palette.mine))
                .frame(minWidth: 44, minHeight: 44)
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

/// 寫日記。草稿放在外面（ContentView），關掉這頁再打開還在；按「收起來就好」或「給牠看」才存
struct DiaryWriteView: View {
    @ObservedObject var model: CompanionModel
    @Binding var draft: String
    var demoKeep: Bool = false          // 截圖用：打開後自己按一次「收起來就好」
    var close: () -> Void
    var sent: () -> Void                // 給牠看而且送出去了：關頁、打開聊天
    var needConsent: (UUID) -> Void     // 存好了，但還沒同意過
    var show: (UUID) -> Void            // 從日記本裡把舊的一篇給牠看

    @AppStorage(DiaryText.hintKey) private var hintDone: Bool = false
    @FocusState private var typing: Bool
    @State private var today: Date = Date()
    @State private var savedId: UUID?
    @State private var answered: Bool = false
    @State private var worse: Bool = false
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
                ToolbarItem(placement: .primaryAction) { Button("日記本") { typing = false; showBook = true } }
            }
            .navigationDestination(isPresented: $showBook) { DiaryBookView(model: model, show: show) }
        }
        .confirmationDialog("丟掉這篇？寫的字不會留下來。", isPresented: $askToss, titleVisibility: .visible) {
            Button("丟掉", role: .destructive) { draft = ""; close() }
            Button("繼續寫", role: .cancel) {}
        }
        .alert("沒有存成。字還在，再按一次。", isPresented: $failed) { Button("好") {} }
        .task {
            guard demoKeep else { return }
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            keep()
        }
    }

    // MARK: 寫

    private var canSave: Bool { DiaryRules.count(draft) > 0 && DiaryRules.over(draft) == 0 }
    /// 牠正在回別的話時先不能給牠看；還沒同意的可以按，會先去同意頁
    private var canShow: Bool { canSave && (model.needsConsent || model.canRead) }
    private var counter: String? {
        let over: Int = DiaryRules.over(draft)
        if over > 0 { return "超過 \(over) 個字，刪掉一些才能存" }
        let left: Int = DiaryRules.maxChars - DiaryRules.count(draft)
        if left <= DiaryText.nearLimit { return "還可以寫 \(left) 個字" }
        return nil
    }

    private var editor: some View {
        VStack(spacing: 10) {
            if !hintDone { firstNote }
            ZStack(alignment: .topLeading) {
                TextEditor(text: $draft)
                    .font(.soft(.body)).foregroundColor(Palette.ink)
                    .scrollContentBackground(.hidden)
                    .focused($typing)
                    .padding(.horizontal, 11).padding(.vertical, 6)
                    .accessibilityLabel("日記")
                    .accessibilityHint(DiaryText.prompt)
                if draft.isEmpty {
                    Text(DiaryText.prompt).font(.soft(.body)).foregroundStyle(Palette.inkSoft)
                        .padding(.horizontal, 16).padding(.vertical, 14)
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: 22).fill(.white).overlay(RoundedRectangle(cornerRadius: 22).stroke(Palette.ink, lineWidth: 2)))
            if let c = counter {
                Text(c).font(.soft(.footnote, .bold)).foregroundStyle(Palette.inkSoft).frame(maxWidth: .infinity, alignment: .trailing)
            }
            HStack(spacing: 10) {
                PageButton(title: "收起來就好") { keep() }
                    .disabled(!canSave).opacity(canSave ? 1 : 0.45)
                PageButton(title: "給牠看") { showToCloud() }
                    .disabled(!canShow).opacity(canShow ? 1 : 0.45)
            }
            Button { toss() } label: {
                Text("不留，丟掉").font(.soft(.footnote, .bold)).foregroundStyle(Palette.inkSoft).frame(maxWidth: .infinity, minHeight: 44)
            }
        }
        .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 6)
    }

    private var firstNote: some View {
        HStack(alignment: .center, spacing: 4) {
            Text(DiaryText.firstNote).font(.soft(.footnote)).foregroundStyle(Palette.inkSoft)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button { hintDone = true } label: {
                Image(systemName: "xmark").font(.system(size: 12, weight: .bold)).foregroundStyle(Palette.inkSoft).frame(width: 44, height: 44)
            }
            .accessibilityLabel("關掉這行說明")
        }
        .padding(.leading, 6)
    }

    private func keep() {
        guard canSave else { return }
        guard let id = model.writeDiary(draft, show: false) else { failed = true; return }
        stored()
        savedId = id
    }

    private func showToCloud() {
        guard canShow else { return }
        guard let id = model.writeDiary(draft, show: true) else { failed = true; return }
        stored()
        if model.bubbles.contains(where: { $0.diary == id }) { sent(); return }      // 送出去了，回覆在聊天裡
        if model.needsConsent && level(id) < 2 { needConsent(id); return }
        savedId = id    // 沒送：這篇讓人擔心（先給專線），或牠剛好在回別的話。之後可以從日記本再給牠看
    }

    /// 存成之後：草稿清掉，第一次那行小字不再出現
    private func stored() { draft = ""; hintDone = true; typing = false }

    private func level(_ id: UUID) -> Int {
        guard let n = model.diaries.first(where: { $0.id == id }) else { return 0 }
        return n.level
    }

    private func toss() {
        if draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { draft = ""; close() } else { askToss = true }
    }

    // MARK: 存好之後

    private func savedPage(_ id: UUID) -> some View {
        // 這篇碰到危機等級 2 以上：放專線，不問「寫完感覺怎麼樣」（跟聊天不問「有被聽懂嗎」同一個道理）
        let worried: Bool = level(id) >= 2
        let asking: Bool = !answered && !worried
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(DiaryText.saved).font(.soft(.title, .heavy)).foregroundStyle(Palette.ink)
                if worried { Text(CrisisText.checkIn).font(.soft(.body)).foregroundStyle(Palette.ink) }
                if worried || model.safety.showCard { CrisisCard(compact: false, close: nil) }
                if asking {
                    DiaryFeltRow(pick: { (v: Int) in felt(id, v) }, skip: { close() })
                } else {
                    if worse { Text(DiaryText.feltWorse).font(.soft(.body)).foregroundStyle(Palette.ink) }
                    PageButton(title: "好") { close() }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(24).padding(.top, 12)
        }
    }

    private func felt(_ id: UUID, _ value: Int) {
        model.feltAfter(id, value)
        if value < 0 { worse = true; answered = true } else { close() }
    }
}

/// 日記本：這個月寫了幾天、依月份排
struct DiaryBookView: View {
    @ObservedObject var model: CompanionModel
    var show: (UUID) -> Void

    var body: some View {
        Group {
            if model.locked { LockedView(model: model).background(Palette.paper.ignoresSafeArea()) } else { list }
        }
        .navigationTitle("日記本").navigationBarTitleDisplayMode(.inline)
    }

    private var list: some View {
        let days: Int = DiaryRules.daysThisMonth(model.diaries, now: Date())
        let months: [DiaryRules.Month] = DiaryRules.byMonth(model.diaries)
        return List {
            // 這個月還沒寫就不顯示，不擺一個 0 在那裡
            if days > 0 { Section { Text("這個月寫了 \(days) 天").font(.soft(.subheadline, .bold)).foregroundStyle(Palette.ink) } }
            if model.diaries.isEmpty { Text(DiaryText.empty).foregroundStyle(Palette.inkSoft) }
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
                Text(DiaryRules.dayText(n.at) + "　" + DiaryRules.timeText(n.at)).font(.soft(.footnote, .bold)).foregroundStyle(Palette.inkSoft)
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
