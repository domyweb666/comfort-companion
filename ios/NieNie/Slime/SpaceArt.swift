import UIKit

/// 星空（多米 2026-12-27：背景換成星空、宇宙，整個畫面都是）。牠飄在裡面，沒有房間、窗台和擺飾（FeelParams.scene 是 0）。
/// 這裡只畫不會動的那一張：底色、銀河、星星、一顆小行星，照畫面大小畫一次存著。會閃的星星和流星由 SlimeView 每格擺（drawSpace）。
/// 位置都是從固定的種子算出來的，每次打開星星都在同一個地方
enum SpaceArt {
    /// 底色從上到下。最上面那個也是 SlimeView 的底色和啟動畫面的顏色（LaunchBackground.colorset），改了那邊要跟著改
    static let top: UInt32 = 0x070B1E, mid: UInt32 = 0x121A3F, bottom: UInt32 = 0x2A2356

    struct Rand {
        var s: UInt32
        mutating func next() -> Double {
            s = s &* 1664525 &+ 1013904223
            return Double(s >> 8) / 16777216
        }
        /// 兩個相加再置中：靠中間的多，兩邊的少
        mutating func mid() -> Double { next() + next() - 1 }
    }

    /// 會閃的星星：位置、半徑、一秒閃幾個弧度、從哪裡開始閃
    struct Twinkle { let x, y, r, speed, phase: Double }

    private static var cache: (key: String, image: UIImage)?
    private static var glow: UIImage?

    private static func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor { UIColor(hex: hex, alpha: a).cgColor }
    private static let space = CGColorSpaceCreateDeviceRGB()

    /// 中間亮、往外淡掉的一團
    private static func blob(_ g: CGContext, x: Double, y: Double, r: Double, hex: UInt32, alpha: Double) {
        let colors: [CGColor] = [rgb(hex, CGFloat(alpha)), rgb(hex, 0)]
        guard let grad = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: [0, 1]) else { return }
        let c = CGPoint(x: x, y: y)
        g.drawRadialGradient(grad, startCenter: c, startRadius: 0, endCenter: c, endRadius: CGFloat(r), options: [])
    }

    /// 銀河從左下斜到右上。k 是 0 到 1，回那條線上的一點
    private static func band(_ k: Double, _ W: Double, _ H: Double) -> (x: Double, y: Double) {
        (x: -0.1 * W + 1.2 * W * k, y: 0.80 * H - 0.62 * H * k)
    }

    static func sky(size: CGSize) -> UIImage {
        let key = "\(Int(size.width))|\(Int(size.height))"
        if let c = cache, c.key == key { return c.image }
        let W = Double(size.width), H = Double(size.height)
        let f = UIGraphicsImageRendererFormat()
        f.opaque = true
        let image = UIGraphicsImageRenderer(size: size, format: f).image { c in
            let g = c.cgContext
            let base: [CGColor] = [rgb(top), rgb(mid), rgb(bottom)]
            if let grad = CGGradient(colorsSpace: space, colors: base as CFArray, locations: [0, 0.55, 1]) {
                g.drawLinearGradient(grad, start: .zero, end: CGPoint(x: 0, y: H), options: [])
            }
            var rnd = Rand(s: 20261227)
            // 銀河：一串淡淡的色塊疊起來
            let tints: [UInt32] = [0x6C5BD6, 0x3E7BD9, 0xC76BB8, 0x4FB3C8, 0x8A6BE0]
            for i in 0..<30 {
                let p = band(rnd.next(), W, H)
                let off = rnd.mid() * 0.10 * H
                let r = (0.14 + 0.20 * rnd.next()) * W
                blob(g, x: p.x + off * 0.46, y: p.y + off * 0.89, r: r, hex: tints[i % tints.count], alpha: 0.045 + 0.05 * rnd.next())
            }
            // 星星：一半散在整個畫面，一半擠在銀河附近。大多很小，幾顆亮的
            let warm: [UInt32] = [0xFFFFFF, 0xFFFFFF, 0xFFFFFF, 0xFFE9C4, 0xCFE0FF]
            for i in 0..<320 {
                var x = rnd.next() * W, y = rnd.next() * H
                if i % 2 == 0 {
                    let p = band(rnd.next(), W, H), off = rnd.mid() * 0.13 * H
                    x = p.x + off * 0.46; y = p.y + off * 0.89
                }
                let k = rnd.next()
                let r = 0.35 + 1.05 * k * k * k
                let a = 0.35 + 0.6 * rnd.next()
                g.setFillColor(rgb(warm[i % warm.count], CGFloat(a)))
                g.fillEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
            }
            for _ in 0..<9 {
                let x = rnd.next() * W, y = rnd.next() * H * 0.92, r = 1.3 + 0.9 * rnd.next()
                blob(g, x: x, y: y, r: r * 6, hex: 0xDCE6FF, alpha: 0.30)
                g.setFillColor(rgb(0xFFFFFF))
                g.fillEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
                g.setStrokeColor(rgb(0xFFFFFF, 0.55))
                g.setLineWidth(0.6)
                g.move(to: CGPoint(x: x - r * 3.2, y: y)); g.addLine(to: CGPoint(x: x + r * 3.2, y: y))
                g.move(to: CGPoint(x: x, y: y - r * 3.2)); g.addLine(to: CGPoint(x: x, y: y + r * 3.2))
                g.strokePath()
            }
            planet(g, x: 0.83 * W, y: 0.65 * H, r: 0.052 * W)
        }
        cache = (key: key, image: image)
        return image
    }

    /// 右下的小行星，帶一圈環。環分兩次畫：後半圈先畫，被星球蓋住；前半圈最後畫，壓在星球上
    private static func planet(_ g: CGContext, x: Double, y: Double, r: Double) {
        let ring = CGRect(x: -2.05 * r, y: -0.46 * r, width: 4.1 * r, height: 0.92 * r)
        g.saveGState()
        g.translateBy(x: CGFloat(x), y: CGFloat(y))
        g.rotate(by: -0.38)
        g.setStrokeColor(rgb(0xE8D8FF, 0.5))
        g.setLineWidth(CGFloat(r * 0.15))
        g.strokeEllipse(in: ring)
        g.saveGState()
        g.addEllipse(in: CGRect(x: -r, y: -r, width: 2 * r, height: 2 * r))
        g.clip()
        let body: [CGColor] = [rgb(0xF6C6AE), rgb(0xC08ACB), rgb(0x6E58B5)]
        if let grad = CGGradient(colorsSpace: space, colors: body as CFArray, locations: [0, 0.55, 1]) {
            g.drawLinearGradient(grad, start: CGPoint(x: -r, y: -r), end: CGPoint(x: r, y: r), options: [])
        }
        blob(g, x: r * 0.75, y: r * 0.75, r: r * 1.5, hex: 0x1A1440, alpha: 0.55)   // 背光的那一邊
        g.restoreGState()
        g.clip(to: CGRect(x: -3 * r, y: 0, width: 6 * r, height: 2 * r))
        g.strokeEllipse(in: ring)
        g.restoreGState()
    }

    /// 會閃的那幾顆放哪裡。避開最上面的標題列和最下面的按鈕
    static func twinkles(size: CGSize) -> [Twinkle] {
        let W = Double(size.width), H = Double(size.height)
        var rnd = Rand(s: 7741)
        var list: [Twinkle] = []
        for _ in 0..<14 {
            list.append(Twinkle(x: (0.05 + 0.9 * rnd.next()) * W, y: (0.10 + 0.72 * rnd.next()) * H,
                                r: 1.1 + 1.1 * rnd.next(), speed: 0.7 + 1.5 * rnd.next(), phase: rnd.next() * 6.28))
        }
        return list
    }

    /// 會閃的星星和流星的頭共用的一顆光點：中間白、外面一圈淡淡的光
    static func glowImage() -> UIImage {
        if let im = glow { return im }
        let s: CGFloat = 32
        let im = UIGraphicsImageRenderer(size: CGSize(width: s, height: s)).image { c in
            let g = c.cgContext
            blob(g, x: Double(s / 2), y: Double(s / 2), r: Double(s / 2), hex: 0xDCE6FF, alpha: 0.55)
            g.setFillColor(rgb(0xFFFFFF))
            g.fillEllipse(in: CGRect(x: s / 2 - 3, y: s / 2 - 3, width: 6, height: 6))
        }
        glow = im
        return im
    }
}
