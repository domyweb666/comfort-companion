import Foundation

/// v2.63 手機大腦第一片「需求和自己醒」(.uiux/04-手感/極致優化規劃-暫定.md C7; .uiux/04-手感/大腦提案-暫定.md).
/// Port of the web's BRAIN, brnd, brainReset, brainJit and the number parts of brainStep, brainPick, brainGoAfterLook (prototype/web/index.html, v2.41 to v2.61),
/// line by line: the same numbers, the same LCG for its own random draws (brnd), the same seconds.
/// Five needs, each 0...1: z 睏, q 好奇, s 想被摸, f 怕 (the wariness, plus how scared it is right now), e 想動. When it is done resting, the strongest one
/// decides what it does next; none above 0.35 and it rests on. Before sleeping it squints and sighs for 2 s, before coming to you it looks at you (前兆, brPre).
/// Each waking and each sleep draws its own pace (作息亂數, brJit). Asleep, the 睏 runs out and it wakes by itself.
/// v2.63 第二片「心情」(mood, moodHalf; the web's BRAIN.m, mS, ev, brainMood, BRM, BRMS, v2.42): m −1...1, a few minutes to change, back to 0.1 when nothing
/// happens; mS the one the body shows (2 s behind). Only this opening: every reset starts it at 0.15, nothing is stored (not across days either).
/// v2.64 第三片「記地方」(brMem; the web's BMEM, MMon, memCellAt, memCellX, memAdd, memFav, memDecay, brainMem, memTouch, memOffer, v2.43; BMEMS v2.61):
/// the sill cut into five cells left to right, each −1 (scared there) to 1 (stroked well there); side −1 (you mostly touch its left) to 1 (its right).
/// The liked cells stay across days, the disliked ones fade in three days (多米 11-14, 第 6 題 kept). The numbers are in Mem below; the body side
/// (brainMem, memHomeX, memOffer, memTouch) is in SlimeRig.swift under MARK v2.64, the storage ("nienie.brain", each slime its own) in SlimeController.
/// v2.64 擺飾變真 (第三批第 2 項; the web's DRon(), v2.46): 推東西 ('cat', drCatOK in the rig) is the last choice; looking at what moves (drLook), the scare
/// of a fall (drCrash) and the night candle as home (drCandleX) are in SlimeRig.swift under MARK v2.64 擺飾變真.
/// What touches the body (sleep, walk, look, go home) is in SlimeRig.swift (brainStep, brainRest, brainGo, brainGoHome); this file only keeps numbers.
/// Foundation only (the Linux check builds it with the physics files).
struct SlimeBrain {
    /// The web's B.pre.k: what it is about to do once the 前兆 is over
    enum Pre { case sleep, greet }
    /// The web's brainPick choices ('offer' since v2.64 with MMon; 'cat' since v2.64 with DRon and decoCat)
    enum Choice: String { case rest, look, go, sleep, greet, offer, cat }

    // the needs (the web's BRAIN starting values; brainReset puts them back)
    var z = 0.3, q = 0.3, s = 0.0, f = 0.0, e = 0.4
    var pre: Pre?
    var preT0 = 0.0
    /// The web's B.want: what brainPick chose last ('' after e4Step took 'greet'); e4Step waits for "greet"
    var want = ""
    /// For a readout (the web's 「牠在想什麼」 brainHud; on the phone since v2.67, the rig's brainRead()): what it is doing, why it chose the last thing
    var act = "休息", why = ""
    var ex0 = 0.0, homeAt = 0.0
    /// brnd's state. The web starts it once at 20261114 when the page loads, brainReset leaves it, brainJit draws a new one
    var seed: UInt32 = 20_261_114
    var naps = 0, selfWake = 0
    /// v2.61 C7 (brJit): zAt how sleepy before it wants to sleep, jA how fast it gets sleepy this waking, jS how fast it sleeps it off this time;
    /// slp = asleep when they were last drawn; ojT = until when brainPick adds the opening's bigger random (OPENJ)
    var zAt = 0.5, jA = 1.0, jS = 1.0, slp = false, ojT = -9.0
    /// v2.63 心情 (the web's B.m, B.mS): m the mood −1...1, mS what the posture shows. Read them through the rig's brainM, brainMS (0 while the mood is off)
    var m = 0.15, mS = 0.15
    /// The web's B.ev: what the mood saw last (MOOD.happyT, ECHO.joyUntil, IMP.w, MOOD.scare), so only a new one counts
    struct Ev { var h = -9.0, j = -9.0, w = 0.0, sc = 0.0 }
    var ev = Ev()

    /// The web's BRJ (v2.61 C7): a the waking's sleepiness rate ×a0...a1 (log-uniform), s the sleep's ×s0...s1 (squared), z the sleepiness it sleeps at,
    /// e how much of the wish to move a waking keeps at least, q the most curiosity a waking brings, lie the most seconds it lies there after waking
    enum Jit {
        static let a0: Double = 0.3, a1: Double = 2.6, s0: Double = 0.45, s1: Double = 2.4, z0: Double = 0.4, z1: Double = 0.75, e0: Double = 0.5, q: Double = 0.6, lie: Double = 9
    }
    /// The web's BR_Q, BR_E, BR_GO, BR_REST: idle, curiosity fills in 30 s and the wish to move in 90 s; setting off uses up 0.5 of it; under 0.35 for all it rests
    enum K {
        static let q: Double = 30, e: Double = 90, go: Double = 0.5, rest: Double = 0.35
    }
    /// The web's OPENJ: for 40 s after an opening each choice gets ±0.4 of random instead of ±0.08
    enum OpenJ {
        static let s: Double = 40, n: Double = 0.8
    }
    /// The web's BR_NAMES (the ones this slice can choose)
    static func name(_ c: Choice) -> String {
        switch c {
        case .rest: return "休息"
        case .look: return "張望"
        case .go: return "走"
        case .sleep: return "睡覺"
        case .greet: return "來找你"
        case .offer: return "把你常摸的那邊靠過來"
        case .cat: return "去推東西"
        }
    }

    /// brnd: the brain's own random numbers, so the order of the rig's other draws stays as it was (the web: Math.random untouched for the selftest's seeds).
    /// seed = seed·1664525 + 1013904223 mod 2³², the web's (Math.imul(seed,1664525)+1013904223)>>>0
    mutating func rnd() -> Double {
        seed = seed &* 1_664_525 &+ 1_013_904_223
        return Double(seed) / 4_294_967_296
    }

    /// brainReset: every opening (the rig's setup) and every slime starts from the same place, however long you were away. The seed and the counts stay.
    /// `now`: what the mood sees at this moment (the web's ev:{h:MOOD.happyT,j:ECHO.joyUntil,w:IMP.w,sc:MOOD.scare})
    mutating func reset(_ t: Double, ev now: Ev) {
        m = 0.15; mS = 0.15; ev = now
        pre = nil; preT0 = 0
        z = 0.3; q = 0.3; s = 0; f = 0; e = 0.4
        want = ""; act = "休息"; why = ""; ex0 = 0; homeAt = t
        zAt = 0.5; jA = 1; jS = 1; slp = false; ojT = -9
    }

    /// brainJit (v2.61 C7, with greetLook): an opening (cold start, a slime switch, back after 10 min) starts four of the needs at random,
    /// and for OpenJ.s s each choice gets a bigger random: the first three things are not the same every time. The caller checks greetLook and the brain.
    /// The draws come from the rig's generator (the web's Math.random), in the web's order: seed, z, q, e, s.
    mutating func jit<G: RandomNumberGenerator>(_ t: Double, trust: Double, using g: inout G) {
        seed = UInt32(truncatingIfNeeded: g.next())   // the web's (Math.random()*4294967296)>>>0
        z = 0.15 + 0.3 * Double.random(in: 0..<1, using: &g)
        q = 0.05 + 0.65 * Double.random(in: 0..<1, using: &g)
        e = 0.15 + 0.7 * Double.random(in: 0..<1, using: &g)
        s = 0.4 * Double.random(in: 0..<1, using: &g) * trust
        ojT = t + OpenJ.s
    }

    /// What brainMood reads this frame.
    struct MoodIn {
        var dt: Double
        var on: Bool            // MDon(): BRon() && mat.mood >= .5
        var purr: Double        // PURR
        var happyT: Double      // MOOD.happyT
        var joyUntil: Double    // ECHO.joyUntil
        var wary: Double        // IMP.w
        var scare: Double       // MOOD.scare
        var half: Double        // mat.moodHalf
    }
    /// brainMood (v2.42): better with a purr (+0.05 a second), the happy moment +0.12, answering its rhythm +0.15 (a look about +0.005 is in the rig's lifeStep);
    /// worse with the wariness (−0.12 for each 0.1 it rises), a scare (−0.04 for each 0.1), woken from sleep −0.1 (the rig's wake). Off: m and mS stay at 0.15
    mutating func mood(_ i: MoodIn) {
        if !i.on { m = 0.15; mS = 0.15; return }
        if i.purr > 0.3 { m += 0.05 * i.dt }
        if i.happyT != ev.h { if i.happyT > ev.h { m += 0.12 }; ev.h = i.happyT }
        if i.joyUntil != ev.j { if i.joyUntil > ev.j { m += 0.15 }; ev.j = i.joyUntil }
        if i.wary > ev.w { m -= 1.2 * (i.wary - ev.w) }
        ev.w = i.wary
        if i.scare > ev.sc { m -= 0.4 * (i.scare - ev.sc) }
        ev.sc = i.scare
        let half: Double = max(10, i.half != 0 ? i.half : 300)   // Math.max(10,mat.moodHalf||300)
        m -= (m - 0.1) * (1 - pow(0.5, i.dt / half))
        m = max(-1, min(1, m)); mS += (m - mS) * (1 - exp(-i.dt / 2))   // mS: 2 s to catch up, the posture does not jump
    }

    /// What brainStep reads from the body and the clock this frame.
    struct In {
        var dt: Double
        var idleT: Double       // idleSec(): how long nobody has been there
        var restMul: Double     // the slime's personality (mat.restMul)
        var e4Mul: Double       // mat.e4Mul
        var night: Bool         // viewBg() === 'night'
        var exLevel: Double     // exLevel(): what it brought back from walks today
        var exert: Double       // BRX.exert: out of breath
        var comfort: Double     // MOOD.c
        var wary: Double        // IMP.w
        var scare: Double       // MOOD.scare
        var trust: Double       // IMP.tr
        var awakeT: Double      // mat.brAwakeT
        var sleepT: Double      // mat.brSleepT
        var engaged: Bool       // a finger is on it
        var asleep: Bool        // SLP.on
        var resting: Bool       // LIFE.st === 'rest'
        var jit: Bool           // mat.brJit >= .5
        var hidden: Bool        // document.hidden (the phone's rig does not step in the background: false)
        var moodOn: Bool        // MDon() (v2.63 slice 2): BRM() is m, else 0
    }

    /// brainStep from `const cl=` to the four clamps: the needs rise and fall. Returns, on a waking with brJit on, how long it may lie there first
    /// (the web's BRJ.lie*brnd()**2; the caller does LIFE.until = max(LIFE.until, t + 1.5 + that)). The caller runs mood() first (the web's brainMood(dt) at the top).
    mutating func step(_ i: In) -> Double? {
        func cl(_ v: Double) -> Double { max(0, min(1, v)) }
        let pz: Double = i.restMul != 0 ? i.restMul : 1   // mat.restMul||1
        let bm: Double = i.moodOn ? m : 0   // BRM() (brainMem: slice 3)
        let mg: Double = max(0, bm), mb: Double = max(0, -bm)
        f = cl(max(i.wary, i.scare) + 0.35 * mb)   // 心情差：容易怕
        if i.engaged { pre = nil }
        var lie: Double? = nil
        if !i.jit { zAt = 0.5; jA = 1; jS = 1; slp = i.asleep }
        else if slp != i.asleep {   // v2.61 C7: each round of the day drawn again; what it wants first on waking differs (now a look about, now lying there a while)
            slp = i.asleep
            if i.asleep { let r = rnd(); jS = Jit.s0 + (Jit.s1 - Jit.s0) * r * r }
            else {
                jA = Jit.a0 * pow(Jit.a1 / Jit.a0, rnd())
                zAt = Jit.z0 + (Jit.z1 - Jit.z0) * rnd()
                e *= Jit.e0 + (1 - Jit.e0) * rnd()
                q = max(q, Jit.q * rnd())
                let r = rnd(); lie = Jit.lie * r * r
            }
        }
        if i.asleep { z -= i.dt / i.sleepT * jS; e += i.dt / (i.jit ? 180 : 90) }   // asleep: the sleepiness goes, the strength comes back
        else {
            z += i.dt / i.awakeT * jA * pz * (i.idleT > 20 ? 2 : 1) * (i.night ? 1.5 : 1)
            if i.resting && !i.engaged { q += i.dt / K.q * (1 + 0.5 * mg); e += i.dt / (K.e * pz) * (1 + i.exLevel) * (1 + 0.5 * mg) }   // idle: more and more wanting something to do, wanting to move (faster on a day you walked a lot)
        }
        let ex = i.exert
        if ex > ex0 + 0.05 { z += 0.25 * (ex - ex0); e -= 0.3 * (ex - ex0) }   // out of breath (a run, fleeing, a hard pull): a little tired, less keen to move
        ex0 = ex
        if i.engaged { s -= i.dt / (i.comfort > 0.2 ? 4 : 10); q -= i.dt / 8 }   // touched: the wish to be stroked goes (a gentle rub faster), its attention is on your hand
        else if !i.asleep && !i.hidden { s += i.dt / 45 * i.trust / (i.e4Mul != 0 ? i.e4Mul : 1) }   // untouched: only a trusting one misses you; 芋圓 is shy, it hardly rises while it does not know you
        z = cl(z); q = cl(q); s = cl(s); e = cl(e)
        return lie
    }

    /// brainPick: rested long enough, each need scores (fear holds back sleeping, coming to you and going, and pushes looking about); the highest wins,
    /// none above K.rest and it rests on; close scores are split by a little random. The draws are only made for the choices that can be made, in the web's order
    /// (look, go, sleep, greet; offer and cat draw nothing while they cannot be chosen). sleepOK here is the web's `!opening&&sleepOK()&&idleT>8`.
    /// One row of brainPick's table: the choice, its score, the need's name and value for `why`
    struct Score { let k: Choice; let v: Double; let why: String; let n: Double }
    /// brm: the web's BRM() (the rig's brainM: the mood, 0 while it is off).
    /// v2.64 記地方: goScared = the web's `MMon()&&SILL.plane==='room'&&BMEM.cell[memCellAt(globalC.xc)]<-.3` (sitting in a cell it was scared in: +0.4 to go);
    /// offerOK = memCanOffer() ('offer' draws its random only then, so brMem 0 draws what v2.63 drew)
    /// catOK = drCatOK() (v2.64; 'cat' draws its random only then, so decoReact / decoCat 0 draws what brMem's version drew)
    mutating func pick(t: Double, greetLook: Bool, canGo: Bool, sleepOK: Bool, e4OK: Bool, brm: Double, goScared: Bool, offerOK: Bool, catOK: Bool = false) -> Choice {
        let na: Double = greetLook && t < ojT ? OpenJ.n : 0.16
        let calm = 1 - f
        var c: [Score] = [Score(k: .rest, v: K.rest, why: "都不高", n: 0)]
        do { let r = rnd(); c.append(Score(k: .look, v: q + 0.3 * f + (r - 0.5) * na, why: "好奇", n: q)) }
        if canGo { let r = rnd(); c.append(Score(k: .go, v: e * (1 - 0.5 * z) * (1 - 0.5 * f) * (1 + 0.3 * brm) + (r - 0.5) * na + (goScared ? 0.4 : 0), why: "想動", n: e)) }
        else { c.append(Score(k: .go, v: -1, why: "想動", n: e)) }
        if sleepOK && z > zAt { let r = rnd(); c.append(Score(k: .sleep, v: z * calm + (r - 0.5) * na, why: "睏", n: z)) } else { c.append(Score(k: .sleep, v: -1, why: "睏", n: z)) }
        if e4OK { let r = rnd(); c.append(Score(k: .greet, v: s * calm + (r - 0.5) * na, why: "想被摸", n: s)) } else { c.append(Score(k: .greet, v: -1, why: "想被摸", n: s)) }
        if offerOK { let r = rnd(); c.append(Score(k: .offer, v: s * calm * 0.9 + (r - 0.5) * na, why: "想被摸", n: s)) } else { c.append(Score(k: .offer, v: -1, why: "想被摸", n: s)) }   // v2.64 (web 'offer')
        if catOK { let r = rnd(); c.append(Score(k: .cat, v: q * calm + 0.15 + (r - 0.5) * na, why: "好奇", n: q)) } else { c.append(Score(k: .cat, v: -1, why: "好奇", n: q)) }   // v2.64 (web 'cat', last: no draw while it cannot be chosen)
        var b = c[0]
        for x in c where x.v > b.v { b = x }
        want = b.k.rawValue
        why = b.k == .rest ? "五個都不高，繼續休息" : b.why + " " + String(format: "%.2f", b.n) + " 最高，" + Self.name(b.k)
        return b.k
    }

    /// brainGoAfterLook: done looking about, does it go over there? By how much it wants to move (v2.40: 65% of the time)
    mutating func goAfterLook() -> Bool {
        let r = rnd()
        return e * (1 - 0.5 * z) * (1 - 0.5 * f) + (r - 0.5) * 0.16 > K.rest
    }

    /// v2.64 第三片「記地方」: the web's BMEM (v2.43). cell: the sill's five cells left to right, −1 (scared there) to 1 (stroked well there);
    /// side: −1 (you mostly touch its left) to 1 (its right). ev: what the memory saw last (MOOD.happyT, IMP.w, MOOD.scare), so only a new one counts;
    /// dirty / at: changed since the last write / when it was last written (the rig writes at most every 3 s, the web's memSave);
    /// leans: how many times it offered you its side this slime; offerAt: when it last did (the web's BMEM.offerAt, −99 from memGet).
    struct Mem {
        struct Ev { var h = -9.0, w = 0.0, sc = 0.0 }
        var cell: [Double] = [0, 0, 0, 0, 0]
        var side = 0.0
        var ev = Ev()
        var dirty = false
        var at = -9.0
        var leans = 0
        var offerAt = -99.0
        /// memAdd: one cell nudged, kept in −1...1
        mutating func add(_ k: Int, _ d: Double) {
            guard cell.indices.contains(k) else { return }
            cell[k] = max(-1, min(1, cell[k] + d)); dirty = true
        }
        /// memFav: the most liked cell, only past 0.3; −1 = none
        func fav() -> Int {
            var b = -1, bv = 0.3
            for k in cell.indices { if cell[k] > bv { bv = cell[k]; b = k } }
            return b
        }
        /// memDecay: the disliked cells fade in three days, the liked ones stay (多米 11-14, 第 6 題). days: since it was put away
        static func decay(_ cell: [Double], days: Double) -> [Double] {
            cell.map { v in v < 0 ? min(0, v + days / 3) : v }
        }
        /// What is kept for one slime (the web's BMEMS entry): cell and side to 3 decimals, ts = when, in ms since 1970 (the web's Date.now())
        struct Saved { var cell: [Double]; var side: Double; var ts: Double }
        /// memPut's rounding (the web's +v.toFixed(3))
        func saved(ts: Double) -> Saved {
            func r3(_ x: Double) -> Double { x.isFinite ? (x * 1000).rounded() / 1000 : 0 }   // a NaN never reaches the stored JSON
            return Saved(cell: cell.map(r3), side: r3(side), ts: ts.isFinite ? ts : 0)
        }
    }
}
