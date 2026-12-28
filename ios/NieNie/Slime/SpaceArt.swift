import UIKit

/// 星空（多米 2026-12-27：背景換成宇宙；12-28：用畫的很假，換成逼真的圖）。牠飄在裡面，沒有房間、窗台和擺飾（FeelParams.scene 是 0）。
/// 底是一張圖：Resources/space.jpg，fal.ai 的 nano-banana-3 生成，上半是安靜的深空、下半是星雲，照畫面大小裁一次存著。
/// 會閃的星星和流星由 SlimeView 每格擺（drawSpace）
enum SpaceArt {
    /// 圖還沒讀進來之前的底色，從上到下，照圖上那幾個位置的平均色取的。最上面那個也是 SlimeView 的底色和啟動畫面的顏色（LaunchBackground.colorset），改了那邊要跟著改
    static let top: UInt32 = 0x080A0D, mid: UInt32 = 0x151B2C, bottom: UInt32 = 0x3B3C58
    /// 圖比畫面每邊多出這麼多：鏡頭跟著牠動的時候，圖會慢慢跟著移一點，不會露出邊
    static let spare: CGFloat = 16

    struct Rand {
        var s: UInt32
        mutating func next() -> Double {
            s = s &* 1664525 &+ 1013904223
            return Double(s >> 8) / 16777216
        }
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

    /// 照畫面大小裁好的那一張：填滿、置中。讀不到圖就只有底色
    static func sky(size: CGSize) -> UIImage {
        let key = "\(Int(size.width))|\(Int(size.height))"
        if let c = cache, c.key == key { return c.image }
        let f = UIGraphicsImageRendererFormat()
        f.opaque = true
        let photo: UIImage? = Bundle.main.url(forResource: "space", withExtension: "jpg").flatMap { (u: URL) -> UIImage? in UIImage(contentsOfFile: u.path) }
        let image = UIGraphicsImageRenderer(size: size, format: f).image { c in
            if let p = photo, p.size.width > 0, p.size.height > 0 {
                let k: CGFloat = max(size.width / p.size.width, size.height / p.size.height)
                let w: CGFloat = p.size.width * k, h: CGFloat = p.size.height * k
                p.draw(in: CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h))
                return
            }
            let base: [CGColor] = [rgb(top), rgb(mid), rgb(bottom)]
            if let grad = CGGradient(colorsSpace: space, colors: base as CFArray, locations: [0, 0.55, 1]) {
                c.cgContext.drawLinearGradient(grad, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
            }
        }
        cache = (key: key, image: image)
        return image
    }

    /// 會閃的那幾顆放哪裡。只放在圖上暗的那一段，很小，跟圖裡的星星差不多大
    static func twinkles(size: CGSize) -> [Twinkle] {
        let W = Double(size.width), H = Double(size.height)
        var rnd = Rand(s: 7741)
        var list: [Twinkle] = []
        for _ in 0..<9 {
            list.append(Twinkle(x: (0.05 + 0.9 * rnd.next()) * W, y: (0.08 + 0.50 * rnd.next()) * H,
                                r: 0.6 + 0.6 * rnd.next(), speed: 0.7 + 1.5 * rnd.next(), phase: rnd.next() * 6.28))
        }
        return list
    }

    /// 會閃的星星和流星的頭共用的一顆光點：中間白，往外很快淡掉，沒有硬邊
    static func glowImage() -> UIImage {
        if let im = glow { return im }
        let s: CGFloat = 32
        let im = UIGraphicsImageRenderer(size: CGSize(width: s, height: s)).image { c in
            let g = c.cgContext
            blob(g, x: Double(s / 2), y: Double(s / 2), r: Double(s / 2), hex: 0xDCE6FF, alpha: 0.35)
            blob(g, x: Double(s / 2), y: Double(s / 2), r: Double(s / 5), hex: 0xFFFFFF, alpha: 1)
        }
        glow = im
        return im
    }
}
