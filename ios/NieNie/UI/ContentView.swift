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

/// v2.52 B7 (多米 11-22 交辦: 上架版本拿掉「調」按鈕，隱藏面板照舊). The 調 button is for 多米's own tuning: there in a development build and on TestFlight,
/// gone in the App Store's build. The hidden panel (long-press the title) stays in every build and can open the desk from there.
enum AppChannel {
    static let showsFeelButton: Bool = {
        #if DEBUG
        return true
        #else
        // a TestFlight install carries a receipt named sandboxReceipt; the App Store's is named receipt
        return Bundle.main.appStoreReceiptURL?.lastPathComponent == "sandboxReceipt"
        #endif
    }()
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

/// 牠讀日記的時候，那一頁可以停在下半截，後面不變暗、雲朵照樣捏得到。平常就是整頁
private struct HalfPage: ViewModifier {
    let on: Bool
    let half: PresentationDetent
    @Binding var detent: PresentationDetent
    func body(content: Content) -> some View {
        content
            .presentationDetents(on ? [half, .large] : [.large], selection: $detent)
            .presentationBackgroundInteraction(on ? .enabled(upThrough: half) : .disabled)
            .presentationBackground(Palette.paper)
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
    /// 牠在讀剛寫好的日記：那一頁縮成下半截，場景往上移，雲朵露在上面，讀的時候也捏得到
    @State private var readHalf: Bool = false
    @State private var detent: PresentationDetent = .large
    private static let half: PresentationDetent = .fraction(1 - drawerTop)
    /// 截圖用：寫日記頁打開後自己做什麼（DiaryWriteView.demo）；單篇那一頁自己按「改」
    @State private var demoWrite: String = ""
    @State private var demoEdit: Bool = false
    /// 截圖用：設定頁打開後自己捲到最下面
    @State private var demoBottom: Bool = false

    enum Page: String, Identifiable { case intro, consent, settings, memory, diary, diarybook, diaryentry, remind; var id: String { rawValue } }
    /// 抽屜上緣在螢幕高度的哪裡。聊天時整個場景往上移，雲朵坐在抽屜上面繼續演、繼續可以捏
    private static let drawerTop: CGFloat = 0.42
    /// 窗台板子的下緣要比抽屜上緣高多少
    private static let sillGap: CGFloat = 12
    /// 抽屜開著時場景要往上移多少。窗台的位置跟 SlimeRig.sillGeo 用同一組數字算（場景那張圖縮放 s，圖上第 1177 列放在畫面高的 0.72）：
    /// 牠坐的檯面是第 1228 列；板子前緣的下緣量截圖大約在第 1292 列。移到板子下緣比抽屜上緣高 sillGap。
    /// 402×874 算出來約 328，375×667 約 262
    private static func lift(_ size: CGSize, floating: Bool) -> CGFloat {
        // 星空裡牠沒有窗台，飄在畫面高的 0.40（FeelParams.homeFrac）：移到露出來那一截的中間偏下。
        // 2026-12-27 看截圖：原本移 0.165 個畫面高，牠的頭頂到動態島底下、還蓋住右上兩顆按鈕；改成移 0.10
        if floating { return max(0, size.height * (0.335 - drawerTop * 0.56)) }
        let s: CGFloat = min(size.width / 860, size.height / 1130)
        let boardBottom: CGFloat = size.height * 0.72 + (1292 - 1177) * s
        let want: CGFloat = size.height * drawerTop - sillGap
        return max(0, boardBottom - want)
    }
    /// 開著鎖而且 App 不在前景：聊天和日記的內容蓋住，多工切換的縮圖看不到字
    private var veil: Bool { companion.lockOn && scenePhase != .active }

    /// 場景要不要往上移：聊天開著，或牠在讀剛寫好的日記
    private var lifted: Bool { companion.open || (readHalf && page != nil) }

    var body: some View {
        let full: CGSize = UIScreen.main.bounds.size
        let screen: CGFloat = full.height
        let up: CGFloat = lifted ? -Self.lift(full, floating: controller.rig.sceneKind == 0) : 0
        ZStack {
            // 場景往上移之後，最下面會空出一條：星空時用星空最下面那個顏色接下去，不然下半截頁面的兩側會露出米白色
            (controller.rig.sceneKind == 0 ? Color(uiColor: UIColor(hex: SpaceArt.bottom)) : Palette.paper).ignoresSafeArea()
            // offset 要寫在 ignoresSafeArea 裡面。反過來寫的話，往上移之後這一塊的安全區會重算，上面那一段不再算進來，
            // 整個場景等於少移一個瀏海的高度（2026-12-24 截圖量到：該移 297pt，只移了 235pt，差的 62pt 就是上方安全區）
            SlimeCanvas(controller: controller)
                .offset(y: up)
                .ignoresSafeArea()
                .animation(controller.reduceMotion ? nil : .easeInOut(duration: 0.35), value: lifted)
            if lifted && controller.rig.sceneKind == 1 {
                // 場景往上移之後，風鈴和窗框會跑到狀態列後面：最上面蓋一層牆的顏色，過了狀態列往下淡掉。只有白天的場景有（晚上牆是暗的）。
                // 高度只比狀態列多 24：小螢幕上雲朵的頭會到很上面，不能蓋到牠
                LinearGradient(stops: [Gradient.Stop(color: Palette.wall, location: 0),
                                       Gradient.Stop(color: Palette.wall, location: 0.45),
                                       Gradient.Stop(color: Palette.wall.opacity(0), location: 1)],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: safeTop + 24)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    .transition(.opacity)
            }
            if companion.open {
                ChatDrawer(model: companion, reduceMotion: controller.reduceMotion, openDiary: { (id: UUID) in entryId = id; page = .diaryentry })
                    .modifier(PrivacyVeil(on: veil, top: 26))
                    .padding(.top, screen * Self.drawerTop - safeTop)
                    .transition(controller.reduceMotion ? .opacity : .move(edge: .bottom))
                    .zIndex(1)
            }
            chrome
        }
        .animation(controller.reduceMotion ? nil : .easeInOut(duration: 0.35), value: lifted)
        .sheet(item: $page) { p in
            pageView(p).modifier(PrivacyVeil(on: veil))
        }
        // 只露出上半截的時候，牠不要晃到畫面外面
        .onChange(of: lifted) { _, on in controller.rig.keepInView = on }
        .onChange(of: page) { _, p in if p == nil { readHalf = false; detent = .large } }
        .onChange(of: companion.leavePages) { _, _ in page = nil }
        // 牠讀了才發現讓人擔心：頁面升到最高，專線卡片整張看得到
        .onChange(of: companion.safety.showCard) { _, on in if on && readHalf { detent = .large } }
        .onChange(of: scenePhase) { _, p in
            if p == .active { companion.comeBack() }
            if p == .background { companion.wentAway() }
        }
        .onAppear {
            #if DEBUG
            if let d = UserDefaults.standard.string(forKey: "cloudDemo") { companion.demo(d) { demoPage($0) }; return }
            #endif
            if !UserDefaults.standard.bool(forKey: "companion.intro") { page = .intro }
            loadDraft()
            openFromReminder()
        }
        .onChange(of: companion.locked) { _, _ in loadDraft() }
        .onChange(of: diaryDraft) { _, text in if draftLoaded { CompanionStore.setDraft(text) } }
        .onReceive(NotificationCenter.default.publisher(for: Reminder.tapName)) { _ in openFromReminder() }
    }

    @ViewBuilder private func pageView(_ p: Page) -> some View {
        switch p {
        case .intro: IntroView { UserDefaults.standard.set(true, forKey: "companion.intro"); page = nil }
        case .consent: ConsentView(fake: companion.backend.isFake, saved: pendingDiary != nil, agree: { agreed() }, decline: { declined() })
        case .settings: SettingsView(model: companion, showDiary: { (id: UUID) in showDiary(id) }, onWipe: { diaryDraft = "" }, demoBottom: demoBottom).environmentObject(controller)
        case .memory: NavigationStack { MemoryPage(model: companion) }
        case .diary:
            DiaryWriteView(model: companion, draft: $diaryDraft, demo: demoWrite, close: { page = nil },
                           kept: { page = nil; savedTap(); showTimedHint(DiaryText.keptHint) },
                           sent: { savedTap(); shrink() },
                           needConsent: { (id: UUID) in pendingDiary = id; page = .consent },
                           show: { (id: UUID) in showDiary(id) },
                           listening: { (on: Bool) in controller.dictation(on) })
                .modifier(HalfPage(on: readHalf, half: Self.half, detent: $detent))
        case .diarybook:
            NavigationStack {
                DiaryBookView(model: companion, show: { (id: UUID) in showDiary(id) })
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("關閉") { page = nil } } }
            }
        case .diaryentry:
            NavigationStack {
                Group {
                    if let id = entryId {
                        DiaryEntryView(model: companion, id: id, show: { (d: UUID) in showDiary(d) }, demoEdit: demoEdit)
                    } else {
                        Text(DiaryText.empty).font(.soft(.body)).foregroundStyle(Palette.inkSoft)
                    }
                }
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("關閉") { page = nil } } }
            }
            .modifier(HalfPage(on: readHalf, half: Self.half, detent: $detent))
        case .remind: RemindPage(model: companion, close: { page = nil })
        }
    }

    /// 縮成下半截，把雲朵露出來。專線卡片開著就不縮
    private func shrink() {
        readHalf = true
        detent = companion.safety.showCard ? .large : Self.half
    }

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
        pendingDiary = nil
        page = .diary
    }

    private var safeTop: CGFloat {
        (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.keyWindow?.safeAreaInsets.top ?? 59
    }
    /// 同意頁按了同意：打開那一篇，牠在下面回。同意頁只會從日記過來（2026-12-27 聊天的入口拿掉了）
    private func agreed() {
        companion.agree()
        guard let d = pendingDiary else { page = nil; return }
        pendingDiary = nil
        entryId = d
        companion.askReply(d)
        shrink()
        page = .diaryentry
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
    private var askingRemind: Bool { companion.askRemind && !companion.breathing && !companion.open && !showTune && !showFeel && page == nil }

    #if DEBUG
    /// 截圖用：CompanionModel.demo 傳來的字。draft: 開頭的是日記草稿，其他是要打開哪一頁
    private func demoPage(_ s: String) {
        if s.hasPrefix("draft:") { diaryDraft = String(s.dropFirst(6)); return }
        if s == "diarykeep" { demoWrite = "keep"; return }
        if s == "diarysend" { demoWrite = "send"; return }
        if s == "diarystart" { demoWrite = "start"; return }
        if s == "settingsbottom" { demoBottom = true; page = .settings; return }
        if s == "diaryentry" || s == "diaryedit" {
            var pick: UUID? = companion.diaries.first?.id
            if let read = companion.diaries.first(where: { $0.reply != nil }) { pick = read.id }
            entryId = pick
            if s == "diaryedit" { demoEdit = true; page = .diaryentry; return }
        }
        page = Page(rawValue: s)
    }
    #endif

    private var chrome: some View {
        ZStack {
            VStack(spacing: 0) {
                topBar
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
                    .opacity(showHint && !showFeel && !lifted && !companion.breathing ? 1 : 0)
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
                if companion.breathing {
                    BreatheView(model: companion) { controller.haptics.transient(intensity: 0.35, sharpness: 0.1) }
                } else if !lifted {
                    bottomBar
                    if !showTune && !showFeel { DockBar(diary: { pendingDiary = nil; page = .diary }, book: { page = .diarybook }).padding(.top, 12) }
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
                withAnimation(controller.reduceMotion ? nil : .easeOut(duration: 0.2)) { showTune.toggle(); if showTune { showFeel = false } }
            }
            .accessibilityAddTraits(.isHeader)
            .accessibilityAction(named: "調手感") { showTune.toggle() }
            // 聊天開著時場景往上移，標題會壓在窗框上：先淡掉，右邊兩顆按鈕留著
            .opacity(lifted ? 0 : 1)
            .allowsHitTesting(!lifted)
            .accessibilityHidden(lifted)

            Spacer()

            // v2.21: three states, music and sounds → sounds only → silent
            Button {
                controller.soundMode = (controller.soundMode + 1) % 3
            } label: {
                Image(systemName: ["music.note", "speaker.wave.2.fill", "speaker.slash.fill"][controller.soundMode])
                    .font(.system(size: 18, weight: .bold))
                    .frame(width: 46, height: 46)
            }
            .buttonStyle(ChipStyle(circle: true))
            // v2.40 環境音: long press to choose rain, a wood fire or lofi
            .contextMenu {
                Picker("背景聲音", selection: $controller.ambience) {
                    Text("雨").tag("rain")
                    Text("柴火").tag("fire")
                    Text("白噪音").tag("noise")
                    Text("lofi").tag("lofi")
                }
            }
            .accessibilityLabel(["環境音和音效", "只有捏的聲音", "全部靜音"][controller.soundMode])
            .accessibilityHint("點一下換下一種，長按選雨、柴火或 lofi")

            Button { page = .settings } label: { Image(systemName: "gearshape.fill").font(.system(size: 18, weight: .bold)).frame(width: 46, height: 46) }
                .buttonStyle(ChipStyle(circle: true))
                .accessibilityLabel("設定")
        }
    }

    private var bottomBar: some View {
        HStack(spacing: 8) {
            // 只有雲朵一隻，沒有選角色那一排
            Button {
                controller.resetShape()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 18, weight: .bold))
                    .frame(width: 46, height: 46)
            }
            .buttonStyle(ChipStyle(circle: true))
            .accessibilityLabel("揉回原形")

            if askingRemind {
                // 「要我每天提醒你寫嗎？」放在這一排中間，不多佔一排的高度；問的時候「調」先讓位
                RemindRow(yes: { page = .remind }, no: { companion.remindAnswered() })
            } else {
            Spacer(minLength: 0)

            // v2.39 手感調節台 (多米 11-16: 要有個操控數值的地方); v2.52 B7: not in the App Store's build
            if AppChannel.showsFeelButton {
            Button {
                withAnimation(controller.reduceMotion ? nil : .easeOut(duration: 0.2)) { showFeel.toggle(); if showFeel { showTune = false } }
            } label: {
                Text("調").font(.rounded(18, .heavy))
                    .frame(width: 46, height: 46)
            }
            .buttonStyle(ChipStyle(circle: true))
            .accessibilityLabel(showFeel ? "收起手感調節台" : "打開手感調節台")
            }
            }
        }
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
