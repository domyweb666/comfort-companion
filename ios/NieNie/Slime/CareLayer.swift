import Foundation

/// 養成那一層（網頁 `index.html` 的 RAISE、FOOD、CAREFX）。只在窗台場景、養成開著時作用；原本的程式只透過這個物件碰到養成：
/// hk 餓的樣子 0 到 1（0 時 SlimeRig 的每個接點都乘 1）；bulgeT 吞下去鼓一下；look 眼睛要看的地方；down、release、step 由 SlimeRig 呼叫。
///
/// 食物：盤子上永遠有一顆草莓。手指落在上面就拿起來（手指的 mode 是 .none，多一個 food），碰到牠：肯吃（肚子低於 75%）就吞，
/// 0.35 秒吸進中心、咕嚕、鼓一下、肚子加一口、馬上存檔。在窗台上方放手會掉到窗台上，牠自己走過去，碰到就吞；不肯吃就看 0.9 秒再撥下窗台。
/// 放在窗台以外的地方直接回盤子，16 秒沒人理也回盤子。一次只有一顆在外面。
final class CareLayer {
    /// tray 在盤子｜held 手上｜fall 掉落｜rest 在窗台上｜sniff 牠在聞｜flick 被撥開｜back 飛回盤子｜eat 被吸進去｜gone 剛吃完，盤子空 0.8 秒
    enum FoodState { case tray, held, fall, rest, sniff, flick, back, eat, gone }

    struct Food {
        var st = FoodState.tray
        var x = 0.0, y = 0.0, vx = 0.0, vy = 0.0
        var t0 = 0.0, x0 = 0.0, y0 = 0.0
        var finger: ObjectIdentifier?
        var rot = 0.0
    }

    /// 網頁的 FOODK：半徑、拿著時抬高多少（點）、按到盤子的範圍（R）、多久叫牠走一次、看多久才撥開、多久沒人理回盤子（秒）
    static let rad = 13.0, lift = 22.0
    private static let grab = 0.36, hunt = 2.5, sniff = 0.9, giveUp = 16.0

    /// 雲朵不養成：肚子、髒、生病、盤子、願望整層關著，不能打開。程式留著，跟史萊姆那邊好對照
    static let enabled = false
    private(set) var on = false
    private(set) var hk = 0.0
    private(set) var bulgeT = -9.0
    private(set) var shakeT = -9.0    // 洗乾淨那一刻抖一下（網頁 CAREFX.shakeT）
    private(set) var sk = 0.0         // 睏的樣子 0 到 1（0 時眼睛照舊）
    private(set) var yawn = 0.0       // 呵欠開多大 0 到 1
    private(set) var abed = false     // 哄睡的那一覺
    /// 熟度四段的畫面值（網頁 CAREFX.tintK、eyeK、hiK、hi2、blushK、stare、smileT）。養成關著、沒有窗台時是 0、1、1、0、1、0、-9，跟沒有這一層一樣
    private(set) var tintK = 0.0, eyeK = 1.0, hiK = 1.0, hi2 = 0.0, blushK = 1.0, stare = 0.0, smileT = -9.0
    private(set) var heartT = -9.0    // 撒嬌冒愛心那一刻
    /// 生病的樣子 0 到 1（網頁 CAREFX.sick）：剛生病 1，好轉的 3 分鐘慢慢變 0。0 時 SlimeRig、SlimeView 的每個接點都乘 1 或加 0
    private(set) var sick = 0.0
    var onTrust: (() -> Void)?        // 生病扣了熟度：呼叫的人馬上存熟度
    private(set) var look: (x: Double, y: Double)?
    private(set) var icon = false
    private(set) var food = Food()
    private(set) var now = 0.0        // 上一次看到的 rig 時鐘（秒），畫面用
    private var huntT = -9.0
    var grey = false                  // 量測的灰盒：養成整層收起來

    private var st: Care.State
    private let clock = CareClock()
    private let store: UserDefaults
    private var writable = true
    private(set) var status = CareSave.Status.empty
    var onFed: (() -> Void)?          // 吃下一口（通知在第一次餵完才問權限）

    init(store: UserDefaults = .standard) {
        self.store = store
        st = Care.fresh(clock.now())
    }

    // MARK: - 數值與存檔

    /// 每次打開都存一筆：第一次開、壞資料重來要從這一刻起算；存檔記的時間比現在晚（快轉過、手機時間往回調）也要改記成現在，不然牠會一直不餓
    func load() {
        let o = CareSave.load(store, now: clock.now())
        st = o.st; on = o.on && Self.enabled; writable = o.writable; status = o.status
        if on { st = Care.advance(st, now: clock.now()) }
        save()
    }

    /// 讀到比這版新的存檔時 writable 是 false，不蓋（回 false）
    @discardableResult
    func save() -> Bool {
        guard writable else { return false }
        _ = read()
        CareSave.save(store, state: st, on: on)
        return true
    }

    /// 關著回 nil
    @discardableResult
    func read() -> Care.Read? {
        guard on else { return nil }
        st = Care.advance(st, now: clock.now())
        return Care.read(st)
    }

    /// 關著的時候時間不算（重新打開從那一刻起算）
    func setOn(_ v: Bool) {
        guard Self.enabled, v != on else { return }
        read()
        on = v
        if v { st = Care.rebase(st, now: clock.now()) }
        save()
    }

    func skip(hours: Double) {
        if on { clock.skip(hours * Care.hour) }
        save()
    }

    func refill() {
        if on {
            var s = Care.fresh(clock.now())
            let o = Care.sane(st, now: 0)
            s.trBak = o.trBak; s.wishDay = o.wishDay; s.wish = o.wish; s.wishDone = o.wishDone
            st = s
            sickWas = false
        }
        save()
    }

    /// 給通知排程看的：牠現在的狀態。養成關著、沒有窗台是 nil
    func notifyState(_ rig: SlimeRig) -> Care.State? {
        guard isLive(rig), read() != nil else { return nil }
        return st
    }

    // MARK: - 食物

    func isLive(_ rig: SlimeRig) -> Bool { on && rig.sillOn && rig.sillG != nil && !grey }

    /// 盤子：窗台下面正中間
    func tray(_ rig: SlimeRig, _ g: SlimeRig.SillGeo) -> (x: Double, y: Double) { ((g.l + g.r) / 2, g.fl + rig.R) }

    private func reset() {
        food.st = .tray; food.vx = 0; food.vy = 0; food.finger = nil; food.t0 = now - 9; food.rot = 0
    }

    private func touches(_ rig: SlimeRig) -> Bool { rig.careTouches(food.x, food.y, Self.rad + rig.R * 0.06) }

    private func back() { food.st = .back; food.t0 = now; food.x0 = food.x; food.y0 = food.y; food.finger = nil }

    private func eat(_ rig: SlimeRig) {
        food.st = .eat; food.t0 = now; food.x0 = food.x; food.y0 = food.y; food.finger = nil
        if rig.careAsleep { rig.careWake() }
    }

    /// 碰到牠：肯吃就吞；不肯吃，醒著就聞一下，睡著就不吵牠
    private func meet(_ rig: SlimeRig, wants: Bool) {
        if wants { eat(rig) }
        else if rig.careAsleep { back() }
        else { food.st = .sniff; food.t0 = now; food.finger = nil }
    }

    /// 手指落下（身體外面）：落在食物上就拿起來，回 true。x, y 是世界座標，sx, sy 是畫面座標
    func down(_ rig: SlimeRig, id: ObjectIdentifier, x: Double, y: Double, sx: Double, sy: Double) -> Bool {
        guard isLive(rig), let g = rig.sillG else { return false }
        now = rig.careNow
        let p = tray(rig, g)
        let hit: Bool
        if food.st == .tray { hit = hypot(x - p.x, y - (p.y - Self.rad)) < rig.R * Self.grab }
        else { hit = (food.st == .rest || food.st == .fall) && hypot(x - food.x, y - food.y) < Self.rad * 2.4 }
        guard hit else { return false }
        if food.st == .tray { food.x = p.x; food.y = p.y - Self.rad }
        food.st = .held; food.finger = id; food.t0 = now; food.vx = 0; food.vy = 0
        rig.careHold(id, x: x, y: y, sx: sx, sy: sy)
        rig.onEvent?(.sfx(kind: "press", gain: 0.2, rate: 1))
        return true
    }

    /// 拿著食物的手指放開（vx, vy 是那根手指平滑過的速度）
    func release(_ rig: SlimeRig, id: ObjectIdentifier, vx: Double, vy: Double) {
        guard food.st == .held, food.finger == id else { return }
        food.finger = nil
        now = rig.careNow
        guard isLive(rig), let g = rig.sillG else { reset(); return }
        let R = rig.R
        func cap(_ v: Double) -> Double { max(-R * 4, min(R * 4, v.isFinite ? v : 0)) * 0.5 }
        if food.y < g.fl - 2 && food.x > g.l && food.x < g.r {
            food.st = .fall; food.vx = cap(vx); food.vy = cap(vy); food.t0 = now
        } else {
            back()
        }
    }

    /// 每幀一次（網頁 CAREFX.step：食物，再來髒斑的位置、揉、睏）
    func step(_ rig: SlimeRig, dt: Double) {
        foodStep(rig, dt: dt)
        if isLive(rig) { dirtPick(rig) }
        washStep(rig, dt: dt)
        lullStep(rig, dt: dt)
        famStep(rig, dt: dt)
        sickStep(rig, dt: dt)
        wishStep(rig, dt: dt)
    }

    private func foodStep(_ rig: SlimeRig, dt: Double) {
        let t = rig.careNow
        now = t
        guard isLive(rig), let g = rig.sillG, let r = read(), let c = rig.careCentre else {
            hk = 0; look = nil; icon = false
            if food.st != .tray {
                if let id = food.finger { rig.fingers[id]?.food = false }
                reset()
            }
            return
        }
        let p = tray(rig, g), rad = Self.rad, R = rig.R
        hk += (r.hungerK - hk) * (1 - exp(-dt / 1.2))
        if r.hungerK == 0 && hk < 1e-3 { hk = 0 }
        icon = r.hungry
        // 時鐘被倒回去（換形狀、轉向重建）
        if food.t0 > t + 0.5 { food.t0 = t }
        if huntT > t { huntT = -9 }
        if bulgeT > t { bulgeT = -9 }
        var see: (x: Double, y: Double)?
        let u = t - food.t0
        switch food.st {
        case .held:
            if let id = food.finger, let f = rig.fingers[id], f.food {
                let k = 1 - exp(-dt / 0.035)
                food.x += (f.rawX - food.x) * k; food.y += (f.rawY - Self.lift - food.y) * k
                if u > 0.12 && !rig.careAir && touches(rig) { f.food = false; meet(rig, wants: r.wants) }
            } else {
                back()
            }
        case .fall:
            food.vy += rig.careGravity * dt; food.x += food.vx * dt; food.y += food.vy * dt; food.vx *= exp(-dt * 1.2); food.rot += food.vx / rad * dt
            see = (food.x, food.y)
            if food.x < g.l + rad { food.x = g.l + rad; food.vx = abs(food.vx) * 0.4 }
            else if food.x > g.r - rad { food.x = g.r - rad; food.vx = -abs(food.vx) * 0.4 }
            let fy = g.fl - rad * 0.7
            if u > 0.1 && !rig.careAir && touches(rig) {
                meet(rig, wants: r.wants)
            } else if food.y >= fy {
                food.y = fy
                if food.vy > R * 1.2 {
                    food.vy = -food.vy * 0.3; food.vx *= 0.6
                    rig.onEvent?(.sfx(kind: "press", gain: 0.12, rate: 1))
                } else {
                    food.st = .rest; food.vx = 0; food.vy = 0; food.t0 = t
                }
            }
        case .rest:
            if !rig.careAsleep { see = (food.x, food.y) }
            if !rig.careAir && touches(rig) {
                if r.wants || !rig.careAsleep { meet(rig, wants: r.wants) }
            } else if u > Self.giveUp {
                back()
            } else if rig.careCalm && rig.careCanWalk && t - huntT > Self.hunt && sick == 0 && (r.wants || !rig.careAsleep) {
                huntT = t
                rig.careWalk(to: food.x)
            }
        case .sniff:
            see = (food.x, food.y)
            if u > Self.sniff {
                let d: Double = food.x >= c.x ? 1 : -1
                food.st = .flick; food.t0 = t; food.vx = d * R * 1.6; food.vy = -R * 4.2
                rig.careVoice("protest", 0.4)
                rig.onEvent?(.sfx(kind: "press", gain: 0.2, rate: 1))
            }
        case .flick:
            food.vy += rig.careGravity * dt; food.x += food.vx * dt; food.y += food.vy * dt; food.rot += food.vx / rad * dt
            see = (food.x, food.y)
            if food.y > g.fl + R * 0.35 || u > 1.5 { back() }
        case .back:
            let e = min(1, u / 0.4), s = e * e * (3 - 2 * e)
            food.x = food.x0 + (p.x - food.x0) * s; food.y = food.y0 + (p.y - rad - food.y0) * s
            if e >= 1 { reset() }
        case .eat:
            let e = min(1, u / 0.35), s = e * e * (3 - 2 * e)
            food.x = food.x0 + (c.x - food.x0) * s; food.y = food.y0 + (c.y - food.y0) * s
            if e >= 1 {
                let q = Care.feed(st, now: clock.now())
                st = q.st
                if q.ate { wishHit(rig, "eat") }
                save()
                onFed?()
                bulgeT = t
                rig.careVoice("gulp", 0.55)
                rig.onEvent?(.sfx(kind: "press", gain: 0.3, rate: 1))
                rig.careLookAtYou(1.4)
                food.st = .gone; food.t0 = t
            }
        case .gone:
            if u > 0.8 { reset(); food.t0 = t }
        case .tray:
            break
        }
        // 餓了每 5.5 秒看盤子 1.6 秒
        if see == nil && r.hungry && food.st == .tray && rig.fingers.isEmpty && t.truncatingRemainder(dividingBy: 5.5) < 1.6 { see = (p.x, p.y - rad) }
        look = see
    }

    // MARK: - 髒斑、揉乾淨（網頁 DIRT、washStep）

    /// 網頁的 DIRTK：6 塊斑的位置（R 的倍數）、亂數晃動、半徑
    private static let spotAt: [(u: Double, v: Double)] = [(-0.46, 0.24), (0.44, 0.36), (0.14, -0.5), (-0.16, 0.5), (0.56, -0.14), (-0.5, -0.3)]
    private static let spotJit = 0.07
    static let spotR = 0.2
    /// 網頁的 WASHK：整塊揉掉要幾秒、手放上去多久才開始算、手速下限和上限（R／秒）、斑的範圍、亮一下多久
    private static let washSec = 2.4, washWarm = 0.15, washMove = 0.25, washMax = 4.0, washReach = 0.3
    static let flashT = 1.2

    /// 每一塊斑綁在哪三個身體粒子上
    private(set) var dirtPts: [[Int]] = []
    private var dirtKey = ""
    private var washing = false
    private(set) var cleanT = -9.0    // 上次整隻洗乾淨

    /// 畫面用：每一塊斑多濃
    var dirt: [Double] { st.dirt }

    /// 位置用這隻的種子決定（自己的亂數，跟網頁同一套，不抽 rig 的亂數）
    private func dirtPick(_ rig: SlimeRig) {
        let key = "\(rig.sgId):\(rig.N):\(rig.careSeed)"
        if dirtKey == key { return }
        dirtKey = key
        var s = UInt32(truncatingIfNeeded: rig.careSeed &* 2654435761 &+ 97)
        func rnd() -> Double {
            s = s &+ 0x6D2B79F5
            var a: UInt32 = (s ^ (s >> 15)) &* (1 | s)
            a ^= a &+ ((a ^ (a >> 7)) &* (61 | a))
            return Double(a ^ (a >> 14)) / 4294967296
        }
        let R = rig.R
        dirtPts = Self.spotAt.map { spot in
            let x: Double = R * (spot.u + Self.spotJit * (2 * rnd() - 1))
            let y: Double = R * (spot.v + Self.spotJit * (2 * rnd() - 1))
            let a: Double = rnd() * 6.283
            return [rig.careNearest(x, y),
                    rig.careNearest(x + R * 0.13 * cos(a), y + R * 0.13 * sin(a)),
                    rig.careNearest(x + R * 0.12 * cos(a + 2.4), y + R * 0.12 * sin(a + 2.4))]
        }
    }

    /// 身體上的手指：抓著、摸著、按著。順手量手速（用螢幕座標算，鏡頭自己動不算在手上），回 true 表示這根是「輕的」
    private func careTouch(_ rig: SlimeRig, _ f: SlimeRig.Finger, dt: Double) -> Bool {
        if f.food || f.propK >= 0 || f.hangN != nil { return false }
        if !f.careOn { f.careOn = true; f.careX = f.sx; f.careY = f.sy; f.careV = 0; f.careRub = 0 }
        let v: Double = hypot(f.sx - f.careX, f.sy - f.careY) / rig.camZ / max(1e-4, dt)
        f.careV += (v - f.careV) * (1 - exp(-dt / 0.12))
        f.careX = f.sx; f.careY = f.sy
        let still: Bool = f.mode == .grab ? rig.careStretch(f) < 0.6 : rig.insideBody(f.rawX, f.rawY)
        f.careOK = f.careV < rig.R * Self.washMax && !rig.careTickling && still
        return f.careOK
    }

    /// 手指下面是哪一塊斑（沒有回 -1）
    private func dirtUnder(_ rig: SlimeRig, _ x: Double, _ y: Double) -> Int {
        var best = -1, bd = rig.R * Self.washReach
        for (k, v) in st.dirt.enumerated() where v >= 0.05 && k < dirtPts.count {
            for i in dirtPts[k] where i < rig.N {
                let p = rig.careParticle(i), q = hypot(p.x - x, p.y - y)
                if q < bd { bd = q; best = k }
            }
        }
        return best
    }

    private func washStep(_ rig: SlimeRig, dt: Double) {
        let was = washing, t = rig.careNow
        washing = false
        if cleanT > t + 0.5 { cleanT = -9 }
        if shakeT > t + 0.5 { shakeT = -9 }
        guard isLive(rig) else { return }
        var wiped = false
        for f in rig.fingers.values {
            let gentle = careTouch(rig, f, dt: dt)
            if !f.careOn { continue }
            if !(gentle && f.careV > rig.R * Self.washMove) { f.careRub = max(0, f.careRub - dt); continue }
            f.careRub = min(1, f.careRub + dt)
            if f.careRub < Self.washWarm { continue }
            let k = dirtUnder(rig, f.rawX, f.rawY)
            if k < 0 { continue }
            st = Care.wash(st, now: clock.now(), spot: k, amount: dt / Self.washSec).st
            washing = true
            if st.dirt[k] < 0.05 { st = Care.wash(st, now: clock.now(), spot: k, amount: 1).st; wiped = true }
        }
        if (wiped || washing) && !st.dirt.contains(where: { $0 >= 0.05 }) {
            // 全部揉掉：抖一下、亮一下、開心、叮一聲（ding 帶一下輕震）、馬上存檔
            st = Care.wash(st, now: clock.now(), spot: -1, amount: 1).st
            washing = false; cleanT = t; shakeT = t
            rig.careLookAtYou(1.6)
            rig.careHappy()
            rig.onEvent?(.ding(gain: 0.4))
            wishHit(rig, "wash")
            save()
        } else if wiped || (was && !washing) {
            save()   // 揉掉一塊、或手停下來：存一次（揉到一半關掉也記得）
        }
    }

    // MARK: - 睏和哄睡（網頁 LULL、lullStep）

    /// 網頁的 LULLK：摸幾秒睡著、摸得多快還算（R／秒）、呵欠多久、第一個多久後、之後隔幾秒
    private static let lullNeed = 5.0, lullV = 3.5, yawnT = 1.8, yawnFirst = 1.5, yawnGap = 8.0, yawnVary = 6.0

    private var lullG = 0.0           // 摸了幾秒
    private var yawnNext = -1.0, yawnAt = -9.0
    private var yawnSeed: UInt32 = 1

    private func yawnRnd() -> Double {
        yawnSeed = yawnSeed &* 1664525 &+ 1013904223
        return Double(yawnSeed) / 4294967296
    }

    /// 牠醒了（rig 的 wake 叫的）：哄睡的那一覺就記下來
    func woke() {
        guard abed, on else { return }
        abed = false
        st = Care.wake(st, now: clock.now()).st
        save()
    }

    /// 養成關掉、換到沒窗台的場景
    private func lullOff(_ rig: SlimeRig) {
        lullG = 0; yawnNext = -1; sk = 0; yawn = 0
        if abed { abed = false; rig.careWake(quiet: true) }
    }

    private func lullStep(_ rig: SlimeRig, dt: Double) {
        guard isLive(rig) else { lullOff(rig); return }
        let t = rig.careNow
        let r = Care.read(st)
        sk += (r.sleepK - sk) * (1 - exp(-dt / 0.6))
        if r.sleepK == 0 && (sk < 0.02 || r.asleep) { sk = 0 }
        if r.asleep {
            abed = true
            if !rig.careAsleep && rig.fingers.isEmpty && !rig.careSwimming { rig.careDozeAgain() }   // 重開 app 牠還在睡
        } else if abed {
            abed = false; rig.careWake(quiet: true); save()   // 睡滿了（或面板快轉過去、回到吃飽）：自己醒
        }
        if abed {
            for f in rig.fingers.values where f.lull && f.mode == .grab && (f.yank || rig.careStretch(f) > 0.9) { rig.careWake(sharp: true) }   // 哄睡的那根手指接著猛扯
        }
        var hand: SlimeRig.Finger?
        var n = 0
        for q in rig.fingers.values where !q.food && q.propK < 0 && q.hangN == nil && q.careOn && (q.mode == .grab || rig.insideBody(q.rawX, q.rawY)) { hand = q; n += 1 }
        if r.sleepy && !r.asleep && n == 1, let h = hand, h.careOK, h.careV < rig.R * Self.lullV, !washing, rig.careCanSleep {
            lullG += dt
        } else {
            lullG = max(0, lullG - 2 * dt)
        }
        if lullG >= Self.lullNeed, let h = hand {
            lullG = 0
            let q = Care.sleep(st, now: clock.now())
            if q.slept {
                st = q.st; abed = true; sk = 0; h.lull = true
                rig.careFallAsleep()
                rig.onEvent?(.fx(kind: "sigh", gain: 0.5, delay: 0))
                rig.onEvent?(.hap(intensity: 0.3, sharpness: 0.2))   // 睡著那一下輕震
                wishHit(rig, "sleep")
                save()
            }
        }
        // 呵欠：睏、醒著的時候每 8 到 14 秒一次
        if yawnAt > t + 0.5 { yawnAt = -9 }
        if r.sleepy && !r.asleep && !rig.careAsleep {
            if yawnNext < 0 || yawnNext > t + 20 { yawnNext = t + Self.yawnFirst }
            if t >= yawnNext {
                yawnAt = t
                yawnNext = t + Self.yawnGap + Self.yawnVary * yawnRnd()
                rig.onEvent?(.fx(kind: "sigh", gain: 0.35, delay: 0))
            }
        } else {
            yawnNext = -1
            if rig.careAsleep || !r.sleepy { yawnAt = -9 }
        }
        let u = t - yawnAt
        yawn = u >= 0 && u < Self.yawnT ? sin(.pi * u / Self.yawnT) : 0
    }

    // MARK: - 熟度四段（網頁 FAMK、FAM、famStep）。只讀 rig.impTrust，不改熟怎麼漲、怎麼存

    /// 分界 25%、50%、75%；面板按鈕跳到各段中間；換段 1.5 秒滑過去；第四段沒事第 7 秒撒嬌、之後每 14 秒
    private static let famAt = [0.25, 0.5, 0.75]
    static let famMid = [0.125, 0.375, 0.625, 0.875]
    static let famColor = (r: 255.0, g: 178.0, b: 205.0)
    private static let famEase = 1.5, famTint = 0.16, famEye = 0.07, famHi = 0.14, famBlush = 0.2, famStare = 0.8, famFirst = 7.0, famEvery = 14.0

    private var famLv = 0.0, famFrom = 0.0, famTo = 0.0, famT0 = 0.0, famBoot = true, famIdle = 0.0, famFired = 0

    static func famStage(_ trust: Double) -> Int { famAt.filter { trust >= $0 }.count }

    private func famApply() {
        let v = famLv, a = max(0, v - 1)
        tintK = Self.famTint * v; eyeK = 1 + Self.famEye * v; hiK = 1 + Self.famHi * v; hi2 = min(1, a)
        blushK = 1 + Self.famBlush * v; stare = Self.famStare * v
    }

    private func famOff() {
        if famLv != 0 { famLv = 0; famFrom = 0; famTo = 0; famApply() }
        famIdle = 0; heartT = -9; smileT = -9
    }

    private func famStep(_ rig: SlimeRig, dt: Double) {
        guard isLive(rig) else { famOff(); return }
        let t = rig.careNow, n = Self.famStage(rig.impTrust), target = Double(n)
        if famT0 > t + 0.01 { famT0 = t - Self.famEase }
        if heartT > t { heartT = -9; smileT = -9 }   // 時鐘被倒回去（換隻、重建）
        if famBoot { famBoot = false; famLv = target; famFrom = target; famTo = target }
        else if target != famTo { famFrom = famLv; famTo = target; famT0 = t }
        if famLv != famTo {
            let e = min(1, max(0, (t - famT0) / Self.famEase))
            famLv = e >= 1 ? famTo : famFrom + (famTo - famFrom) * e * e * (3 - 2 * e)
        }
        famApply()
        if n != 3 || !rig.fingers.isEmpty { famIdle = 0; return }   // 手指一碰就重算；牠在睡、在走、在忙別的只是暫停
        if !(rig.careIdle && hk == 0 && sick == 0 && food.st == .tray) { return }
        famIdle += dt
        if famIdle >= (famFired > 0 ? Self.famEvery : Self.famFirst) {
            famIdle = 0; famFired += 1
            heartT = t; smileT = t + 1.6
            rig.careCuddle()
        }
    }

    // MARK: - 生病（網頁 SICK、sickStep、sickJoy）。規則在 Care；這裡做畫面值、扣熟度、好起來的慶祝

    private var sickWas = false, sickHop = false, sickBoot = true

    /// 好起來那一刻：笑、冒愛心、出聲；醒著就再開心小跳一下
    private func sickJoy(_ rig: SlimeRig) {
        let t = rig.careNow
        heartT = t; smileT = t + 2.2
        rig.careCheer(look: 2.4)
        rig.careSayHappy(0.8)
        rig.onEvent?(.ding(gain: 0.4))
        sickHop = true
    }

    private func sickStep(_ rig: SlimeRig, dt: Double) {
        guard isLive(rig) else { sickWas = false; sickHop = false; sickBoot = true; sick = 0; return }
        let to = Care.read(st).sickK
        if sickBoot { sickBoot = false; sick = to } else { sick += (to - sick) * (1 - exp(-dt / 1.2)) }
        if to == 0 && sick < 0.002 { sick = 0 }
        if sickHop && !rig.careAsleep && rig.fingers.isEmpty && rig.careHop() { sickHop = false }
        let ill = Care.isSick(st), changed = ill != sickWas
        sickWas = ill
        // 扣熟度：先把舊值備份進養成存檔（save 成功）才寫
        if ill && rig.params.trKeep >= 0.5 && rig.params.imp >= 0.5 {
            let old = st, tr = rig.impTrust
            let q = Care.toll(old, now: clock.now(), pet: rig.sgId, trust: tr)
            st = q.st
            if q.tr != tr {
                if save() { rig.careSetTrust(q.tr); onTrust?() } else { st = old }
                return
            }
        }
        if changed {
            if !ill { sickJoy(rig) }
            save()
        }
    }

    // MARK: - 每天的願望（網頁 WISHK、WISH、wishStep、wishHit）。抽哪一個、做不做得到在 Care；畫泡泡在 CareWishArt

    /// 做到時熟度多漲多少（乘這隻的熟得快慢）、呼嚕累計幾秒算揉到、幾秒後小跳、泡泡啵掉花多久、淡入淡出
    static let wishPop = 0.45
    private static let wishTrust = 0.03, wishPurr = 3.0, wishHop = 0.6, wishEase = 0.22

    private(set) var wishA = 0.0          // 泡泡的濃淡 0 到 1（網頁 CAREFX.wishA）
    private(set) var wishKind = ""        // 泡泡裡畫的是哪一個（淡出時還留著）
    private(set) var wishPopT = -9.0      // 啵的那一刻
    private var wishSalt = 0, wishG = 0.0, wishHopAt = 0.0

    /// 抽願望用這隻固定的種子（面板改外形種子不影響）
    private func wishSeed(_ rig: SlimeRig) -> Double {
        var p = rig.params
        SlimeKind(rawValue: rig.sgId)?.apply(&p)
        return p.seed
    }

    /// 剛做了一件事（餵進去、整隻洗乾淨、哄睡著、揉到呼嚕）：是今天的願望就啵掉泡泡、開心、熟度多漲一點。先存「做到了」再加熟度，重開不會加兩次
    private func wishHit(_ rig: SlimeRig, _ kind: String) {
        guard isLive(rig) else { return }
        let q = Care.wishHit(st, now: clock.now(), kind: kind)
        st = q.st
        guard q.met else { return }
        let saved = save()
        let t = rig.careNow
        wishKind = kind; wishPopT = t; wishHopAt = t + Self.wishHop; wishG = 0; wishA = 0
        smileT = t + 2
        rig.careCheer(look: 2.2)
        rig.onEvent?(.sfx(kind: "press", gain: 0.35, rate: 1))
        rig.onEvent?(.ding(gain: 0.4))
        if saved && rig.params.imp >= 0.5 {
            rig.careSetTrust(min(1, rig.impTrust + Self.wishTrust * rig.params.trRate))
            onTrust?()
        }
    }

    private func wishStep(_ rig: SlimeRig, dt: Double) {
        guard isLive(rig) else { wishA = 0; wishKind = ""; wishHopAt = 0; wishPopT = -9; wishG = 0; return }
        let t = rig.careNow
        if wishPopT > t + 0.01 { wishPopT = -9 }   // 時鐘被倒回去（換隻、重建）
        if wishHopAt > t + 2 { wishHopAt = 0 }
        let q = Care.wishRoll(st, now: clock.now(), seed: wishSeed(rig))
        st = q.st
        if q.changed { wishG = 0; save() }
        if st.wish == "purr" && !st.wishDone && rig.purr > 0.3 && !rig.fingers.isEmpty && !rig.careAsleep {
            wishG += dt
            if wishG >= Self.wishPurr { wishHit(rig, "purr") }
        }
        if wishHopAt != 0 && t >= wishHopAt && !rig.careAsleep && rig.fingers.isEmpty && rig.careHop() {
            wishHopAt = 0
            rig.careSayHappy(0.8)
        }
        let k = rig.careAsleep || sick > 0.05 || rig.careEntering ? "" : Care.wishShow(st, now: clock.now())
        if !k.isEmpty { wishKind = k }
        wishA += ((k.isEmpty ? 0 : 1) - wishA) * (1 - exp(-dt / Self.wishEase))
        if k.isEmpty && wishA < 0.02 { wishA = 0 }
    }

    /// 面板那一行：今天想要什麼、做了沒
    func wishText() -> String {
        guard let r = read() else { return "" }
        let now = clock.now()
        if st.wish.isEmpty || st.wishDay != Care.dayOf(now) { return r.sick ? "今天沒有願望（生病中）" : "今天還沒有願望" }
        let name = ["eat": "吃草莓", "wash": "揉乾淨", "sleep": "摸到睡著", "purr": "輕輕揉"][st.wish] ?? ""
        let done = st.wishDone ? "　做了" : (Care.wishShow(st, now: now).isEmpty ? "　還沒做（現在做不到，泡泡收著）" : "　還沒做")
        return "今天想要：" + name + done
    }

    /// 面板「重抽願望」
    func rerollWish(_ rig: SlimeRig) {
        guard on else { return }
        wishSalt += 1
        st = Care.wishRoll(st, now: clock.now(), seed: wishSeed(rig), salt: wishSalt).st
        wishG = 0
        save()
    }
}
