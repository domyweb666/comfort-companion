import Foundation

/// 養成存檔（網頁 `care-save.js`，逐行照搬）。用自己的一格 `nienie.care`，絕不讀寫 `nienie.imp`、`nienie.brain` 等現有的 key。
/// 壞掉的原文留一份在 `nienie.care.bad`（只留最近一份），不直接清掉。存檔內容不印到 log。
///
/// 存的樣子（版本 1，跟網頁同一串字）：`{"v":1,"full":0.333333,"t":1800000000000,"on":1,"dirt":[1,0.5,0,0,0,0],"tired":0.4,"nap":0}`
/// full 肚子 0 到 1；t 這些數字是幾點算的（毫秒）；on 養成總開關；dirt 身上每一塊斑 0 到 1；tired 睏 0 到 1；nap 幾點睡著的（0 是醒著）。
/// 舊存檔沒有 dirt、tired、nap：當作乾淨、不睏、醒著，版本號不變。
/// 健康那幾格（starveAt、filthAt、sickAt、wellAt、soothed、sickPet、sickTr、shed、trBak，意思見 `Care.State`）沒有的話當作健康。
/// wishDay、wish、wishDone 是每日願望；缺或壞都當沒有願望。
/// 之後改格式：version 加 1，在 up 補一條「從舊版轉成下一版」，舊資料才讀得回來。
enum CareSave {
    static let key = "nienie.care", badKey = "nienie.care.bad", version = 1, maxLen = 4096

    /// 舊版轉新版：up[n] 把版本 n 的資料轉成 n+1。現在只有版本 1，所以是空的
    private static let up: [Int: ([String: Any]) -> [String: Any]] = [:]

    /// empty 沒存過｜ok 讀到了｜bad 壞資料（已備份，能救的欄位留著）｜newer 比這版新（這次不寫，免得蓋掉）。
    /// 網頁多一個 nostore（瀏覽器存不了）；UserDefaults 讀寫不會丟錯，這裡沒有
    enum Status { case empty, ok, bad, newer }

    struct Loaded {
        let st: Care.State
        let on: Bool
        let status: Status
        let writable: Bool
    }

    /// JSON 裡的數字；布林不算（網頁的 typeof true 不是 number）
    private static func num(_ v: Any?) -> Double? {
        guard let n = v as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() else { return nil }
        return n.doubleValue
    }

    /// 網頁的 `x ? 1 : 0`
    private static func truthy(_ v: Any?) -> Bool {
        if let n = v as? NSNumber { return n.doubleValue != 0 && !n.doubleValue.isNaN }
        if let s = v as? String { return !s.isEmpty }
        return v != nil && !(v is NSNull)
    }

    /// 讀。永遠回一個能用的狀態
    static func load(_ store: UserDefaults, now: Double) -> Loaded {
        guard let any = store.object(forKey: key) else { return Loaded(st: Care.fresh(now), on: true, status: .empty, writable: true) }
        let raw = any as? String
        var parsed: [String: Any]?
        if let raw, raw.utf16.count <= maxLen {
            parsed = (try? JSONSerialization.jsonObject(with: Data(raw.utf8))) as? [String: Any]
        }
        guard var o = parsed else {
            store.set(String((raw ?? String(describing: any)).prefix(maxLen)), forKey: badKey)
            return Loaded(st: Care.fresh(now), on: true, status: .bad, writable: true)
        }
        var status = Status.ok, writable = true
        let v = num(o["v"]) ?? .nan
        if !v.isFinite || v < 1 || v != v.rounded(.down) {
            store.set(raw, forKey: badKey); status = .bad                 // 版本號壞了：欄位能救就救
        } else if v > Double(version) {
            status = .newer; writable = false                             // 新版存的：讀得懂的欄位拿來用，但不寫回去
        } else {
            var at = Int(v)
            while at < version {
                guard let step = up[at] else { store.set(raw, forKey: badKey); status = .bad; break }
                o = step(o)
                at += 1
            }
        }
        let dirt = (o["dirt"] as? [Any])?.map { num($0) ?? 0 }
        var raw1 = Care.State(full: num(o["full"]) ?? .nan, t: num(o["t"]) ?? .nan)
        raw1.dirt = dirt ?? []
        raw1.tired = num(o["tired"]) ?? .nan
        raw1.nap = num(o["nap"]) ?? .nan
        raw1.starveAt = num(o["starveAt"]) ?? 0
        raw1.filthAt = num(o["filthAt"]) ?? 0
        raw1.sickAt = num(o["sickAt"]) ?? 0
        raw1.wellAt = num(o["wellAt"]) ?? 0
        raw1.soothed = truthy(o["soothed"])
        raw1.sickPet = o["sickPet"] as? String ?? ""
        raw1.sickTr = num(o["sickTr"]) ?? -1
        raw1.shed = num(o["shed"]) ?? 0
        for (k, v) in o["trBak"] as? [String: Any] ?? [:] { if let x = num(v) { raw1.trBak[k] = x } }
        let day = num(o["wishDay"]) ?? 0
        raw1.wishDay = day >= 19700101 && day <= 99991231 && day == day.rounded(.down) ? Int(day) : 0
        raw1.wish = o["wish"] as? String ?? ""
        raw1.wishDone = truthy(o["wishDone"])
        let st = Care.sane(raw1, now: now)
        return Loaded(st: st, on: num(o["on"]) != 0, status: status, writable: writable)
    }

    /// 寫。只寫 `nienie.care` 這一格
    static func save(_ store: UserDefaults, state: Care.State, on: Bool) {
        let s = Care.sane(state, now: 0)
        // 最多六位小數、尾巴的 0 不寫（網頁 +x.toFixed(6)）
        func six(_ x: Double) -> String {
            var v = String(format: "%.6f", x)
            while v.hasSuffix("0") { v.removeLast() }
            if v.hasSuffix(".") { v.removeLast() }
            return v
        }
        let t = String(format: "%.0f", s.t.rounded()), nap = String(format: "%.0f", s.nap.rounded())
        let dirt = s.dirt.map(six).joined(separator: ",")
        let head = "{\"v\":\(version),\"full\":\(six(s.full)),\"t\":\(t),\"on\":\(on ? 1 : 0)"
        func ms(_ x: Double) -> String { String(format: "%.0f", x.rounded()) }
        // 生病前是哪一隻：讀進來的任意字串，交給 JSON 去跳脫
        let pet = (try? JSONSerialization.data(withJSONObject: s.sickPet, options: [.fragmentsAllowed])).flatMap { String(data: $0, encoding: .utf8) } ?? "\"\""
        // trBak 的 key 在 sane() 裡檢查過，只有英數字、底線、減號
        let bak = s.trBak.keys.sorted().map { "\"\($0)\":\(six(s.trBak[$0] ?? 0))" }.joined(separator: ",")
        let health = ",\"starveAt\":\(ms(s.starveAt)),\"filthAt\":\(ms(s.filthAt)),\"sickAt\":\(ms(s.sickAt)),\"wellAt\":\(ms(s.wellAt)),\"soothed\":\(s.soothed ? 1 : 0)"
        let toll = ",\"sickPet\":\(pet),\"sickTr\":\(s.sickTr < 0 ? "-1" : six(s.sickTr)),\"shed\":\(six(s.shed)),\"trBak\":{\(bak)}"
        // wish 在 sane() 裡檢查過，只會是四種之一或空字串
        let wish = ",\"wishDay\":\(s.wishDay),\"wish\":\"\(s.wish)\",\"wishDone\":\(s.wishDone ? 1 : 0)"
        let tail = ",\"dirt\":[\(dirt)],\"tired\":\(six(s.tired)),\"nap\":\(nap)" + health + toll + wish + "}"
        store.set(head + tail, forKey: key)
    }
}
