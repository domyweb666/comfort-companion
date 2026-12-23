import Foundation

/// 養成數值引擎（網頁 `care.js`，逐行照搬）。對外只有幾個問法，全部是純函式：給它狀態和「現在幾點」，它回新的狀態。
/// 這裡不碰畫面、聲音、存檔，也不自己讀系統時間（只有 CareClock 的預設值會讀）。時間一律是毫秒，跟網頁的存檔一樣。
enum Care {
    static let hour = 3600e3
    /// 可調的數字。肚子：吃飽 1，fullHours 小時走到 0；低於 hungryAt 算餓。
    /// 餵：一口加 bite；肚子低於 eatBelow 牠才肯吃（比 hungryAt 高，剛吃一口還吃得下第二口，飽了才推開）
    static let fullHours = 12.0, hungryAt = 0.5, eatBelow = 0.75, bite = 0.6
    /// 髒：身上固定 spots 塊斑，各自 0 到 1，整體髒度是平均。照順序填（第 1 塊填滿換第 2 塊），乾淨後 dirtHours 小時全滿；超過 dirtyAt 算明顯髒。
    /// 睏：tired 0 到 1，醒著 tiredHours 小時走到 1，超過 sleepyAt 算睏。nap 是睡著那一刻的時間（0 是醒著），睡滿 sleepHours 小時歸零、自己醒
    static let dirtHours = 48.0, dirtyAt = 0.5, tiredHours = 20.0, sleepyAt = 0.7, sleepHours = 6.0
    static let spots = 6
    /// 健康（C1）：肚子到 0 或髒到滿（六塊全滿）之後再放 sickHours 小時就生病。好起來：不餓、不髒、不睏（睡著、或這次生病裡哄睡過也算）連續 healMinutes 分鐘。
    /// 熟度：生病期間每過一天扣生病前的 trDrop，最多扣到剩 trFloor；熟度本身不在這裡，由呼叫的人把現在的值傳進 toll()
    static let sickHours = 36.0, healMinutes = 3.0, trDrop = 0.05, trFloor = 0.5

    struct State {
        var full: Double
        var t: Double
        var dirt: [Double] = Array(repeating: 0, count: Care.spots)
        var tired: Double = 0
        var nap: Double = 0
        // 健康：starveAt／filthAt 肚子、髒度見底的時刻；sickAt 生病的時刻；wellAt 開始及格的時刻（都是 0 表示沒有）；
        // soothed 這次生病哄睡過；sickPet／sickTr 生病前是哪一隻、熟度多少（-1 還沒記）；shed 這次已經扣掉多少熟度；trBak 舊值備份
        var starveAt: Double = 0
        var filthAt: Double = 0
        var sickAt: Double = 0
        var wellAt: Double = 0
        var soothed = false
        var sickPet = ""
        var sickTr: Double = -1
        var shed: Double = 0
        var trBak: [String: Double] = [:]
        // 每日願望：wishDay 是哪一天抽的（本地日期 20270105 這種整數，0 是沒有）；wish 牠想要什麼（`wishes` 之一或空字串）；wishDone 做到了沒
        var wishDay = 0
        var wish = ""
        var wishDone = false
    }

    struct Read {
        let full: Double
        let fullPct: Int
        let hungry: Bool
        let starving: Bool
        let label: String
        let wants: Bool        // 現在給牠食物，牠吃不吃
        let hungerK: Double    // 餓的樣子要多明顯：剛開始餓 0.5，餓到底 1，不餓 0
        let dirt: Double
        let dirtPct: Int
        let dirty: Bool
        let tired: Double
        let tiredPct: Int
        let sleepy: Bool
        let asleep: Bool
        let sleepK: Double     // 睏的樣子要多明顯：剛開始睏 0.5，睏到底 1，不睏、睡著了 0
        let sick: Bool
        let healing: Bool
        let healK: Double
        let healthPct: Int
        let sickK: Double      // 生病的樣子要多明顯：好轉中慢慢變淡，健康 0
    }

    private static func num(_ x: Double?, _ fallback: Double) -> Double {
        if let x, x.isFinite { return x }
        return fallback
    }
    private static func clamp01(_ x: Double) -> Double { x < 0 ? 0 : (x > 1 ? 1 : x) }

    /// 剛裝好：吃飽、乾淨、不睏、醒著
    static func fresh(_ now: Double) -> State { State(full: 1, t: num(now, 0)) }

    /// 斑的陣列：永遠回一份長度剛好 spots、每個在 0 到 1 的
    private static func spotList(_ a: [Double]?) -> [Double] {
        (0..<spots).map { i in clamp01(num(i < (a?.count ?? 0) ? a?[i] : nil, 0)) }
    }

    /// 寵物代號：1 到 24 個英數字、底線、減號
    static func petOK(_ s: String) -> Bool {
        let u = s.utf8
        return u.count >= 1 && u.count <= 24 && u.allSatisfy { c in
            (c >= 48 && c <= 57) || (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c == 95 || c == 45
        }
    }
    /// 寵物代號 → 第一次動牠的熟度之前的舊值。只收 0 到 1 的數字，最多 20 筆
    private static func backups(_ o: [String: Double]) -> [String: Double] {
        var out: [String: Double] = [:]
        for key in o.keys.sorted() where out.count < 20 && petOK(key) {
            if let v = o[key], v.isFinite { out[key] = clamp01(v) }
        }
        return out
    }

    /// 把任何讀進來的東西變成合法的狀態：缺的、不是數字的（存檔讀不到的填 .nan）用預設值，數字夾在範圍內
    static func sane(_ raw: State, now: Double) -> State {
        let t = num(raw.t, num(now, 0)), nap = num(raw.nap, 0)
        func when(_ x: Double) -> Double { let v = num(x, 0); return v > 0 ? min(v, t) : 0 }
        let sickTr = num(raw.sickTr, -1)
        var s = State(full: clamp01(num(raw.full, 1)), t: t, dirt: spotList(raw.dirt), tired: clamp01(num(raw.tired, 0)), nap: nap > 0 ? min(nap, t) : 0)
        s.starveAt = when(raw.starveAt); s.filthAt = when(raw.filthAt); s.sickAt = when(raw.sickAt); s.wellAt = when(raw.wellAt)
        s.soothed = raw.soothed
        s.sickPet = String(raw.sickPet.prefix(24))
        s.sickTr = sickTr >= 0 ? clamp01(sickTr) : -1
        s.shed = clamp01(num(raw.shed, 0))
        s.trBak = backups(raw.trBak)
        // 壞值一律當作沒有願望
        if wishes.contains(raw.wish) && raw.wishDay >= 19700101 && raw.wishDay <= 99991231 {
            s.wishDay = raw.wishDay; s.wish = raw.wish; s.wishDone = raw.wishDone
        }
        return s
    }

    private static func dirtSum(_ s: State) -> Double {
        var x = 0.0
        for i in 0..<spots { x += s.dirt[i] }
        return x
    }
    /// 現在顧得及不及格：不餓、不髒、不睏（睡著或哄睡過也算）
    private static func fine(_ s: State) -> Bool {
        s.full >= hungryAt - 1e-9 && dirtSum(s) / Double(spots) < dirtyAt - 1e-9 && (s.nap > 0 || s.soothed || s.tired < sleepyAt - 1e-9)
    }
    /// 數字剛變過之後，把健康那幾格對齊
    private static func settle(_ state: State) -> State {
        var s = state
        let now = max(1, s.t)
        if s.full > 1e-9 { s.starveAt = 0 } else if s.starveAt == 0 { s.starveAt = now }
        if dirtSum(s) < Double(spots) - 1e-9 { s.filthAt = 0 } else if s.filthAt == 0 { s.filthAt = now }
        if s.sickAt == 0 {
            let bottom = min(s.starveAt != 0 ? s.starveAt : .infinity, s.filthAt != 0 ? s.filthAt : .infinity)
            s.wellAt = 0; s.soothed = false; s.sickPet = ""; s.sickTr = -1; s.shed = 0
            if s.t - bottom >= sickHours * hour - 0.5 { s.sickAt = max(1, bottom + sickHours * hour) }
        }
        if s.sickAt != 0 {
            if !fine(s) { s.wellAt = 0 } else if s.wellAt == 0 { s.wellAt = now }
        }
        return s
    }
    /// 什麼都不做的話，幾點會開始不及格（給「關掉的這段時間有沒有好起來」用）
    private static func failAt(_ s: State) -> Double {
        var at = s.t + (s.full - hungryAt) * fullHours * hour
        at = min(at, s.t + (dirtyAt * Double(spots) - dirtSum(s)) / Double(spots) * dirtHours * hour)
        if !s.soothed {
            let awake = sleepyAt * tiredHours * hour
            at = min(at, s.nap != 0 ? s.nap + sleepHours * hour + awake : s.t + awake - s.tired * tiredHours * hour)
        }
        return at
    }

    /// 只換「這些數字是幾點算的」，不算中間過的時間。睡著的話，睡著的時刻一起平移（已經睡多久不變）
    static func rebase(_ state: State, now: Double) -> State {
        var s = sane(state, now: now)
        guard now.isFinite else { return s }
        let d = now - s.t
        func move(_ x: Double) -> Double { x != 0 ? max(1, x + d) : 0 }
        s.nap = move(s.nap)
        s.starveAt = move(s.starveAt); s.filthAt = move(s.filthAt); s.sickAt = move(s.sickAt); s.wellAt = move(s.wellAt)
        s.t = now
        return s
    }

    /// 時間走到 now：肚子照比例往下掉，到 0 就停；髒照順序往斑裡填；醒著越來越睏，睡著越睡越不睏。
    /// 時間倒退（手機時間被往回調）當作沒過時間，並把記的時間改成 now。不這樣做的話牠會凍住，直到真實時間追上原本記的那一刻
    static func advance(_ state: State, now: Double) -> State {
        var s = sane(state, now: now)
        guard now.isFinite else { return s }
        let dt = now - s.t
        if !(dt > 0) { return settle(rebase(s, now: now)) }
        s = settle(s)
        // 這段時間裡有沒有好起來：及格撐滿 healMinutes 分鐘，而且撐滿之前沒有因為放太久又不及格
        if s.sickAt != 0 && s.wellAt != 0 {
            let cureAt = s.wellAt + healMinutes * 60e3
            if cureAt <= now && cureAt <= failAt(s) { s.sickAt = 0 }
        }
        // 這段時間裡見底的話，記下是幾點見底的（不是現在）
        if s.full > 1e-9 && s.full - dt / (fullHours * hour) <= 1e-9 { s.starveAt = (s.t + s.full * fullHours * hour).rounded() }
        let had = dirtSum(s), six = Double(spots)
        if had < six - 1e-9 && had + dt / (dirtHours * hour) * six >= six - 1e-9 { s.filthAt = (s.t + (six - had) / six * dirtHours * hour).rounded() }
        var pour = dt / (dirtHours * hour) * Double(spots), dirt = s.dirt
        var i = 0
        while i < spots && pour > 0 {
            let add = min(pour, 1 - dirt[i])
            dirt[i] += add; pour -= add
            i += 1
        }
        var tired = s.tired, nap = s.nap, awake = dt
        if nap != 0 {
            let end = nap + sleepHours * hour
            tired = max(0, tired - max(0, min(now, end) - s.t) / (sleepHours * hour))
            if now >= end { tired = 0; nap = 0; awake = now - max(s.t, end) } else { awake = 0 }
        }
        let full = clamp01(s.full - dt / (fullHours * hour))
        var out = s
        out.full = full <= 1e-9 ? 0 : full
        out.t = now; out.dirt = dirt; out.tired = clamp01(tired + awake / (tiredHours * hour)); out.nap = nap
        return settle(out)
    }

    /// 給畫面和面板看的讀數
    static func read(_ state: State) -> Read {
        let s = sane(state, now: 0)
        let starving = s.full <= 0, hungry = s.full < hungryAt
        let hungerK: Double = hungry && hungryAt > 0 ? 0.5 + 0.5 * (1 - s.full / hungryAt) : 0
        var dirtK = 0.0
        for i in 0..<spots { dirtK += s.dirt[i] / Double(spots) }
        let sleepy = s.tired >= sleepyAt - 1e-9   // 1e-9：剛好 14 小時不要被小數誤差算成還不睏
        let sleepK: Double = sleepy && s.nap == 0 ? 0.5 + 0.5 * min(1, max(0, (s.tired - sleepyAt) / max(1e-6, 1 - sleepyAt))) : 0
        let sick = s.sickAt > 0
        let healK: Double = sick && s.wellAt != 0 ? clamp01((s.t - s.wellAt) / (healMinutes * 60e3)) : 0
        return Read(full: s.full, fullPct: Int((s.full * 100).rounded()), hungry: hungry, starving: starving,
                    label: starving ? "很餓" : (hungry ? "餓" : ""), wants: s.full < eatBelow, hungerK: hungerK,
                    dirt: dirtK, dirtPct: Int((dirtK * 100).rounded()), dirty: dirtK >= dirtyAt - 1e-9,
                    tired: s.tired, tiredPct: Int((s.tired * 100).rounded()), sleepy: sleepy, asleep: s.nap > 0, sleepK: sleepK,
                    sick: sick, healing: sick && s.wellAt > 0, healK: healK, healthPct: sick ? min(99, Int((healK * 100).rounded(.down))) : 100,
                    sickK: sick ? max(0.01, 1 - healK) : 0)
    }

    /// 餵一口。先把時間走到 now 再加；不肯吃（已經夠飽）就原樣回來
    static func feed(_ state: State, now: Double) -> (st: State, ate: Bool) {
        var s = advance(state, now: now)
        if !(s.full < eatBelow) { return (s, false) }
        s.full = clamp01(s.full + bite)
        return (settle(s), true)
    }

    /// 洗掉第 i 塊斑的 amt（剩不到 0.02 直接清掉）；i 是 -1 就整隻洗乾淨。washed 是洗掉多少（整體髒度的比例）
    static func wash(_ state: State, now: Double, spot i: Int, amount: Double) -> (st: State, washed: Double) {
        var s = advance(state, now: now)
        let a = clamp01(num(amount, 1))
        var before = 0.0, after = 0.0
        for j in 0..<spots {
            before += s.dirt[j]
            if i == -1 { s.dirt[j] = 0 }
            else if i == j { s.dirt[j] = max(0, s.dirt[j] - a); if s.dirt[j] < 0.02 { s.dirt[j] = 0 } }
            after += s.dirt[j]
        }
        return (settle(s), (before - after) / Double(spots))
    }

    /// 哄睡：睏了才睡得著
    static func sleep(_ state: State, now: Double) -> (st: State, slept: Bool) {
        var s = advance(state, now: now)
        if s.nap != 0 || !read(s).sleepy { return (s, false) }
        if s.sickAt != 0 { s.soothed = true }
        s.nap = max(1, s.t)
        return (settle(s), true)
    }

    /// 叫醒。woke 本來有沒有在睡
    static func wake(_ state: State, now: Double) -> (st: State, woke: Bool) {
        var s = advance(state, now: now)
        if s.nap == 0 { return (s, false) }
        s.nap = 0
        return (settle(s), true)
    }

    /// 現在是不是生病
    static func isSick(_ state: State) -> Bool { sane(state, now: 0).sickAt > 0 }

    // MARK: - 每日願望

    static let wishes = ["eat", "wash", "sleep", "purr"]

    /// 本地日期，20270105 這種整數；算不出來是 0
    static func dayOf(_ now: Double) -> Int {
        guard now.isFinite else { return 0 }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let c = calendar.dateComponents([.era, .year, .month, .day], from: Date(timeIntervalSince1970: now / 1000))
        guard c.era == 1, let y = c.year, let m = c.month, let d = c.day, y >= 1970, y <= 9999 else { return 0 }
        return y * 10000 + m * 100 + d
    }

    /// 這個願望現在做不做得到。抽「想洗」要有一塊看得清楚的斑（0.3），之後只要還有斑就算
    private static func doable(_ s: State, _ kind: String, drawing: Bool) -> Bool {
        switch kind {
        case "eat": return s.full < eatBelow
        case "wash": return s.dirt.contains { $0 >= (drawing ? 0.3 : 0.05) }
        case "sleep": return s.nap == 0 && s.tired >= sleepyAt - 1e-9
        case "purr": return drawing || s.nap == 0
        default: return false
        }
    }

    /// 網頁的 `x >>> 0`
    private static func u32(_ x: Double) -> UInt32 { x.isFinite && abs(x) < 9e15 ? UInt32(truncatingIfNeeded: Int64(x)) : 0 }

    /// 日期加種子的亂數（同樣的輸入永遠同一個數，跟網頁逐位元相同），0 以上、1 以下
    static func hash01(_ a: Double, _ b: Double) -> Double {
        var x: UInt32 = (u32(a) &* 2654435761) ^ ((u32(b) &+ 1) &* 1597334677)
        x = (x ^ (x >> 16)) &* 2246822507
        x = (x ^ (x >> 13)) &* 3266489909
        return Double(x ^ (x >> 16)) / 4294967296
    }

    /// 換天就抽今天的願望。seed 是寵物的種子；salt 大於 0 是面板的「重抽」（當天也換，盡量換成別種）。changed 有沒有改到願望。
    /// 同一天不重抽。日期倒退只把日期改記成今天，願望和做了沒照舊。生病不抽；舊的那天的願望直接清掉
    static func wishRoll(_ state: State, now: Double, seed: Double, salt: Int = 0) -> (st: State, changed: Bool) {
        var s = advance(state, now: now)
        let day = dayOf(now)
        if day == 0 { return (s, false) }
        let again = salt > 0
        if !s.wish.isEmpty && !again {
            if s.wishDay == day { return (s, false) }
            if s.wishDay > day { s.wishDay = day; return (s, true) }
        }
        if s.sickAt != 0 {
            if s.wish.isEmpty || s.wishDay == day { return (s, false) }
            s.wishDay = 0; s.wish = ""; s.wishDone = false
            return (s, true)
        }
        var pool = wishes.filter { doable(s, $0, drawing: true) }
        if again && pool.count > 1 { pool = pool.filter { $0 != s.wish } }
        if pool.isEmpty { return (s, false) }
        s.wish = pool[min(pool.count - 1, Int(hash01(Double(day), seed + Double(salt) * 7919) * Double(pool.count)))]
        s.wishDay = day; s.wishDone = false
        return (s, true)
    }

    /// 現在泡泡該畫什麼：空字串就是不畫（沒願望、不是今天的、做過了、生病、現在做不到）
    static func wishShow(_ state: State, now: Double) -> String {
        let s = advance(state, now: now)
        return !s.wish.isEmpty && !s.wishDone && s.sickAt == 0 && s.wishDay == dayOf(now) && doable(s, s.wish, drawing: false) ? s.wish : ""
    }

    /// 剛做了一件事（kind）：是不是今天的願望。是的話記成做到了（當天只算一次）。生病時不算
    static func wishHit(_ state: State, now: Double, kind: String) -> (st: State, met: Bool) {
        var s = advance(state, now: now)
        let met = !s.wish.isEmpty && s.wish == kind && !s.wishDone && s.sickAt == 0 && s.wishDay == dayOf(now)
        if met { s.wishDone = true }
        return (s, met)
    }

    /// 生病扣熟度。pet 是哪一隻，tr 是牠現在的熟度（0 到 1）。回新狀態和熟度該是多少。
    /// 呼叫的人要先把 st 存起來（裡面有舊值備份），存成功了才可以把新的 tr 寫回熟度存檔。
    /// 健康、不是生病時記下的那一隻：熟度原樣。扣的量以 0.001 為一格，生病前的熟度是底，最多扣到剩 trFloor
    static func toll(_ state: State, now: Double, pet: String, trust: Double) -> (st: State, tr: Double) {
        var s = advance(state, now: now)
        if s.sickAt == 0 || !trust.isFinite || !petOK(pet) { return (s, trust) }
        let cur = clamp01(trust)
        if s.sickTr < 0 {
            s.sickPet = pet; s.sickTr = cur; s.shed = 0
            if s.trBak[pet] == nil { s.trBak[pet] = cur }
        }
        if s.sickPet != pet { return (s, trust) }
        let days = max(0, s.t - s.sickAt) / (24 * hour), floor = s.sickTr * trFloor
        let due = (min(s.sickTr - floor, s.sickTr * trDrop * days) * 1000 + 1e-6).rounded(.down) / 1000, d = due - s.shed
        if !(d > 1e-9) { return (s, trust) }
        s.shed = due
        return (s, max(cur - d, min(cur, floor)))
    }
}

/// 「現在幾點」的入口。養成的程式一律問它。skip(ms) 把時鐘往後撥（面板快轉）；只能往後，負的、不是數字的不理
final class CareClock {
    private let sys: () -> Double
    private var off = 0.0

    init(sys: @escaping () -> Double = { (Date().timeIntervalSince1970 * 1000).rounded() }) { self.sys = sys }

    func now() -> Double { sys() + off }
    func skip(_ ms: Double) { if ms.isFinite && ms > 0 { off += ms } }
}
