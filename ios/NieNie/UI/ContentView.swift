import SwiftUI

enum Palette {
    static let ink = Color(red: 0x2E / 255, green: 0x3A / 255, blue: 0x2A / 255)
    static let inkSoft = Color(red: 0x5E / 255, green: 0x74 / 255, blue: 0x58 / 255)
    static let chip = Color.white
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
    @State private var hintText = "捏它、拉它、揉它。放著不管它也會自己動"
    @State private var hintGen = 0

    enum Page: String, Identifiable { case intro, consent, settings, memory; var id: String { rawValue } }
    /// 抽屜上緣在螢幕高度的哪裡；窗台檯面大約在 0.76，聊天時整個場景往上移，雲朵坐在抽屜上面繼續演、繼續可以捏
    private static let drawerTop = 0.42, sillAt = 0.76

    var body: some View {
        let screen = UIScreen.main.bounds.height
        ZStack {
            Palette.paper.ignoresSafeArea()
            SlimeCanvas(controller: controller)
                .ignoresSafeArea()
                .offset(y: companion.open ? -screen * (Self.sillAt - Self.drawerTop) : 0)
                .animation(controller.reduceMotion ? nil : .easeInOut(duration: 0.35), value: companion.open)
            if companion.open {
                ChatDrawer(model: companion, reduceMotion: controller.reduceMotion)
                    .padding(.top, screen * Self.drawerTop - safeTop)
                    .transition(controller.reduceMotion ? .opacity : .move(edge: .bottom))
                    .zIndex(1)
            }
            chrome
        }
        .animation(controller.reduceMotion ? nil : .easeInOut(duration: 0.35), value: companion.open)
        .sheet(item: $page) { p in
            switch p {
            case .intro: IntroView { UserDefaults.standard.set(true, forKey: "companion.intro"); page = nil }
            case .consent: ConsentView(fake: companion.backend.isFake, agree: { companion.agree(); page = nil; companion.open = true }, decline: { page = nil })
            case .settings: SettingsView(model: companion).environmentObject(controller)
            case .memory: NavigationStack { MemoryPage(model: companion) }
            }
        }
        .onChange(of: scenePhase) { _, p in if p == .active { companion.comeBack() } }
        .onAppear {
            #if DEBUG
            if let d = UserDefaults.standard.string(forKey: "cloudDemo") { companion.demo(d) { page = Page(rawValue: $0) }; return }
            #endif
            if !UserDefaults.standard.bool(forKey: "companion.intro") { page = .intro }
        }
    }

    private var safeTop: CGFloat {
        (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.keyWindow?.safeAreaInsets.top ?? 59
    }
    private func talk() { if companion.needsConsent { page = .consent } else { companion.open = true } }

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
                    .opacity(showHint && !showFeel && !companion.open && !companion.breathing ? 1 : 0)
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
                } else if !companion.open {
                    bottomBar
                    if !showTune && !showFeel { DockBar(model: companion, talk: talk).padding(.top, 12) }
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
        HStack {
            // hidden tuning panel: long-press the title (no clash with system three-finger gestures)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("雲朵").font(.rounded(26, .heavy))
                if companion.greetingOn { Text(CompanionModel.greeting(Date())).font(.soft(.subheadline)).foregroundStyle(Palette.inkSoft) }
            }
            .foregroundStyle(Palette.ink)
            .contentShape(Rectangle())
            .onLongPressGesture(minimumDuration: 1.2) {
                withAnimation(controller.reduceMotion ? nil : .easeOut(duration: 0.2)) { showTune.toggle(); if showTune { showFeel = false } }
            }
            .accessibilityAddTraits(.isHeader)
            .accessibilityAction(named: "調手感") { showTune.toggle() }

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
                .accessibilityLabel("設定和求助專線")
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
