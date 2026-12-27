import AVFoundation
import Speech
import SwiftUI

/// 用講的寫日記（多米 2026-12-27）。用 iPhone 內建的語音辨識（Speech），講的字直接接在日記後面，邊講邊出字。
/// 手機自己轉得了就不離開手機；轉不了才交給 Apple 的伺服器。App 不存錄音，我們的伺服器也收不到聲音。
/// 只有寫新日記那一頁有，改舊日記那一頁沒有。
///
/// 一段辨識最長大約一分鐘（Apple 的限制），停頓久了也會自己結束：只要還開著，結束了就接著開下一段，使用者不用再按。
/// 很久都沒聽到字（idle 秒）才自己關掉，免得麥克風一直開著。
/// 不標 @MainActor：辨識和權限的回呼來自別的執行緒，一律自己丟回主執行緒再碰狀態
final class Dictation: ObservableObject {
    enum Problem: Equatable {
        case denied        // 麥克風或語音辨識沒有允許
        case unavailable   // 這支手機現在辨識不了國語（沒有網路又沒有離線模型，或系統不支援）
        case failed        // 開了又馬上斷掉
        var text: String {
            switch self {
            case .denied: return "麥克風或語音辨識沒有打開。到 iPhone 的「設定」裡找到這個 App，把兩個都允許，再回來按一次。"
            case .unavailable: return "現在沒辦法把聲音轉成字。連上網路再試一次。"
            case .failed: return "剛剛沒聽成。再按一次麥克風試試。"
            }
        }
    }

    @Published private(set) var on: Bool = false
    @Published var problem: Problem?
    /// 這一段到現在聽到的字。寫日記頁在麥克風那一排上面放一行，日記很長、新的字跑到畫面外面時也看得到牠有在聽
    @Published private(set) var live: String = ""

    /// 紙上現在的字、把整段新的字寫回紙上。寫日記頁打開時接上
    var read: (() -> String)?
    var write: ((String) -> Void)?
    /// 開始聽、不聽了。外面把 App 自己的聲音關掉再開回來，不然雨聲會被麥克風收進去
    var listening: ((Bool) -> Void)?

    /// 這麼久都沒聽到新的字，一段結束時就不再接下一段
    static let idle: TimeInterval = 40
    /// 一段開了不到這麼久就斷，算沒開成
    static let tooSoon: TimeInterval = 1.0

    private let recognizer: SFSpeechRecognizer? = SFSpeechRecognizer(locale: Locale(identifier: "zh-TW"))
    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    /// 這一段開始之前紙上已經有的字；上一次寫到紙上的整段字
    private var base: String = ""
    private var last: String = ""
    /// 每開一段加一。舊的那一段晚到的結果不收
    private var round: Int = 0
    private var roundStart: Date = Date()
    private var lastHeard: Date = Date()
    /// 連續幾段一開就斷
    private var quick: Int = 0
    /// 手機上的離線辨識開不起來（模型還沒下載之類的）：這次改交給 Apple 的伺服器
    private var localBroken: Bool = false
    private var watching: [NSObjectProtocol] = []

    deinit { for w in watching { NotificationCenter.default.removeObserver(w) } }

    func toggle() { if on { stop() } else { start() } }

    /// 第一次會先問語音辨識、再問麥克風。兩個都允許才開始
    func start() {
        guard !on else { return }
        guard recognizer != nil else { problem = .unavailable; return }
        SFSpeechRecognizer.requestAuthorization { [weak self] (status: SFSpeechRecognizerAuthorizationStatus) in
            DispatchQueue.main.async {
                guard let self else { return }
                guard status == .authorized else { self.problem = .denied; return }
                AVAudioApplication.requestRecordPermission { [weak self] (ok: Bool) in
                    DispatchQueue.main.async {
                        guard let self else { return }
                        if ok { self.begin() } else { self.problem = .denied }
                    }
                }
            }
        }
    }

    func stop() {
        guard on else { return }
        on = false
        live = ""
        round += 1
        endRound()
        // 放回 App 平常的設定（跟 SlimeAudio 的 init 同一組）
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
        try? session.setPreferredIOBufferDuration(0.005)
        try? session.setActive(true)
        listening?(false)
    }

    /// 紙上的字變了。是我們自己剛寫的就沒事；是使用者自己打字、刪字，這一段就從改過的地方重新接
    func edited(_ text: String) {
        guard on, text != last else { return }
        round += 1
        endRound()
        startRound()
    }

    private func begin() {
        guard !on else { return }
        guard let r = recognizer, r.isAvailable else { problem = .unavailable; return }
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playAndRecord, mode: .default, options: [.duckOthers, .defaultToSpeaker, .allowBluetooth])
            // 錄音的時候系統預設會把震動關掉：打開，講話的時候捏牠照樣有手感
            try? session.setAllowHapticsAndSystemSoundsDuringRecording(true)
            try session.setActive(true)
        } catch {
            problem = .failed
            return
        }
        watch()
        listening?(true)
        on = true
        quick = 0
        localBroken = false
        lastHeard = Date()
        startRound()
    }

    /// 來電、Siri 之類的把聲音搶走，或 App 離開前景：直接關掉
    private func watch() {
        guard watching.isEmpty else { return }
        let nc = NotificationCenter.default
        watching.append(nc.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] (note: Notification) in
            guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  AVAudioSession.InterruptionType(rawValue: raw) == .began else { return }
            self?.stop()
        })
        watching.append(nc.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { [weak self] (_: Notification) in
            self?.stop()
        })
    }

    private func startRound() {
        guard on, let r = recognizer else { return }
        round += 1
        let mine: Int = round
        base = read?() ?? ""
        last = base
        live = ""
        roundStart = Date()

        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        req.addsPunctuation = true
        if r.supportsOnDeviceRecognition && !localBroken { req.requiresOnDeviceRecognition = true }
        request = req

        let input: AVAudioInputNode = engine.inputNode
        let format: AVAudioFormat = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { giveUp(.failed); return }
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak req] (buffer: AVAudioPCMBuffer, _: AVAudioTime) in
            req?.append(buffer)
        }
        engine.prepare()
        do { try engine.start() } catch { giveUp(.failed); return }

        task = r.recognitionTask(with: req) { [weak self] (result: SFSpeechRecognitionResult?, error: Error?) in
            let text: String? = result?.bestTranscription.formattedString
            let done: Bool = (result?.isFinal ?? false) || error != nil
            let broke: Bool = error != nil
            DispatchQueue.main.async { self?.heard(mine, text, done: done, broke: broke) }
        }
    }

    private func endRound() {
        if engine.isRunning { engine.stop() }
        engine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        task?.cancel()
        request = nil
        task = nil
    }

    private func giveUp(_ why: Problem) {
        stop()
        problem = why
    }

    private func heard(_ r: Int, _ text: String?, done: Bool, broke: Bool) {
        guard on, r == round else { return }
        var got: Bool = false
        if let t = text, !t.isEmpty {
            // 紙上的字跟我們上次寫的不一樣：使用者剛好在改，這一筆不寫，等 edited 重新接
            if (read?() ?? "") == last {
                let out: String = base + t
                if out != last {
                    last = out
                    lastHeard = Date()
                    live = t
                    write?(out)
                }
                got = true
            }
        }
        guard done else { return }
        let now = Date()
        let short: Bool = now.timeIntervalSince(roundStart) < Dictation.tooSoon
        endRound()
        if broke && short && !got {
            quick += 1
            // 第一次一開就斷：多半是離線模型開不起來，改交給 Apple 的伺服器再試一次
            if quick == 1 && recognizer?.supportsOnDeviceRecognition == true && !localBroken { localBroken = true; startRound(); return }
            if quick >= 2 { giveUp(recognizer?.isAvailable == true ? .failed : .unavailable); return }
        } else {
            quick = 0
        }
        if now.timeIntervalSince(lastHeard) > Dictation.idle { stop(); return }
        startRound()
    }
}

/// 寫日記頁那顆麥克風。沒在聽的時候是一顆小小的麥克風；在聽的時候變成實心的、後面有一圈慢慢放大的波紋，旁邊寫「在聽」
struct MicButton: View {
    let on: Bool
    var reduceMotion: Bool = false
    var tap: () -> Void
    @State private var pulse: Bool = false

    var body: some View {
        Button(action: tap) {
            HStack(spacing: 6) {
                ZStack {
                    if on {
                        Circle().stroke(Palette.ink.opacity(0.35), lineWidth: 2)
                            .frame(width: 30, height: 30)
                            .scaleEffect(pulse ? 1.35 : 1).opacity(pulse ? 0 : 1)
                    }
                    Circle().fill(on ? Palette.ink : Palette.mine).frame(width: 30, height: 30)
                    Image(systemName: on ? "mic.fill" : "mic").font(.system(size: 14, weight: .bold))
                        .foregroundStyle(on ? Color.white : Palette.ink)
                }
                Text(on ? DiaryText.micOn : DiaryText.mic).font(.soft(.footnote, .bold)).lineLimit(1)
                    .foregroundStyle(on ? Palette.ink : Palette.inkSoft)
            }
            .frame(minHeight: 44).contentShape(Rectangle())
        }
        .accessibilityLabel(on ? "停止用講的" : "用講的寫")
        .accessibilityHint(on ? "點兩下停止聽" : "點兩下開始聽，講的話會變成字接在日記後面")
        .onChange(of: on) { _, now in
            pulse = false
            guard now, !reduceMotion else { return }
            withAnimation(.easeOut(duration: 1.1).repeatForever(autoreverses: false)) { pulse = true }
        }
    }
}
