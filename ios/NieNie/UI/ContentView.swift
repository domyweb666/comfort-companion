import SwiftUI

enum Palette {
    static let ink = Color(red: 0x2E / 255, green: 0x3A / 255, blue: 0x2A / 255)
    static let inkSoft = Color(red: 0x5E / 255, green: 0x74 / 255, blue: 0x58 / 255)
    static let chip = Color.white
    /// 房間的牆。跟 SceneArt 畫牆用的是同一個顏色（F2E7DC），那邊改了這裡要跟著改
    static let wall = Color(red: 0xF2 / 255, green: 0xE7 / 255, blue: 0xDC / 255)
}

extension Font {
    static func rounded(_ size: CGFloat, _ weight: Font.Weight = .bold) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }
}

/// Chunky cartoon chip: white fill, thick ink outline.
struct ChipStyle: ButtonStyle {
    var circle = false
    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        return configuration.label
            .foregroundStyle(Palette.ink)
            // no hard drop under the outline: 多米 2026-11-01 saw it as two rings stacked; pressing scales down a little instead
            .background(Group {
                if circle {
                    Circle().fill(Palette.chip).overlay(Circle().stroke(Palette.ink, lineWidth: 2.5))
                } else {
                    Capsule().fill(Palette.chip).overlay(Capsule().stroke(Palette.ink, lineWidth: 2.5))
                }
            })
            .scaleEffect(pressed ? 0.94 : 1)
    }
}

/// v2.67 架構批第 1 片「牠在想什麼」（網頁 brainHud，字樣照網頁）：心情（開著才有）、睏、好奇、想被摸、怕、想動各一條，記地方的五格（開著才有），
/// 再來三行字：大狀態和原因（同時算兩個以上時後面寫「同時也算」）、在做什麼、上次怎麼決定。數字由 SlimeController 每 0.2 秒從 rig 讀一次放進 model，
/// 這裡只看 model，所以一秒重畫五次的只有這一小塊。顏色用手機自己的墨綠（網頁是紫的）。整塊不吃觸控
struct BrainHudView: View {
    @ObservedObject var model: BrainHudModel

    var body: some View {
        if let r = model.read {
            VStack(alignment: .leading, spacing: 3) {
                Group {
                    if let m = r.mood {
                        bar("心情", (m + 1) / 2, (m >= 0 ? "+" : "") + String(format: "%.2f", m))
                    }
                    bar("睏", r.z, String(format: "%.2f", r.z))
                    bar("好奇", r.q, String(format: "%.2f", r.q))
                    bar("想被摸", r.s, String(format: "%.2f", r.s))
                    bar("怕", r.f, String(format: "%.2f", r.f))
                    bar("想動", r.e, String(format: "%.2f", r.e))
                    if let cell = r.cell {
                        placeRow(cell, r.side)
                    }
                }
                Group {
                    Text(r.top)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 2)
                    Text("在做：" + r.act)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("上次決定：" + (r.why.isEmpty ? "還沒決定" : r.why))
                        .fixedSize(horizontal: false, vertical: true)
                        .opacity(0.75)
                }
            }
            .font(.rounded(12, .medium))
            .foregroundStyle(Palette.ink)
            .frame(width: 200, alignment: .leading)
            .padding(.horizontal, 10).padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.white).opacity(0.82))
            .allowsHitTesting(false)
        }
    }

    /// 一條：名字 44、長條 92（v 是 0 到 1）、數字 38
    private func bar(_ name: String, _ v: Double, _ num: String) -> some View {
        let w: CGFloat = 92 * CGFloat(max(0, min(1, v)))
        return HStack(spacing: 6) {
            Text(name).frame(width: 44, alignment: .leading)
            ZStack(alignment: .leading) {
                Capsule().fill(Color(white: 0.86)).frame(width: 92, height: 6)
                Capsule().fill(Palette.inkSoft).frame(width: w, height: 6)
            }
            Text(num).frame(width: 38, alignment: .trailing)
        }
    }

    /// 記地方：窗台由左到右五格，喜歡的墨綠、怕的紅，越深越強；右邊寫你常摸牠哪一邊（不明顯就空著）
    private func placeRow(_ cell: [Double], _ side: Double) -> some View {
        let sideText: String = abs(side) < 0.3 ? "" : (side > 0 ? "右" : "左")
        return HStack(spacing: 6) {
            Text("地方").frame(width: 44, alignment: .leading)
            HStack(spacing: 2) {
                ForEach(cell.indices, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 2)
                        .fill(cell[i] >= 0 ? Palette.inkSoft : Color(red: 224.0 / 255, green: 80.0 / 255, blue: 80.0 / 255))
                        .opacity(0.12 + 0.88 * min(1, abs(cell[i])))
                        .frame(width: 16.8, height: 10)
                }
            }
            Text(sideText).frame(width: 38, alignment: .trailing)
        }
    }
}

/// 主畫面下面一排六顆，按了馬上換，牠照樣可以捏。選好按「完成」
struct LookBar: View {
    @Binding var look: CloudLook
    var done: () -> Void
    private let columns: [GridItem] = Array(repeating: GridItem(.flexible(), spacing: 10), count: 3)

    var body: some View {
        VStack(spacing: 14) {
            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(CloudLook.allCases) { (k: CloudLook) in chip(k) }
            }
            Button(action: done) {
                Text("完成").font(.serif(18)).foregroundStyle(Color.white).frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    private func chip(_ k: CloudLook) -> some View {
        let on: Bool = k == look
        return Button { look = k } label: {
            Text(k.name).font(.serif(17))
                .foregroundStyle(on ? Palette.ink : Color.white)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(RoundedRectangle(cornerRadius: 8).fill(on ? Color.white : Color.black.opacity(0.35)))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.white.opacity(on ? 1 : 0.55), lineWidth: 1.5))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

struct ContentView: View {
    @EnvironmentObject var controller: SlimeController
    @EnvironmentObject var companion: CompanionModel
    @Environment(\.scenePhase) private var scenePhase
    @State private var page: Page?
    @State private var showHint: Bool

    init() {
        // 提案第 32 條: the hint shows on the first three launches only
        _showHint = State(initialValue: UserDefaults.standard.integer(forKey: "launchCount") < 3)
    }
    @State private var showTune = false
    @State private var showFeel = false
    /// 主畫面下面那排「換樣子」的按鈕開著嗎。開著時書先收起來，雲朵照樣可以捏
    @State private var showLooks = false
    @State private var hintText = "捏牠、拉牠、揉牠。放著不管牠也會自己動"
    @State private var hintGen = 0

    /// 還沒存的日記草稿。每次變動都寫進手機（CompanionStore.draft），App 被系統收掉再打開還在
    @State private var diaryDraft: String = ""
    /// 手機上存的草稿讀進來了沒。開著鎖、還沒解鎖時先不讀（不然不用 Face ID 就看得到上次寫到一半的字），也先不寫回去
    @State private var draftLoaded: Bool = false
    /// 存好了、等同意之後要給牠看的那一篇
    @State private var pendingDiary: UUID?
    /// 單篇日記那一頁在看哪一篇
    @State private var entryId: UUID?
    /// 寫日記從翻開到聊完走到哪（DiaryStage.swift）。那幾頁不是跳出來的頁面，是直接蓋在星空上，雲朵一直都在
    @StateObject private var flow = DiaryFlow()
    /// 截圖用：寫日記頁打開後自己做什麼（DiaryWriteView.demo）；單篇那一頁自己按「改」
    @State private var demoWrite: String = ""
    @State private var demoEdit: Bool = false
    /// 截圖用：設定頁打開後自己捲到最下面
    @State private var demoBottom: Bool = false

    enum Page: String, Identifiable { case intro, consent, settings, memory, diarybook, diaryentry, remind; var id: String { rawValue } }
    /// 抽屜上緣在螢幕高度的哪裡。聊天時整個場景往上移，雲朵坐在抽屜上面繼續演、繼續可以捏
    private static let drawerTop: CGFloat = 0.42
    /// 開著鎖而且 App 不在前景：聊天和日記的內容蓋住，多工切換的縮圖看不到字
    private var veil: Bool { companion.lockOn && scenePhase != .active }

    /// 主畫面的標題、按鈕要不要收起來：聊天開著，或正在寫日記、牠在讀、在聊
    private var lifted: Bool { companion.open || flow.busy }

    /// 雲朵站哪裡、多大。一起呼吸的時候回到畫面中間
    private func pose(_ places: DiaryPlaces) -> CloudPose {
        if companion.open { return CloudPose(x: places.size.width * 0.5, y: places.size.height * 0.30) }
        return places.cloud(flow.stage)
    }

    var body: some View {
        let full: CGSize = UIScreen.main.bounds.size
        let places = DiaryPlaces(size: full, safeTop: safeTop)
        let still: Bool = controller.reduceMotion
        ZStack {
            (controller.rig.sceneKind == 0 ? Color(uiColor: UIColor(hex: SpaceArt.bottom)) : Palette.paper).ignoresSafeArea()
            SlimeCanvas(controller: controller, pose: pose(places))
                .ignoresSafeArea()
            // 書和它的動畫：座標從螢幕左上角算，所以要包一層不管安全區的
            if !companion.open && !companion.breathing && !showTune && !showFeel && !showLooks {
                GeometryReader { _ in
                    BookStage(flow: flow, places: places, still: still, hold: { startWriting() },
                              letGo: { if flow.letGo() { showTimedHint("按住不放，書才會打開") } },
                              openNow: { pendingDiary = nil; flow.jump(.write) })
                }
                .ignoresSafeArea()
                .modifier(PrivacyVeil(on: veil && flow.busy))
            }
            if flow.stage == .read { readingLine(full) }
            if flow.stage == .write { writePage(places, still) }
            if flow.stage == .talk, let id = flow.id { talkPage(id, places, still) }
            if companion.open {
                ChatDrawer(model: companion, reduceMotion: controller.reduceMotion, openDiary: { (id: UUID) in entryId = id; page = .diaryentry })
                    .modifier(PrivacyVeil(on: veil, top: 26))
                    .padding(.top, full.height * Self.drawerTop - safeTop)
                    .transition(controller.reduceMotion ? .opacity : .move(edge: .bottom))
                    .zIndex(1)
            }
            chrome
        }
        .animation(controller.reduceMotion ? nil : .easeInOut(duration: 0.35), value: lifted)
        .sheet(item: $page) { p in
            pageView(p).modifier(PrivacyVeil(on: veil))
        }
        // 旁邊有紙的時候，牠不要晃到畫面外面
        .onChange(of: lifted) { _, on in controller.rig.keepInView = on; if on { showLooks = false } }
        .onChange(of: companion.leavePages) { _, _ in page = nil; flow.home() }
        // 牠開始回話、或沒讀成：換到聊天那一頁。發現讓人擔心就不等動畫，專線卡片馬上出來
        .onChange(of: flow.stage) { _, _ in followReading() }
        .onChange(of: companion.phase) { _, _ in followReading() }
        .onChange(of: companion.safety.showCard) { _, on in if on && (flow.stage == .shut || flow.stage == .give || flow.stage == .read) { flow.talkNow() } }
        .onChange(of: scenePhase) { _, p in
            if p == .active { companion.comeBack() }
            if p == .background { companion.wentAway() }
        }
        .onAppear {
            #if DEBUG
            if let d = UserDefaults.standard.string(forKey: "cloudDemo") { companion.demo(d) { demoPage($0) }; if d == "diaryopen" { DispatchQueue.main.asyncAfter(deadline: .now() + 5) { startWriting() } }; return }
            #endif
            if !UserDefaults.standard.bool(forKey: "companion.intro") { page = .intro }
            loadDraft()
            openFromReminder()
        }
        .onChange(of: companion.locked) { _, _ in loadDraft() }
        .onChange(of: diaryDraft) { _, text in if draftLoaded { CompanionStore.setDraft(text) } }
        .onReceive(NotificationCenter.default.publisher(for: Reminder.tapName)) { _ in openFromReminder() }
    }

    private func readingLine(_ full: CGSize) -> some View {
        let fade: AnyTransition = AnyTransition.opacity.animation(.easeOut(duration: 0.4))
        return Text(DiaryText.reading).font(.serif(18)).foregroundStyle(Color.white).shadow(color: .black.opacity(0.8), radius: 6)
            .position(x: full.width / 2, y: full.height * 0.52).ignoresSafeArea()
            .allowsHitTesting(false).transition(fade)
    }

    private func writePage(_ places: DiaryPlaces, _ still: Bool) -> some View {
        // 等書放到最大才蓋上來
        let come: AnyTransition = AnyTransition.opacity.animation(Animation.easeOut(duration: 0.25).delay(still ? 0 : 0.5).speed(1 / DiaryFlow.slow))
        let go: AnyTransition = AnyTransition.opacity.animation(.easeOut(duration: 0.15))
        return DiaryWriteView(model: companion, draft: $diaryDraft, places: places, demo: demoWrite,
                              close: { flow.home() },
                              kept: { savedTap(); flow.shut(still: still); showTimedHint(DiaryText.keptHint) },
                              sent: { (id: UUID) in
                                  savedTap()
                                  if companion.safety.showCard { flow.talk(id) } else { flow.give(id, still: still) }
                              },
                              worried: { (id: UUID) in savedTap(); flow.talk(id) },
                              needConsent: { (id: UUID) in savedTap(); pendingDiary = id; page = .consent; flow.home() },
                              listening: { (on: Bool) in controller.dictation(on) })
            .modifier(PrivacyVeil(on: veil))
            .transition(.asymmetric(insertion: come, removal: go))
            .zIndex(1)
    }

    private func talkPage(_ id: UUID, _ places: DiaryPlaces, _ still: Bool) -> some View {
        let up: AnyTransition = AnyTransition.move(edge: .bottom).animation(Animation.timingCurve(0.2, 0.8, 0.25, 1, duration: 0.7).speed(1 / DiaryFlow.slow))
        let fade: AnyTransition = AnyTransition.opacity.animation(.easeOut(duration: 0.2))
        return DiaryTalkView(model: companion, id: id, show: { (d: UUID) in showDiary(d) }, close: { flow.home() },
                             listening: { (on: Bool) in controller.dictation(on) })
            .modifier(PrivacyVeil(on: veil))
            .padding(.top, places.talkTop - safeTop)
            .transition(still ? fade : up)
            .zIndex(1)
    }

    @ViewBuilder private func pageView(_ p: Page) -> some View {
        switch p {
        case .intro: IntroView { UserDefaults.standard.set(true, forKey: "companion.intro"); page = nil }
        case .consent: ConsentView(fake: companion.backend.isFake, saved: pendingDiary != nil, agree: { agreed() }, decline: { declined() })
        case .settings: SettingsView(model: companion, showDiary: { (id: UUID) in showDiary(id) }, onWipe: { diaryDraft = "" }, demoBottom: demoBottom, pickLook: { page = nil; showTune = false; showFeel = false; showLooks = true }).environmentObject(controller)
        case .memory: NavigationStack { MemoryPage(model: companion) }
        case .diarybook:
            NavigationStack {
                DiaryBookView(model: companion, show: { (id: UUID) in showDiary(id) }, talk: { (id: UUID) in talkAbout(id) })
                    .toolbar { ToolbarItem(placement: .cancellationAction) { closeButton } }
            }
        case .diaryentry:
            NavigationStack {
                Group {
                    if let id = entryId {
                        DiaryEntryView(model: companion, id: id, show: { (d: UUID) in showDiary(d) }, talk: { (d: UUID) in talkAbout(d) }, demoEdit: demoEdit)
                    } else {
                        Text(DiaryText.empty).font(.soft(.body)).foregroundStyle(Palette.inkSoft)
                    }
                }
                .toolbar { ToolbarItem(placement: .cancellationAction) { closeButton } }
            }
        case .remind: RemindPage(model: companion, close: { page = nil })
        }
    }

    /// 日記本在星空上，關閉也用白字
    private var closeButton: some View { Button { page = nil } label: { Text("關閉").foregroundStyle(Color.white) } }

    /// 手指按住那本書
    private func startWriting() {
        pendingDiary = nil
        controller.haptics.transient(intensity: 0.3, sharpness: 0.3)
        flow.hold(still: controller.reduceMotion,
                  tick: { (p: Double) in controller.haptics.transient(intensity: 0.15 + 0.35 * p, sharpness: 0.3) },
                  boom: { controller.haptics.transient(intensity: 0.8, sharpness: 0.5) })
    }
    /// 牠在讀的時候一直看讀到哪了，有話說就把紙升上來
    private func followReading() {
        guard flow.stage == .read, let id = flow.id, companion.reading(id) != .waiting else { return }
        flow.talkNow()
    }
    /// 從日記本接著聊一篇
    private func talkAbout(_ id: UUID) { page = nil; flow.talk(id) }

    /// 日記存成的那一下輕輕震一下（設定裡關了震動就不會震）
    private func savedTap() { controller.haptics.transient(intensity: 0.35, sharpness: 0.1) }

    /// 把手機上存的草稿讀進來，只做一次。鎖著就等解鎖。鎖著的時候已經先寫了幾個字的話，舊的草稿放前面、新寫的接在後面，兩邊都不丟
    private func loadDraft() {
        guard !draftLoaded, !companion.locked else { return }
        let old: String = CompanionStore.draft()
        draftLoaded = true
        if old.isEmpty || old == diaryDraft {
            if !diaryDraft.isEmpty { CompanionStore.setDraft(diaryDraft) }
            return
        }
        diaryDraft = diaryDraft.isEmpty ? old : old + "\n\n" + diaryDraft
    }

    /// 點了每天的提醒進來：直接打開寫日記頁。已經開著別的頁（介紹、同意、設定…）就不搶
    private func openFromReminder() {
        guard Reminder.tapped else { return }
        Reminder.tapped = false
        guard page == nil else { return }
        guard flow.stage == .home else { return }
        showLooks = false
        pendingDiary = nil
        flow.jump(.write)
    }

    private var safeTop: CGFloat {
        (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.keyWindow?.safeAreaInsets.top ?? 59
    }
    /// 同意頁按了同意：回到星空，牠開始讀那一篇。同意頁只會從日記過來（2026-12-27 聊天的入口拿掉了）
    private func agreed() {
        companion.agree()
        guard let d = pendingDiary else { page = nil; return }
        pendingDiary = nil
        page = nil
        companion.askReply(d)
        flow.read(d)
    }
    /// 同意頁按了「先不要」。日記已經存好，只是沒有送出去。之後寫日記預設鎖著，不會每篇都再問一次
    private func declined() {
        companion.decline()
        let kept: Bool = pendingDiary != nil
        pendingDiary = nil
        page = nil
        if kept { showTimedHint("日記收好了，沒有給牠看") }
    }
    /// 把存著的一篇給牠看：還沒同意先去同意頁；同意過就留在那一頁，回覆出在日記下面
    private func showDiary(_ id: UUID) {
        if companion.needsConsent { pendingDiary = id; page = .consent; return }
        guard companion.canRead else { return }
        companion.askReply(id)
    }
    /// 寫完第一篇日記後問一次要不要每天提醒
    private var askingRemind: Bool { companion.askRemind && !companion.breathing && !companion.open && !showTune && !showFeel && !showLooks && page == nil && !flow.busy }

    #if DEBUG
    /// 截圖用：CompanionModel.demo 傳來的字。draft: 開頭的是日記草稿，其他是要打開哪一頁
    private func demoPage(_ s: String) {
        if s.hasPrefix("draft:") { diaryDraft = String(s.dropFirst(6)); return }
        if s == "diarykeep" { demoWrite = "keep"; return }
        if s == "diarysend" { demoWrite = "send"; return }
        if s == "diarystart" { demoWrite = "start"; return }
        if s == "settingsbottom" { demoBottom = true; page = .settings; return }
        if s == "diary" { flow.jump(.write); return }
        if s == "diaryentry" || s == "diaryedit" {
            var pick: UUID? = companion.diaries.first?.id
            if let read = companion.diaries.first(where: { $0.reply != nil }) { pick = read.id }
            entryId = pick
            if s == "diaryedit" { demoEdit = true; page = .diaryentry; return }
        }
        if s == "looks" { showLooks = true; return }
        page = Page(rawValue: s)
    }
    #endif

    private var chrome: some View {
        ZStack {
            VStack(spacing: 0) {
                topBar
                if askingRemind { RemindRow(yes: { page = .remind }, no: { companion.remindAnswered() }).padding(.top, 12) }
                // v2.39 手感調節台: over the sky, the slime stays squishable below it
                if showFeel {
                    FeelDesk(isPresented: $showFeel)
                        .padding(.top, 10)
                        .transition(.opacity)
                }
                Text(hintText)
                    .font(.rounded(14))
                    .foregroundStyle(Palette.ink)
                    .padding(.horizontal, 16).padding(.vertical, 8)
                    .background(Capsule().fill(.white).overlay(Capsule().stroke(Palette.ink, lineWidth: 2.5)))
                    .padding(.top, 14)
                    .opacity(showHint && !showFeel && !lifted && !companion.breathing && !askingRemind ? 1 : 0)
                    .allowsHitTesting(false)
                Spacer(minLength: 0)
                // v2.67 架構批第 1 片「牠在想什麼」：預設看不到；調整面板那顆開著時，收起面板和調節台就在史萊姆選單上面。不擋捏的手指
                if controller.brainHud && !showTune && !showFeel {
                    BrainHudView(model: controller.brainSeen)
                        .padding(.bottom, 10)
                        .allowsHitTesting(false)
                }
                if showTune {
                    TunePanel(isPresented: $showTune, openFeel: {
                        withAnimation(controller.reduceMotion ? nil : .easeOut(duration: 0.2)) { showTune = false; showFeel = true }
                    })
                        .padding(.bottom, 12)
                        .transition(.opacity)
                }
                if showLooks { LookBar(look: $controller.look) { showLooks = false }.transition(.opacity) }
                if companion.breathing {
                    BreatheView(model: companion) { controller.haptics.transient(intensity: 0.35, sharpness: 0.1) }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 18)
        }
        .onChange(of: controller.toastGen) { _, _ in showTimedHint(controller.toastText) }   // v2.59 窗景
        .onChange(of: showFeel) { _, open in controller.labDesk(open: open) }   // v2.61 B7: not the desk's own onAppear and onDisappear, opened again while it fades out they can come in the wrong order
        .task {
            UserDefaults.standard.set(UserDefaults.standard.integer(forKey: "launchCount") + 1, forKey: "launchCount")
            guard showHint else { return }
            try? await Task.sleep(nanoseconds: 7_000_000_000)
            withAnimation(controller.reduceMotion ? nil : .easeOut(duration: 0.6)) { showHint = false }
        }
    }

    private var topBar: some View {
        // 星空（sceneKind 0）和夜晚的房間（2）底是暗的，墨綠的標題和問候看不清楚：這時改成白色。白天的房間不變
        let night: Bool = controller.rig.sceneKind != 1
        let titleColor: Color = night ? Color.white : Palette.ink
        let greetColor: Color = night ? Color.white : Palette.inkSoft
        return HStack {
            // hidden tuning panel: long-press the title (no clash with system three-finger gestures)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("雲朵").font(.rounded(26, .heavy))
                if companion.greetingOn { Text(CompanionModel.greeting(Date())).font(.soft(.subheadline)).foregroundStyle(greetColor) }
            }
            .foregroundStyle(titleColor)
            .contentShape(Rectangle())
            .onLongPressGesture(minimumDuration: 1.2) {
                withAnimation(controller.reduceMotion ? nil : .easeOut(duration: 0.2)) { showTune.toggle(); if showTune { showFeel = false; showLooks = false } }
            }
            .accessibilityAddTraits(.isHeader)
            .accessibilityAction(named: "調手感") { showTune.toggle() }
            // 聊天開著時場景往上移，標題會壓在窗框上：先淡掉，右邊兩顆按鈕留著
            .opacity(lifted ? 0 : 1)
            .allowsHitTesting(!lifted)
            .accessibilityHidden(lifted)

            Spacer()

            // 只留兩個細線圖示，主畫面才會只看到那本書。聲音搬進設定（多米 2026-12-28）
            HStack(spacing: 0) {
                iconButton("book.closed", "日記本", titleColor) { page = .diarybook }
                iconButton("gearshape", "設定", titleColor) { page = .settings }
            }
            .padding(.trailing, -8)
            .opacity(lifted ? 0 : 1)
            .allowsHitTesting(!lifted)
            .accessibilityHidden(lifted)
        }
        .animation(controller.reduceMotion ? nil : .easeOut(duration: 0.3), value: lifted)
    }
    private func iconButton(_ icon: String, _ label: String, _ color: Color, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 21, weight: .regular)).foregroundStyle(color)
                .frame(width: 48, height: 48).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func showTimedHint(_ text: String) {
        hintText = text
        hintGen += 1
        let gen = hintGen
        withAnimation(controller.reduceMotion ? nil : .easeOut(duration: 0.2)) { showHint = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.6) {
            guard gen == hintGen else { return }
            withAnimation(controller.reduceMotion ? nil : .easeOut(duration: 0.6)) { showHint = false }
        }
    }
}
