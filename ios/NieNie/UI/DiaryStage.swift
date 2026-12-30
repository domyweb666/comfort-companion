import SwiftUI

/// 寫日記從頭到尾走到哪：主畫面的書 → 按住 → 按滿了升上來翻開 → 寫 → 闔上交給牠 → 牠讀 → 聊
@MainActor final class DiaryFlow: ObservableObject {
    enum Stage: Equatable { case home, charge, rise, open, write, shut, give, read, talk }

    @Published private(set) var stage: Stage = .home
    /// 牠在讀、在聊的是哪一篇
    @Published private(set) var id: UUID?
    /// 按下去的時間：星光照這個算
    @Published private(set) var pressed: Date?
    private var job: Task<Void, Never>?

    /// 要按住幾秒才會炸開（多米 2026-12-29：點一下就觸發不行，要持續按住），炸開幾秒收完
    static let charge: Double = 2.0, burst: Double = 0.85
    /// 按住打開過 learn 次之後，只要按 quick 秒：還是要按住，只是每天寫的人不用每次等兩秒（2026-12-30）。要改回一律兩秒，把 quick 改成 2.0
    static let quick: Double = 1.0, learn: Int = 3
    private static let openedKey: String = "diary.opened"
    /// 現在按下去要按幾秒
    static func needNow() -> Double {
        #if DEBUG
        // 截圖的示範一律照兩秒走：每一張是照秒數拍的，中途變短就對不上
        if UserDefaults.standard.string(forKey: "cloudDemo") != nil { return charge }
        #endif
        return UserDefaults.standard.integer(forKey: openedKey) >= learn ? quick : charge
    }
    /// 這一次要按幾秒。按下去的當下定好，按到一半不會變
    @Published private(set) var need: Double = DiaryFlow.charge
    /// 截圖用：-cloudSlow 6 把整段動畫放慢六倍，雲端的模擬器一秒只錄得到兩三格，照原速看不出來。正式版永遠是 1
    static let slow: Double = {
        #if DEBUG
        let v: Double = UserDefaults.standard.double(forKey: "cloudSlow")
        return v > 0 ? v : 1
        #else
        return 1
        #endif
    }()

    var busy: Bool { stage != .home }
    /// 打開的動畫還在走，再點一下就跳過
    var canSkip: Bool { stage == .rise || stage == .open }

    private func run(_ steps: [(Double, Stage)]) {
        job?.cancel()
        job = Task { [weak self] in
            for (wait, next) in steps {
                if wait > 0 { try? await Task.sleep(nanoseconds: UInt64(wait * DiaryFlow.slow * 1_000_000_000)) }
                guard !Task.isCancelled, let self else { return }
                self.stage = next
            }
        }
    }

    /// 手指按住那本書。按滿 charge 秒才會打開，中途放開叫 letGo。
    /// tick：按著的時候一下一下的震動，帶按到幾成；boom：按滿那一下
    func hold(still: Bool, tick: @escaping (Double) -> Void, boom: @escaping () -> Void) {
        guard stage == .home else { return }
        job?.cancel()
        id = nil
        need = Self.needNow()
        pressed = Date()
        stage = .charge
        job = Task { [weak self] in
            // 照按下去的時間算還要等多久。每段各等 0.2 秒的話，手機一忙每段都會晚一點，加起來就不只 2 秒（2026-12-29 Intel 模擬器按 3 秒還沒打開）
            let beats = 10, from = Date(), total: Double = (self?.need ?? Self.charge) * Self.slow
            for n in 1...beats {
                let left: Double = total * Double(n) / Double(beats) - Date().timeIntervalSince(from)
                if left > 0 { try? await Task.sleep(nanoseconds: UInt64(left * 1_000_000_000)) }
                guard !Task.isCancelled, let self, self.stage == .charge else { return }
                if n < beats { tick(Double(n) / Double(beats)) }
            }
            guard !Task.isCancelled, let self else { return }
            boom()
            UserDefaults.standard.set(UserDefaults.standard.integer(forKey: Self.openedKey) + 1, forKey: Self.openedKey)
            if still { self.jump(.write); return }
            self.stage = .rise
            self.run([(0.48, .open), (0.67, .write)])
        }
    }
    /// 還沒按滿就放開：退回主畫面。已經打開了就不管。回傳是不是真的退回去
    @discardableResult func letGo() -> Bool {
        guard stage == .charge else { return false }
        home()
        return true
    }
    func skip() { if canSkip { jump(.write) } }
    /// 不演，直接到那一頁
    func jump(_ s: Stage) { job?.cancel(); job = nil; pressed = nil; stage = s }
    func home() { jump(.home); id = nil }

    /// 存好、只留在手機：書闔上，回主畫面
    func shut(still: Bool) {
        if still { home(); return }
        stage = .shut
        run([(1.0, .home)])
    }
    /// 存好、給牠看：書闔上、交過去、牠讀。讀到有話說的時候由 ContentView 換到 .talk
    func give(_ d: UUID, still: Bool) {
        id = d
        if still { jump(.read); return }
        stage = .shut
        run([(0.95, .give), (0.55, .read)])
    }
    /// 書已經收起來了（同意頁、日記本那邊過來的）：直接從牠在讀開始
    func read(_ d: UUID) { id = d; jump(.read) }
    func talk(_ d: UUID) { id = d; jump(.talk) }
    func talkNow() { if id != nil { jump(.talk) } }
}

/// 每一段東西放哪裡。設計稿是 390×844，這裡照螢幕大小換算
struct DiaryPlaces {
    let size: CGSize
    let safeTop: CGFloat
    var k: CGFloat { size.width / 390 }

    /// 寫字頁的紙從哪裡開始、聊天的紙從哪裡開始
    var pageTop: CGFloat { safeTop + 54 }
    var talkTop: CGFloat { max(safeTop + 136, size.height * 0.242) }

    func cloud(_ s: DiaryFlow.Stage) -> CloudPose {
        let w: CGFloat = size.width, h: CGFloat = size.height
        switch s {
        case .home: return CloudPose(x: w * 0.5, y: h * 0.335)
        case .charge: return CloudPose(x: w * 0.5, y: h * 0.345, sx: 1.08, sy: 0.93)
        case .rise, .open, .shut: return CloudPose(x: w * 0.5, y: h * 0.225, sx: 0.84, sy: 0.84)
        case .write: return CloudPose(x: w * 0.72, y: pageTop - 18 * k, sx: 0.42, sy: 0.42)
        case .give, .read: return CloudPose(x: w * 0.5, y: h * 0.3)
        case .talk: return CloudPose(x: w * 0.5, y: safeTop + (talkTop - safeTop) * 0.52, sx: 0.62, sy: 0.62)
        }
    }

    /// 書原本的大小：寬是整個畫面，高照 390:560
    var book: CGSize { CGSize(width: size.width, height: 560 * k) }
    struct Book { let x: CGFloat; let y: CGFloat; let scale: CGFloat; let height: CGFloat }
    func book(_ s: DiaryFlow.Stage) -> Book {
        let w: CGFloat = size.width, h: CGFloat = size.height, full: CGFloat = book.height
        switch s {
        case .home: return Book(x: w * 0.5, y: h * 0.715, scale: 0.34, height: full)
        case .charge: return Book(x: w * 0.5, y: h * 0.715, scale: 0.43, height: full)
        case .rise, .shut: return Book(x: w * 0.5, y: h * 0.6, scale: 0.56, height: full)
        case .open: return Book(x: w * 0.608, y: h * 0.6, scale: 0.56, height: full)
        case .write: return Book(x: w * 0.5, y: pageTop + (h - pageTop) / 2, scale: 1, height: h - pageTop)
        case .give, .read, .talk: return Book(x: w * 0.5, y: h * 0.36, scale: 0.15, height: full)
        }
    }
}

/// 主畫面那本書，和它翻開、闔上的動畫。整個畫面大小，座標從左上角算
struct BookStage: View {
    @ObservedObject var flow: DiaryFlow
    let places: DiaryPlaces
    let still: Bool
    /// 手指按下去、還沒按滿就放開
    var hold: () -> Void
    var letGo: () -> Void
    /// 輔助使用（VoiceOver）點兩下：不用按住，直接打開
    var openNow: () -> Void
    @GestureState private var held: Bool = false

    var body: some View {
        let s: DiaryFlow.Stage = flow.stage
        let at: DiaryPlaces.Book = places.book(s)
        let shown: Bool = s == .home || s == .charge || s == .rise || s == .open || s == .write || s == .shut
        ZStack(alignment: .topLeading) {
            glow(s)
            if let t0 = flow.pressed, !still { BookFX(start: t0, charge: flow.need, center: CGPoint(x: places.size.width / 2, y: places.book(.home).y), k: places.k) }
            TimelineView(.animation(minimumInterval: nil, paused: still || (s != .home && s != .charge))) { (c: TimelineViewDefaultContext) in
                let m = motion(c.date, s)
                BookPicture(open: s == .open || s == .write, ink: s == .open || s == .write || s == .shut, height: at.height, places: places)
                    .rotationEffect(.degrees(m.turn))
                    .offset(x: m.x, y: m.y)
            }
            .frame(width: places.book.width, height: at.height)
            .scaleEffect(at.scale)
            .position(x: at.x, y: at.y)
            // 到寫字頁時，真的那一頁（DiaryWriteView）同一個位置蓋上來，書等它蓋好再淡掉
            // 動畫只准管淡入淡出：寫成 .animation(_, value:) 會連上面的放大、移動一起接管，書就不會長成整頁（2026-12-28 慢動作錄影看到的）
            .animation(still ? nil : BookStage.fade(s).speed(1 / DiaryFlow.slow)) { $0.opacity(shown && s != .write ? 1 : 0) }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            // 按住的時候這塊要一直在，拿掉的話手勢會斷
            if s == .home || s == .charge { holdArea(s) }
            if flow.canSkip {
                Button { flow.skip() } label: { Color.clear.contentShape(Rectangle()) }
                    .buttonStyle(.plain).accessibilityLabel("跳過動畫")
            }
        }
        .frame(width: places.size.width, height: places.size.height, alignment: .topLeading)
        .animation(still ? nil : BookStage.curve(s, flow.need).speed(1 / DiaryFlow.slow), value: s)
    }

    static func fade(_ s: DiaryFlow.Stage) -> Animation {
        s == .write ? .linear(duration: 0.15).delay(0.6) : .easeOut(duration: 0.25)
    }
    static func curve(_ s: DiaryFlow.Stage, _ charge: Double) -> Animation {
        switch s {
        case .charge: return .easeIn(duration: charge)
        case .rise: return .timingCurve(0.35, 0.05, 0.15, 1, duration: 0.55)
        default: return .timingCurve(0.35, 0.05, 0.15, 1, duration: 0.65)
        }
    }

    private func glow(_ s: DiaryFlow.Stage) -> some View {
        let d: CGFloat = 360 * places.k
        return RadialGradient(colors: [Ink.foil.opacity(0.5), Ink.foil.opacity(0)], center: .center, startRadius: 0, endRadius: d / 2)
            .frame(width: d, height: d)
            .scaleEffect(s == .charge ? 1.35 : 1)
            .opacity(s == .charge ? 1 : (s == .home ? 0.4 : 0))
            .position(x: places.size.width / 2, y: places.book(.home).y)
            .allowsHitTesting(false).accessibilityHidden(true)
    }

    /// 書加上下面的字，整塊都可以按住。大小照主畫面那本書算，書變大時字不會跟著跑
    private func holdArea(_ s: DiaryFlow.Stage) -> some View {
        let at: DiaryPlaces.Book = places.book(.home)
        let h: CGFloat = places.book.height * at.scale
        let grab = DragGesture(minimumDistance: 0).updating($held) { (v: DragGesture.Value, on: inout Bool, _: inout Transaction) in
            on = hypot(v.translation.width, v.translation.height) < 90   // 滑開太遠就算放開
        }
        return VStack(spacing: 6) {
            Text("寫今天的日記").font(.serif(21, bold: true, .title3)).kerning(1).foregroundStyle(Color.white)
                .lineLimit(1).minimumScaleFactor(0.6)
                .shadow(color: .black.opacity(0.8), radius: 6, y: 1)
            ZStack {
                Text("按住書本打開").font(.serif(14)).foregroundStyle(Color.white.opacity(0.75))
                    .lineLimit(1).minimumScaleFactor(0.6)
                    .shadow(color: .black.opacity(0.8), radius: 4, y: 1)
                    .opacity(s == .charge ? 0 : 1)
                    .animation(.easeOut(duration: 0.15), value: s)   // 不能跟著外面 2 秒的動畫慢慢淡，會跟進度條疊在一起
                holdBar.opacity(s == .charge ? 1 : 0)
                    .animation(.easeOut(duration: 0.15), value: s)
            }
        }
        .frame(width: 220 * places.k, height: h + 88, alignment: .bottom)
        .contentShape(Rectangle())
        .gesture(grab)
        .onChange(of: held) { _, on in if on { hold() } else { letGo() } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("寫今天的日記")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { openNow() }
        .position(x: at.x, y: at.y + 44)
        .transition(.opacity)
    }

    /// 按到幾成了。減少動態效果時書不抖、沒有星光，只看這一條
    private var holdBar: some View {
        TimelineView(.animation(minimumInterval: nil, paused: flow.stage != .charge)) { (c: TimelineViewDefaultContext) in
            let t: Double = flow.pressed.map { c.date.timeIntervalSince($0) } ?? 0
            let p: Double = min(1, max(0, t / (flow.need * DiaryFlow.slow)))
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.25))
                Capsule().fill(Color.white).frame(width: 120 * CGFloat(p))
            }
            .frame(width: 120, height: 4)
        }
        .animation(nil, value: flow.stage)
    }

    /// 平常慢慢飄；按住之後越抖越厲害
    private func motion(_ now: Date, _ s: DiaryFlow.Stage) -> (x: CGFloat, y: CGFloat, turn: Double) {
        if still { return (0, 0, s == .home ? -4 : 0) }
        guard s == .home || s == .charge else { return (0, 0, 0) }
        let t: Double = now.timeIntervalSinceReferenceDate
        let bob: Double = sin(t * 2 * Double.pi / 5)
        var p: Double = 0
        if s == .charge, let t0 = flow.pressed { p = min(1, max(0, now.timeIntervalSince(t0) / (flow.need * DiaryFlow.slow))) }
        let calm: Double = 1 - min(1, p * 4), amp: Double = 12 * p * p
        return (CGFloat(amp * sin(t * 47)), CGFloat(-7 * calm * bob + amp * 0.5 * cos(t * 53)), (-4.2 + 0.8 * bob) * calm + 1.6 * p * p * sin(t * 41))
    }
}

/// 一本書的樣子：底下是有日期的紙，上面是會翻的封面
private struct BookPicture: View {
    let open: Bool
    let ink: Bool
    let height: CGFloat
    let places: DiaryPlaces
    @State private var day: Date = Date()

    var body: some View {
        ZStack(alignment: .topLeading) {
            UnevenRoundedRectangle(topLeadingRadius: 4, bottomLeadingRadius: 4, bottomTrailingRadius: 16, topTrailingRadius: 16).fill(Ink.paper)
                .overlay { Gutter() }
                .shadow(color: .black.opacity(0.5), radius: 26, y: 14)
            VStack(alignment: .leading, spacing: 20) {
                DateBlock(date: day)
                Rules()
            }
            .padding(EdgeInsets(top: 28, leading: 32, bottom: 0, trailing: 26))
            .opacity(ink ? 1 : 0)
            CoverFlip(angle: open ? -168 : 0, k: places.k)
                .frame(height: places.book.height)
                .animation(Animation.timingCurve(0.5, 0.05, 0.25, 1, duration: 0.8).speed(1 / DiaryFlow.slow), value: open)
        }
        .frame(width: places.book.width, height: height)
        .onChange(of: ink) { _, on in if on { day = Date() } }
    }
}

/// 封面。轉過 90 度之後看到的是背面
private struct CoverFlip: View, Animatable {
    var angle: Double
    let k: CGFloat
    var animatableData: Double { get { angle } set { angle = newValue } }

    var body: some View {
        ZStack {
            if angle > -90 { front } else {
                UnevenRoundedRectangle(topLeadingRadius: 4, bottomLeadingRadius: 4, bottomTrailingRadius: 16, topTrailingRadius: 16)
                    .fill(Ink.coverBack).overlay(UnevenRoundedRectangle(topLeadingRadius: 4, bottomLeadingRadius: 4, bottomTrailingRadius: 16, topTrailingRadius: 16).strokeBorder(Ink.cover, lineWidth: 8))
            }
        }
        .rotation3DEffect(.degrees(angle), axis: (x: 0, y: 1, z: 0), anchor: .leading, perspective: 0.4)
    }

    private var front: some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: 4, bottomLeadingRadius: 4, bottomTrailingRadius: 16, topTrailingRadius: 16)
        return ZStack {
            shape.fill(Ink.cover)
            RoundedRectangle(cornerRadius: 8).strokeBorder(Ink.foil.opacity(0.55), lineWidth: 1.5).padding(14)
            LinearGradient(stops: [Gradient.Stop(color: .black.opacity(0.38), location: 0), Gradient.Stop(color: .white.opacity(0.07), location: 0.7),
                                   Gradient.Stop(color: .black.opacity(0.22), location: 1)], startPoint: .leading, endPoint: .trailing)
                .frame(width: 26).frame(maxWidth: .infinity, alignment: .leading)
            VStack(spacing: 0) {
                Image("CoverMochi").resizable().scaledToFit().frame(width: 168 * k, height: 131 * k).padding(.top, -12 * k).padding(.bottom, -12 * k)
                Text("日記").font(.serifFixed(46 * k, bold: true)).kerning(14).padding(.leading, 14).padding(.top, 18 * k)
                Text(String(DiaryRules.year(Date()))).font(.serifFixed(24 * k)).kerning(3).padding(.top, 96 * k)
            }
            .foregroundStyle(Ink.foil).padding(.leading, 26).padding(.top, 60 * k)
        }
        .clipShape(shape)
    }
}

/// 星光往書裡聚，滿了炸開一圈（做法照習慣地瓜的按住特效）。全部是時間的函數，沒有狀態
private struct BookFX: View {
    let start: Date
    /// 這一次要按幾秒（DiaryFlow.need）
    let charge: Double
    let center: CGPoint
    let k: CGFloat
    private var total: Double { charge + DiaryFlow.burst }
    @State private var over: Bool = false

    var body: some View {
        TimelineView(.animation(minimumInterval: nil, paused: over)) { (c: TimelineViewDefaultContext) in
            Canvas { (g: inout GraphicsContext, _: CGSize) in
                let t: Double = c.date.timeIntervalSince(start) / DiaryFlow.slow
                guard t >= 0, t < total else { return }
                g.translateBy(x: center.x, y: center.y)
                g.scaleBy(x: k, y: k)
                if t < charge { BookFX.gather(&g, t, charge) } else { BookFX.burst(&g, t - charge) }
            }
        }
        // 雲朵在上面：光飛到牠那裡之前淡掉，不蓋到臉
        .mask {
            LinearGradient(stops: [Gradient.Stop(color: .clear, location: 0.36), Gradient.Stop(color: .black, location: 0.50)], startPoint: .top, endPoint: .bottom)
        }
        .allowsHitTesting(false).accessibilityHidden(true)
        .task(id: start) {
            over = false
            try? await Task.sleep(nanoseconds: UInt64((total + 0.1) * DiaryFlow.slow * 1_000_000_000))
            if !Task.isCancelled { over = true }
        }
    }

    private static func rnd(_ i: Int, _ n: Int) -> Double {
        let x: Double = sin(Double(i) * 127.1 + Double(n) * 311.7) * 43758.5453
        return x - x.rounded(.down)
    }
    private static func clamp(_ x: Double) -> Double { max(0, min(1, x)) }
    private static func out(_ x: Double) -> Double { let y: Double = 1 - clamp(x); return 1 - y * y * y }
    /// 書外面那一圈再往外 d 點
    private static func ring(_ a: Double, _ d: Double) -> CGPoint { CGPoint(x: cos(a) * (74 + d), y: sin(a) * (100 + d)) }
    private static func color(_ i: Int, _ n: Int) -> Color { i % n == 1 ? Color(uiColor: UIColor(hex: 0xF0A9B0)) : .white }
    private static func dot(_ g: inout GraphicsContext, _ p: CGPoint, _ r: Double, _ c: Color) {
        g.fill(Path(ellipseIn: CGRect(x: p.x - CGFloat(r), y: p.y - CGFloat(r), width: CGFloat(r * 2), height: CGFloat(r * 2))), with: .color(c))
    }
    private static func line(_ g: inout GraphicsContext, _ a: Double, _ d0: Double, _ d1: Double, _ w: Double, _ c: Color) {
        var p = Path()
        p.move(to: ring(a, d0)); p.addLine(to: ring(a, d1))
        g.stroke(p, with: .color(c), style: StrokeStyle(lineWidth: CGFloat(w), lineCap: .round))
    }

    private static func gather(_ g: inout GraphicsContext, _ t: Double, _ charge: Double) {
        let p: Double = clamp(t / charge), tau: Double = 2 * Double.pi
        for i in 0..<40 {
            let u: Double = (t / (0.6 + 0.5 * rnd(i, 11)) + rnd(i, 12)).truncatingRemainder(dividingBy: 1)
            let at: CGPoint = ring(tau * rnd(i, 13) + 0.7 * u, 170 * (1 - u * u))
            let a: Double = 0.9 * sin(Double.pi * u) * clamp(p * 5)
            dot(&g, at, 1 + 1.6 * rnd(i, 15), color(i, 5).opacity(a))
        }
        for i in 0..<26 {
            let gate: Double = 0.04 + 0.5 * Double(i) / 26
            guard p > gate else { continue }
            let ph: Double = t / (0.34 + 0.2 * rnd(i, 1)) + rnd(i, 2), n: Double = ph.rounded(.down), u: Double = ph - n
            let j: Int = Int(n)
            let d: Double = 4 + (110 + 60 * rnd(i + j, 4)) * (1 - u * u)
            let len: Double = (12 + 34 * p) * (0.6 + 0.8 * rnd(i, 5)) * (1 - 0.5 * u)
            let a: Double = pow(max(0, sin(Double.pi * u)), 0.7) * clamp((p - gate) * 8)
            line(&g, tau * rnd(i * 31 + j, 3), d, d + len, 1.4 + 1.6 * p, color(i, 6).opacity(a))
        }
    }

    private static func burst(_ g: inout GraphicsContext, _ b: Double) {
        let tau: Double = 2 * Double.pi
        if b < 0.2 {
            let glow = Gradient(colors: [Color.white.opacity(0.6 * (1 - b / 0.2)), Color.white.opacity(0)])
            g.fill(Path(ellipseIn: CGRect(x: -360, y: -360, width: 720, height: 720)), with: .radialGradient(glow, center: .zero, startRadius: 0, endRadius: 360))
        }
        let f: Double = clamp(b / 0.6), o: Double = 200 * out(f)
        g.stroke(Path(ellipseIn: CGRect(x: -(74 + o), y: -(100 + o), width: 2 * (74 + o), height: 2 * (100 + o))),
                 with: .color(Ink.foil.opacity(0.9 * (1 - f))), lineWidth: CGFloat(6 * (1 - f) + 0.5))
        let q: Double = clamp(b / 0.45)
        if q < 1 {
            for i in 0..<18 {
                let d: Double = 10 + 300 * out(q) * (0.7 + 0.6 * rnd(i, 8))
                line(&g, tau * (Double(i) + 0.6 * rnd(i, 7)) / 18, d, d + 120 * (1 - q) + 6, 7 * (1 - q) + 1, color(i, 5).opacity(1 - q * q))
            }
        }
        let r: Double = clamp(b / DiaryFlow.burst)
        for i in 0..<44 {
            var at: CGPoint = ring(tau * rnd(i, 21), (90 + 230 * rnd(i, 22)) * out(r))
            at.y += CGFloat(40 * r * r)
            dot(&g, at, 1 + 2 * rnd(i, 23), color(i, 5).opacity((1 - r) * (0.6 + 0.4 * sin(b * 30 + Double(i)))))
        }
    }
}
