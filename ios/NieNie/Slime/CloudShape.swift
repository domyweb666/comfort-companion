import Foundation

/// 雲朵的靜止輪廓、鼓包和臉的數字（網頁 `prototype/web/cloud.js`，同一組數字、同一個亂數順序）。只准用 Foundation。
/// 座標單位是 R（身體半徑），y 向下。改雲的長相只要改 puffs、floor 和 Look；身體物理、大腦、手勢都不在這裡。
struct CloudShape {
    struct Puff { let x, y, r: Double; let base: Bool }

    /// 網頁 Cloud.LOOK：腮紅、偽足換成鼓包時的高度倍數和寬度、心情色混進多少、上緣凹凸加強多少
    enum Look {
        static let blush = (r: 242.0, g: 176.0, b: 178.0)
        static let podAmp = 0.28, podSig = 0.36, mood = 0.2, crisp = 0.4
    }

    /// 前五個是看得到的鼓包（上緣，大小不同、不對稱）；後兩個是墊在下面的底，讓下緣圓滑偏平
    private static let source: [Puff] = [
        Puff(x: -0.90, y: 0.24, r: 0.33, base: false),
        Puff(x: -0.56, y: -0.20, r: 0.40, base: false),
        Puff(x: 0.08, y: -0.50, r: 0.53, base: false),
        Puff(x: 0.66, y: -0.12, r: 0.37, base: false),
        Puff(x: 0.93, y: 0.28, r: 0.30, base: false),
        Puff(x: -0.36, y: 0.22, r: 0.46, base: true),
        Puff(x: 0.36, y: 0.22, r: 0.46, base: true),
    ]
    private static let floor = 0.60
    private static let n = 720

    let puffs: [Puff]
    private let tab: [Double]   // 每半度一格的半徑，已經乘好面積倍數

    init(seed: Int) {
        var x = seed * 9301 + 49297
        func rnd() -> Double { x = (x * 9301 + 49297) % 233280; return Double(x) / 233280 }
        let flip: Double = seed % 2 != 0 ? 1 : -1   // 種子單雙決定大鼓包在哪一邊，其餘只微微變
        var ps: [Puff] = []
        for p in Self.source {
            if p.base { ps.append(Puff(x: flip * p.x, y: p.y, r: p.r, base: true)); continue }
            let dy: Double = (rnd() - 0.5) * 0.05   // 先抽 y 再抽 r，順序跟網頁一樣
            let kr: Double = 0.97 + 0.06 * rnd()
            ps.append(Puff(x: flip * p.x, y: p.y + dy, r: p.r * kr, base: false))
        }
        let n = Self.n
        var raw = [Double](repeating: 0, count: n), out = raw
        for i in 0..<n {
            let a: Double = Double(i) / Double(n) * 2 * Double.pi, c = cos(a), s = sin(a)
            var best = 0.3
            for p in ps {
                let b: Double = c * p.x + s * p.y
                let q: Double = b * b - (p.x * p.x + p.y * p.y - p.r * p.r)
                if q > 0 { best = max(best, b + q.squareRoot()) }
            }
            raw[i] = s > 0 ? min(best, Self.floor / s) : best
        }
        // 角度上磨圓一點：鼓包之間的凹不要變成尖角，外圈粒子才不會打架；上緣再把凹凸加強（crisp），因為物理和遮罩的模糊會吃掉一些
        var area = 0.0
        for i in 0..<n {
            var v = 0.0, w = 0.0, u = 0.0, z = 0.0
            for k in -14...14 { let g = exp(-Double(k * k) / 50); v += g * raw[(i + k + n) % n]; w += g }
            v /= w
            for k in stride(from: -60, through: 60, by: 2) { let g = exp(-Double(k * k) / 1600); u += g * raw[(i + k + n) % n]; z += g }
            let up: Bool = sin(Double(i) / Double(n) * 2 * Double.pi) < 0.15
            out[i] = v + (up ? Look.crisp * (v - u / z) : 0)
            area += out[i] * out[i]
        }
        let k: Double = 0.98 / (area / Double(n)).squareRoot()   // 面積對齊原本的史萊姆，手感才不會因為換外形變大變小
        puffs = ps.map { Puff(x: $0.x * k, y: $0.y * k, r: $0.r * k, base: $0.base) }
        tab = out.map { $0 * k }
    }

    /// 角度 a 的半徑（R）
    func r(_ a: Double) -> Double {
        let n = Self.n
        var u: Double = (a / (2 * Double.pi) * Double(n)).truncatingRemainder(dividingBy: Double(n))
        if u < 0 { u += Double(n) }
        let i = Int(u), f: Double = u - Double(i)
        return tab[i % n] * (1 - f) + tab[(i + 1) % n] * f
    }
}

/// 雲朵的六種樣子（多米 2026-12-30：先都做進來，在手機上換著看再決定）。只差在怎麼上色，外框、物理、手感都一樣。
/// rawValue 就是著色器的 look，順序要跟 ios/tools/cloud_looks.py 一樣
enum CloudLook: Int, CaseIterable, Identifiable {
    case mochi, mist, lamp, book, dusk, paper
    var id: Int { rawValue }
    var name: String {
        switch self {
        case .mochi: return "麻糬"
        case .mist: return "雲霧"
        case .lamp: return "夜燈"
        case .book: return "繪本"
        case .dusk: return "晚霞"
        case .paper: return "紙雕"
        }
    }
    static let key = "cloud.look"
    /// 沒選過就是夜燈
    static var saved: CloudLook {
        guard let n = UserDefaults.standard.object(forKey: key) as? NSNumber else {
            // 啟動參數（截圖用的 -cloud.look 3）讀進來是字串
            return CloudLook(rawValue: Int(UserDefaults.standard.string(forKey: key) ?? "") ?? -1) ?? .lamp
        }
        return CloudLook(rawValue: n.intValue) ?? .lamp
    }
}
