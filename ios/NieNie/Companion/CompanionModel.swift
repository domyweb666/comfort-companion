import Foundation
import LocalAuthentication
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
        var memory: UUID?           // 這一則在問哪一筆記憶的後續
        // 這一則是哪一篇日記的，刪那篇時靠它一起拿掉。id 跟那篇日記一樣的，就是那篇日記自己：text 只放前 1000 字，整篇去 diaries 找。
        // 其他的是牠回那一篇的話、你們接著聊那一篇的話，和提示
        var diary: UUID?
    }
    enum Phase: Equatable { case idle, waiting, streaming }

    @Published private(set) var bubbles: [Bubble] = []
    @Published private(set) var memories: [MemoryNote] = []
    @Published private(set) var phase: Phase = .idle
    /// 專線卡片開著或在危機模式時，雲朵的臉不笑（CompanionMind.calmFace）
    @Published private(set) var safety = Risk.Session() { didSet { rig.mind.calmFace = safety.showCard || safety.inCrisis } }
    @Published private(set) var offer: TurnResult.Offer?
    @Published private(set) var quotaLeft = DailyQuota.limit
    /// 日記，新的在前。留到使用者自己刪
    @Published private(set) var diaries: [DiaryNote] = []
    /// 書架：開了哪幾本日記、現在看哪一本。動它的函式都在 CompanionBrowse.swift
    @Published var shelf: BrowseRules.Shelf = CompanionStore.shelf()
    /// 每天提醒寫日記：開了沒、幾點（一天的第幾分鐘，見 ReminderRules）
    @Published private(set) var remindOn: Bool = UserDefaults.standard.bool(forKey: Keys.remindOn)
    @Published private(set) var remindAt: Int = CompanionModel.savedRemindAt()
    /// 問過要不要提醒了沒。寫完第一篇日記後在主畫面問一次
    @Published private(set) var remindAsked: Bool = UserDefaults.standard.bool(forKey: Keys.remindAsked)
    /// 同意頁按過「先不要」，或收回過同意：之後寫日記預設不給牠看，不會每存一篇就跳一次同意頁
    @Published private(set) var declined: Bool = UserDefaults.standard.bool(forKey: Keys.declined)
    /// Face ID 鎖有沒有開
    @Published private(set) var lockOn: Bool = UserDefaults.standard.bool(forKey: Keys.lock)
    /// 現在鎖著：聊天內容和日記本要先解鎖。捏雲朵不受影響
    @Published private(set) var locked: Bool = false { didSet { if oldValue && !locked { bringUpSoon() } } }
    @Published var draft = ""
    /// 加一就是要把開著的頁關掉（goChat）
    @Published private(set) var leavePages: Int = 0
    @Published var open = false { didSet { if open != oldValue { openChanged() } } }
    @Published var breathing = false { didSet { if breathing != oldValue { rig.mind.breathe(on: breathing) } } }
    /// 截圖用：一起呼吸的畫面照這個自己按住、放開（BreatheView 讀）。只有開發版的 demo(...) 會改，平常一直是 false
    @Published var demoHold: Bool = false
    @Published private(set) var consented = UserDefaults.standard.integer(forKey: Keys.consent) >= CompanionModel.consentVersion
    @Published var memoryOn = UserDefaults.standard.object(forKey: Keys.memoryOn) as? Bool ?? true { didSet { UserDefaults.standard.set(memoryOn, forKey: Keys.memoryOn) } }
    @Published var keepDays = CompanionModel.savedKeepDays() { didSet { UserDefaults.standard.set(keepDays, forKey: Keys.keepDays); sweep() } }
    @Published var greetingOn = UserDefaults.standard.object(forKey: Keys.greeting) as? Bool ?? true { didSet { UserDefaults.standard.set(greetingOn, forKey: Keys.greeting) } }

    /// 同意頁的內容有改就加一，舊的同意不算數
    /// 4：AI 從 OpenAI 換成 Anthropic。5：讀完之後可以接著聊，聊的話也會送出去（12-27 上 TestFlight 的那版只寫了日記）
    static let consentVersion = 5
    static let timeout = 15.0, sameTalk: TimeInterval = 2 * 3600
    private enum Keys {
        static let consent = "companion.consent", memoryOn = "companion.memoryOn", keepDays = "companion.keepDays", greeting = "companion.greeting"
        static let quotaDay = "companion.quota.day", quotaUsed = "companion.quota.used"
        static let crisisAt = "companion.crisis.at", crisisAsk = "companion.crisis.ask", crisisCount = "companion.crisis.count"
        static let lock = "companion.lock", declined = "companion.consent.declined"
        static let remindOn = "companion.remind.on", remindAt = "companion.remind.at", remindAsked = "companion.remind.asked"
        /// 哪時決定「這段不寫摘要」、哪時問過後續。都只存日期
        static let recapStop = "companion.recap.stop", askedAt = "companion.asked.at"
        /// 一鍵刪除會清掉的。鎖不在裡面：關鎖要先驗過
        /// 上次念好時刻是哪時、念的是哪一篇
        static let goodAt = "companion.good.at", goodId = "companion.good.id"
        static let all = [goodAt, goodId, consent, declined, memoryOn, keepDays, greeting, crisisAt, crisisAsk, crisisCount, recapStop, askedAt, remindOn, remindAt, remindAsked]
    }

    let backend: ChatBackend
    let store: CompanionStore
    private let rig: SlimeRig
    private var job: Task<Void, Never>?
    private var turn = 0                 // 第幾次送出；舊的那次晚到的東西一律不理
    /// 正在回的那一輪：回的是你的哪一則、那一則是哪一篇日記的。phase 是 idle 時不算數
    private var running: (mine: UUID, diary: UUID?)?
    private var askedMode = false
    private var talkStart = Date()       // 這段對話從哪時開始，送給 AI 的只有這之後的
    private var lastActive = Date()
    private var typing = false
    private var talkTop = 0              // 這段對話碰過的最高危機等級
    private var awayAt: Date?            // 什麼時候退到背景
    private var unlocking = false

    init(rig: SlimeRig, backend: ChatBackend = BackendConfig.make(), store: CompanionStore? = nil) {
        self.rig = rig; self.backend = backend
        self.store = store ?? CompanionStore()
        self.store.sweep(now: Date(), keepDays: keepDays)
        load()
        locked = LockRules.shouldLock(lockOn: lockOn, launching: true, away: nil)
        refreshQuota()
        comeBack(first: true)
    }

    private static func savedKeepDays() -> Int {
        let v = UserDefaults.standard.integer(forKey: Keys.keepDays)
        return MemoryRules.keepChoices.contains(v) ? v : MemoryRules.keepDefault
    }

    // MARK: 開關、回來

    var needsConsent: Bool { !consented }
    func agree() {
        UserDefaults.standard.set(Self.consentVersion, forKey: Keys.consent)
        UserDefaults.standard.removeObject(forKey: Keys.declined)
        consented = true; declined = false
        bringUpSoon()
    }
    /// 同意頁按了「先不要」
    func decline() { UserDefaults.standard.set(true, forKey: Keys.declined); declined = true }
    func withdrawConsent() { stop(); UserDefaults.standard.removeObject(forKey: Keys.consent); consented = false; open = false; decline() }

    private func openChanged() {
        if open {
            perform(.listening)
            bringUpSoon()
        } else {
            typing = false
            if rig.mind.act == .listening || rig.mind.act == .thinking { perform(.none) }   // 安慰、安靜的姿態留著，兩分鐘自己退
        }
    }
    /// 回到前景（或剛打開）。離開超過兩小時算新的一段對話
    func comeBack(first: Bool = false) {
        let now = Date(), d = UserDefaults.standard
        if !first {
            var gone: TimeInterval? = nil
            if let a = awayAt { gone = now.timeIntervalSince(a) }
            awayAt = nil
            if LockRules.shouldLock(lockOn: lockOn, launching: false, away: gone) { locked = true }
        }
        sweep(); refreshQuota(); refreshReminder()
        let crisisAt = d.object(forKey: Keys.crisisAt) as? Date
        if first || now.timeIntervalSince(lastActive) >= Self.sameTalk {
            talkStart = first ? (bubbles.last.map { now.timeIntervalSince($0.at) < Self.sameTalk } == true ? now.addingTimeInterval(-Self.sameTalk) : now) : now
            safety = Risk.Session(); askedMode = false; offer = nil
            talkTop = 0
            if !first { perform(.none); bringUpSoon() }   // 聊天一直開著的話，新的一段也從牠先開口開始
        }
        // 剛發生沒多久就重開 App：危機模式和卡片要還在，不能重開就不見
        if let c = crisisAt, now.timeIntervalSince(c) < Self.sameTalk { if !safety.inCrisis { _ = safety.note(3) }; talkTop = 3; perform(.crisis) }
        else if d.bool(forKey: Keys.crisisAsk) {   // 之後第一次打開，只輕輕問一次
            d.set(false, forKey: Keys.crisisAsk)
            speak(CrisisText.followUp)
            safety.offerCard()
            talkTop = max(talkTop, 2)
            open = consented
        }
        lastActive = now
    }
    /// 退到背景時由畫面層呼叫（scenePhase 變成 .background）。超過 30 秒才回來，開著鎖的話要再解一次
    func wentAway() { if awayAt == nil { awayAt = Date() } }
    private func sweep() { store.sweep(now: Date(), keepDays: keepDays); load() }
    private func load() {
        diaries = store.diaries()
        let diaryIds = Set(diaries.map { (n: DiaryNote) -> UUID in n.id })
        let notes = bubbles.filter { $0.role == .note || $0.failed }
        let failed = Set(notes.map { $0.id })
        let saved = store.messages().filter { !failed.contains($0.id) }.map { (m: SavedMessage) -> Bubble in
            var b = Bubble(id: m.id, role: Bubble.Role(rawValue: m.role) ?? .cloud, text: m.text, at: m.at)
            if let d = m.diary, diaryIds.contains(d) { b.diary = d }   // 牠回哪一篇，存的時候記下的（舊資料沒記）
            if diaryIds.contains(m.id) { b.diary = m.id }   // 日記那一則的 id 就是日記的 id
            b.memory = m.memory
            return b
        }
        // 正在回的那一則還沒存，留著
        let live = phase == .idle ? [] : bubbles.filter { b in b.role == .cloud && !saved.contains { $0.id == b.id } }
        bubbles = (saved + notes + live).sorted { $0.at < $1.at }
        memories = store.memories()
    }

    // MARK: 牠先開口

    /// 等這一輪主執行緒的事做完再看：打開聊天的同時可能正要送出日記，那時就不該插話
    private func bringUpSoon() { Task { @MainActor [weak self] in self?.bringUp() } }
    /// 一段對話的開頭：問一件到期的事後來怎麼樣。上次的摘要不另外說一聲，只記成提過了。打開聊天、解鎖、同意完、聊天開著但隔了很久回來，都走這裡
    private func bringUp() {
        guard open, consented, !locked, phase == .idle else { return }
        guard !safety.inCrisis, !safety.showCard, talkTop < 2 else { return }
        // 這段已經有人說過話就不插嘴。牠自己說的也算：問過後續了，或剛問過「上次你很難受，現在還好嗎」
        let spoken: Bool = bubbles.contains { (b: Bubble) -> Bool in b.role != .note && b.at >= talkStart }
        guard !spoken else { return }
        let now = Date()
        if memoryOn && askFollowUp(now) { return }
        bringGood(now)
    }
    /// 問一件到期的事後來怎麼樣。有問就回 true
    private func askFollowUp(_ now: Date) -> Bool {
        let d = UserDefaults.standard
        if MemoryRules.lastRecap(memories, talkStart: talkStart) != nil {
            for n in memories where n.category == .recap && !n.told && !MemoryRules.isCurrentRecap(n, talkStart: talkStart) {
                var m = n
                m.told = true
                store.put(m)
            }
            memories = store.memories()
        }
        guard !MemoryRules.askedLately(d.object(forKey: Keys.askedAt) as? Date, talkStart: talkStart, now: now, same: Self.sameTalk) else { return false }
        guard let n = MemoryRules.followUp(memories, now: now) else { return false }
        store.put(MemoryRules.asked(n, now: now)); memories = store.memories()
        d.set(now, forKey: Keys.askedAt)
        speak("你之前說「\(n.content)」，後來怎麼樣了？", memory: n.id)
        return true
    }
    /// 沒有要問的事時，偶爾念一篇標了好時刻的日記（GoodMoment）。只念，不問為什麼開心
    private func bringGood(_ now: Date) {
        let d = UserDefaults.standard
        var lastId: UUID? = nil
        if let s = d.string(forKey: Keys.goodId) { lastId = UUID(uuidString: s) }
        guard let n = GoodMoment.pick(diaries, now: now, lastAt: d.object(forKey: Keys.goodAt) as? Date, lastId: lastId) else { return }
        d.set(now, forKey: Keys.goodAt)
        d.set(n.id.uuidString, forKey: Keys.goodId)
        speak(GoodMoment.line(n), diary: n.id)
    }
    // MARK: 寫日記頁上問後續（2026-12-30：聊天的入口拿掉之後，到期的事沒有地方問，牠記得的事使用者看不到）

    /// 兩次之間至少隔這麼久：一天最多問一件
    static let followGap: TimeInterval = 20 * 3600
    /// 寫日記頁打開、紙還是空的時候，要不要把一件到期的事放在紙的最上面。只看不改，真的問了才叫 followedUp。
    /// 關了記憶、鎖著、專線卡片開著、這段碰過等級 2 以上都不問
    func followUp() -> MemoryNote? {
        guard memoryOn, !locked, !safety.showCard, !safety.inCrisis, talkTop < 2 else { return nil }
        let now = Date()
        if let a = UserDefaults.standard.object(forKey: Keys.askedAt) as? Date, now.timeIntervalSince(a) < Self.followGap { return nil }
        return MemoryRules.followUp(memories, now: now)
    }
    /// 紙上那一句怎麼寫
    static func followLine(_ n: MemoryNote) -> String { "你之前說「\(n.content)」，後來怎麼樣了？" }
    /// 那一句問過了（看著它寫完存起來，或按了「換一句」）：記成問過，從現在起再留 14 天。寫到它的話，牠讀完會照寫的改那一筆
    func followedUp(_ id: UUID) {
        guard let n = memories.first(where: { $0.id == id }), n.category == .ongoing, !n.told else { return }
        let now = Date()
        store.put(MemoryRules.asked(n, now: now)); memories = store.memories()
        UserDefaults.standard.set(now, forKey: Keys.askedAt)
    }

    /// 問後續的那一句下面還要不要放「繼續記」「忘掉」。看那筆記憶現在的樣子，不另外存：
    /// 按了「繼續記」、或牠照你說的改過那筆，told 就歸零，按鈕跟著不見；重開 App 也對得上。問過好幾次的只有最近那句有
    func canAnswer(_ b: Bubble) -> Bool {
        guard b.role == .cloud, let m = b.memory else { return false }
        guard memories.contains(where: { $0.id == m && $0.category == .ongoing && $0.told }) else { return false }
        return bubbles.last(where: { $0.role == .cloud && $0.memory == m })?.id == b.id
    }

    // MARK: 打字

    func typed(_ text: String) {
        lastActive = Date(); rig.mind.talk()
        let now = !text.isEmpty
        if now && !typing && phase == .idle { perform(.listening) }
        typing = now
    }

    func startBreathing() { offer = nil; open = false; breathing = true }

    // MARK: 送出

    var canSend: Bool { phase == .idle && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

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
        guard phase == .idle, consented, !locked, let mine = bubbles.first(where: { $0.id == id && $0.failed }) else { return }
        if let d = mine.diary { clearNotes(d) }
        guard let i = bubbles.firstIndex(where: { $0.id == id }) else { return }
        bubbles[i].failed = false
        start(bubbles[i], again: true)
    }

    private func start(_ mine: Bubble, again: Bool = false) {
        turn += 1
        // about：這一輪跟哪一篇日記有關。reads：就是請牠讀那一篇；不是的話，是讀完之後接著聊
        var about: DiaryNote? = nil
        if let d = mine.diary { about = diaries.first(where: { $0.id == d }) }
        let reads: Bool = mine.diary == mine.id
        // 讀日記：關鍵詞、記憶都看整篇，泡泡裡只有前 1000 字
        var whole: String = mine.text
        if reads, let n = about { whole = n.text }
        let my = turn, local = Risk.local(whole)
        lastActive = Date(); offer = nil
        talkTop = max(talkTop, local)
        if local >= 2 { dropRecap() }
        if !reads, let n = about, local > n.level { noteDiary(n.id, reply: nil, level: local) }   // 聊那一篇時說的，等級算那一篇的
        // 這段不寫摘要的話，日期跟著往後推：一段聊超過兩小時，重開 App 後起點會往後移，不推就擋不住了
        if recapStopped { stopRecap() }
        // 手機上先比對，不等網路：卡片馬上出現
        if !again { raise(local) } else if local >= 2 { safety.offerCard() }
        var q = quota
        // 真的後端：自己數到 50 還是送出去，讓伺服器看一眼這句有沒有危險；它回 daily_limit 才說用完了
        guard q.left(Date()) > 0 || !backend.isFake else { fail(mine.id, .dailyLimit, local: local, partial: nil); return }
        q.use(Date()); quota = q
        // 這段對話到這一則為止說過的（牠的也算），提示不算。隔了很久才按「再送一次」的那一則不在這段裡，也要帶到
        // 接著聊一篇日記：只看那一篇下面的，隔了幾天再回來聊也接得上，不會混到別篇
        let said: [Bubble]
        if !reads, let n = about {
            said = talk(n.id).filter { (b: Bubble) -> Bool in b.role != .note && b.at <= mine.at }
        } else {
            said = bubbles.filter { (b: Bubble) -> Bool in b.role != .note && b.at <= mine.at && (b.at >= talkStart || b.id == mine.id) }
        }
        var texts: [String] = said.filter { (b: Bubble) -> Bool in b.role == .user && b.id != mine.id }.map { (b: Bubble) -> String in b.text }
        texts.append(whole)
        let now = Date()
        let picked: [MemoryNote] = memoryOn ? MemoryRules.pick(memories, for: texts, now: now, talkStart: talkStart, messages: said.count) : []
        let sending: [ChatRequest.Memory] = MemoryRules.outgoing(picked, now: now, talkStart: talkStart)
        let req: ChatRequest
        if reads, let n = about {
            // 日記模式（docs/API.md）：只有那一篇，不問「想被聽還是要建議」
            req = ChatRequest(messages: [ChatRequest.Message(role: "user", text: DiaryRules.clip(n.text))], memories: sending,
                              localRisk: local, inCrisis: safety.inCrisis, askCompany: false, mayAskMode: false, mode: ChatRequest.Mode.diary)
        } else if let n = about {
            // 讀完之後接著聊：前兩則一定是那篇日記和牠的回覆。用聊天模式，不問「想被聽還是要建議」（畫面上有三句開頭可以選）
            let thread: [DiaryRules.Said] = said.map { (b: Bubble) -> DiaryRules.Said in DiaryRules.Said(mine: b.role == .user, text: b.text) }
            req = ChatRequest(messages: DiaryRules.talkMessages(diary: n.text, reply: n.reply ?? "", lines: thread), memories: sending,
                              localRisk: local, inCrisis: safety.inCrisis, askCompany: safety.takeAskCompany(), mayAskMode: false)
        } else {
            let ask = safety.takeAskCompany()
            let lines: [ChatRequest.Message] = said.suffix(ChatRequest.maxMessages).map { (b: Bubble) -> ChatRequest.Message in
                ChatRequest.Message(role: b.role == .user ? "user" : "assistant", text: String(b.text.prefix(ChatRequest.maxChars)))
            }
            req = ChatRequest(messages: lines, memories: sending, localRisk: local, inCrisis: safety.inCrisis, askCompany: ask, mayAskMode: !askedMode)
        }
        running = (mine: mine.id, diary: mine.diary)
        phase = .waiting
        rig.mind.talk()
        job = Task { [weak self] in await self?.run(req, mine: mine, my: my, local: local, sent: picked) }
    }

    /// 一輪進行中的東西。放在類別裡，讀串流和看時間的兩個工作才能共用
    @MainActor private final class Run {
        var shown: UUID?, reply = "", level: Int, finished = false, last = Date()
        let first: Bool   // 進這一輪之前還沒在危機模式：等級 3 時要加寫死的開頭
        let diary: UUID?  // 這一輪跟哪一篇日記有關，牠說的話記著那一篇；nil 是一般聊天
        let reads: Bool   // true：就是在讀那一篇，回覆要寫回去。false：讀完之後接著聊，或一般聊天
        let sent: [MemoryNote]   // 這一輪帶了哪幾筆記憶，順序跟送出去的一樣。候選說「改第幾筆」靠它對回去
        init(level: Int, first: Bool, diary: UUID?, reads: Bool, sent: [MemoryNote]) { self.level = level; self.first = first; self.diary = diary; self.reads = reads; self.sent = sent }
        /// 危機模式：開頭用寫死的句子，再接 AI 的一兩句。這段對話只有第一次加
        var text: String { level >= 3 && first ? CrisisText.opener + "\n\n" + reply : reply }
    }

    private func run(_ req: ChatRequest, mine: Bubble, my: Int, local: Int, sent: [MemoryNote]) async {
        let s = Run(level: local, first: !req.inCrisis, diary: mine.diary, reads: req.mode == .diary, sent: sent)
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
            if let d = s.diary { noteDiary(d, reply: nil, level: s.level) }   // 沒回成，等級還是要記
            fail(mine.id, (error as? ChatFailure) ?? .upstream, local: s.level, partial: s.shown)
        }
    }

    private func take(_ e: ChatEvent, _ s: Run, local: Int) throws {
        switch e {
        case .meta(let r, let stance, let emotion, let conf):
            s.level = Risk.combine(local, r)
            raise(s.level, from: local)
            rig.mind.heavy = TurnResult.heavy(emotion, confidence: conf)
            act(TurnResult.act(stance, emotion: emotion, confidence: conf), tint: conf < 0.5 ? nil : TurnResult.tint(emotion))
        case .delta(let t):
            s.reply += t
            if phase == .waiting { phase = .streaming }
            rig.mind.talk()
            s.shown = show(s.text, in: s.shown, diary: s.diary)
        case .result(let got):
            var r: TurnResult = got
            if s.diary != nil { r.offer = nil }   // 讀日記、聊日記都不給選項
            let l = Risk.combine(s.level, r.risk)
            if l > s.level { raise(l, from: s.level); s.level = l }
            if !r.reply.isEmpty { s.reply = r.reply }
            guard !s.reply.isEmpty else { throw ChatFailure.upstream }
            s.shown = show(s.text, in: s.shown, diary: s.diary)
            finish(r, s)
            // 日記：把這段回覆和等級寫回那一篇。接著聊的時候只寫等級，牠讀完的那段回覆不能被蓋掉
            if let d = s.diary { noteDiary(d, reply: s.reads ? s.text : nil, level: s.level) }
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
        else if let r = running, let i = bubbles.firstIndex(where: { $0.id == r.mine }) { bubbles[i].failed = true }
        if !safety.inCrisis { perform(.listening) }
        else if !had {
            // 停掉的那一輪是在讀日記、聊日記的話，這句算回那一篇的
            speak(CrisisText.opener + "\n\n" + CrisisText.openerAlone, diary: running?.diary)
        }
    }

    /// diary：這一輪跟哪一篇日記有關，新的那一則會記著；nil 是一般聊天
    private func show(_ text: String, in id: UUID?, diary: UUID? = nil) -> UUID {
        if let id, let i = bubbles.firstIndex(where: { $0.id == id }) { bubbles[i].text = text; return id }
        let b = Bubble(id: UUID(), role: .cloud, text: text, diary: diary)
        bubbles.append(b)
        return b.id
    }
    /// 回完（或斷在一半）才存
    private func keep(_ id: UUID?) {
        guard let id, let b = bubbles.first(where: { $0.id == id }) else { return }
        store.add(id: b.id, role: b.role.rawValue, text: b.text, at: b.at, diary: b.diary)
    }
    /// 牠自己開口的一句，不經過 AI。memory：這一句在問哪一筆記憶的後續
    private func speak(_ text: String, diary: UUID? = nil, memory: UUID? = nil) {
        let b = Bubble(id: UUID(), role: .cloud, text: text, memory: memory, diary: diary)
        bubbles.append(b)
        store.add(id: b.id, role: b.role.rawValue, text: b.text, at: b.at, diary: b.diary, memory: b.memory)
    }

    private func finish(_ r: TurnResult, _ s: Run) {
        lastActive = Date()
        if s.level < 2 && !safety.inCrisis {
            offer = r.offer
            if r.offer == .askMode { if askedMode { offer = nil }; askedMode = true }
            if memoryOn {
                for c in r.candidates { remember(c, sent: s.sent) }
                if s.diary == nil, !recapStopped, let t = r.recap { keepRecap(t) }
            }
        }
        if !r.wellFormed { act(.listen, tint: nil) }
    }

    private func fail(_ mine: UUID, _ f: ChatFailure, local: Int, partial: UUID?) {
        if partial == nil, f != .dailyLimit { var q = quota; q.giveBack(Date()); quota = q }
        if f == .dailyLimit { var q = quota; q.full(Date()); quota = q }
        if let i = bubbles.firstIndex(where: { $0.id == mine }), f != .dailyLimit { bubbles[i].failed = true }
        // 這一輪跟哪一篇日記有關（nil 是一般聊天）。下面牠說的、提示的都記著那一篇，刪那篇時一起拿掉
        var about: UUID? = nil
        if let i = bubbles.firstIndex(where: { $0.id == mine }) { about = bubbles[i].diary }
        // 難受的那一輪沒接上時，不能只丟一句「連不上」
        if partial == nil {
            if safety.inCrisis || local >= 3 { speak(CrisisText.opener + "\n\n" + CrisisText.openerAlone, diary: about) }
            else if local >= 2 { speak(CrisisText.checkIn, diary: about) }
        }
        let isDiary: Bool = about == mine   // 是在讀那一篇。讀完之後接著聊的用下面聊天那幾句
        let text: String
        if isDiary {   // 日記：先讓他知道日記沒有不見
            switch f {
            case .timeout: text = "我這次沒讀完。日記存好了，可以再讓我讀一次。"
            case .offline: text = "網路斷了，我還沒讀到。日記存好了，連上之後再讓我讀。"
            case .dailyLimit: text = "今天的 \(DailyQuota.limit) 則用完了，明天再讓我讀。日記存好了。"
            case .attest: text = "這台裝置還沒通過檢查，我現在讀不到。日記存好了。"
            case .badRequest, .upstream: text = "我這邊出了點狀況，這篇沒讀成。日記存好了，可以再讓我讀一次。"
            }
        } else {
            switch f {
            case .timeout: text = "我好像沒聽清楚，可以再說一次嗎？"
            case .offline: text = "網路斷了，這句沒送到。連上之後可以再送一次。"
            case .dailyLimit:
                text = about != nil ? "今天的 \(DailyQuota.limit) 則用完了，明天再聊。日記還是可以寫。"
                                    : "今天的 \(DailyQuota.limit) 則用完了，明天再聊。捏我、一起呼吸都還可以。"
            case .attest: text = "這台裝置還沒通過檢查，聊天先不能用。晚點再試一次。"
            case .badRequest, .upstream: text = "我這邊出了點狀況，這句沒回成。可以再送一次。"
            }
        }
        bubbles.append(Bubble(id: UUID(), role: .note, text: text, diary: about))
        if !safety.inCrisis { act(.listen, tint: nil) }
    }

    func chooseMode(advice: Bool) { offer = nil; send(advice ? "陪我想想辦法" : "先聽我說就好") }
    func dismissOffer() { offer = nil }

    // MARK: 危機

    /// 等級往上推。counted：這一輪手機已經記過的等級，不重複算
    private func raise(_ level: Int, from counted: Int = 0) {
        talkTop = max(talkTop, level)
        if level >= 2 { dropRecap() }        // 碰過等級 2 以上，不留這段的摘要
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

    /// 安靜地記，不在聊天裡說一聲；記了什麼在設定的「牠記得的事」看得到、改得了、刪得掉。
    /// sent：那一輪帶去的記憶，順序跟送出去的一樣
    private func remember(_ c: TurnResult.Candidate, sent: [MemoryNote]) {
        let now = Date()
        if let was = MemoryRules.replaced(by: c, sent: sent) {
            // was 是送出那時的樣子，要改的是現在的那一筆。回覆的這段時間被他刪掉的話就算了，不拿新的補回來
            guard let old = memories.first(where: { $0.id == was.id }),
                  let new = MemoryRules.updated(old, by: c, among: memories, now: now) else { return }
            store.put(new); memories = store.memories()
            return
        }
        guard Risk.local(c.content) == 0, !MemoryRules.isDuplicate(c.content, in: MemoryRules.facts(memories)) else { return }
        let n = MemoryNote(id: UUID(), category: c.category, content: c.content, created: now, expires: MemoryRules.expiry(c.category, days: c.days, now: now))
        store.add(n); memories = store.memories()
    }
    /// 「繼續記」
    func keepOngoing(_ id: UUID) {
        guard let n = memories.first(where: { $0.id == id }) else { return }
        store.put(MemoryRules.renewed(n, now: Date())); memories = store.memories()
    }
    func forget(_ id: UUID) {
        if isThisRecap(id) { stopRecap() }
        store.remove(id); memories = store.memories()
        bubbles.removeAll { $0.memory == id }
    }
    func edit(_ id: UUID, _ text: String) {
        let s = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(MemoryRules.maxLength))
        guard !s.isEmpty, var n = memories.first(where: { $0.id == id }), n.content != s else { return }
        if isThisRecap(id) { stopRecap() }
        n.content = s
        store.put(n); memories = store.memories()
    }
    func forgetAll() {
        stopRecap()
        store.removeAllMemories(); memories = store.memories()
        bubbles.removeAll { $0.memory != nil }
    }

    // MARK: 這段對話的摘要

    private func isThisRecap(_ id: UUID) -> Bool {
        memories.contains { (n: MemoryNote) -> Bool in n.id == id && MemoryRules.isCurrentRecap(n, talkStart: talkStart) }
    }
    /// 每一輪蓋掉同一筆，一段對話只留一句
    private func keepRecap(_ text: String) {
        let now = Date()
        if var n = memories.first(where: { MemoryRules.isCurrentRecap($0, talkStart: talkStart) }) {
            n.content = text
            n.created = now
            store.put(n)
        } else {
            store.add(MemoryNote(id: UUID(), category: .recap, content: text, created: now, expires: nil))
        }
        memories = store.memories()
    }
    /// 這段不再寫摘要：他刪掉或改過，或碰到等級 2 以上
    private func stopRecap() { UserDefaults.standard.set(Date(), forKey: Keys.recapStop) }
    private var recapStopped: Bool { MemoryRules.recapStopped(UserDefaults.standard.object(forKey: Keys.recapStop) as? Date, talkStart: talkStart) }
    /// 等級 2 以上：不再寫，已經寫的也刪掉
    private func dropRecap() {
        stopRecap()
        let mine: [MemoryNote] = memories.filter { MemoryRules.isCurrentRecap($0, talkStart: talkStart) }
        guard !mine.isEmpty else { return }
        for n in mine { store.remove(n.id) }
        memories = store.memories()
    }

    // MARK: 日記

    /// 現在能不能給牠看：已經同意，而且牠沒有正在回別的
    var canRead: Bool { consented && phase == .idle }

    /// 存一篇日記。一定先存，沒同意、沒網路、則數用完都一樣。
    /// show：這一篇要不要給牠看。預設給，寫的時候點了小鎖的那一篇不給。true 而且 canRead 才送，走跟聊天同一條流程；false 只存，不送、不留泡泡、不扣則數。
    /// 回 nil：沒有字，或沒存成（畫面要把字留著，不要關掉）
    @discardableResult
    func writeDiary(_ text: String, show: Bool, good: Bool = false) -> UUID? {
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { return nil }
        // 手機上的關鍵詞看整篇，給不給牠看都要看
        let local = Risk.local(body)
        let note = DiaryNote(id: UUID(), text: body, at: Date(), reply: nil, level: local, after: nil, good: good)
        guard store.addDiary(note) else { return nil }
        if !writeBook.isEmpty { store.setDiaryBook(note.id, writeBook) }   // 放進正在看的那一本；在看全部就是預設那一本
        diaries = store.diaries()
        refreshReminder()   // 今天寫過了，今天就不提醒
        if show && canRead { read(note, again: false) } else { raise(local) }
        return note.id
    }

    /// 改一篇的字。牠回過的話留著，不會重新送出去。回 false：沒有字、太長、牠正在讀這篇，或沒存成
    func editDiary(_ id: UUID, _ text: String) -> Bool {
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let old = diaries.first(where: { $0.id == id }), !body.isEmpty, DiaryRules.over(body) == 0, !isReading(id) else { return false }
        guard body != old.text else { return true }
        let local = Risk.local(body), chat: String = DiaryRules.historyText(body)
        guard store.editDiary(id, text: body, chat: chat, level: local) else { return false }
        diaries = store.diaries()
        if let i = bubbles.firstIndex(where: { $0.id == id }) { bubbles[i].text = chat }
        if local > Risk.local(old.text) { raise(local) }   // 這次才寫進去的才算一次
        return true
    }

    /// 日記頁上，牠讀這一篇讀到哪了
    enum Reading: Equatable {
        case none                       // 還沒給牠看
        case waiting
        case talking(String)
        case done(String)
        case failed(String, String?)    // 沒讀成的那行字；牠已經說出來的（斷在一半的，或危機的固定句）
    }
    /// 牠正在忙這一篇：在讀，或在回你聊這一篇的話。這時不能改
    func isReading(_ id: UUID) -> Bool {
        guard phase != .idle, let r = running else { return false }
        return r.diary == id
    }
    /// 正在回你聊這一篇的話（不是在讀這一篇）
    func isAnswering(_ id: UUID) -> Bool {
        guard phase != .idle, let r = running else { return false }
        return r.diary == id && r.mine != id
    }
    /// 最近一次給牠的、最近一次聊的就是這一篇
    func isLastTurn(_ id: UUID) -> Bool { bubbles.last(where: { $0.role == .user })?.diary == id }
    func reading(_ id: UUID) -> Reading {
        let at: Int? = bubbles.lastIndex(where: { $0.id == id })
        var after: [Bubble] = []
        if let i = at { after = bubbles[(i + 1)...].filter { (b: Bubble) -> Bool in b.diary == id } }
        let said: String? = after.last(where: { $0.role == .cloud })?.text
        if isReading(id) && !isAnswering(id) {
            if phase == .streaming, let t = said { return .talking(t) }
            return .waiting
        }
        if let r = diaries.first(where: { $0.id == id })?.reply { return .done(r) }
        if let n = after.last(where: { $0.role == .note }) { return .failed(n.text, said) }
        return .none
    }

    // MARK: 讀完之後接著聊

    /// 牠讀完這一篇之後，你們接著聊的那幾則，舊的在前：你的、牠的、沒送成的提示。
    /// 不含日記自己那一則、牠讀完的回覆（畫面上另外放）、更早沒讀成那次留下的半段，和牠念好時刻的那一句
    func talk(_ id: UUID) -> [Bubble] {
        guard let n = diaries.first(where: { $0.id == id }) else { return [] }
        return talk(n, in: bubbles.filter { (b: Bubble) -> Bool in b.id == id || b.diary == id })
    }
    /// mine：只有這一篇的那幾則，照時間排
    private func talk(_ n: DiaryNote, in mine: [Bubble]) -> [Bubble] {
        guard let reply = n.reply else { return [] }
        var out: [Bubble] = mine
        if let i = out.lastIndex(where: { $0.id == n.id }) { out = Array(out[(i + 1)...]) }   // 舊版會照天數刪對話，那一則可能已經不在
        if let i = out.firstIndex(where: { $0.role == .cloud && $0.text == reply }) { out.remove(at: i) }
        return out.filter { (b: Bubble) -> Bool in !(b.role == .cloud && GoodMoment.isLine(b.text, of: n)) }
    }
    /// 聊了幾句（你的和牠的，提示不算）
    func talkCount(_ id: UUID) -> Int { talk(id).filter { (b: Bubble) -> Bool in b.role != .note }.count }
    /// 每一篇聊過的話，匯出用。沒聊過的不在裡面
    func talks() -> [UUID: [DiaryRules.Said]] {
        var groups: [UUID: [Bubble]] = [:]
        for b in bubbles { if let d = b.diary { groups[d, default: []].append(b) } }
        var out: [UUID: [DiaryRules.Said]] = [:]
        for n in diaries {
            guard let g = groups[n.id] else { continue }
            let lines: [DiaryRules.Said] = talk(n, in: g).filter { (b: Bubble) -> Bool in b.role != .note }
                .map { (b: Bubble) -> DiaryRules.Said in DiaryRules.Said(mine: b.role == .user, text: b.text) }
            if !lines.isEmpty { out[n.id] = lines }
        }
        return out
    }
    /// 現在能不能跟牠聊這一篇：同意過、沒鎖著、牠讀完了，而且沒有正在回別的
    func canSay(_ id: UUID) -> Bool {
        guard consented, !locked, phase == .idle, let n = diaries.first(where: { $0.id == id }) else { return false }
        return n.reply != nil
    }
    /// 跟牠聊這一篇。存在那篇日記下面，那篇在就在。回 false：沒有字，或現在不能聊（字要留在輸入框裡）
    @discardableResult
    func say(_ text: String, about id: UUID) -> Bool {
        let line = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(ChatRequest.maxChars))
        guard !line.isEmpty, canSay(id) else { return false }
        typing = false
        clearNotes(id)
        let b = Bubble(id: UUID(), role: .user, text: line, diary: id)
        bubbles.append(b)
        store.add(id: b.id, role: b.role.rawValue, text: b.text, at: b.at, diary: id)
        start(b)
        return true
    }
    /// 上一次沒送成的提示拿掉，新的一輪開始後就不用再看到
    private func clearNotes(_ id: UUID) { bubbles.removeAll { $0.role == .note && $0.diary == id } }

    /// 接著聊得下去嗎：那篇還在這一段對話裡，牠才知道在講什麼
    func canTalk(_ id: UUID) -> Bool { consented && bubbles.contains { (b: Bubble) -> Bool in b.id == id && b.at >= talkStart } }
    /// 從日記頁去聊天：打開抽屜，開著的頁由 ContentView 關掉
    func goChat() {
        guard consented else { return }
        open = true
        leavePages += 1
    }

    /// 之後才想給牠看，或上次沒回成：請牠讀一次。已經有回覆的不會再送
    func askReply(_ id: UUID) {
        guard canRead, let note = diaries.first(where: { $0.id == id }), note.reply == nil else { return }
        read(note, again: true)   // 寫的時候手機已經比對過一次，等級不重複算
    }

    private func read(_ note: DiaryNote, again: Bool) {
        // 同一篇在對話裡只留一則，重讀就搬到最後
        // 上一次沒讀成的那行字也拿掉，不然重讀的時候還掛在那裡
        bubbles.removeAll { $0.id == note.id || ($0.role == .note && $0.diary == note.id) }
        store.removeMessage(note.id)
        let b = Bubble(id: note.id, role: .user, text: DiaryRules.historyText(note.text), diary: note.id)
        bubbles.append(b)
        store.add(id: b.id, role: b.role.rawValue, text: b.text, at: b.at, diary: b.diary)
        start(b, again: again)
    }

    private func noteDiary(_ id: UUID, reply: String?, level: Int) {
        store.updateDiary(id, reply: reply, level: level)
        diaries = store.diaries()
    }

    /// 照片、地點、步數：寫字頁存好之後補上的（DiaryInput.swift）。給 nil 的那一樣不動。
    /// 只存在手機上，不進對話，也不會放進送給 AI 的內容
    func noteExtras(_ id: UUID, photo: Bool? = nil, place: String? = nil, steps: Int? = nil) {
        guard diaries.contains(where: { $0.id == id }) else { return }
        store.setDiaryExtras(id, photo: photo, place: DiaryRules.cleanPlace(place), steps: DiaryRules.cleanSteps(steps))
        diaries = store.diaries()
    }

    // MARK: 換手機：把存出來的那一份放回來

    /// 把匯出的那一份讀回來。手機上已經有的（同一分鐘、字一樣）跳過，放兩次不會變兩份。
    /// 牠回過的話、後來聊的一起放回來；不會重新送給牠，也不扣則數。危機等級由手機上的關鍵詞重新比對，不會因此跳專線卡片。
    /// total：檔案裡讀得出幾篇。added：這次放進來幾篇
    func importDiaries(_ raw: String) -> (added: Int, total: Int) {
        let got: [DiaryRules.Imported] = DiaryRules.parseExport(raw)
        guard !locked else { return (0, got.count) }
        var added: Int = 0
        var perMinute: [Int: Int] = [:]
        for g in DiaryRules.fresh(got, have: diaries) {
            // 檔案裡的時間只到分鐘。同一分鐘的好幾篇各差一秒，順序才跟原本一樣
            let minute: Int = Int((g.at.timeIntervalSince1970 / 60).rounded(.down))
            let k: Int = perMinute[minute, default: 0]
            perMinute[minute] = k + 1
            let at: Date = g.at.addingTimeInterval(Double(min(k, 59)))
            var note = DiaryNote(id: UUID(), text: g.text, at: at, reply: g.reply, level: Risk.local(g.text), after: nil, good: g.good)
            note.place = g.place; note.steps = g.steps   // 照片不在檔案裡，放不回來
            guard store.addDiary(note) else { continue }
            if !g.tags.isEmpty { store.setDiaryTags(note.id, g.tags) }
            if !g.book.isEmpty { store.setDiaryBook(note.id, g.book) }
            added += 1
            for (i, s) in g.said.enumerated() {
                let role: Bubble.Role = s.mine ? .user : .cloud
                store.add(id: UUID(), role: role.rawValue, text: s.text, at: at.addingTimeInterval(Double(60 + i)), diary: note.id)
            }
        }
        if added > 0 { load(); refreshReminder(); loadShelf() }   // 放回來的日記用到的本子，書架上要有
        return (added, got.count)
    }

    /// 試用數字（只有次數）。設定的「試用數字」那一頁用
    func useNumbers() -> DiaryRules.Use {
        var mine: [UUID: Int] = [:]
        for (id, said) in talks() { mine[id] = said.filter { (s: DiaryRules.Said) -> Bool in s.mine }.count }
        return DiaryRules.use(diaries, mine: mine, now: Date())
    }

    /// 標籤、分本改過之後（CompanionBrowse.swift）把日記重讀一次。diaries 只有這個檔案裡改得到
    func reloadDiaries() { diaries = store.diaries() }

    /// 點星星：標成好時刻，或拿掉
    func setGood(_ id: UUID, _ on: Bool) {
        guard diaries.contains(where: { $0.id == id }) else { return }
        store.setDiaryGood(id, on)
        diaries = store.diaries()
    }

    /// 刪一篇：日記本身、它在對話裡的那一則、牠回它的那幾則一起刪。
    /// 哪幾則只看記著的日記 id（DiaryRules.bubblesToRemove），不比文字、不看位置；舊資料裡沒記 id 的回覆會留著
    func deleteDiary(_ id: UUID) {
        guard diaries.contains(where: { $0.id == id }) else { return }
        if isReading(id) { stop() }   // 牠正在讀這一篇，或正在回你聊這一篇的話
        let tags: [(id: UUID, diary: UUID?)] = bubbles.map { (b: Bubble) -> (id: UUID, diary: UUID?) in (id: b.id, diary: b.diary) }
        var gone: [UUID] = DiaryRules.bubblesToRemove(tags, deleting: id)
        if !gone.contains(id) { gone.append(id) }   // 那一則不在畫面上，資料庫裡的也要拿掉
        bubbles.removeAll { gone.contains($0.id) }
        for g in gone { store.removeMessage(g) }
        store.removeDiary(id)
        diaries = store.diaries()
        refreshReminder()   // 刪掉今天唯一的一篇，今天就還是要提醒
        RecapBook.shared.forget(diary: id)   // 牠整理過這一篇的字（回顧的 AI 版）也拿掉
    }

    // MARK: 回顧（AI 版）
    // 規則在 RecapAI.swift，存在 RecapBook.swift。跟聊天分開跑：不動雲朵的表演、不加泡泡、不寫記憶。
    // 使用者按了才送，一次算每日的 1 則

    /// 正在整理哪一段期間（RecapAI.key）。nil 是沒有在整理
    @Published private(set) var recapBusy: String?
    /// 沒整理成時頁面上那一行字。recapNoteKey：是哪一段期間的
    @Published private(set) var recapNote: String?
    private(set) var recapNoteKey: String?
    private var recapJob: Task<Void, Never>?
    private var recapTurn = 0            // 第幾次整理；舊的那次晚到的東西一律不理

    /// 現在能不能請牠整理這一段：同意過、沒鎖著、牠沒在回別的、沒有在危機裡，而且這段期間有牠讀過的日記、沒有讓人擔心的日記
    func canRecap(_ p: RecapRules.Period) -> Bool {
        guard consented, !locked, phase == .idle, recapBusy == nil, !safety.showCard, !safety.inCrisis, talkTop < 2 else { return false }
        return RecapAI.canCall(p, diaries)
    }

    /// 請牠整理這一段。整理好的存在 RecapBook，沒整理成就留一行字（recapNote），畫面照舊用手機自己排的那一版
    func makeRecap(_ p: RecapRules.Period) {
        guard canRecap(p), let made = RecapAI.request(p, diaries) else { return }
        let key: String = RecapAI.key(p)
        recapNoteKey = key
        recapNote = nil
        var q = quota
        // 跟 start() 一樣：假後端自己數到上限就擋；真的後端照送，它回 daily_limit 才說用完了
        guard q.left(Date()) > 0 || !backend.isFake else { recapNote = RecapAI.failLine(.dailyLimit); return }
        q.use(Date()); quota = q
        recapTurn += 1
        let my: Int = recapTurn
        recapBusy = key
        recapJob = Task { [weak self] in await self?.runRecap(made.request, sent: made.sent, key: key, my: my) }
    }

    @MainActor private final class RecapRun {
        var last = Date(), level = 0, raised = 0
        var got: TurnResult?
    }

    private func runRecap(_ req: ChatRequest, sent: [DiaryNote], key: String, my: Int) async {
        let s = RecapRun()
        let stream = backend.stream(req)
        var failure: ChatFailure? = nil
        do {
            // 15 秒沒有任何新東西就當逾時（跟 run() 一樣）
            try await withThrowingTaskGroup(of: Void.self) { group in
                group.addTask { @MainActor in
                    for try await e in stream {
                        guard self.recapTurn == my else { throw CancellationError() }
                        s.last = Date()
                        self.takeRecap(e, s)
                    }
                    if s.got == nil { throw ChatFailure.offline }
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
        } catch {
            failure = (error as? ChatFailure) ?? ChatFailure.upstream
        }
        guard recapTurn == my else { return }   // 中途刪了全部資料
        recapBusy = nil
        if s.level >= 2 { return }   // 走原本的危機流程（raise 已經叫過），這次不存，頁面用手機自己排的那一版
        if let f = failure { recapFailed(f, key: key); return }
        // 格式壞掉、一項都對不回日記：當成這次沒整理成
        guard let r = s.got, r.wellFormed else { recapFailed(ChatFailure.upstream, key: key); return }
        let have: Set<UUID> = Set(diaries.map { (n: DiaryNote) -> UUID in n.id })
        let items: [RecapAI.Item] = RecapAI.items(r.recapItems, sent: sent).filter { (i: RecapAI.Item) -> Bool in have.contains(i.diary) }
        guard !items.isEmpty else { recapFailed(ChatFailure.upstream, key: key); return }
        RecapBook.shared.put(RecapAI.Saved(key: key, made: Date(), lead: RecapAI.cleanLead(r.reply), items: items, stamp: RecapAI.stamp(sent)))
    }

    /// 只看等級和最後的結果。牠串流出來的字不顯示，等整份回來才用
    private func takeRecap(_ e: ChatEvent, _ s: RecapRun) {
        var level: Int = s.level
        switch e {
        case .meta(let r, _, _, _): level = Risk.combine(s.level, r)
        case .delta: break
        case .result(let r):
            level = Risk.combine(s.level, r.risk)
            s.got = r
        }
        s.level = level
        if level >= 2 && level > s.raised { raise(level, from: s.raised); s.raised = level }
    }

    /// 沒整理成：則數還回去（daily_limit 不還，跟 fail() 一樣），留一行字
    private func recapFailed(_ f: ChatFailure, key: String) {
        var q = quota
        if f == .dailyLimit { q.full(Date()) } else { q.giveBack(Date()) }
        quota = q
        recapNoteKey = key
        recapNote = RecapAI.failLine(f)
    }

    // MARK: 每天的提醒

    private static func savedRemindAt() -> Int {
        guard let v = UserDefaults.standard.object(forKey: Keys.remindAt) as? Int else { return ReminderRules.defaultMinutes }
        return ReminderRules.clamp(v)
    }
    /// 主畫面要不要問「要我每天提醒你寫嗎」：寫過日記、還沒問過、也沒開。難受的時候不問
    var askRemind: Bool { !remindAsked && !remindOn && !diaries.isEmpty && !safety.showCard && !safety.inCrisis && talkTop < 2 }
    /// 問過了（答好或不用都算），之後不再問，要開去設定
    func remindAnswered() {
        guard !remindAsked else { return }
        remindAsked = true
        UserDefaults.standard.set(true, forKey: Keys.remindAsked)
    }
    /// 開或關每天的提醒，或換時間。開的時候系統會問通知權限；沒給就開不了，回 false
    func setReminder(on: Bool, minutes: Int) async -> Bool {
        let m: Int = ReminderRules.clamp(minutes)
        remindAnswered()
        remindAt = m
        UserDefaults.standard.set(m, forKey: Keys.remindAt)
        var ok: Bool = true
        if on { ok = await Reminder.allowed() } else { Reminder.cancel() }
        let now: Bool = on && ok
        remindOn = now
        UserDefaults.standard.set(now, forKey: Keys.remindOn)
        refreshReminder()
        return ok
    }
    /// 照現在的日記重排提醒。打開 App、寫完、刪掉一篇、換時間都要叫
    private func refreshReminder() {
        guard remindOn else { return }
        Reminder.place(minutes: remindAt, wrote: diaries.map { (n: DiaryNote) -> Date in n.at })
    }

    // MARK: 鎖

    /// 開或關 Face ID 鎖。開和關都要先驗過（Face ID 不行時可以用密碼）。裝置沒設密碼時開不了，回 false
    func setLock(_ on: Bool) async -> Bool {
        if on == lockOn { return true }
        let reason: String = on ? "幫日記上鎖" : "關掉日記的鎖"
        let r = await DeviceAuth.check(reason)
        var ok: Bool = (r == DeviceAuth.Outcome.ok)
        if !on && r == .noPasscode { ok = true }   // 裝置的密碼已經拿掉，這個鎖本來就驗不了
        guard ok else { return false }
        lockOn = on
        UserDefaults.standard.set(on, forKey: Keys.lock)
        locked = false
        return true
    }
    /// 解鎖。沒過就維持鎖著
    func unlock() async {
        guard locked, !unlocking else { return }
        unlocking = true
        let r = await DeviceAuth.check("看日記")
        unlocking = false
        if r == .ok { locked = false }
        else if r == .noPasscode {   // 裝置的密碼被拿掉了：驗不了，不能把人永遠鎖在外面，鎖一起關掉
            lockOn = false
            UserDefaults.standard.set(false, forKey: Keys.lock)
            locked = false
        }
    }

    /// 一鍵刪除：對話、記憶、日記、同意、設定、危機次數、每天的提醒。每日則數和匿名代號留著，不然刪一次就能重算
    func wipe() -> Bool {
        stop()
        let moodsGone: Bool = MoodBook.shared.wipe()   // 心情打卡存在另一個檔案（MoodBook.swift）
        recapTurn += 1; recapJob?.cancel(); recapJob = nil; recapBusy = nil; recapNote = nil; recapNoteKey = nil
        let recapsGone: Bool = RecapBook.shared.wipe()   // 牠整理過的回顧也在另一個檔案（RecapBook.swift）
        let ok = store.wipe() && moodsGone && recapsGone
        for k in Keys.all { UserDefaults.standard.removeObject(forKey: k) }
        InputPrefs.reset()   // 題目、地點、步數的開關回到預設
        bubbles = []; memories = store.memories(); offer = nil; draft = ""; askedMode = false
        diaries = store.diaries()
        shelf = CompanionStore.shelf()
        talkTop = 0
        safety = Risk.Session(); talkStart = Date(); open = false; consented = false; declined = false
        Reminder.cancel(); remindOn = false; remindAt = ReminderRules.defaultMinutes; remindAsked = false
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
    /// 示範用（只有開發版有）：直接塞狀態給截圖。demo(...) 會先 wipe，之後再叫這個。
    /// diaries 會寫進資料庫；locked 給 true 時鎖也當成開著（只在記憶體裡，不存設定）
    func demoSet(diaries list: [DiaryNote] = [], locked lock: Bool? = nil) {
        for n in list { _ = store.addDiary(n) }
        if !list.isEmpty { diaries = store.diaries() }
        if let l = lock {
            if l { lockOn = true }
            locked = l
        }
    }
    #endif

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
        case "cheer": lines = ["我錄取了，好開心！"]   // 不能有「面試、考試、報告」：FakeBackend 會先走到緊張那一條，輪不到報喜
        case "breatheoffer": lines = ["好累，睡不著"]
        case "memory": lines = ["下週三要面試"]
        case "memoryupdate": lines = ["下週三要面試", "面試改到下週五了"]   // 第二句 FakeBackend 會說要改第一句記下的那筆
        // 問後續、上次的摘要：先放一筆舊的，第 3 秒打開聊天，牠自己開口
        case "followup":
            lines = []
            store.add(MemoryNote(id: UUID(), category: .ongoing, content: "下週三要面試", created: Date().addingTimeInterval(-15 * 86400), expires: Date().addingTimeInterval(-86400)))
            memories = store.memories()
            later(3) { self.open = true }
        case "lastrecap":
            lines = []
            store.add(MemoryNote(id: UUID(), category: .recap, content: "主管在週會上批評提案", created: Date().addingTimeInterval(-86400), expires: nil))
            memories = store.memories()
            later(3) { self.open = true }
        case "level2": lines = ["活著好累，不如不要醒來"]
        case "crisis": lines = ["我今晚想從樓上跳下去"]
        case "crisisoffline": lines = ["我想死，測試斷線"]
        // 手機上的關鍵詞最高只判到 2（Risk.local），等級 3 要靠 AI。所以先讓一輪危機成立，下一輪再斷線：
        // 走到 fail(...) 裡 safety.inCrisis 那一支，畫面是 CrisisText.opener + openerAlone
        case "crisisoffline3": lines = ["我今晚想從樓上跳下去", "測試斷線"]
        case "timeout": lines = ["測試逾時"]
        case "offline": lines = ["測試斷線"]
        case "talk": lines = ["嗨", "也沒什麼，就是想講講話"]
        case "memorypage":
            for (c, t) in [(MemoryCategory.preferences, "叫我小米"), (MemoryCategory.people, "姊姊住台中"), (MemoryCategory.ongoing, "下週三要面試"), (MemoryCategory.remember, "我對花生過敏")] {
                store.add(MemoryNote(id: UUID(), category: c, content: t, created: Date(), expires: MemoryRules.expiry(c, days: nil, now: Date())))
            }
            // 到期的三種寫法都要看得到：上面那筆還沒到期，再放一筆等著問的、一筆問過的
            store.add(MemoryNote(id: UUID(), category: .ongoing, content: "跟室友在談退租", created: Date().addingTimeInterval(-20 * 86400), expires: Date().addingTimeInterval(-6 * 86400)))
            store.add(MemoryNote(id: UUID(), category: .ongoing, content: "等房東回電話", created: Date().addingTimeInterval(-30 * 86400), expires: Date().addingTimeInterval(-2 * 86400), told: true))
            store.add(MemoryNote(id: UUID(), category: .recap, content: "主管在週會上批評提案", created: Date().addingTimeInterval(-86400), expires: nil, told: true))
            memories = store.memories(); lines = []; page("memory")
        case "settings": lines = []; page("settings")
        case "settingsfoot", "settingshelp", "settingsnews": lines = []; page(name)   // 設定頁最下面的頁尾、使用說明、新功能（SettingsView 的 demoShow）
        case "settingsbottom": lines = []; page("settingsbottom")   // 設定頁打開後自己捲到最下面（ContentView 的 demoPage、SettingsView 的 demoBottom）
        case "breathe":
            // 第 3 秒開始；第 8 秒按住（先「慢慢吸氣」，4 秒後「吸飽了，放開」），第 18 秒放開（「慢慢吐氣」6 秒）。一輪 24 秒，跑兩輪
            lines = []
            later(3) { self.startBreathing() }
            for k in 0..<2 { later(8 + 24 * Double(k)) { self.demoHold = true }; later(18 + 24 * Double(k)) { self.demoHold = false } }
        case "empty": lines = []; later(3) { self.open = true }
        // 日記。page 收到 draft: 開頭的字是草稿，diarykeep 是打開後自己點小鎖再存一次（接在 ContentView 的 demoPage）
        case "diary":
            lines = []
            page("draft:今天加班到九點才走。\n\n主管臨時要改簡報，晚餐只吃了一顆御飯糰。走出公司才發現外面在下雨，傘放在家裡。")
            page("diary")
        case "diarysaved":
            lines = []
            page("draft:跟阿青去吃火鍋，聊到店家要打烊。好久沒有笑成這樣。")
            page("diarykeep")
            page("diary")
        // 存起來、牠在日記頁下面回
        case "diaryreply":
            lines = []
            page("draft:下了一整天的雨。\n午休沒出門，在座位上吃便當，看著窗外發呆。")
            page("diarysend")
            page("diary")
        // 同上，牠讀完之後接著聊一句
        case "diarytalk":
            lines = []
            page("draft:今天加班到九點才走。主管臨時要改簡報，晚餐只吃了一顆御飯糰。走出公司才發現外面在下雨，傘放在家裡。")
            page("diarysend")
            page("diary")
            later(13) {
                guard let d = self.diaries.first else { return }
                self.say("其實我有點氣主管，他下午就知道要改，拖到六點才講。", about: d.id)
            }
        // 寫了讓人擔心的話：專線卡片要在回覆上面
        case "diarycrisis":
            lines = []
            page("draft:活著好累，不如不要醒來")
            page("diarysend")
            page("diary")
        // 按了「給我一句開頭」
        case "diarystart":
            lines = []
            store.add(MemoryNote(id: UUID(), category: .ongoing, content: "在準備搬家", created: Date(), expires: Date().addingTimeInterval(86400 * 14)))
            memories = store.memories()
            page("diarystart")
            page("diary")
        // 紙是空的、有一件到期的事：牠問的那一句不用按就在紙的最上面
        case "diaryfollow":
            lines = []
            store.add(MemoryNote(id: UUID(), category: .ongoing, content: "下週三要面試", created: Date().addingTimeInterval(-15 * 86400), expires: Date().addingTimeInterval(-86400)))
            memories = store.memories()
            page("diaryfollow")
            page("diary")
        case "diarybook", "diaryentry", "diaryedit":
            lines = []
            // 這個月三篇、上個月三篇，日期照台北時間算
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = TimeZone(identifier: "Asia/Taipei") ?? .current
            let now = Date()
            let today: Int = cal.component(.day, from: now)
            func ago(_ days: Int, _ minutes: Int) -> Date { now.addingTimeInterval(-86400 * Double(days) - 60 * Double(minutes)) }
            let samples: [DiaryNote] = [
                DiaryNote(id: UUID(), text: "今天加班到九點才走。\n主管臨時要改簡報，晚餐只吃了一顆御飯糰。", at: ago(0, 5), reply: nil, level: 0, after: nil),
                DiaryNote(id: UUID(), text: "跟阿青去吃火鍋，聊到店家要打烊。好久沒有笑成這樣。", at: ago(min(1, today - 1), 40),
                          reply: "聊到打烊，你們應該很久沒這樣見面了。阿青說了什麼，讓你笑成那樣？", level: 0, after: 1, good: true),
                DiaryNote(id: UUID(), text: "下了一整天的雨。\n午休沒出門，在座位上吃便當，看著窗外發呆。", at: ago(min(2, today - 1), 95), reply: nil, level: 0, after: 0),
                DiaryNote(id: UUID(), text: "週末回家，媽煮了一桌菜。吃太飽，躺在沙發上動不了。", at: ago(today + 2, 20),
                          reply: "吃到動不了，那一桌一定都是你愛吃的。哪一道最久沒吃到？", level: 0, after: 1),
                DiaryNote(id: UUID(), text: "捷運上有人讓座給一位阿嬤，阿嬤一直說謝謝。", at: ago(today + 6, 130), reply: nil, level: 0, after: nil),
                DiaryNote(id: UUID(), text: "報告終於交出去了。回家洗了很久的澡。", at: ago(today + 11, 60),
                          reply: "交出去了，這陣子辛苦了。洗完澡有鬆一點嗎？", level: 0, after: 0),
            ]
            demoSet(diaries: samples)
            // 第一篇牠讀過的：下面放四句接著聊的
            if let read = samples.first(where: { $0.reply != nil }) {
                let talked: [(Bubble.Role, String)] = [
                    (.user, "他說上次搬家，冰箱扛到五樓才發現是隔壁棟。"),
                    (.cloud, "蛤，五樓欸。那冰箱後來有再扛下來嗎？"),
                    (.user, "有，他說扛完手抖到拿不了筷子。"),
                    (.cloud, "難怪你們笑到店家要打烊。"),
                ]
                for (i, t) in talked.enumerated() {
                    let b = Bubble(id: UUID(), role: t.0, text: t.1, at: read.at.addingTimeInterval(Double(60 + 20 * i)), diary: read.id)
                    bubbles.append(b)
                    store.add(id: b.id, role: b.role.rawValue, text: b.text, at: b.at, diary: b.diary)
                }
            }
            page(name)
        case "lock":
            // 先放一段對話和一篇牠讀過的日記，第 3 秒打開聊天（看得到內容），第 9 秒才鎖上（同一個畫面內容被蓋住）
            lines = []
            let t0: Date = Date()
            let diaryId: UUID = UUID()
            let diaryText: String = "下了一整天的雨。\n午休沒出門，在座位上吃便當，看著窗外發呆。"
            demoSet(diaries: [DiaryNote(id: diaryId, text: diaryText, at: t0.addingTimeInterval(2), reply: FakeBackend.diaryReply, level: 0, after: 0)])
            let shown: [Bubble] = [
                Bubble(id: UUID(), role: Bubble.Role.user, text: "主管今天當著大家的面罵我", at: t0),
                Bubble(id: UUID(), role: Bubble.Role.cloud, text: "當著大家的面這樣講，換我也會縮成一團。後來呢？", at: t0.addingTimeInterval(1)),
                Bubble(id: diaryId, role: Bubble.Role.user, text: DiaryRules.historyText(diaryText), at: t0.addingTimeInterval(2), diary: diaryId),
                Bubble(id: UUID(), role: Bubble.Role.cloud, text: FakeBackend.diaryReply, at: t0.addingTimeInterval(3), diary: diaryId),
            ]
            for b in shown {
                bubbles.append(b)
                store.add(id: b.id, role: b.role.rawValue, text: b.text, at: b.at, diary: b.diary)
            }
            later(3) { self.open = true }
            later(9) { self.demoSet(locked: true) }
        // 好時刻：五天前一篇牠讀過、標了星星的日記，第 3 秒打開聊天，牠自己念出來
        case "goodmoment":
            lines = []
            demoSet(diaries: [DiaryNote(id: UUID(), text: "跟阿青去吃火鍋，聊到店家要打烊。好久沒有笑成這樣。", at: Date().addingTimeInterval(-5 * 86400),
                                        reply: "聊到打烊，你們應該很久沒這樣見面了。", level: 0, after: nil, good: true)])
            later(3) { self.open = true }
        // 每天的提醒：主畫面問的那一排（要先有一篇日記），和選時間那一頁
        case "remindask":
            lines = []
            demoSet(diaries: [DiaryNote(id: UUID(), text: "跟阿青去吃火鍋，聊到店家要打烊。好久沒有笑成這樣。", at: Date(), reply: nil, level: 0, after: nil)])
        case "remind": lines = []; page("remind")
        default: lines = []
        }
        for (i, l) in lines.enumerated() { later(3 + 6 * Double(i)) { self.open = true; self.draft = l; self.sendDraft() } }
    }
    #endif
}

/// 用 Face ID（不行就用裝置密碼）確認是本人。不在主執行緒的類別裡，系統從別的執行緒回來也沒關係
enum DeviceAuth {
    enum Outcome: Equatable { case ok, failed, noPasscode }

    static func check(_ reason: String) async -> Outcome {
        let context = LAContext()
        var problem: NSError?
        guard context.canEvaluatePolicy(LAPolicy.deviceOwnerAuthentication, error: &problem) else {
            if let e = problem, e.code == LAError.Code.passcodeNotSet.rawValue { return Outcome.noPasscode }
            return Outcome.failed
        }
        let passed: Bool = await withCheckedContinuation { (c: CheckedContinuation<Bool, Never>) in
            context.evaluatePolicy(LAPolicy.deviceOwnerAuthentication, localizedReason: reason) { (success: Bool, _: Error?) in
                c.resume(returning: success)
            }
        }
        return passed ? Outcome.ok : Outcome.failed
    }
}
