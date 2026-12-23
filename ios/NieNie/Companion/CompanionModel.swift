import Foundation
import SwiftUI

/// 聊天的主流程：送出、串流、中止、重試、逾時，危機分級、記憶、姿態都從這裡接到雲朵身上
@MainActor final class CompanionModel: ObservableObject {
    struct Bubble: Identifiable, Equatable {
        enum Role: String { case user, cloud, note }
        let id: UUID
        var role: Role
        var text: String
        var at = Date()
        var failed = false          // 你的這句沒有得到回覆，可以重試
        var memory: UUID?           // 「我記下了」那一行對應的記憶
    }
    enum Phase: Equatable { case idle, waiting, streaming }
    enum Quick: String, CaseIterable, Identifiable {
        case comfort = "我想被安慰", talk = "我想說說話", advice = "我需要建議", quiet = "我現在只想安靜一下"
        var id: String { rawValue }
    }

    @Published private(set) var bubbles: [Bubble] = []
    @Published private(set) var memories: [MemoryNote] = []
    @Published private(set) var phase: Phase = .idle
    @Published private(set) var safety = Risk.Session()
    @Published private(set) var offer: TurnResult.Offer?
    @Published private(set) var quotaLeft = DailyQuota.limit
    @Published var draft = ""
    @Published var open = false { didSet { if open != oldValue { openChanged() } } }
    @Published var breathing = false { didSet { if breathing != oldValue { rig.mind.breathe(on: breathing) } } }
    @Published private(set) var consented = UserDefaults.standard.integer(forKey: Keys.consent) >= CompanionModel.consentVersion
    @Published var memoryOn = UserDefaults.standard.object(forKey: Keys.memoryOn) as? Bool ?? true { didSet { UserDefaults.standard.set(memoryOn, forKey: Keys.memoryOn) } }
    @Published var keepDays = CompanionModel.savedKeepDays() { didSet { UserDefaults.standard.set(keepDays, forKey: Keys.keepDays); sweep() } }
    @Published var greetingOn = UserDefaults.standard.object(forKey: Keys.greeting) as? Bool ?? true { didSet { UserDefaults.standard.set(greetingOn, forKey: Keys.greeting) } }

    /// 同意頁的內容有改就加一，舊的同意不算數
    static let consentVersion = 1
    static let timeout = 15.0, sameTalk: TimeInterval = 2 * 3600
    private enum Keys {
        static let consent = "companion.consent", memoryOn = "companion.memoryOn", keepDays = "companion.keepDays", greeting = "companion.greeting"
        static let quotaDay = "companion.quota.day", quotaUsed = "companion.quota.used"
        static let crisisAt = "companion.crisis.at", crisisAsk = "companion.crisis.ask", crisisCount = "companion.crisis.count"
        static let all = [consent, memoryOn, keepDays, greeting, crisisAt, crisisAsk, crisisCount]
    }

    let backend: ChatBackend
    let store: CompanionStore
    private let rig: SlimeRig
    private var job: Task<Void, Never>?
    private var turn = 0                 // 第幾次送出；舊的那次晚到的東西一律不理
    private var askedMode = false
    private var talkStart = Date()       // 這段對話從哪時開始，送給 AI 的只有這之後的
    private var lastActive = Date()
    private var typing = false

    init(rig: SlimeRig, backend: ChatBackend = BackendConfig.make(), store: CompanionStore? = nil) {
        self.rig = rig; self.backend = backend
        self.store = store ?? CompanionStore()
        self.store.sweep(now: Date(), keepDays: keepDays)
        load()
        refreshQuota()
        comeBack(first: true)
    }

    private static func savedKeepDays() -> Int {
        let v = UserDefaults.standard.integer(forKey: Keys.keepDays)
        return MemoryRules.keepChoices.contains(v) ? v : MemoryRules.keepDefault
    }

    // MARK: 開關、回來

    var needsConsent: Bool { !consented }
    func agree() { UserDefaults.standard.set(Self.consentVersion, forKey: Keys.consent); consented = true }
    func withdrawConsent() { stop(); UserDefaults.standard.removeObject(forKey: Keys.consent); consented = false; open = false }

    private func openChanged() {
        if open { perform(.listening) } else { typing = false; if rig.mind.act == .listening || rig.mind.act == .thinking { perform(.none) } }   // 安慰、安靜的姿態留著，兩分鐘自己退
    }
    /// 回到前景（或剛打開）。離開超過兩小時算新的一段對話
    func comeBack(first: Bool = false) {
        let now = Date(), d = UserDefaults.standard
        sweep(); refreshQuota()
        let crisisAt = d.object(forKey: Keys.crisisAt) as? Date
        if first || now.timeIntervalSince(lastActive) >= Self.sameTalk {
            talkStart = first ? (bubbles.last.map { now.timeIntervalSince($0.at) < Self.sameTalk } == true ? now.addingTimeInterval(-Self.sameTalk) : now) : now
            safety = Risk.Session(); askedMode = false; offer = nil
            if !first { perform(.none) }
        }
        // 剛發生沒多久就重開 App：危機模式和卡片要還在，不能重開就不見
        if let c = crisisAt, now.timeIntervalSince(c) < Self.sameTalk { if !safety.inCrisis { _ = safety.note(3) }; perform(.crisis) }
        else if d.bool(forKey: Keys.crisisAsk) {   // 之後第一次打開，只輕輕問一次
            d.set(false, forKey: Keys.crisisAsk)
            say(CrisisText.followUp)
            safety.offerCard()
            open = consented
        }
        lastActive = now
    }
    private func sweep() { store.sweep(now: Date(), keepDays: keepDays); load() }
    private func load() {
        let notes = bubbles.filter { $0.role == .note || $0.failed }
        let failed = Set(notes.map { $0.id })
        let saved = store.messages().filter { !failed.contains($0.id) }.map { Bubble(id: $0.id, role: Bubble.Role(rawValue: $0.role) ?? .cloud, text: $0.text, at: $0.at) }
        // 正在回的那一則還沒存，留著
        let live = phase == .idle ? [] : bubbles.filter { b in b.role == .cloud && !saved.contains { $0.id == b.id } }
        bubbles = (saved + notes + live).sorted { $0.at < $1.at }
        memories = store.memories()
    }

    // MARK: 打字

    func typed(_ text: String) {
        lastActive = Date(); rig.mind.talk()
        let now = !text.isEmpty
        if now && !typing && phase == .idle { perform(.listening) }
        typing = now
    }

    func pick(_ q: Quick) {
        if q == .quiet { startBreathing(); return }   // 不送 AI
        send(q.rawValue)
    }
    func startBreathing() { offer = nil; open = false; breathing = true }

    // MARK: 送出

    var canSend: Bool { phase == .idle && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    /// 這段對話還沒開始，才顯示快速選項
    var fresh: Bool { !bubbles.contains { $0.role == .user && $0.at >= talkStart } }

    func sendDraft() { guard canSend else { return }; let t = draft; draft = ""; typing = false; send(t) }

    private func send(_ raw: String) {
        let text = String(raw.trimmingCharacters(in: .whitespacesAndNewlines).prefix(ChatRequest.maxChars))
        guard !text.isEmpty, phase == .idle, consented else { return }
        let b = Bubble(id: UUID(), role: .user, text: text)
        bubbles.append(b)
        store.add(id: b.id, role: b.role.rawValue, text: b.text, at: b.at)
        start(b)
    }

    func retry(_ id: UUID) {
        guard phase == .idle, let i = bubbles.firstIndex(where: { $0.id == id && $0.failed }) else { return }
        bubbles[i].failed = false
        start(bubbles[i], again: true)
    }

    private func start(_ mine: Bubble, again: Bool = false) {
        turn += 1
        let my = turn, local = Risk.local(mine.text)
        lastActive = Date(); offer = nil
        // 手機上先比對，不等網路：卡片馬上出現
        if !again { raise(local) } else if local >= 2 { safety.offerCard() }
        var q = quota
        guard q.left(Date()) > 0 else { fail(mine.id, .dailyLimit, local: local, partial: nil); return }
        q.use(Date()); quota = q
        let ask = safety.takeAskCompany()
        let history = bubbles.filter { $0.role != .note && $0.at >= talkStart && $0.at <= mine.at }.suffix(ChatRequest.maxMessages)
        let req = ChatRequest(messages: history.map { .init(role: $0.role == .user ? "user" : "assistant", text: String($0.text.prefix(ChatRequest.maxChars))) },
                              memories: memoryOn ? MemoryRules.pick(memories, for: mine.text, now: Date()).map { .init(category: $0.category.rawValue, content: $0.content) } : [],
                              localRisk: local, inCrisis: safety.inCrisis, askCompany: ask, mayAskMode: !askedMode)
        phase = .waiting
        rig.mind.talk()
        job = Task { [weak self] in await self?.run(req, mine: mine, my: my, local: local) }
    }

    /// 一輪進行中的東西。放在類別裡，讀串流和看時間的兩個工作才能共用
    @MainActor private final class Run {
        var shown: UUID?, reply = "", level: Int, finished = false, last = Date()
        let first: Bool   // 進這一輪之前還沒在危機模式：等級 3 時要加寫死的開頭
        init(level: Int, first: Bool) { self.level = level; self.first = first }
        /// 危機模式：開頭用寫死的句子，再接 AI 的一兩句。這段對話只有第一次加
        var text: String { level >= 3 && first ? CrisisText.opener + "\n\n" + reply : reply }
    }

    private func run(_ req: ChatRequest, mine: Bubble, my: Int, local: Int) async {
        let s = Run(level: local, first: !req.inCrisis)
        // 前兆：0.6 秒還沒動靜就「想一下」，一秒內一定看得到；15 秒沒有任何新東西就當逾時
        let think = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 600_000_000)
            guard !Task.isCancelled, let self, self.turn == my, self.phase == .waiting else { return }
            self.perform(.thinking)
        }
        defer { think.cancel() }
        let stream = backend.stream(req)
        do {
            try await withThrowingTaskGroup(of: Void.self) { group in
                group.addTask { @MainActor in
                    for try await e in stream {
                        guard self.turn == my else { throw CancellationError() }
                        s.last = Date()
                        try self.take(e, s, local: local)
                    }
                    if !s.finished { throw ChatFailure.offline }
                }
                group.addTask { @MainActor in
                    while true {
                        try await Task.sleep(nanoseconds: 250_000_000)
                        if Date().timeIntervalSince(s.last) > Self.timeout { throw ChatFailure.timeout }
                    }
                }
                defer { group.cancelAll() }
                _ = try await group.next()
            }
            guard turn == my else { return }
            keep(s.shown)
            phase = .idle
        } catch {
            guard turn == my else { return }   // 按了停止，或已經送出下一句
            keep(s.shown)
            phase = .idle
            fail(mine.id, (error as? ChatFailure) ?? .upstream, local: s.level, partial: s.shown)
        }
    }

    private func take(_ e: ChatEvent, _ s: Run, local: Int) throws {
        switch e {
        case .meta(let r, let stance, let emotion, let conf):
            s.level = Risk.combine(local, r)
            raise(s.level, from: local)
            act(TurnResult.act(stance, emotion: emotion, confidence: conf), tint: conf < 0.5 ? nil : TurnResult.tint(emotion))
        case .delta(let t):
            s.reply += t
            if phase == .waiting { phase = .streaming }
            rig.mind.talk()
            s.shown = show(s.text, in: s.shown)
        case .result(let r):
            let l = Risk.combine(s.level, r.risk)
            if l > s.level { raise(l, from: s.level); s.level = l }
            if !r.reply.isEmpty { s.reply = r.reply }
            guard !s.reply.isEmpty else { throw ChatFailure.upstream }
            s.shown = show(s.text, in: s.shown)
            finish(r, level: s.level)
            s.finished = true
        }
    }

    /// 中止：已經出來的字留著
    func stop() {
        guard phase != .idle else { return }
        turn += 1
        job?.cancel(); job = nil
        let had = phase == .streaming
        phase = .idle
        if had { keep(bubbles.last { $0.role == .cloud }?.id) }
        else if let i = bubbles.lastIndex(where: { $0.role == .user }) { bubbles[i].failed = true }
        if !safety.inCrisis { perform(.listening) }
        else if !had { say(CrisisText.opener + "\n\n" + CrisisText.openerAlone) }
    }

    private func show(_ text: String, in id: UUID?) -> UUID {
        if let id, let i = bubbles.firstIndex(where: { $0.id == id }) { bubbles[i].text = text; return id }
        let b = Bubble(id: UUID(), role: .cloud, text: text)
        bubbles.append(b)
        return b.id
    }
    /// 回完（或斷在一半）才存
    private func keep(_ id: UUID?) {
        guard let id, let b = bubbles.first(where: { $0.id == id }) else { return }
        store.add(id: b.id, role: b.role.rawValue, text: b.text, at: b.at)
    }
    private func say(_ text: String) {
        let b = Bubble(id: UUID(), role: .cloud, text: text)
        bubbles.append(b)
        store.add(id: b.id, role: b.role.rawValue, text: b.text, at: b.at)
    }

    private func finish(_ r: TurnResult, level: Int) {
        lastActive = Date()
        if level < 2 && !safety.inCrisis {
            offer = r.offer
            if r.offer == .askMode { if askedMode { offer = nil }; askedMode = true }
            if memoryOn { for c in r.candidates { remember(c) } }
        }
        if !r.wellFormed { act(.listen, tint: nil) }
    }

    private func fail(_ mine: UUID, _ f: ChatFailure, local: Int, partial: UUID?) {
        if partial == nil, f != .dailyLimit { var q = quota; q.giveBack(Date()); quota = q }
        if f == .dailyLimit { var q = quota; q.full(Date()); quota = q }
        if let i = bubbles.firstIndex(where: { $0.id == mine }), f != .dailyLimit { bubbles[i].failed = true }
        // 難受的那一輪沒接上時，不能只丟一句「連不上」
        if partial == nil {
            if safety.inCrisis || local >= 3 { say(CrisisText.opener + "\n\n" + CrisisText.openerAlone) }
            else if local >= 2 { say(CrisisText.checkIn) }
        }
        let text: String
        switch f {
        case .timeout: text = "我好像沒聽清楚，可以再說一次嗎？"
        case .offline: text = "網路斷了，這句沒送到。連上之後可以再送一次。"
        case .dailyLimit: text = "今天的 \(DailyQuota.limit) 則用完了，明天再聊。捏我、一起呼吸都還可以。"
        case .attest: text = "這台裝置還沒通過檢查，聊天先不能用。晚點再試一次。"
        case .badRequest, .upstream: text = "我這邊出了點狀況，這句沒回成。可以再送一次。"
        }
        bubbles.append(Bubble(id: UUID(), role: .note, text: text))
        if !safety.inCrisis { act(.listen, tint: nil) }
    }

    func chooseMode(advice: Bool) { offer = nil; send(advice ? "陪我想想辦法" : "先聽我說就好") }
    func dismissOffer() { offer = nil }

    // MARK: 危機

    /// 等級往上推。counted：這一輪手機已經記過的等級，不重複算
    private func raise(_ level: Int, from counted: Int = 0) {
        guard level > counted else { return }
        let fresh = counted >= 1 ? safety.lift(level) : safety.note(level)
        if fresh {
            let d = UserDefaults.standard
            d.set(d.integer(forKey: Keys.crisisCount) + 1, forKey: Keys.crisisCount)   // 只記次數，不記內容
            d.set(Date(), forKey: Keys.crisisAt); d.set(true, forKey: Keys.crisisAsk)
        }
        if safety.inCrisis { offer = nil; perform(.crisis) }
    }
    func hideCard() { safety.hideCard() }

    // MARK: 雲朵

    private func act(_ s: Stance, tint: CompanionMind.Tint?) { perform(.stance(s), tint: tint) }
    /// 危機模式裡一律是「靠過來、慢慢呼吸」，別的表演都不接
    private func perform(_ a: CompanionMind.Act, tint: CompanionMind.Tint? = nil) {
        rig.mind.ask(safety.inCrisis ? .crisis : a, tint: safety.inCrisis ? nil : tint)
    }
    func hold(_ on: Bool) { rig.mind.breathe(hold: on) }

    // MARK: 記憶

    private func remember(_ c: TurnResult.Candidate) {
        guard Risk.local(c.content) == 0, !MemoryRules.isDuplicate(c.content, in: memories) else { return }
        let now = Date(), n = MemoryNote(id: UUID(), category: c.category, content: c.content, created: now, expires: MemoryRules.expiry(c.category, days: c.days, now: now))
        store.add(n); memories = store.memories()
        bubbles.append(Bubble(id: UUID(), role: .note, text: "我記下了：\(c.content)", memory: n.id))
    }
    func forget(_ id: UUID) {
        store.remove(id); memories = store.memories()
        bubbles.removeAll { $0.memory == id }
    }
    func edit(_ id: UUID, _ text: String) {
        let s = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(MemoryRules.maxLength))
        guard !s.isEmpty else { return }
        store.update(id, content: s); memories = store.memories()
    }
    func forgetAll() { store.removeAllMemories(); memories = []; bubbles.removeAll { $0.memory != nil } }

    /// 一鍵刪除：對話、記憶、同意、設定、危機次數。每日則數和匿名代號留著，不然刪一次就能重算
    func wipe() -> Bool {
        stop()
        let ok = store.wipe()
        for k in Keys.all { UserDefaults.standard.removeObject(forKey: k) }
        bubbles = []; memories = store.memories(); offer = nil; draft = ""; askedMode = false
        safety = Risk.Session(); talkStart = Date(); open = false; consented = false
        memoryOn = true; greetingOn = true; keepDays = MemoryRules.keepDefault
        rig.mind.ask(.none)
        return ok
    }

    // MARK: 則數

    private var quota: DailyQuota {
        get { DailyQuota(day: UserDefaults.standard.string(forKey: Keys.quotaDay) ?? "", used: UserDefaults.standard.integer(forKey: Keys.quotaUsed)) }
        set { UserDefaults.standard.set(newValue.day, forKey: Keys.quotaDay); UserDefaults.standard.set(newValue.used, forKey: Keys.quotaUsed); quotaLeft = newValue.left(Date()) }
    }
    private func refreshQuota() { quotaLeft = quota.left(Date()) }

    static func greeting(_ d: Date) -> String {
        switch Calendar.current.component(.hour, from: d) {
        case 5..<11: return "早安"
        case 11..<14: return "午安，吃了嗎"
        case 14..<18: return "下午好"
        case 18..<23: return "晚上好"
        default: return "這麼晚還沒睡"
        }
    }

    #if DEBUG
    /// 雲端截圖用（只有開發版有）：啟動參數 -cloudDemo 名字。每次先清空，走跟真手指一樣的入口
    func demo(_ name: String, page: @escaping (String) -> Void) {
        _ = wipe()
        UserDefaults.standard.set(true, forKey: "companion.intro")
        func later(_ s: Double, _ f: @escaping () -> Void) { DispatchQueue.main.asyncAfter(deadline: .now() + s, execute: f) }
        if name == "intro" { page("intro"); return }
        if name == "consent" { page("consent"); return }
        agree()
        let lines: [String]
        switch name {
        case "chat": lines = ["主管今天當著大家的面罵我"]
        case "sad": lines = ["今天跟男朋友分手了，好難過"]
        case "cheer": lines = ["我面試上了！"]
        case "breatheoffer": lines = ["好累，睡不著"]
        case "memory": lines = ["下週三要面試"]
        case "level2": lines = ["活著好累，不如不要醒來"]
        case "crisis": lines = ["我今晚想從樓上跳下去"]
        case "crisisoffline": lines = ["我想死，測試斷線"]
        case "timeout": lines = ["測試逾時"]
        case "offline": lines = ["測試斷線"]
        case "talk": lines = ["嗨", "也沒什麼，就是想講講話"]
        case "memorypage":
            for (c, t) in [(MemoryCategory.preferences, "叫我小米"), (.people, "姊姊住台中"), (.ongoing, "下週三要面試"), (.remember, "我對花生過敏")] {
                store.add(MemoryNote(id: UUID(), category: c, content: t, created: Date(), expires: MemoryRules.expiry(c, days: nil, now: Date())))
            }
            memories = store.memories(); lines = []; page("settings")
        case "settings": lines = []; page("settings")
        case "breathe":
            lines = []
            later(3) { self.startBreathing() }
            for k in 0..<6 { later(5 + 10 * Double(k)) { self.hold(true) }; later(9 + 10 * Double(k)) { self.hold(false) } }
        case "empty": lines = []; later(2) { self.open = true }
        default: lines = []
        }
        for (i, l) in lines.enumerated() { later(3 + 6 * Double(i)) { self.open = true; self.draft = l; self.sendDraft() } }
    }
    #endif
}
