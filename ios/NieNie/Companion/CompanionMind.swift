import Foundation

/// AI 給的陪伴姿態（規格「AI 姿態怎麼交給牠的大腦」）。AI 只能五選一，怎麼演由 CompanionMind 和大腦決定
enum Stance: String, Codable, CaseIterable { case listen, comfort, quiet, cheer, play }

/// 五個新表演和「一起呼吸」的節奏與幅度。只算數字，不碰粒子；SlimeRig 每格讀這些數字，套在原本的呼吸、姿勢、眼神上。
/// 全部都是 0 或 1 倍的時候，身體跟沒有這個檔案時一模一樣：捏的手感、物理、觸覺都不在這裡。
/// 規則：手指抓著時不開演，等放手；姿態聊完 2 分鐘慢慢退；危機時不玩鬧。只准用 Foundation，CI 會單獨編來測。
struct CompanionMind {
    enum Act: Equatable { case none, listening, thinking, stance(Stance), crisis }
    /// 心情色（規格「色彩」）。nil 是不加顏色
    enum Tint: String { case blue, lavender, yellow, pink
        var rgb: (Double, Double, Double) {
            switch self {
            case .blue: return (0xB9, 0xD6, 0xED)
            case .lavender: return (0xD6, 0xC9, 0xEC)
            case .yellow: return (0xF8, 0xE5, 0xA9)
            case .pink: return (0xF2, 0xC9, 0xC8)
            }
        }
    }
    /// 身體這一格要做的一次性動作，由 SlimeRig 執行
    enum Cue: Equatable { case wake, lookAtYou(Double), pod, sigh, walkToFront, cheer }

    enum K {
        static let stay = 120.0, fade = 30.0          // 最後一次說話後幾秒開始退、退多久
        static let calmT = 10.0                       // 一起安靜：10 秒一口氣，每分鐘 6 次
        static let inhale = 4.0, exhale = 6.0         // 一起呼吸：吸 4 秒、吐 6 秒
        static let breathW = 0.13, breathH = 0.17     // 吸飽時變寬、變高多少
        static let tint = 0.2                         // 心情色最多混兩成
    }

    private(set) var act: Act = .none
    private(set) var pending: Act?
    private var wantTint: Tint?, nextTint: Tint?
    private(set) var clock = 0.0
    private var t0 = 0.0, lastTalk = 0.0, done = Set<Int>()

    // 給 SlimeRig 讀的
    private(set) var calm = 0.0          // 0 照牠自己的呼吸，1 每分鐘 6 次
    private(set) var small = 0.0         // 聆聽：呼吸放慢放小
    private(set) var px = 1.0, py = 1.0  // 姿勢的寬、高倍數
    private(set) var tintK = 0.0
    private(set) var tint: (Double, Double, Double) = Tint.blue.rgb
    // 一起呼吸
    private(set) var breathing = false, held = false
    private(set) var breath = 0.0        // 0 吐完，1 吸飽

    /// 換一個表演。手指抓著時先記著，放手才開始；抓著的時候再換就只留最後一個
    mutating func ask(_ a: Act, tint: Tint? = nil) {
        lastTalk = clock
        if a == act && pending == nil { wantTint = tint; return }
        pending = a; nextTint = tint
    }
    /// 對話還在繼續（打字、送出、收到字）：姿態不要退
    mutating func talk() { lastTalk = clock }
    mutating func breathe(on: Bool) { breathing = on; if !on { held = false } }
    mutating func breathe(hold: Bool) { held = breathing && hold }

    /// 停住自己的玩鬧：不張望、不走動、不推東西
    var holds: Bool {
        if breathing { return true }
        switch act {
        case .none, .stance(.play), .stance(.cheer): return false
        default: return weight > 0.5
        }
    }
    var inCrisis: Bool { act == .crisis }
    /// 還剩多少：聊完 2 分鐘開始退。危機模式和打字、等回覆不退
    var weight: Double {
        switch act {
        case .none: return 0
        case .crisis: return 1
        default: return max(0, min(1, 1 - (clock - lastTalk - K.stay) / K.fade))
        }
    }
    /// 看哪裡：(0,0) 是看你，y 正的是往下看輸入框，負的是往上想事情；nil 照牠自己的
    var gaze: (x: Double, y: Double)? {
        if breathing { return (0, 0) }
        guard weight > 0.5 else { return nil }
        switch act {
        case .listening: return (0, 0.9)
        case .thinking: return (0.35, -0.85)
        case .crisis: return (0, 0)
        case .stance(let s): return s == .play ? nil : (clock - t0 < 6 || s == .listen ? (0, 0) : nil)
        case .none: return nil
        }
    }
    /// 為你開心：眼睛 ∩ 1.8 秒。不走牠自己的開心，所以牠的心情不會被聊天內容改掉
    var smiles: Bool { act == .stance(.cheer) && clock - t0 < 1.8 }
    /// 擔心你的小波浪嘴。安慰的姿態還在就留著：你再開始打字、牠換成別的姿態，或聊完兩分鐘姿態退掉才收
    /// （原本只有剛靠過來的那兩秒，兩秒後就變回微笑）
    var worried: Bool { act == .stance(.comfort) && weight > 0.5 }
    /// 這一輪你講的是難受的事。由 CompanionModel 照每一輪的情緒設；姿態退掉、收起來時自己歸零
    var heavy: Bool = false
    /// 聽你講難受的事的時候嘴是平的，不掛著笑（先聽、一起安靜這兩個姿態本來是預設的微笑）。
    /// 你接著打字、牠在想的時候也一樣；安慰的姿態另外有擔心的小波浪嘴
    var sober: Bool {
        guard heavy, weight > 0.5 else { return false }
        switch act {
        case .listening, .thinking, .stance(.listen), .stance(.quiet), .stance(.comfort): return true
        case .none, .crisis, .stance(.cheer), .stance(.play): return false
        }
    }
    /// 專線卡片開著或在危機模式：這段時間嘴是平的、不笑，眼睛也不瞇成開心的樣子。由 CompanionModel 照 safety 設
    var calmFace: Bool = false

    /// 每格一次。engaged：手指在牠身上。free：沒在掉落、進場、逃跑
    mutating func step(_ dt: Double, engaged: Bool, free: Bool, reduceMotion: Bool) -> [Cue] {
        clock += dt
        var cues: [Cue] = []
        if let p = pending, !engaged, free {
            act = p; wantTint = nextTint; pending = nil; t0 = clock; done = []
            if p == .none { heavy = false }
            if p != .none { cues.append(.wake) }
        }
        if act != .none && weight <= 0 { act = .none; wantTint = nil; heavy = false }
        let u = clock - t0
        func once(_ k: Int, _ at: Double) -> Bool {
            guard u >= at, !done.contains(k) else { return false }
            done.insert(k); return true
        }
        if !engaged && free && !breathing {
            switch act {
            case .thinking:   // 鼓包輕點兩下；3 秒、8 秒各嘆一小口氣
                if once(0, 0) { cues.append(.pod) }
                if once(1, 0.55) { cues.append(.pod) }
                if once(2, 3) { cues.append(.sigh) }
                if once(3, 8) { cues.append(.sigh) }
            case .stance(.comfort), .crisis:   // 先看你，再過去
                if once(0, 0) { cues.append(.lookAtYou(3)) }
                if once(1, 1) { cues.append(.walkToFront) }
            case .stance(.cheer):   // 只跳一次
                if once(0, 0.15) { cues.append(.cheer) }
            case .stance(.listen), .stance(.quiet):
                if once(0, 0) { cues.append(.lookAtYou(2)) }
            default: break
            }
        }
        // 姿勢：幅度從一成起步，三成以內。減少動態時減半
        var tx = 1.0, ty = 1.0, tc = 0.0, ts = 0.0
        let w = weight
        switch act {
        case .listening: tx = 0.95; ty = 1.10; ts = 1
        case .thinking: tx = 0.96; ty = 1.06; ts = 0.5
        case .stance(.listen): tx = 0.97; ty = 1.08; ts = 1
        case .stance(.comfort), .crisis:
            // 貼過來：整團大一圈，再左右蹭；一次兩下，隔六秒再一次
            tc = 0.7
            if u > 1.6 {
                let v = (u - 1.6).truncatingRemainder(dividingBy: 7)
                let rub = v < 2 && act != .crisis ? 0.05 * sin(.pi * v) * sin(2 * .pi * v) : 0
                tx = 1.12 + rub; ty = 1.10 - rub
            }
        case .stance(.quiet): tx = 1.08; ty = 0.93; tc = 1
        case .stance(.cheer): if u < 1.8 { ty = 1.10; tx = 0.95 }
        default: break
        }
        if breathing { tx = 1; ty = 1; tc = 0; ts = 0 }
        let rm = reduceMotion ? 0.5 : 1.0
        let kp = 1 - exp(-dt / 0.35), kc = 1 - exp(-dt / 1.2)
        px += (1 + (tx - 1) * w * rm - px) * kp
        py += (1 + (ty - 1) * w * rm - py) * kp
        calm += (tc * w - calm) * kc; small += (ts * w - small) * kc
        if tc == 0 && calm < 1e-4 { calm = 0 }
        if ts == 0 && small < 1e-4 { small = 0 }
        if tx == 1 && abs(px - 1) < 1e-5 { px = 1 }
        if ty == 1 && abs(py - 1) < 1e-5 { py = 1 }
        // 心情色慢慢進出
        let on = wantTint != nil && act != .crisis
        if on, let g = wantTint?.rgb {
            let k = tintK < 0.02 ? 1 : 1 - exp(-dt / 1.5)
            tint.0 += (g.0 - tint.0) * k; tint.1 += (g.1 - tint.1) * k; tint.2 += (g.2 - tint.2) * k
        }
        tintK += ((on ? w : 0) - tintK) * (1 - exp(-dt / 2))
        if !on && tintK < 1e-3 { tintK = 0 }
        // 一起呼吸：按著吸、放開吐；頭尾放慢
        let lin = held ? dt / K.inhale : -dt / (breathing ? K.exhale : 1.5)
        breath = max(0, min(1, breath + lin))
        return cues
    }
    /// 一起呼吸的身體大小（頭尾放慢的曲線）
    func breathScale(reduceMotion: Bool) -> (w: Double, h: Double) {
        let e = breath * breath * (3 - 2 * breath), rm = reduceMotion ? 0.5 : 1.0
        return (1 + K.breathW * e * rm, 1 + K.breathH * e * rm)
    }
}
