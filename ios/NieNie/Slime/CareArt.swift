import UIKit

/// 盤子、盤子左邊的餓圖示、草莓（網頁 CAREFX.draw、foodBerry）。蓋在身體和碗上面。
/// 整層用世界座標畫，鏡頭的平移縮放放在最外面那層的 transform 上。呼叫的人（SlimeView.redraw）已經關掉隱含動畫。
final class CareArt {
    let layer = CALayer()
    private let plateShadow = CAShapeLayer(), plate = CAShapeLayer(), plateInner = CAShapeLayer()
    private let icon = CALayer(), iconDisc = CAShapeLayer(), iconBowl = CAShapeLayer()
    private let contact = CAShapeLayer()
    private let berry = CALayer()
    private let hearts = [CAShapeLayer(), CAShapeLayer(), CAShapeLayer()]   // 熟度第四段撒嬌
    private var builtR = -1.0
    private let wish = CareWishArt()   // 頭上的願望泡泡

    private static func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor { UIColor(hex: hex, alpha: a).cgColor }
    private static let shade = UIColor(red: 120 / 255, green: 70 / 255, blue: 40 / 255, alpha: 1)

    init() {
        layer.anchorPoint = .zero
        layer.position = .zero
        layer.zPosition = 4.5
        layer.isHidden = true
        plateShadow.fillColor = Self.shade.withAlphaComponent(0.16).cgColor
        plate.fillColor = Self.rgb(0xFBF6EE); plate.strokeColor = Self.rgb(0xD8C7B0); plate.lineWidth = 1.5
        plateInner.fillColor = Self.rgb(0xEFE5D6)
        iconDisc.path = CGPath(ellipseIn: CGRect(x: -12, y: -12, width: 24, height: 24), transform: nil)
        iconDisc.lineWidth = 1.5
        let bowl = CGMutablePath()
        bowl.addArc(center: CGPoint(x: 0, y: -0.5), radius: 6.2, startAngle: 0, endAngle: .pi, clockwise: false)   // y 往下：0 到 π 是下半圓
        bowl.closeSubpath()
        bowl.addRect(CGRect(x: -2.6, y: 5, width: 5.2, height: 1.6))
        iconBowl.path = bowl
        icon.addSublayer(iconDisc); icon.addSublayer(iconBowl)
        contact.fillColor = Self.shade.withAlphaComponent(0.2).cgColor
        contact.path = CGPath(ellipseIn: CGRect(x: -CareLayer.rad * 0.9, y: -CareLayer.rad * 0.22, width: CareLayer.rad * 1.8, height: CareLayer.rad * 0.44), transform: nil)
        berry.contents = Self.berryImage()
        berry.bounds = CGRect(x: 0, y: 0, width: CareLayer.rad * 3, height: CareLayer.rad * 3)
        for l in [plateShadow, plate, plateInner, icon, contact, berry] as [CALayer] { layer.addSublayer(l) }
        for h in hearts {
            h.fillColor = Self.rgb(0xFF6F91); h.strokeColor = Self.rgb(0xFFFFFF); h.lineWidth = 2; h.lineJoin = .round; h.isHidden = true
            layer.addSublayer(h)
        }
        layer.addSublayer(wish.layer)   // 最上面
    }

    /// 草莓畫一次，半徑 CareLayer.rad，四周留半個半徑給葉子
    private static func berryImage() -> CGImage? {
        let r = CGFloat(CareLayer.rad)
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 3
        let img = UIGraphicsImageRenderer(size: CGSize(width: r * 3, height: r * 3), format: fmt).image { ctx in
            let g = ctx.cgContext
            g.translateBy(x: r * 1.5, y: r * 1.5)
            let body = CGMutablePath()
            body.move(to: CGPoint(x: 0, y: r))
            body.addCurve(to: CGPoint(x: 0, y: -r * 0.72), control1: CGPoint(x: -r * 1.25, y: r * 0.35), control2: CGPoint(x: -r * 1.05, y: -r * 0.95))
            body.addCurve(to: CGPoint(x: 0, y: r), control1: CGPoint(x: r * 1.05, y: -r * 0.95), control2: CGPoint(x: r * 1.25, y: r * 0.35))
            body.closeSubpath()
            g.saveGState()
            g.addPath(body); g.clip()
            if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [Self.rgb(0xFF9A8A), Self.rgb(0xEE5B55), Self.rgb(0xC93F45)] as CFArray, locations: [0, 0.55, 1]) {
                g.drawRadialGradient(grad, startCenter: CGPoint(x: -r * 0.3, y: -r * 0.35), startRadius: r * 0.1,
                                     endCenter: .zero, endRadius: r * 1.05, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            }
            g.restoreGState()
            // 亮點
            g.saveGState()
            g.translateBy(x: -r * 0.36, y: -r * 0.22); g.rotate(by: -0.6)
            g.setFillColor(UIColor(white: 1, alpha: 0.75).cgColor)
            g.fillEllipse(in: CGRect(x: -r * 0.2, y: -r * 0.12, width: r * 0.4, height: r * 0.24))
            g.restoreGState()
            // 籽
            g.setFillColor(Self.rgb(0xFFE9B8))
            let seeds: [(CGFloat, CGFloat)] = [(0.28, 0.05), (-0.05, 0.38), (0.38, 0.42), (-0.42, 0.22)]
            for (x, y) in seeds { g.fillEllipse(in: CGRect(x: x * r - r * 0.06, y: y * r - r * 0.09, width: r * 0.12, height: r * 0.18)) }
            // 葉子
            let leaf = CGMutablePath()
            leaf.addLines(between: [CGPoint(x: 0, y: -r * 0.62), CGPoint(x: -r * 0.55, y: -r * 0.98), CGPoint(x: -r * 0.12, y: -r * 0.84),
                                    CGPoint(x: 0, y: -r * 1.2), CGPoint(x: r * 0.12, y: -r * 0.84), CGPoint(x: r * 0.55, y: -r * 0.98)])
            leaf.closeSubpath()
            g.setFillColor(Self.rgb(0x6FA85A))
            g.addPath(leaf); g.fillPath()
        }
        return img.cgImage
    }

    private func placeBerry(_ x: Double, _ y: Double, scale: Double, alpha: Double, rot: Double) {
        berry.isHidden = false
        berry.position = CGPoint(x: x, y: y)
        berry.setAffineTransform(CGAffineTransform(rotationAngle: rot).scaledBy(x: scale, y: scale))
        berry.opacity = Float(alpha)
    }

    /// 頭上三顆小愛心（網頁 famDraw），2.2 秒
    private func drawHearts(_ rig: SlimeRig, _ care: CareLayer) {
        let u = rig.careNow - care.heartT
        var top = 1e9
        for p in rig.boundaryPoints() { top = min(top, p.y) }
        let R = rig.R, x = rig.careCentre?.x
        let spec: [(d: Double, dx: Double, r: Double)] = [(0, -0.24, 11), (0.3, 0.3, 8), (0.65, 0.04, 9.5)]
        for (h, s) in zip(hearts, spec) {
            let q = (u - s.d) / 1.5
            guard u >= 0, u < 2.2, q > 0, q < 1, let x else { h.isHidden = true; continue }
            let hx: Double = x + s.dx * R + sin(q * 6) * 4, hy: Double = top - 12 - q * R * 0.6, r: Double = s.r * min(1, q * 5)
            let path = CGMutablePath()
            path.move(to: CGPoint(x: hx, y: hy + r))
            path.addCurve(to: CGPoint(x: hx, y: hy - r * 0.4), control1: CGPoint(x: hx - r * 1.6, y: hy - r * 0.1), control2: CGPoint(x: hx - r * 0.9, y: hy - r * 1.25))
            path.addCurve(to: CGPoint(x: hx, y: hy + r), control1: CGPoint(x: hx + r * 0.9, y: hy - r * 1.25), control2: CGPoint(x: hx + r * 1.6, y: hy - r * 0.1))
            h.isHidden = false
            h.path = path
            h.opacity = Float(min(1, (1 - q) * 2.5))
        }
    }

    func update(_ rig: SlimeRig, top: Double) {
        guard let care = rig.care, care.isLive(rig), let g = rig.sillG else { layer.isHidden = true; return }
        layer.isHidden = false
        let z = rig.camZ, v = rig.viewV
        layer.setAffineTransform(CGAffineTransform(a: z, b: 0, c: 0, d: z, tx: v.x - z * rig.camX, ty: v.y - z * rig.camY))
        let p = care.tray(rig, g), R = rig.R, rad = CareLayer.rad
        // 盤子
        if R != builtR {
            builtR = R
            func oval(_ dy: Double, _ rx: Double, _ ry: Double) -> CGPath { CGPath(ellipseIn: CGRect(x: -rx, y: dy - ry, width: rx * 2, height: ry * 2), transform: nil) }
            plateShadow.path = oval(7, R * 0.4, R * 0.075)
            plate.path = oval(0, R * 0.38, R * 0.085)
            plateInner.path = oval(1, R * 0.25, R * 0.048)
        }
        for l in [plateShadow, plate, plateInner] { l.position = CGPoint(x: p.x, y: p.y) }
        // 餓圖示：盤子左邊一個小圓牌，裡面一個空碗。餓了亮起來、慢慢一脹一縮；不餓只剩淡淡的框
        let on = care.icon, k: Double = on ? 1 + 0.07 * sin(care.now * 3.2) : 1
        icon.position = CGPoint(x: p.x - R * 0.62, y: p.y - 2)
        icon.setAffineTransform(CGAffineTransform(scaleX: k, y: k))
        icon.opacity = on ? 1 : 0.28
        iconDisc.fillColor = on ? Self.rgb(0xE2764F) : UIColor(white: 1, alpha: 0.6).cgColor
        iconDisc.strokeColor = on ? Self.rgb(0xB9552F) : Self.rgb(0xB9A58D)
        iconBowl.fillColor = on ? Self.rgb(0xFFFFFF) : Self.rgb(0xB9A58D)
        drawHearts(rig, care)
        wish.update(rig, care, top: top)
        // 食物
        let it = care.food, u = care.now - it.t0
        contact.isHidden = true
        switch it.st {
        case .tray:
            placeBerry(p.x, p.y - rad, scale: 1, alpha: min(1, max(0, u / 0.25)), rot: 0)
        case .eat:
            let e = max(0, min(1, u / 0.35))
            placeBerry(it.x, it.y, scale: 1 - 0.75 * e, alpha: 1 - 0.5 * e, rot: it.rot)
        case .gone:
            berry.isHidden = true
        case .held, .fall, .rest, .sniff, .flick, .back:
            if it.st == .rest || it.st == .sniff {
                contact.isHidden = false
                contact.position = CGPoint(x: it.x, y: g.fl + 1)
            }
            placeBerry(it.x, it.y, scale: it.st == .held ? 1.12 : 1, alpha: 1, rot: it.rot)
        }
    }
}

/// 頭上的願望泡泡（網頁 wishBubble、wishIcon、wishPlace、wishPop、wishDraw）。世界座標，掛在 CareArt 最上面。
/// 泡泡和裡面的圖示四種各畫一張圖存著；尾巴兩顆小圓、啵掉的短線是向量。畫在身體外面，不碰身體的點
final class CareWishArt {
    let layer = CALayer()
    private let bubble = CALayer(), burst = CAShapeLayer()
    private let tail = [CAShapeLayer(), CAShapeLayer()]
    private var images: [String: CGImage] = [:]
    private var shown = ""

    /// 網頁的 WISHK：泡泡半徑、往旁邊放多遠（R）
    private static let r = 24.0, dx = 0.66, side = 60.0
    private static let ink = UIColor(hex: 0x5A3A2E).cgColor, paper = UIColor(hex: 0xFFFAF3).cgColor

    init() {
        bubble.bounds = CGRect(x: 0, y: 0, width: Self.side, height: Self.side)
        for t in tail { t.fillColor = Self.paper; t.strokeColor = Self.ink; t.lineWidth = 2.6; layer.addSublayer(t) }
        layer.addSublayer(bubble)
        burst.fillColor = nil; burst.strokeColor = Self.ink; burst.lineWidth = 2.6; burst.lineCap = .round
        layer.addSublayer(burst)
        hide()
    }

    private func hide() {
        bubble.isHidden = true; burst.isHidden = true
        for t in tail { t.isHidden = true }
    }

    /// 泡泡放哪：頭頂右上方（右邊放不下就左上方）；上面頂到按鈕列就往下壓、同時往旁邊讓開眼睛。回世界座標，tail 是尾巴指向哪裡（被壓到頭頂以下時不畫）
    private func place(_ rig: SlimeRig, _ xc: Double, top limit: Double) -> (x: Double, y: Double, tail: (x: Double, y: Double)?) {
        var top = 1e9
        for p in rig.boundaryPoints() { top = min(top, p.y) }
        let v = rig.viewV, z = rig.camZ, m = Self.r + 5, R = rig.R, W = v.x * 2
        func sx(_ x: Double) -> Double { (x - rig.camX) * z + v.x }
        func wx(_ x: Double) -> Double { (x - v.x) / z + rig.camX }
        let lim = wx(0) + m / z, lim2 = wx(W) - m / z, minY = (limit + m - v.y) / z + rig.camY
        var side: Double = sx(xc + R * Self.dx) + m > W ? -1 : 1
        var x = xc + side * R * Self.dx, y = top - Self.r * 0.55
        if y < minY {
            y = minY; x = xc + side * R * 1.02
            if sx(x) + side * m > W || sx(x) + side * m < 0 { side = -side; x = xc + side * R * 1.02 }
        }
        let at: (x: Double, y: Double)? = y > top ? nil : (xc + side * R * 0.42, top + R * 0.2)
        return (max(lim, min(lim2, x)), y + sin(rig.careNow * 2.1) * 2, at)
    }

    func update(_ rig: SlimeRig, _ care: CareLayer, top: Double) {
        hide()
        let u = rig.careNow - care.wishPopT, popping = u >= 0 && u < CareLayer.wishPop
        let a = care.wishA, kind = care.wishKind
        guard !kind.isEmpty, popping || a > 0.02, let c = rig.careCentre else { return }
        if shown != kind {
            if images[kind] == nil { images[kind] = Self.image(kind) }
            bubble.contents = images[kind]; shown = kind
        }
        let p = place(rig, c.x, top: top), r = Self.r
        func show(_ alpha: Double, _ scale: Double) {
            bubble.isHidden = false
            bubble.position = CGPoint(x: p.x, y: p.y)
            bubble.setAffineTransform(CGAffineTransform(scaleX: scale, y: scale))
            bubble.opacity = Float(alpha)
        }
        if popping {   // 啵：泡泡脹大變淡，四周噴幾道短線
            let e = u / CareLayer.wishPop
            if e < 0.55 { show(1 - e / 0.55, 1 + 0.8 * e) }
            let path = CGMutablePath()
            for i in 0..<8 {
                let w = Double(i) * .pi / 4 + 0.4, d = r * (1.05 + 0.7 * e), d2 = d + 9 * (1 - e)
                path.move(to: CGPoint(x: p.x + cos(w) * d, y: p.y + sin(w) * d))
                path.addLine(to: CGPoint(x: p.x + cos(w) * d2, y: p.y + sin(w) * d2))
            }
            burst.isHidden = false; burst.path = path; burst.opacity = Float(1 - e * e)
            return
        }
        let s = 0.7 + 0.3 * a
        show(a, s)
        guard let at = p.tail else { return }
        let dot: [(q: Double, r: Double)] = [(0.3, 0.2), (0.62, 0.11)]
        for (l, k) in zip(tail, dot) {
            var d = hypot(at.x - p.x, at.y - p.y)
            if d == 0 { d = 1 }
            let m = r * s + d * k.q * 0.4, rr = r * k.r * s
            let x = p.x + (at.x - p.x) / d * m, y = p.y + (at.y - p.y) / d * m
            l.isHidden = false
            l.path = CGPath(ellipseIn: CGRect(x: x - rr, y: y - rr, width: 2 * rr, height: 2 * rr), transform: nil)
            l.opacity = Float(a)
        }
    }

    /// 泡泡加圖示，原點在泡泡中心
    private static func image(_ kind: String) -> CGImage? {
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 6
        let img = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: fmt).image { ctx in
            let g = ctx.cgContext
            g.translateBy(x: side / 2, y: side / 2)
            g.setFillColor(paper); g.setStrokeColor(ink); g.setLineWidth(2.6)
            g.addEllipse(in: CGRect(x: -r, y: -r, width: 2 * r, height: 2 * r))
            g.drawPath(using: .fillStroke)
            icon(g, kind)
        }
        return img.cgImage
    }

    /// 四個圖示：平塗、粗描邊，畫在半徑 24 的泡泡裡
    private static func icon(_ g: CGContext, _ kind: String) {
        func color(_ hex: UInt32) -> CGColor { UIColor(hex: hex).cgColor }
        func pt(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y) }
        g.setLineJoin(.round); g.setLineCap(.round); g.setStrokeColor(ink); g.setLineWidth(2.4)
        func paint(_ path: CGPath, _ c: UInt32) {
            g.addPath(path); g.setFillColor(color(c)); g.drawPath(using: .fillStroke)
        }
        func oval(_ x: Double, _ y: Double, _ rx: Double, _ ry: Double) -> CGPath {
            CGPath(ellipseIn: CGRect(x: x - rx, y: y - ry, width: 2 * rx, height: 2 * ry), transform: nil)
        }
        /// 網頁的 arc：角度往正的方向走（y 往下時是順時針）
        func arc(_ x: Double, _ y: Double, _ radius: Double, _ a0: Double, _ a1: Double) {
            g.addArc(center: pt(x, y), radius: radius, startAngle: a0, endAngle: a1, clockwise: false)
        }
        switch kind {
        case "eat":
            let body = CGMutablePath()
            body.move(to: pt(0, 13))
            body.addCurve(to: pt(0, -7), control1: pt(-16, 4), control2: pt(-13, -12))
            body.addCurve(to: pt(0, 13), control1: pt(13, -12), control2: pt(16, 4))
            paint(body, 0xEE5B55)
            let leaf = CGMutablePath()
            leaf.addLines(between: [pt(0, -5), pt(-9, -11), pt(-2, -10), pt(0, -15), pt(2, -10), pt(9, -11)])
            leaf.closeSubpath()
            paint(leaf, 0x7FB866)
            g.setFillColor(color(0xFFE9B8))
            for (x, y) in [(-5.0, -1.0), (4.0, 1.0), (-1.0, 6.0)] { g.fillEllipse(in: CGRect(x: x - 1.2, y: y - 1.8, width: 2.4, height: 3.6)) }
        case "wash":
            g.saveGState()
            g.rotate(by: -0.18)
            paint(CGPath(roundedRect: CGRect(x: -13, y: 0, width: 24, height: 13), cornerWidth: 6, cornerHeight: 6, transform: nil), 0xFFB8CC)
            g.restoreGState()
            paint(oval(-6, -6, 6.5, 6.5), 0xCDEEFF)
            paint(oval(6, -9, 4.5, 4.5), 0xCDEEFF)
            paint(oval(10, 0, 3, 3), 0xCDEEFF)
            g.setStrokeColor(color(0xFFFFFF)); g.setLineWidth(1.6)
            arc(-6, -6, 3.4, 3.4, 4.6)
            g.strokePath()
        case "sleep":
            let moon = CGMutablePath()
            moon.addArc(center: pt(-2, 1), radius: 13, startAngle: 0.5, endAngle: 4.9, clockwise: false)
            moon.addCurve(to: pt(9.4, 7.2), control1: pt(-7, -4), control2: pt(-2, 10))
            moon.closeSubpath()
            paint(moon, 0xFFD45C)
            let star = CGMutablePath()
            star.addLines(between: (0..<8).map { i -> CGPoint in
                let a = Double(i) * .pi / 4, q: Double = i % 2 == 1 ? 2 : 6
                return pt(9 + q * cos(a), -8 + q * sin(a))
            })
            star.closeSubpath()
            g.setLineWidth(1.8)
            paint(star, 0xFFD45C)
        case "purr":   // 一隻手加兩道摸過去的弧線
            let skin = color(0xFFD2A8)
            g.saveGState()
            g.translateBy(x: 2, y: 1); g.rotate(by: -0.35)
            let fingers: [(Double, Double, Double, Double)] = [(-5, 3, -6, -9), (0, 3, 0, -11), (5, 3, 6, -8), (-5, 7, -11, 0)]
            for (w, c) in [(9.6, ink), (5.4, skin)] {
                g.setStrokeColor(c); g.setLineWidth(w)
                for f in fingers { g.move(to: pt(f.0, f.1)); g.addLine(to: pt(f.2, f.3)); g.strokePath() }
                g.setLineWidth(w > 5.6 ? w - 5.6 : w)   // 網頁設負的寬度會被忽略，沿用前一個
                g.addPath(oval(0, 5, 7, 7)); g.strokePath()
            }
            g.setFillColor(skin); g.fillEllipse(in: CGRect(x: -6.4, y: -1.4, width: 12.8, height: 12.8))
            g.restoreGState()
            g.setStrokeColor(ink); g.setLineWidth(2.2)
            for q in [15.0, 19.5] { arc(1, 0, q, 2.75, 3.55); g.strokePath() }
        default:
            break
        }
    }
}

/// 身上的髒斑（網頁 CAREFX.paint）：整隻蒙一層灰、6 塊斑、洗乾淨那一刻的白光。掛在 litGroup 裡，跟著身體的外框裁切，蓋在果凍皮上面、腮紅和眼睛下面。座標是畫面點
final class CareDirtArt {
    let layer = CALayer()
    private let flash = CAGradientLayer(), dull = CAShapeLayer()
    private let blobs: [[CAGradientLayer]] = (0..<Care.spots).map { _ in [CAGradientLayer(), CAGradientLayer(), CAGradientLayer()] }
    private let dots: [CAShapeLayer] = (0..<Care.spots).map { _ in CAShapeLayer() }

    private static func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: Double) -> CGColor {
        UIColor(red: r / 255, green: g / 255, blue: b / 255, alpha: CGFloat(a)).cgColor
    }

    init() {
        layer.isHidden = true
        for l in [flash] + blobs.flatMap({ $0 }) {
            l.type = .radial; l.startPoint = CGPoint(x: 0.5, y: 0.5); l.endPoint = CGPoint(x: 1, y: 1); l.locations = [0, 0.55, 1]
        }
        layer.addSublayer(flash)
        layer.addSublayer(dull)
        for k in 0..<Care.spots {
            for l in blobs[k] { layer.addSublayer(l) }
            layer.addSublayer(dots[k])
        }
    }

    private func soft(_ l: CAGradientLayer, _ x: Double, _ y: Double, _ r: Double, _ c: (CGFloat, CGFloat, CGFloat), _ a: Double) {
        l.isHidden = false
        l.bounds = CGRect(x: 0, y: 0, width: 2 * r, height: 2 * r)
        l.position = CGPoint(x: x, y: y)
        l.colors = [Self.color(c.0, c.1, c.2, a), Self.color(c.0, c.1, c.2, a * 0.5), Self.color(c.0, c.1, c.2, 0)]
    }

    func update(_ rig: SlimeRig, body: CGPath, z: Double) {
        guard let care = rig.care, care.isLive(rig), care.dirtPts.count == care.dirt.count, let c = rig.careCentre else { layer.isHidden = true; return }
        let d = care.dirt, u = rig.careNow - care.cleanT
        let shine: Double = u >= 0 && u < CareLayer.flashT ? sin(.pi * u / CareLayer.flashT) : 0
        if shine == 0 && !d.contains(where: { $0 >= 0.05 }) { layer.isHidden = true; return }
        layer.isHidden = false
        let R = rig.R
        if shine > 0 {
            let p = rig.toScreen(c.x - R * 0.15, c.y - R * 0.2)
            soft(flash, p.x, p.y, R * 1.5 * z, (255, 255, 255), 0.6 * shine)
        } else { flash.isHidden = true }
        // 整隻蒙一層灰灰的：越髒越暗，洗掉就亮回來
        var sum = 0.0
        for v in d { sum += v }
        dull.path = body
        dull.fillColor = Self.color(104, 92, 78, 0.16 * sum / Double(d.count))
        for k in 0..<Care.spots {
            let v = d[k], p = care.dirtPts[k]
            guard v >= 0.05, p.allSatisfy({ $0 < rig.N }) else {
                for l in blobs[k] { l.isHidden = true }
                dots[k].isHidden = true
                continue
            }
            let at = p.map { i -> (x: Double, y: Double) in let q = rig.careParticle(i); return rig.toScreen(q.x, q.y) }
            let r: Double = R * CareLayer.spotR * (0.8 + 0.2 * v) * z
            soft(blobs[k][0], at[0].x, at[0].y, r, (118, 88, 56), 0.85 * v)
            soft(blobs[k][1], at[1].x, at[1].y, r * 0.66, (118, 88, 56), 0.7 * v)
            soft(blobs[k][2], at[2].x, at[2].y, r * 0.5, (118, 88, 56), 0.7 * v)
            let path = CGMutablePath()
            let spec: [(i: Int, j: Int, q: Double, w: Double)] = [(0, 1, 0.45, 0.2), (0, 2, 0.7, 0.14), (1, 2, 0.3, 0.17), (0, 1, 1.25, 0.11)]
            for s in spec {
                let x: Double = at[s.i].x + (at[s.j].x - at[s.i].x) * s.q
                let y: Double = at[s.i].y + (at[s.j].y - at[s.i].y) * s.q
                let rr: Double = r * s.w
                path.addEllipse(in: CGRect(x: x - rr, y: y - rr, width: 2 * rr, height: 2 * rr))
            }
            dots[k].isHidden = false
            dots[k].path = path
            dots[k].fillColor = Self.color(88, 62, 38, 0.55 * v)
        }
    }
}
