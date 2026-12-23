import SwiftUI
import UserNotifications

/// 通知（PRD 故事 10，只有 iPhone 版）。總開關預設關（還沒在真機驗過）；關著時不問權限、不排、已經排的清掉。
/// 只用本機通知，不接推播伺服器。自己的一格 `nienie.notify`，內容不印到 log。養成的存檔 `nienie.care` 這裡不碰。
///
/// 存的樣子（版本 1）：`{"v":1,"on":0,"asked":0,"sent":0,"at":0}`
/// on 總開關；asked 問過權限了沒；sent 上一則已經發出的觸發時間、at 排著還沒到的觸發時間（毫秒，0 是沒有）。
/// 分兩格：排明天的那一則被取消時，「今天發過了」不能跟著忘掉
struct CareNotifyRecord {
    static let key = "nienie.notify", version = 1, maxLen = 1024

    var on = false
    var asked = false
    var sent = 0.0
    var at = 0.0

    /// 排著的那一則時間到了：算發出去了
    mutating func settle(now: Double) {
        if at > 0 && at <= now { sent = max(sent, at); at = 0 }
    }

    /// 排著的取消掉。已經到時間的照算發過
    mutating func cancel(now: Double) {
        settle(now: now)
        at = 0
    }

    /// 沒存過、壞掉：用預設（關）。比這版新的：當作關著，而且不寫回去
    static func load(_ store: UserDefaults) -> (record: CareNotifyRecord, writable: Bool) {
        var r = CareNotifyRecord()
        guard let raw = store.string(forKey: key), raw.utf16.count <= maxLen,
              let o = (try? JSONSerialization.jsonObject(with: Data(raw.utf8))) as? [String: Any],
              let v = (o["v"] as? NSNumber)?.intValue, v >= 1 else { return (r, true) }
        if v > version { return (r, false) }
        r.on = (o["on"] as? NSNumber)?.intValue == 1
        r.asked = (o["asked"] as? NSNumber)?.intValue == 1
        func time(_ x: Any?) -> Double {
            let d = (x as? NSNumber)?.doubleValue ?? 0
            return d.isFinite && d > 0 && d < 1e14 ? d : 0
        }
        r.sent = time(o["sent"]); r.at = time(o["at"])
        return (r, true)
    }

    func save(_ store: UserDefaults) {
        let times = String(format: "\"sent\":%.0f,\"at\":%.0f", sent, at)
        store.set("{\"v\":\(Self.version),\"on\":\(on ? 1 : 0),\"asked\":\(asked ? 1 : 0),\(times)}", forKey: Self.key)
    }
}

/// 排程的判斷，純函式：不碰系統的通知、存檔、時鐘。時間一律毫秒
enum CareNotifyPlan {
    /// 已經餓了：多久以後提醒
    static let hungryWait = Care.hour
    /// 晚上 quietFrom 點到早上 quietTo 點（當地）不發
    static let quietFrom = 22, quietTo = 8

    /// 通知的句子集中放這裡（之後髒、睏加在旁邊）
    static func hungryText(_ name: String) -> String { name + "肚子有點餓了" }

    enum Permission { case notAsked, allowed, denied }
    enum Skip { case off, noPermission, noState, clockBack, sentToday }
    enum Result {
        case schedule(at: Double, body: String)
        case skip(Skip)
    }

    /// state：養成現在的狀態（nil 是養成關著或沒有窗台），t 是這個數字幾點算的。sent：上一則發出的時間（0 是沒發過）
    static func plan(now: Double, state: Care.State?, sent: Double, permission: Permission, on: Bool,
                     name: String, calendar: Calendar) -> Result {
        if !on { return .skip(.off) }
        if permission != .allowed { return .skip(.noPermission) }
        guard now.isFinite, now > 0, sent.isFinite, let s = state,
              s.full.isFinite, s.full >= 0, s.full <= 1, s.t.isFinite else { return .skip(.noState) }
        if s.t > now || sent > now { return .skip(.clockBack) }
        // 先把肚子走到現在，再算還要多久掉到 hungryAt 以下
        let full = Care.advance(s, now: now).full
        var at = full < Care.hungryAt ? now + hungryWait
            : now + max(60e3, (full - Care.hungryAt) * Care.fullHours * Care.hour)
        at = awake(at, calendar)
        if sent > 0 && calendar.startOfDay(for: date(at)) <= calendar.startOfDay(for: date(sent)) { return .skip(.sentToday) }
        return .schedule(at: at, body: hungryText(name))
    }

    private static func date(_ ms: Double) -> Date { Date(timeIntervalSince1970: ms / 1000) }

    /// 落在半夜就挪到早上 quietTo 點
    static func awake(_ ms: Double, _ calendar: Calendar) -> Double {
        let d = date(ms), h = calendar.component(.hour, from: d)
        if h >= quietTo && h < quietFrom { return ms }
        guard let day = h >= quietFrom ? calendar.date(byAdding: .day, value: 1, to: d) : d else { return ms }
        var c = calendar.dateComponents([.year, .month, .day], from: day)
        c.hour = quietTo
        return calendar.date(from: c).map { $0.timeIntervalSince1970 * 1000 } ?? ms
    }
}

/// 系統呼叫那一層：權限、開關、排與取消、面板讀數
final class CareNotify: ObservableObject {
    typealias Permission = CareNotifyPlan.Permission
    /// 固定的 identifier：排之前清舊的，同時只有一則待發
    static let hungryID = "nienie.care.hungry", testID = "nienie.care.test"
    static let testWait = 10.0

    @Published private(set) var on = false
    @Published private(set) var permission = Permission.notAsked
    /// 系統權限框之前那一句話（安全標準：問之前先講會通知什麼）
    @Published var showAsk = false
    /// 面板「測試通知」按下去的回話
    @Published private(set) var testNote = ""

    private let store: UserDefaults
    private var record: CareNotifyRecord
    private let writable: Bool
    private let center = UNUserNotificationCenter.current()
    /// 牠現在的狀態和名字（SlimeController 給）
    private var look: () -> (state: Care.State?, name: String) = { (nil, "") }
    private var gen = 0               // 取消一次加 1：背景那邊慢回來的排程就不做了
    private var testUntil = 0.0

    init(store: UserDefaults = .standard) {
        self.store = store
        (record, writable) = CareNotifyRecord.load(store)
        on = record.on
    }

    private func save() { if writable { record.save(store) } }

    /// 通知照手機真的時間算（面板快轉的時鐘只影響肚子）
    private static func now() -> Double { (Date().timeIntervalSince1970 * 1000).rounded() }

    /// 進背景排、回前景取消
    func attach(_ look: @escaping () -> (state: Care.State?, name: String)) {
        self.look = look
        NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification,
                                               object: nil, queue: .main) { [weak self] _ in self?.reschedule() }
        NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            self?.cancelAll()
            self?.refreshPermission()
        }
    }

    func cancelAll() {
        gen += 1
        testUntil = 0
        center.removePendingNotificationRequests(withIdentifiers: [Self.hungryID, Self.testID])
        let before = (record.sent, record.at)
        record.cancel(now: Self.now())
        if before != (record.sent, record.at) { save() }
    }

    /// 重新排一次
    private func reschedule() {
        gen += 1
        center.removePendingNotificationRequests(withIdentifiers: [Self.hungryID])
        record.cancel(now: Self.now())
        save()
        // 剛按了測試通知就鎖螢幕：那一則還在路上，這次不另外排。開關關著：什麼都不排
        guard on, writable, Self.now() >= testUntil else { return }
        let g = gen, seen = look()
        var task = UIBackgroundTaskIdentifier.invalid
        let done = {
            if task != .invalid { UIApplication.shared.endBackgroundTask(task); task = .invalid }
        }
        task = UIApplication.shared.beginBackgroundTask(expirationHandler: done)
        refreshPermission { [weak self] p in
            guard let self, g == self.gen else { done(); return }
            let now = Self.now()
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = .current
            // 狀態剛剛才走到現在（面板快轉過的話記的時間在前面），改記成手機的時間
            let state = seen.state.map { Care.State(full: $0.full, t: now) }
            switch CareNotifyPlan.plan(now: now, state: state, sent: self.record.sent, permission: p, on: self.on,
                                       name: seen.name, calendar: calendar) {
            case .schedule(let at, let body):
                self.record.at = at
                self.save()
                self.add(Self.hungryID, body: body, after: (at - now) / 1000, done: done)
            case .skip(let why):
                // 上一則的時間比現在晚兩天以上：時鐘亂過，丟掉那筆，不然會一直不排
                if why == .clockBack && self.record.sent > now + 48 * Care.hour { self.record.sent = 0; self.save() }
                done()
            }
        }
    }

    private func add(_ id: String, body: String, after seconds: Double, done: @escaping () -> Void = {}) {
        let c = UNMutableNotificationContent()
        c.body = body
        c.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, seconds), repeats: false)
        center.add(UNNotificationRequest(identifier: id, content: c, trigger: trigger)) { _ in
            DispatchQueue.main.async(execute: done)
        }
    }

    /// 面板「測試通知」：不受一天一則和夜間限制，受總開關和權限限制
    func test() {
        guard on else { testNote = "通知是關著的，先打開。"; return }
        refreshPermission { [weak self] p in
            guard let self else { return }
            switch p {
            case .notAsked: self.testNote = "還沒有通知權限，先餵牠一次。"
            case .denied: self.testNote = "沒有通知權限，到 iPhone 的「設定」裡打開。"
            case .allowed:
                self.cancelAll()
                self.testUntil = Self.now() + Self.testWait * 1000
                self.add(Self.testID, body: CareNotifyPlan.hungryText(self.look().name), after: Self.testWait)
                self.testNote = "10 秒後發。現在鎖螢幕或回主畫面才看得到。"
            }
        }
    }

    func toggle() {
        record.on.toggle()
        on = record.on
        testNote = ""
        if !on { showAsk = false; cancelAll() }
        save()
        refreshPermission()
    }

    /// 問系統現在的權限（使用者可能在系統設定改過），回主執行緒
    func refreshPermission(_ then: ((Permission) -> Void)? = nil) {
        center.getNotificationSettings { [weak self] s in
            let p: Permission
            switch s.authorizationStatus {
            case .notDetermined: p = .notAsked
            case .denied: p = .denied
            default: p = .allowed
            }
            DispatchQueue.main.async {
                self?.permission = p
                then?(p)
            }
        }
    }

    // MARK: - 權限（片 F1）

    /// 牠剛吃下一口。總開關開著、沒問過：等吞的動作演完再開口
    func fed() {
        guard on, !record.asked else { return }
        refreshPermission { [weak self] p in
            guard let self else { return }
            if p != .notAsked { self.record.asked = true; self.save(); return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                guard let self, self.on, !self.record.asked else { return }
                self.showAsk = true
            }
        }
    }

    /// 看完那一句話：記下「問過了」，跳系統的框。答應或拒絕都不再問
    func ask() {
        showAsk = false
        guard on, !record.asked else { return }
        record.asked = true
        save()
        center.requestAuthorization(options: [.alert, .sound]) { [weak self] _, _ in
            DispatchQueue.main.async { self?.refreshPermission() }
        }
    }
}

/// 第一次餵完之後的那一句話
struct CareNotifyAsk: ViewModifier {
    @ObservedObject var notify: CareNotify

    func body(content: Content) -> some View {
        content.alert("要提醒你嗎", isPresented: $notify.showAsk) {
            Button("知道了") { notify.ask() }
        } message: {
            Text("牠肚子餓的時候提醒你一下，一天最多一則，晚上不吵你。下一步由手機問你要不要允許。")
        }
    }
}

/// 面板「養成」那一塊最下面的兩排。chip 用面板自己的那顆按鈕
struct CareNotifyRows<Chip: View>: View {
    @ObservedObject var notify: CareNotify
    let chip: (String, Bool, @escaping () -> Void) -> Chip

    private var status: String {
        switch notify.permission {
        case .notAsked: return "通知權限：還沒問（餵牠一次才會問）"
        case .allowed: return "通知權限：已允許"
        case .denied: return "通知權限：已拒絕（要改到 iPhone 的「設定」裡開）"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                chip("通知（還沒在真機驗過）：" + (notify.on ? "開" : "關"), notify.on) { notify.toggle() }
                chip("測試通知", false) { notify.test() }
                Spacer(minLength: 0)
            }
            Text(status + (notify.testNote.isEmpty ? "" : "\n" + notify.testNote))
                .font(.rounded(11, .medium))
                .foregroundStyle(Palette.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
        }
        .onAppear { notify.refreshPermission() }
    }
}
