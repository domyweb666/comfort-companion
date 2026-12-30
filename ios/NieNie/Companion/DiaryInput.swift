import Foundation

// 寫字頁多出來的三樣：空白頁的題目、一篇一張照片、存的時候記下的地點和步數。
// 這個檔案只放算的和碰檔案的，只准用 Foundation，CI 會在 Linux 上單獨編來測（ios/check/InputCheck.swift）。
// 畫面在 Chat/DiaryPhoto.swift，定位和計步在 Companion/DayContext.swift。
// 三樣都只留在手機上：沒有任何一樣會放進送給 AI 的內容（ChatRequest 沒有動）

/// 三個開關，和題目輪到第幾句。存在 UserDefaults，「刪除全部資料」時回到預設
enum InputPrefs {
    static let promptsKey: String = "diary.prompts.on"
    static let placeKey: String = "diary.place.on"
    static let stepsKey: String = "diary.steps.on"
    static let promptAtKey: String = "diary.prompts.at"

    /// 空白頁要不要放一句題目。預設開
    static var promptsOn: Bool { UserDefaults.standard.object(forKey: promptsKey) as? Bool ?? true }
    /// 存的時候記不記地點、步數。預設都關
    static var placeOn: Bool { UserDefaults.standard.bool(forKey: placeKey) }
    static var stepsOn: Bool { UserDefaults.standard.bool(forKey: stepsKey) }
    /// 下一次從第幾句題目開始
    static var promptAt: Int {
        get { UserDefaults.standard.integer(forKey: promptAtKey) }
        set { UserDefaults.standard.set(newValue, forKey: promptAtKey) }
    }
    static func reset() {
        for k in [promptsKey, placeKey, stepsKey, promptAtKey] { UserDefaults.standard.removeObject(forKey: k) }
    }
}

/// 空白頁上的題目。手機上的固定清單，不經過 AI，不存進日記。
/// 問今天發生的、看到的、做了的小事；不問為什麼、不問感覺，也不碰傷害自己的話題
enum WritingPrompts {
    static let pool: [String] = [
        "今天有哪一刻你想記下來？",
        "今天第一個跟你講話的人是誰？",
        "今天最好吃的一口是什麼？",
        "今天出門的時候，天氣怎麼樣？",
        "今天有誰讓你笑出來？",
        "手機裡最新的那張照片，拍的是什麼？",
        "今天有哪件事比你想的順利？",
        "今天聽到的哪一句話，你還記得？",
        "今天花了一筆什麼錢？",
        "今天回到家，第一件事做了什麼？",
        "今天你幫了誰，或誰幫了你？",
        "今天有哪件事拖到最後才做？",
        "今天你等了誰，或等了什麼？",
        "今天有誰傳訊息給你？說了什麼？",
        "今天喝了什麼？在哪裡喝的？",
        "今天有沒有看到貓、狗，或別的動物？",
        "今天有什麼東西，你本來想買、最後沒買？",
        "今天有哪首歌一直在腦袋裡轉？",
        "今天你在哪裡坐得最久？",
        "今天哪件事做到一半被打斷？",
        "今天有哪件小事，跟昨天不一樣？",
        "今天最安靜的是哪一段時間？那時候你在做什麼？",
        "今天你穿了什麼出門？",
        "今天哪個時候，你看了好幾次時間？",
        "今天有沒有哪個瞬間，你停下來多看了一眼？",
        "今天有哪句話，你想說但沒說出口？",
        "今天有哪件事，你想明天再繼續？",
        "今天誰的樣子，你現在還想得起來？",
        "這個禮拜有哪一天，你想再過一次？",
        "最近有哪個地方，你一直想去還沒去？",
    ]

    /// 要不要放題目：開關開著、紙是空的、牠沒有到期的事要問、沒鎖著、專線卡片沒開著
    static func shows(on: Bool, draftEmpty: Bool, asking: Bool, locked: Bool, card: Bool) -> Bool {
        on && draftEmpty && !asking && !locked && !card
    }

    /// 收進 0 到 pool.count - 1。存的數字壞掉（負的、太大）也不會出事
    static func wrap(_ k: Int) -> Int {
        let n: Int = pool.count
        return ((k % n) + n) % n
    }

    /// 從第 k 句開始排一輪，每一句剛好一次。「換一句」就是照這個順序往下走，走完一輪之前不會重複
    static func list(from k: Int) -> [String] {
        let s: Int = wrap(k)
        return Array(pool[s...]) + Array(pool[..<s])
    }

    /// 寫字頁用的那一排：第一句是題目，牠記得的事（最多兩件，手機上現成的句子）接在後面，再來是剩下的題目
    static func list(from k: Int, mine: [String]) -> [String] {
        let all: [String] = list(from: k)
        return [all[0]] + mine + Array(all.dropFirst())
    }

    /// 畫面上換到這一句之後，下一次打開該從第幾句開始。不是清單裡的句子（牠記得的事）回 nil，位置不動
    static func after(_ line: String) -> Int? {
        guard let i = pool.firstIndex(of: line) else { return nil }
        return wrap(i + 1)
    }
}

/// 照片的檔名和大小
enum PhotoRules {
    /// 存之前縮到長邊這麼多像素
    static let longSide: Int = 1600
    /// JPEG 的品質
    static let quality: Double = 0.8
    static let head: String = "photo-"
    static let tail: String = ".jpg"
    /// 寫字頁選了、還沒存成日記的那一張
    static let draftName: String = "draft-photo.jpg"

    /// 「photo-日記的 id.jpg」，id 一律小寫
    static func name(_ id: UUID) -> String { head + id.uuidString.lowercased() + tail }
    /// 檔名是不是某一篇的照片；是的話回那篇的 id
    static func id(of name: String) -> UUID? {
        guard name.hasPrefix(head), name.hasSuffix(tail), name.count > head.count + tail.count else { return nil }
        return UUID(uuidString: String(name.dropFirst(head.count).dropLast(tail.count)))
    }
    /// 這個資料夾裡歸照片管的檔案：每一篇的照片，和還沒存的那一張。資料庫、文字草稿都不算
    static func isOurs(_ name: String) -> Bool { name == draftName || id(of: name) != nil }
}

/// 放照片的資料夾。App 裡用 CompanionStore.photos()（跟資料庫同一個資料夾：鎖定時讀不到，跟著 iPhone 的備份走）
struct PhotoFiles {
    let dir: URL

    func url(_ id: UUID) -> URL { dir.appendingPathComponent(PhotoRules.name(id)) }
    var draftURL: URL { dir.appendingPathComponent(PhotoRules.draftName) }

    func has(_ id: UUID) -> Bool { FileManager.default.fileExists(atPath: url(id).path) }
    func data(_ id: UUID) -> Data? { try? Data(contentsOf: url(id)) }
    func draft() -> Data? { try? Data(contentsOf: draftURL) }

    /// 寫字頁選了一張：先放成「還沒存的那一張」，蓋掉上一張
    @discardableResult
    func saveDraft(_ data: Data) -> Bool { write(data, to: draftURL) }
    func dropDraft() { try? FileManager.default.removeItem(at: draftURL) }

    /// 日記存成了：還沒存的那一張改名成這一篇的。沒有那一張，或搬不成，回 false
    @discardableResult
    func keepDraft(as id: UUID) -> Bool {
        let fm = FileManager.default
        guard fm.fileExists(atPath: draftURL.path) else { return false }
        let to: URL = url(id)
        try? fm.removeItem(at: to)
        do { try fm.moveItem(at: draftURL, to: to) } catch { return false }
        Self.protect(to)
        return true
    }

    /// 刪一篇時跟著刪。本來就沒有照片也沒關係
    func remove(_ id: UUID) { try? FileManager.default.removeItem(at: url(id)) }

    /// 現在有照片的是哪幾篇
    func ids() -> [UUID] {
        let names: [String] = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        return names.compactMap { (n: String) -> UUID? in PhotoRules.id(of: n) }
    }

    /// 「刪除全部資料」：每一篇的照片和還沒存的那一張。別的檔案不碰。回 false 是沒刪乾淨
    @discardableResult
    func removeAll() -> Bool {
        let fm = FileManager.default
        let names: [String] = (try? fm.contentsOfDirectory(atPath: dir.path)) ?? []
        for n in names where PhotoRules.isOurs(n) { try? fm.removeItem(at: dir.appendingPathComponent(n)) }
        let left: [String] = (try? fm.contentsOfDirectory(atPath: dir.path)) ?? []
        return !left.contains { (n: String) -> Bool in PhotoRules.isOurs(n) }
    }

    private func write(_ data: Data, to url: URL) -> Bool {
        do { try data.write(to: url, options: [.atomic]) } catch { return false }
        Self.protect(url)
        return true
    }
    /// 跟資料庫一樣的保護：手機鎖著的時候讀不到
    private static func protect(_ url: URL) {
        #if os(iOS)
        try? FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: url.path)
        #endif
    }
}

/// 地點的名字怎麼組。只用到「縣市」和「區、鄉鎮」這兩層，街道、門牌、經緯度都不拿
enum PlaceRules {
    private static func hasLatin(_ s: String) -> Bool {
        s.unicodeScalars.contains { (u: Unicode.Scalar) -> Bool in u.isASCII && u.properties.isAlphabetic }
    }

    /// admin：縣市或州（台北市）。subAdmin：有些地方縣市放在這一層。locality：區、鄉鎮或城市（大安區）。
    /// 中文是「台北市大安區」；有英文字母的是「San Francisco, California」。什麼都沒有回 nil
    static func name(admin: String?, subAdmin: String?, locality: String?) -> String? {
        let a: String? = DiaryRules.cleanPlace(admin)
        let s: String? = DiaryRules.cleanPlace(subAdmin)
        let l: String? = DiaryRules.cleanPlace(locality)
        let big: String? = a ?? s
        var small: String? = l
        if small == nil, a != nil { small = s }
        guard let b = big else { return small }
        guard let m = small, m != b else { return b }
        if b.contains(m) { return b }
        if m.contains(b) { return m }
        let joined: String = (hasLatin(b) || hasLatin(m)) ? (m + ", " + b) : (b + m)
        return DiaryRules.cleanPlace(joined)
    }
}

/// 單篇那一頁，日期下面那一行小字
enum DayLine {
    /// 「4,321 步」
    static func steps(_ n: Int) -> String {
        let digits: [Character] = Array(String(max(0, n)))
        var out: String = ""
        for (i, c) in digits.enumerated() {
            if i > 0 && (digits.count - i) % 3 == 0 { out.append(",") }
            out.append(c)
        }
        return out + " 步"
    }

    /// 「台北市大安區 · 4,321 步」。只有一樣就只寫那一樣；都沒有，或步數是 0，那一樣就不寫。都沒得寫回 nil
    static func text(place: String?, steps: Int?) -> String? {
        var parts: [String] = []
        if let p = DiaryRules.cleanPlace(place) { parts.append(p) }
        if let s = DiaryRules.cleanSteps(steps), s > 0 { parts.append(DayLine.steps(s)) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}
