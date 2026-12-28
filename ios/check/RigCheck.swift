import Foundation
#if os(Linux)
// CareSave 用到、Linux 沒有的兩個函式。這支檢查不讀存檔，不會走到
func CFGetTypeID(_ v: NSNumber) -> Int { 0 }
func CFBooleanGetTypeID() -> Int { 1 }
#endif

// 手感沒被動到的證明：同一顆亂數種子、同一套假手指，跑這份身體，把每 0.1 秒的位置和形狀印出來。
// CI 用改之前的 commit 和現在各編一支，兩份輸出要一字不差。-D MIND 時多驗陪伴的表演。
func make() -> SlimeRig {
    var p = SlimeKind.cloud.material.defaults
    SlimeKind.cloud.apply(&p)
    p.rubVary = 0   // 揉完的隨機反應用沒固定種子的亂數（rubvS），開著每次跑都不同，沒辦法比
    let r = SlimeRig(params: p)
    r.labNoSave = true; r.sgId = "cloud"; r.seedRandom(7); r.setup(width: 393, height: 852)
    return r
}
func line(_ r: SlimeRig) -> String {
    let s = r.labShape(), c = r.labCentre
    return "\(c.x) \(c.y) \(s) \(r.breathWave) \(r.deformation)"
}
final class Finger {}
@main struct RigCheck {
    static func main() {
        let dt = 1.0 / 60, id = Finger(), f = ObjectIdentifier(id)
        #if MIND
        // 對照：不演的時候，原本的身體自己跳一下會不會也翻面
        do {
            let r = make(); var flips = 0
            for _ in 0..<480 { r.update(dt) }
            _ = r.careHop()
            for _ in 0..<600 { r.update(dt); if r.labShape().flips > 0 { flips += 1 } }
            print("對照，原本就有的小跳：翻面 \(flips) 格")
        }
        var bad = 0
        func size(_ r: SlimeRig) -> (w: Double, h: Double) {
            let p = r.cloudPuffs
            let x = p.map { $0.x }, y = p.map { $0.y }
            return ((x.max() ?? 0) - (x.min() ?? 0), (y.max() ?? 0) - (y.min() ?? 0))
        }
        for (name, act) in [("listening", CompanionMind.Act.listening), ("thinking", .thinking), ("comfort", .stance(.comfort)), ("quiet", .stance(.quiet)), ("cheer", .stance(.cheer)), ("crisis", .crisis)] {
            let r = make()
            for _ in 0..<480 { r.update(dt) }
            r.mind.ask(act, tint: .blue)
            var hi = 0.0, lo = 9e9, wd = 0.0, flips = 0, nan = 0, at = -1
            for k in 0..<600 { r.update(dt); let s = size(r); hi = max(hi, s.h); lo = min(lo, s.h); wd = max(wd, s.w); if !s.w.isFinite { nan += 1 }; if r.labShape().flips > 0 { flips += 1; if at < 0 { at = k } } }
            if nan > 0 { bad += 1 }
            print("\(name): 鼓包高 \(Int(lo))...\(Int(hi))，寬到 \(Int(wd))，中心 \(r.labCentre)，翻面 \(flips) 格（第一次在 \(at)），壞數字 \(nan)")
        }
        let r = make()
        for _ in 0..<480 { r.update(dt) }
        r.mind.breathe(on: true)
        for _ in 0..<120 { r.update(dt) }
        let a = size(r); r.mind.breathe(hold: true)
        for _ in 0..<250 { r.update(dt) }
        let b = size(r); r.mind.breathe(hold: false)
        for _ in 0..<400 { r.update(dt) }
        let c = size(r)
        print("一起呼吸：寬 \(a.w) → \(b.w) → \(c.w)，高 \(a.h) → \(b.h) → \(c.h)")
        if b.w < a.w * 1.05 || b.h < a.h * 1.05 { print("FAIL 吸氣沒有看得出來變大"); bad += 1 }
        // 星空裡牠讀日記時（keepInView）整隻要留在畫面裡。每顆種子先讓牠自己晃 20 秒，再開，給 3 秒跟上，之後看 90 秒。
        // 沒開的那次是對照：要真的會跑出去，這個檢查才有意義
        func out(_ on: Bool, seeds: Int) -> (worst: Double, share: Double) {
            var worst = 0.0, off = 0, all = 0
            for seed in 1...seeds {
                var p = SlimeKind.cloud.material.defaults
                SlimeKind.cloud.apply(&p)
                p.scene = 0
                let r = SlimeRig(params: p)
                r.labNoSave = true; r.sgId = "cloud"; r.seedRandom(numericCast(seed)); r.setup(width: 393, height: 852)
                for _ in 0..<1200 { r.update(dt) }
                r.keepInView = on
                for _ in 0..<180 { r.update(dt) }
                for _ in 0..<5400 {
                    r.update(dt)
                    var x0 = 1e9, x1 = -1e9
                    for q in r.cloudPuffs { let c = r.toScreen(q.x, q.y), w = q.r * r.labRadius * r.drawZ; x0 = min(x0, c.x - w); x1 = max(x1, c.x + w) }
                    let o = max(0, max(-x0, x1 - 393))
                    worst = max(worst, o); all += 1; if o > 0 { off += 1 }
                }
            }
            return (worst, 100 * Double(off) / Double(all))
        }
        let free = out(false, seeds: 2), kept = out(true, seeds: 10)
        print("星空晃出畫面：平常最多 \(Int(free.worst)) pt、\(Int(free.share))% 的時間；讀日記時最多 \(Int(kept.worst)) pt、\(Int(kept.share))% 的時間")
        if free.worst < 20 { print("FAIL 對照沒有跑出去，這個檢查沒驗到東西"); bad += 1 }
        // 牠突然衝一下的那幾格會多出 2 pt，看不出來，容許 4
        if kept.worst > 4 { print("FAIL 讀日記時牠還是跑出畫面"); bad += 1 }
        // 按下日記的那一刻牠可能正飄在邊上。0.72 秒後書升起、牠縮小，那時還有一截在畫面外的話，縮小後會看到一條直的切口
        var late = 0.0, start = 0.0, slow = 0
        for seed in 1...40 {
            var p = SlimeKind.cloud.material.defaults
            SlimeKind.cloud.apply(&p)
            p.scene = 0
            let r = SlimeRig(params: p)
            r.labNoSave = true; r.sgId = "cloud"; r.seedRandom(numericCast(seed)); r.setup(width: 393, height: 852)
            for _ in 0..<(900 + seed * 97) { r.update(dt) }
            func out() -> Double {
                var x0 = 1e9, x1 = -1e9
                for q in r.cloudPuffs { let c = r.toScreen(q.x, q.y), w = q.r * r.labRadius * r.drawZ; x0 = min(x0, c.x - w); x1 = max(x1, c.x + w) }
                return max(0, max(-x0, x1 - 393))
            }
            start = max(start, out())
            r.keepInView = true
            for _ in 0..<Int(0.72 / dt) { r.update(dt) }
            let o = out(); late = max(late, o); if o > 4 { slow += 1 }
        }
        print("按下日記 0.72 秒後：還在畫面外最多 \(Int(late)) pt（按下去那一刻最多 \(Int(start)) pt），40 次裡有 \(slow) 次超過 4 pt")
        if slow > 0 { print("FAIL 牠縮小的時候還沒整隻回到畫面裡"); bad += 1 }
        print(bad == 0 ? "mind ok" : "mind FAILED \(bad)")
        exit(bad == 0 ? 0 : 1)
        #else
        let r = make()
        var now = 1000.0, x = 0.0, y = 0.0
        for k in 0..<2400 {
            if k == 600 || k == 1200 { let c = r.toScreen(r.labCentre.x, r.labCentre.y); x = c.x + 20; y = c.y - 20; r.touchBegan(f, x: x, y: y, time: now, radius: 26) }
            if k > 1200 && k < 1290 { y -= 2; x += 0.5; r.touchMoved(f, x: x, y: y, predictedX: nil, predictedY: nil, distance: 2.06, radius: 26) }
            if k == 780 || k == 1400 { r.touchEnded(f, time: now) }
            r.update(dt); now += dt
            if k % 6 == 0 { print(k, line(r)) }
        }
        #endif
    }
}
