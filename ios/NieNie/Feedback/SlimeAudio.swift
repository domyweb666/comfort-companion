import AVFoundation
import UIKit

/// Where slime sounds come from. v2 (2026-11-01, layered): the physics decides how loud, how high and how bright
/// each layer plays. Same table as the web prototype's `prototype/web/sfx/engine.js` and
/// `.uiux/04-手感/音效參數對應-暫定.md`; change the numbers in all three together.
protocol SlimeSoundSource: AnyObject {
    var muted: Bool { get set }
    var master: Double { get set }
    var pitchJitter: Double { get set }
    var pullMax: Double { get set }      // loudest the stretching-strand loop gets
    var rubMax: Double { get set }       // loudest the rub loop gets (the rub level passed to frame is already scaled by it)
    /// v2.61 B1 (FeelParams.snd61): the new rub loop, and the rain at 0.3 instead of 0.6 while held. false = v2.60
    var snd61: Bool { get set }
    /// v2.63 C6 (FeelParams.rubVary): each kind of voice plays all its files, shuffled, before a new shuffle (a new round never starts with the last one). false = a random file each time
    var voiceBag: Bool { get set }
    /// v2.63 B6 (FeelParams.sndB6): a press clears only the last release's tail (the settle bubbles), not the drip after a tear or other delayed sounds. false = a press clears everything queued
    var sndB6: Bool { get set }
    /// v2.63 B5 (FeelParams.sndB5): startle, happy, protest and the press's wet layer play a copy of each file without its quiet lead-in (made at load). false = the files as they are
    var sndB5: Bool { get set }
    /// v2.63 B1 pull (FeelParams.pullFx; web SFX.frame st.open): how fast a grabbing finger opens new ground (radii a second), set before each frame; 0 = off
    var pullOpen: Double { get set }
    /// v2.63 B9 (FeelParams.sndGrain; web SFX.gr): the rub and strand loops' share while grains play (0.5), 1 = as before
    var grainLoop: Double { get set }
    /// v2.61 B7: what the engine says its own output adds (seconds), for the copied measurement only
    var engineLatency: Double { get }
    var settleAmt: Double { get set }    // after-release bubbles / hiss, 0 = off
    var music: Double { get set }        // v2.21 background volume (lofi; v2.40 rain and fire too), 0 = off
    /// v2.40 環境音: "lofi", "rain" or "fire" (web `SFX.setAmb`). Scenes come from `amb.json`. 白噪音 2026-12-29 拿掉。
    func setAmbience(_ name: String)
    /// Finger landed. `intensity` 0...1 (the controller folds in contact size).
    func press(intensity: Double)
    /// Stretched past another step: one strand snaps.
    func strand(gain: Double)
    /// Let go. `gain` is the release event's 0.35...1; strength s = (gain − 0.35) / 0.65.
    func release(gain: Double)
    /// v2.63 D4 (FeelParams.flinchFx): the small sound when it flinches from your touch: the release pop's air layer, quiet, a little higher. No tail
    func flinch(gain: Double)
    /// v2.63 B9 (FeelParams.sndGrain): one fine slime grain for a texture tick; `gain` 0...1 is the tick's (how fast the hand is)
    func grain(gain: Double)
    /// Every frame. `rub` 0...1 (already × rubMax), `stretch` in radii of the most-stretched grabbing finger.
    func frame(dt: Double, rub: Double, stretch: Double, grabbing: Bool)
    /// App going to the background: loops off, nothing pending.
    func stopAll()
    /// v2.22 E1: one of its small sounds (`voice.<kind>` in the manifest); `rate` is the pitch from the impression.
    func voice(_ kind: String, gain: Double, rate: Double)
    /// v2.31 搖晃沉澱: the ding when it has settled clear (three sines, baked to a file)
    func ding(gain: Double)
    /// v2.50 場景聲 (`fx.<kind>` in the manifest, AI samples): crawl, climb, land, swimin, cling, unstick, drip, snore, sigh. Silent without the files.
    /// v2.64 B9：`rate` 是音高（撞側牆越大力越低，網頁 S.fx 的 r）；其他場景聲走下面 extension 那個，rate 1
    func fx(_ kind: String, gain: Double, delay: Double, rate: Double)
    /// v2.64 擺飾變真 (`prop.<kind>` in the manifest: glass, candle, book, bell; web S.knock): a thing knocked; far = fallen out of sight (quieter, duller). Silent without the files.
    func knock(_ kind: String, gain: Double, far: Bool)
    /// 候選 17: one release "pop" file, for Core Haptics to register (nil until there is one).
    var releaseSampleURL: URL? { get }
}
extension SlimeSoundSource {
    /// v2.50 場景聲，音高照舊（rate 1），跟 v2.64 之前一樣
    func fx(_ kind: String, gain: Double, delay: Double) { fx(kind, gain: gain, delay: delay, rate: 1) }
}

/// Sample bank + layered playback. Reads `manifest.json` from the bundle:
/// v2 `{"version":2, "press":{"body":[],"wet":[],"air":[]}, "release":{...}, "pull":{"loop":[],"strand":[]},
/// "rub":{"loop":[]}, "settle":{"bubble":[],"hiss":[]}}`; the old flat `{"press":[...]}` still loads (one layer "all").
/// Every buffer is decoded into memory just after launch, so a touch never waits on disk. `.ambient` session: the silent switch mutes it.
final class SlimeAudio: SlimeSoundSource {
    var muted = false { didSet { applyVolume(); if muted { pending.removeAll() } } }
    var master = 0.9 { didSet { applyVolume() } }
    var pitchJitter = 0.08
    var pullMax = 0.6
    var rubMax = 0.7
    var snd61 = true   // v2.61 B1
    var voiceBag = true   // v2.63 C6
    var sndB6 = true   // v2.63 B6
    var sndB5 = true   // v2.63 B5
    var pullOpen = 0.0   // v2.63 B1 pull
    var grainLoop = 1.0   // v2.63 B9
    var engineLatency: Double { ready ? engine.outputNode.presentationLatency : 0 }
    var settleAmt = 1.0
    private(set) var releaseSampleURL: URL?
    /// v2.21 background lofi (多米 build 77: put lofi behind it), `bgm-lofi.caf` (ALAC: AAC pads silence, and AVAudioPlayer loops the whole file, so an m4a has a gap) from `prototype/sfx-design/design_lofi.py`: a 126 s loop.
    /// Streamed by AVAudioPlayer (decoded whole it would be about 44 MB of stereo floats), outside the effects' engine, so "sounds only"
    /// and the effects' volume do not touch it. Ducks to 0.6 while a finger holds the body (0.4 s down, 1.2 s back), paused in the background.
    var music = 0.0 { didSet { bgmTarget = -1 } }
    private var bgm: AVAudioPlayer?
    private var bgmTarget = -1.0

    // ---- v2.40 環境音 (多米 11-09: the background becomes real ambience, rain or a wood fire). Port of the web engine's `setAmb`/`ambStep`.
    // A bed (`amb-<scene>-bed.m4a`, a 120 s seamless loop with 1 s of the loop's own content padded at each end against the AAC priming)
    // streamed from disk by one player node, scheduling the looped middle again whenever a segment is consumed, so one is always queued;
    // and events (taps, drips, gusts, thunder; crackles, settling logs) from `amb.json`, each at its own rate (exponential gaps, at least
    // minGap s, sometimes a burst of 2-4), random take, gain within its range, pan within ±pan. They all go through one mixer whose
    // volume follows `music` × ambRatio, ducking to 0.6 while held. lofi stays on the AVAudioPlayer above.
    private var ambName = "rain"
    private var ambMeta: [String: Any]?
    private let ambMix = AVAudioMixerNode()
    private let ambBed = AVAudioPlayerNode()
    private var ambEvents: [AVAudioPlayerNode] = []
    private var ambBusy: [Double] = []   // when each event player is free again (isPlaying stays true after a buffer ends)
    private var ambBank: [String: AVAudioPCMBuffer] = [:]
    private var ambFile: AVAudioFile?
    private var ambTok = 0
    private var ambNext: [String: Double] = [:]
    private var ambLast: [String: Int] = [:]
    private var ambQueue: [(at: Double, kind: String)] = []
    private var ambLevel = 0.0
    private let ambRatio = 1.6   // web ambVol 0.4 against lofi's 0.25: the rain bed plays about −32 dBFS, a press about −34 (ASMR: the slime in front)

    // ---- the table (keep in step with engine.js) ----
    private struct Play { var gain: Double; var rate: Double; var lowpass: Double; var delay = 0.0; var deco = false; var take: Int? = nil }   // take: which file (v2.63 C6 voice bag); nil = random
    private let maxVoices = 14              // one-shots at once; past this the decoration layers (air, settle, strand) are dropped
    private let retrigger = 0.06            // same kind again within 60 ms: wet layer only, × 0.6
    private static func rnd(_ a: Double, _ b: Double) -> Double { Double.random(in: a...b) }
    private static func clamp(_ x: Double, _ a: Double, _ b: Double) -> Double { max(a, min(b, x)) }

    private let pressLayers: [(String, (Double) -> Play?)] = [
        ("body", { i in i > 0.3 ? Play(gain: 0.9 * pow(i, 1.2), rate: 1.06 - 0.14 * i, lowpass: 2600) : nil }),
        ("wet", { i in Play(gain: 0.45 + 0.45 * i, rate: 1, lowpass: 1600 + 3400 * i) }),
        ("air", { i in Double.random(in: 0..<1) < 0.35 + 0.6 * i
            ? Play(gain: 0.25 + 0.45 * i, rate: SlimeAudio.rnd(0.9, 1.15), lowpass: 6000, delay: SlimeAudio.rnd(0.015, 0.045), deco: true) : nil }),
    ]
    private let releaseLayers: [(String, (Double) -> Play?)] = [
        ("air", { s in Play(gain: 0.55 + 0.45 * s, rate: 1.08 - 0.14 * s, lowpass: 7000) }),
        ("wet", { s in Play(gain: 0.25 + 0.6 * s, rate: 1, lowpass: 1800 + 4200 * s) }),
        ("body", { s in s > 0.2 ? Play(gain: 0.85 * pow(s, 1.3), rate: 1.05 - 0.1 * s, lowpass: 2400) : nil }),
    ]
    // pull: st = stretch (radii), v = its rate of change (radii/s, smoothed 60 ms)
    private let pullOn = 0.2
    private func pullGain(_ st: Double, _ v: Double) -> Double { (0.12 + 0.18 * (1 - exp(-max(0, st - 0.6) / 4))) * Self.clamp((st - 0.2) / 0.4, 0, 1) + 0.88 * min(1, v / 2.5) }   // v2.54: held still a long pull still hums a little
    private func pullRate(_ st: Double) -> Double { 0.85 * pow(2, 16 * (1 - exp(-st / 5)) / 12) }   // v2.54 無限拉: keeps rising (tanh stopped at about 3R): 3 semitones at 1R, 7 at 3R, 11 at 6R, 14.5 at 12R, at most 16
    private func pullLowpass(_ st: Double) -> Double { 1000 + 7000 * (1 - exp(-st / 5)) }
    private func strandRate(_ st: Double, _ v: Double) -> Double { st > 0.4 ? (2 + 16 * (1 - exp(-st / 4))) * (0.25 + 0.75 * min(1, v / 2.5)) : 0 }
    private func strandPlay(_ st: Double) -> Play { Play(gain: Self.rnd(0.12, 0.3), rate: 0.85 * pow(2, 18 * (1 - exp(-st / 5)) / 12) * Self.rnd(0.92, 1.08), lowpass: 9000, deco: true) }
    // rub: n = level / rubMax; ducks under the strand loop once pulled far
    private func rubDuck(_ st: Double) -> Double { Self.clamp(1 - (st - 0.3) / 0.7, 0, 1) }

    // ---- engine ----
    private let engine = AVAudioEngine()
    private let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1)!
    private var bank: [String: [AVAudioPCMBuffer]] = [:]   // "press.body" → takes
    private var bankB5: [String: [AVAudioPCMBuffer]] = [:]   // v2.63 B5: the same takes without their lead-in, same order

    private final class Voice {
        let player = AVAudioPlayerNode()
        let speed = AVAudioUnitVarispeed()
        let eq = AVAudioUnitEQ(numberOfBands: 1)
        var busyUntil = 0.0
        var level = 0.0          // loops: smoothed volume
        var playing = false      // loops
        init() {
            let b = eq.bands[0]
            // 順序不能換：filterType 一定放最後，後面不要再設別的。設了種類，系統會在背景重建參數表，這時再改參數偶爾會當掉（啟動閃退，12-28、12-30）。
            // 2026-12-30 Intel 模擬器各重複啟動 1600 次：種類先設當 10 次，只拿掉 bandwidth 當 6 次，這個順序 0 次。低通用不到 bandwidth
            b.frequency = 8000
            b.bypass = false
            b.filterType = .lowPass
        }
    }
    private var voices: [Voice] = []
    private let pullVoice = Voice()
    private let rubVoice = Voice()

    private var lastKind: [String: Double] = [:]
    private var pending: [(at: Double, key: String, play: Play, tail: Bool)] = []   // tail: a release's settle bubble (v2.63 B6: the only thing a press clears)
    private var st = 0.0, stV = 0.0
    private var wasGrabbing = false
    private var lastStretch = 0.0, heldFor = 0.0

    /// 聲音準備好了沒。準備好之前主執行緒不准碰 engine 和接在上面的節點（連 mainMixerNode、outputNode 都不行，一碰就會去等系統的音訊服務）
    private var ready = false
    /// 背景做好、一次交給主執行緒的東西
    private struct Built {
        var voices: [Voice] = []
        var bank: [String: [AVAudioPCMBuffer]] = [:], bankB5: [String: [AVAudioPCMBuffer]] = [:]
        var amb: [String: AVAudioPCMBuffer] = [:]
        var bgm: AVAudioPlayer?
    }

    /// 這裡只做不會等的事。音訊引擎第一次啟動要等系統的音訊服務回應，服務卡住時會一直等，等太久系統直接把 App 中止
    /// （2026-12-30 Intel 模擬器：啟動時卡在 mainMixerNode 35 秒，AURemoteIO 的 RPC timeout，abort）。
    /// 所以等 App 開好了才在背景做：畫面不用等聲音，也避開啟動最忙的那一刻。準備好之前沒有聲音，其他照常
    init() {
        if let url = Bundle.main.url(forResource: "amb", withExtension: "json"), let d = try? Data(contentsOf: url) {
            ambMeta = try? JSONSerialization.jsonObject(with: d) as? [String: Any]
        }
        let manifest = Self.manifest()
        releaseSampleURL = Self.releaseSample(manifest)
        for _ in 0..<6 {
            ambEvents.append(AVAudioPlayerNode())
            ambBusy.append(0)
        }
        DispatchQueue.main.async { [self] in   // App 開好、開始轉之後才輪到這一行
            #if DEBUG
            // 日記的自動測試（DiaryFlowTests）用：整個不開聲音，ready 一直是 false。模擬器的音訊服務太慢時系統會中止 App，跟日記無關
            if ProcessInfo.processInfo.arguments.contains("-noAudio") { return }
            #endif
            let events = eventFiles(ambScene), nodes = ambEvents
            DispatchQueue.global(qos: .userInitiated).async { [self] in
                let b = build(manifest, events: events, nodes: nodes)
                DispatchQueue.main.async { [self] in finish(b) }
            }
        }

        let nc = NotificationCenter.default
        nc.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  AVAudioSession.InterruptionType(rawValue: raw) == .ended else { return }
            self?.startEngine()
        }
        nc.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            guard let self, self.ready else { return }
            self.pullVoice.playing = false
            self.rubVoice.playing = false
            self.startEngine()
            self.setAmbience(self.ambName)   // the player nodes were stopped
        }
        nc.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            self?.startEngine()
            self?.bgmTarget = -1   // the next frame starts the music again (fading in)
            if let self, self.ready, !self.ambBed.isPlaying { self.setAmbience(self.ambName) }
        }
    }

    /// 在背景跑。只碰 engine、節點和自己新做的東西；其他屬性是主執行緒的，這裡不讀不寫
    private func build(_ manifest: [String: Any], events: [String], nodes: [AVAudioPlayerNode]) -> Built {
        var b = Built()
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
        // 提案第 10 條: a short IO buffer so the sound lands closer to the touch and the haptic
        // (the default is around 20 ms; the real value shows in the panel readout)
        try? session.setPreferredIOBufferDuration(0.005)
        try? session.setActive(true)

        for _ in 0..<(maxVoices + 4) {
            let v = Voice()
            attach(v)
            b.voices.append(v)
        }
        attach(pullVoice)
        attach(rubVoice)
        engine.attach(ambMix)
        engine.connect(ambMix, to: engine.mainMixerNode, format: nil)
        ambMix.outputVolume = 0
        engine.attach(ambBed)
        engine.connect(ambBed, to: ambMix, format: AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2))
        for p in nodes {
            engine.attach(p)
            engine.connect(p, to: ambMix, format: format)   // mono, so pan places it
        }
        engine.prepare()
        loadBank(manifest, into: &b)
        for f in events { b.amb[f] = eventBuffer(f) }
        try? engine.start()
        if let url = Bundle.main.url(forResource: "bgm-lofi", withExtension: "caf"), let p = try? AVAudioPlayer(contentsOf: url) {
            p.numberOfLoops = -1; p.volume = 0; p.prepareToPlay(); b.bgm = p
        }
        return b
    }

    /// 回到主執行緒：從這裡開始有聲音
    private func finish(_ b: Built) {
        voices = b.voices
        bank = b.bank
        bankB5 = b.bankB5
        ambBank.merge(b.amb) { old, _ in old }
        bgm = b.bgm
        pending.removeAll()   // 準備期間排的不要補播
        ready = true
        applyVolume()
        setAmbience(ambName)   // 準備期間選的背景聲從這裡開始；裡面會確認引擎有在跑，bgmTarget 也會重設
    }

    private func applyVolume() {
        guard ready else { return }   // finish 會補上
        engine.mainMixerNode.outputVolume = muted ? 0 : Float(master)
    }

    private func attach(_ v: Voice) {
        engine.attach(v.player)
        engine.attach(v.speed)
        engine.attach(v.eq)
        engine.connect(v.player, to: v.speed, format: format)
        engine.connect(v.speed, to: v.eq, format: format)
        engine.connect(v.eq, to: engine.mainMixerNode, format: format)
    }

    private func startEngine() {
        guard ready, !engine.isRunning else { return }
        try? AVAudioSession.sharedInstance().setActive(true)
        try? engine.start()
    }

    // MARK: - Loading

    private static func manifest() -> [String: Any] {
        guard let url = Bundle.main.url(forResource: "manifest", withExtension: "json"), let data = try? Data(contentsOf: url) else { return [:] }
        return (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
    }
    /// 放手「啵」的第一個檔，給 Core Haptics 登記用：只要網址，不用等解碼
    private static func releaseSample(_ manifest: [String: Any]) -> URL? {
        let layers = manifest["release"] as? [String: [String]]
        for name in layers?["air"] ?? layers?["all"] ?? manifest["release"] as? [String] ?? [] {
            if let u = fileURL(name) { return u }
        }
        return nil
    }
    private static func fileURL(_ name: String) -> URL? {
        let base = (name as NSString).deletingPathExtension, ext = (name as NSString).pathExtension
        return Bundle.main.url(forResource: base, withExtension: ext.isEmpty ? nil : ext)
    }

    private func loadBank(_ manifest: [String: Any], into b: inout Built) {
        for (kind, value) in manifest {
            var layers: [String: [String]] = [:]
            if let flat = value as? [String] {
                layers[kind == "rub" ? "loop" : kind == "pull" ? "strand" : "all"] = flat   // old one-pack-per-kind format
            } else if let dict = value as? [String: [String]] {
                layers = dict
            } else { continue }
            for (layer, files) in layers {
                var buffers: [AVAudioPCMBuffer] = []
                for name in files {
                    guard let u = Self.fileURL(name), let buffer = load(u) else { continue }
                    buffers.append(buffer)
                }
                b.bank["\(kind).\(layer)"] = buffers
                if B5Set.keys.contains("\(kind).\(layer)") { b.bankB5["\(kind).\(layer)"] = buffers.map { leadTrim($0) } }   // v2.63 B5
            }
        }
    }

    /// v2.63 B5 (web leadTrim, B5K; the same numbers): these files start with a quiet lead-in (the loudest part 60 to 267 ms in), heard as a beat late.
    /// The file is left alone: a copy starts 20 ms before the first −6 dB point (5 ms blocks, max of |x|, half the file's peak) when that is later
    /// than 30 ms, with a 13 ms raised-cosine fade in.
    private enum B5Set {
        static let keys: Set<String> = ["voice.startle", "voice.happy", "voice.protest", "press.wet"]
        static let thr: Float = 0.5, late = 0.03, keep = 0.02, fade = 0.013
    }
    private func leadTrim(_ b: AVAudioPCMBuffer) -> AVAudioPCMBuffer {
        guard let d = b.floatChannelData?[0] else { return b }
        let sr: Double = b.format.sampleRate, len = Int(b.frameLength), w = max(1, Int((0.005 * sr).rounded())), nb = len / w
        guard nb > 0 else { return b }
        var env = [Float](repeating: 0, count: nb)
        var pk: Float = 0
        for k in 0..<nb {
            var m: Float = 0
            for i in (k * w)..<((k + 1) * w) { m = max(m, abs(d[i])) }
            env[k] = m
            pk = max(pk, m)
        }
        var on = 0
        while on < nb && env[on] < pk * B5Set.thr { on += 1 }
        let onset = Double(on * w) / sr
        guard onset > B5Set.late else { return b }
        let skip = Int(((onset - B5Set.keep) * sr).rounded()), n = len - skip, fade = max(1, Int((B5Set.fade * sr).rounded()))
        guard n > 0, let o = AVAudioPCMBuffer(pcmFormat: b.format, frameCapacity: AVAudioFrameCount(n)), let out = o.floatChannelData?[0] else { return b }
        o.frameLength = AVAudioFrameCount(n)
        for i in 0..<n {
            let g: Float = i < fade ? Float(0.5 - 0.5 * cos(Double.pi * Double(i) / Double(fade))) : 1
            out[i] = d[i + skip] * g
        }
        return o
    }

    /// Reads a file and converts it to the engine's mono 48k float format.
    private func load(_ url: URL) -> AVAudioPCMBuffer? {
        guard let file = try? AVAudioFile(forReading: url) else { return nil }
        let inFormat = file.processingFormat
        let frames = AVAudioFrameCount(file.length)
        guard frames > 0, let inBuf = AVAudioPCMBuffer(pcmFormat: inFormat, frameCapacity: frames) else { return nil }
        do { try file.read(into: inBuf) } catch { return nil }
        if inFormat.sampleRate == format.sampleRate && inFormat.channelCount == format.channelCount {
            return inBuf
        }
        guard let converter = AVAudioConverter(from: inFormat, to: format) else { return nil }
        converter.downmix = true   // v2.40: the ambience's stereo events fold to mono (both channels, not just the left)
        let outFrames = AVAudioFrameCount(Double(frames) * format.sampleRate / inFormat.sampleRate) + 1024
        guard let outBuf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: outFrames) else { return nil }
        var consumed = false
        var error: NSError?
        _ = converter.convert(to: outBuf, error: &error) { _, status in
            if consumed {
                status.pointee = .endOfStream
                return nil
            }
            consumed = true
            status.pointee = .haveData
            return inBuf
        }
        return error == nil ? outBuf : nil
    }

    // MARK: - One-shots

    private var now: Double { CACurrentMediaTime() }
    private func jitter() -> Double { 1 + Double.random(in: -pitchJitter...pitchJitter) }

    private func one(_ key: String, _ p: Play) {
        guard !muted, let takes = (sndB5 ? bankB5[key] : nil) ?? bank[key], !takes.isEmpty else { return }   // v2.63 B5: the trimmed copies where there are
        if p.delay > 0 {
            var q = p
            q.delay = 0
            pending.append((at: now + p.delay, key: key, play: q, tail: false))
            return
        }
        let t = now
        let busy = voices.filter { $0.busyUntil > t }.count
        if p.deco && busy >= maxVoices { return }
        // a free voice; if none, steal the one closest to finishing (only past maxVoices, so rare)
        guard let v = voices.first(where: { $0.busyUntil <= t }) ?? voices.min(by: { $0.busyUntil < $1.busyUntil }) else { return }
        startEngine()
        guard engine.isRunning else { return }
        let buf = takes[p.take.map { $0 % takes.count } ?? Int.random(in: 0..<takes.count)]
        let rate = p.rate * jitter()
        v.player.stop()
        v.speed.rate = Float(Self.clamp(rate, 0.25, 4))
        v.eq.bands[0].frequency = Float(min(20_000, p.lowpass))
        v.player.volume = Float(Self.clamp(p.gain, 0, 1))
        v.player.scheduleBuffer(buf, at: nil, options: [], completionHandler: nil)
        v.player.play()
        v.busyUntil = t + Double(buf.frameLength) / format.sampleRate / max(0.25, rate) + 0.02
    }

    /// One event: each layer picks its own take, its own pitch, and decides whether to sound.
    private func layered(_ kind: String, _ x: Double, _ layers: [(String, (Double) -> Play?)]) {
        guard !muted else { return }
        let t = now, again = t - (lastKind[kind] ?? -1) < retrigger
        lastKind[kind] = t
        if bank["\(kind).all"] != nil {   // old format
            one("\(kind).all", Play(gain: 0.4 + 0.6 * x, rate: 1, lowpass: 20_000))
            return
        }
        for (name, spec) in layers {
            if again && name != "wet" { continue }
            guard var p = spec(x) else { continue }
            if again { p.gain *= 0.6 }
            one("\(kind).\(name)", p)
        }
    }

    func press(intensity: Double) {
        if sndB6 { pending.removeAll { $0.tail } } else { pending.removeAll() }   // touching again cuts the last release's tail (v2.63 B6: only that; before, the drip after a tear went too)
        layered("press", Self.clamp(intensity, 0, 1), pressLayers)
    }

    func voice(_ kind: String, gain: Double, rate: Double) {
        let key = "voice.\(kind)", n = bank[key]?.count ?? 0
        one(key, Play(gain: Self.clamp(gain, 0, 1), rate: rate, lowpass: 4000, take: voiceBag && n > 1 ? vbagPick(key, n) : nil))
    }
    /// v2.63 C6 (web vbagPick): one shuffled round of a voice's files; a new round never starts with the last one.
    private struct VBag { var n: Int; var q: [Int]; var last: Int }
    private var vbag: [String: VBag] = [:]
    private func vbagPick(_ key: String, _ n: Int) -> Int {
        var b = vbag[key] ?? VBag(n: n, q: [], last: -1)
        if b.n != n { b = VBag(n: n, q: [], last: -1) }
        if b.q.isEmpty {
            b.q = Array(0..<n).shuffled()
            if n > 1 && b.q[0] == b.last { b.q.append(b.q.removeFirst()) }
        }
        let k = b.q.removeFirst()
        b.last = k
        vbag[key] = b
        return k
    }

    /// `rate`（v2.64 B9 撞側牆，網頁 S.fx 的 r）：音高再乘上這個，其他呼叫照舊是 1
    func fx(_ kind: String, gain: Double, delay: Double, rate: Double) {
        let key = "fx.\(kind)", t = now
        if t - (lastKind[key] ?? -9) < 0.25 { return }   // the same kind at most every 0.25 s (web S.fx)
        lastKind[key] = t
        one(key, Play(gain: Self.clamp(gain, 0, 1), rate: (rate > 0 && rate.isFinite ? rate : 1) * Self.rnd(0.96, 1.04), lowpass: 9000, delay: delay))
    }

    /// v2.64 (web S.knock, the same numbers): near 0.9 × gain, pitch ±6 %, low-pass 5 kHz; far half as loud, 0.9 × the pitch, 1.2 kHz
    func knock(_ kind: String, gain: Double, far: Bool) {
        one("prop.\(kind)", Play(gain: Self.clamp(gain, 0, 1) * (far ? 0.5 : 0.9), rate: Self.rnd(0.94, 1.06) * (far ? 0.9 : 1), lowpass: far ? 1200 : 5000))
    }

    func ding(gain: Double) {
        one("ding.all", Play(gain: Self.clamp(gain, 0, 1), rate: 1, lowpass: 16000))
    }

    func strand(gain: Double) {
        var p = strandPlay(st)
        p.gain = Self.clamp(p.gain * (0.6 + 0.8 * gain), 0, 1)
        p.deco = false
        one("pull.strand", p)
    }

    /// v2.63 D4 (web SFX.flinch: the same numbers): `gain` from the rig (0.3 × the flinch's size); nothing queued, lastStretch untouched
    func flinch(gain: Double) {
        one("release.air", Play(gain: Self.clamp(gain, 0, 1), rate: Self.rnd(1.08, 1.16), lowpass: 7000))
    }

    /// v2.63 B9 (web SFX.grain: the same numbers): the shortest, finest slime file (settle.bubble, 0.11 s), louder, higher and brighter the faster
    func grain(gain: Double) {
        let k = Self.clamp(gain, 0, 1)
        var p = Play(gain: 0.08 + 0.2 * k, rate: 0.95 + 0.3 * k, lowpass: 2500 + 5500 * k)
        p.deco = true
        one("settle.bubble", p)
    }

    func release(gain: Double) {
        let s = Self.clamp((gain - 0.35) / 0.65, 0, 1)
        layered("release", s, releaseLayers)
        guard settleAmt > 0, !muted else { return }
        if lastStretch >= 0.4 {
            // pulled: 1–3 small bubbles between 0.12 and 0.7 s later
            for _ in 0..<Int((1 + 2 * s).rounded()) where Double.random(in: 0..<1) < 0.7 {
                let p = Play(gain: (Self.rnd(0.12, 0.22) + 0.15 * s) * settleAmt, rate: Self.rnd(0.85, 1.35), lowpass: 6000, deco: true)
                pending.append((at: now + Self.rnd(0.12, 0.7), key: "settle.bubble", play: p, tail: true))
            }
        } else if heldFor >= 0.5 && Double.random(in: 0..<1) < 0.6 {
            // pressed a while without pulling: air refilling, a very small hiss
            one("settle.hiss", Play(gain: (0.35 + 0.35 * s) * settleAmt, rate: Self.rnd(0.9, 1.1), lowpass: 8000, delay: 0.03, deco: true))
        }
    }

    // MARK: - Every frame: loops and the pending queue

    func frame(dt rawDt: Double, rub: Double, stretch rawStretch: Double, grabbing: Bool) {
        let dt = Self.clamp(rawDt, 0.001, 0.1)
        let stretch = grabbing ? rawStretch : 0
        ambFrame(dt: dt, grabbing: grabbing)   // v2.40
        if let p = bgm {
            let target = ambName == "lofi" ? music * (grabbing ? 0.6 : 1) : 0
            if abs(target - bgmTarget) > 0.005 {
                if target > 0 && !p.isPlaying { p.play() }
                p.setVolume(Float(target), fadeDuration: target < bgmTarget ? 0.4 : 1.2)
                bgmTarget = target
            }
        }
        let vraw = abs(stretch - st) / dt
        st = stretch
        stV += (vraw - stV) * (1 - exp(-dt / 0.06))
        // this grab's longest pull and how long it was held: reset when a grab starts, kept after letting go
        // (the release event comes before the next frame, so release() reads the grab that just ended)
        if grabbing && !wasGrabbing { lastStretch = 0; heldFor = 0 }
        if grabbing { lastStretch = max(lastStretch, stretch); heldFor += dt }
        wasGrabbing = grabbing

        if !pending.isEmpty {
            let t = now
            let due = pending.filter { $0.at <= t }
            pending.removeAll { $0.at <= t }
            for e in due { one(e.key, e.play) }
        }

        // stretching-strand loop: thinner = higher and brighter, faster = louder, held still = almost silent
        // v2.63 B1 pull (web: the same lines): pulled open onto new ground, a floor of pullMax × 0.3 × min(1, speed ÷ 0.5) under the old level
        let open: Double = grabbing ? max(0, pullOpen) : 0
        let pFloor: Double = open > 0 ? pullMax * PullFxSet.g * min(1, open / PullFxSet.v) : 0
        let pulling = grabbing && (stretch > pullOn || pFloor > 0.005) && !muted
        let pullTarget = (pulling ? max(stretch > pullOn ? pullMax * Self.clamp(pullGain(stretch, stV), 0, 1) : 0, pFloor) : 0) * grainLoop   // v2.63 B9: half while grains play
        driveLoop(pullVoice, key: "pull.loop", target: pullTarget, dt: dt, attack: 0.05, decay: 0.12,
                  rate: pulling ? pullRate(stretch) : nil, lowpass: pulling ? pullLowpass(stretch) : nil)
        if pulling, stretch > pullOn, Double.random(in: 0..<1) < strandRate(stretch, stV) * dt { one("pull.strand", strandPlay(stretch)) }

        // rub loop, giving way to the strand loop once pulled far
        let level = muted ? 0 : Self.clamp(rub, 0, 1) * rubDuck(stretch) * grainLoop   // v2.63 B9: half while grains play; the pitch and brightness as before (n below)
        let n = rubMax > 0 && grainLoop > 0 ? Self.clamp(level / grainLoop / rubMax, 0, 1) : 0
        // v2.61 B1: the new loop; without its files the old one. A loop already sounding keeps its file, the next rub picks again
        let rubKey = snd61 && !(bank["rub.loop61"] ?? []).isEmpty ? "rub.loop61" : "rub.loop"
        driveLoop(rubVoice, key: rubKey, target: level, dt: dt, attack: 0.06, decay: 0.06,
                  rate: 0.94 + 0.12 * n, lowpass: 1400 + 2600 * n)
    }

    private func driveLoop(_ v: Voice, key: String, target: Double, dt: Double, attack: Double, decay: Double, rate: Double?, lowpass: Double?) {
        if target > 0.005 && !v.playing {
            guard let takes = bank[key], !takes.isEmpty else { return }
            startEngine()
            guard engine.isRunning else { return }
            v.player.stop()
            v.player.volume = 0
            v.level = 0
            v.player.scheduleBuffer(takes[Int.random(in: 0..<takes.count)], at: nil, options: [.loops], completionHandler: nil)
            v.player.play()
            v.playing = true
        }
        guard v.playing else { return }
        v.level += (target - v.level) * (1 - exp(-dt / (target > v.level ? attack : decay)))
        v.player.volume = Float(v.level)
        if let rate { v.speed.rate += (Float(rate) - v.speed.rate) * Float(1 - exp(-dt / 0.03)) }
        if let lowpass { v.eq.bands[0].frequency += (Float(lowpass) - v.eq.bands[0].frequency) * Float(1 - exp(-dt / 0.03)) }
        if target <= 0.005 && v.level < 0.004 {
            v.player.stop()
            v.playing = false
            v.level = 0
        }
    }

    func stopAll() {
        pending.removeAll()
        bgm?.pause(); bgmTarget = -1
        ambTok += 1; ambBusy = ambBusy.map { _ in 0 }; ambQueue.removeAll(); ambNext.removeAll(); ambLevel = 0
        if ready { ambBed.stop(); for p in ambEvents { p.stop() }; ambMix.outputVolume = 0 }
        for v in [pullVoice, rubVoice] where v.playing {
            v.player.stop()
            v.playing = false
            v.level = 0
        }
        st = 0
        stV = 0
        wasGrabbing = false
    }

    // MARK: - v2.40 環境音

    private var ambScene: [String: Any]? { (ambMeta?["scenes"] as? [String: Any])?[ambName] as? [String: Any] }

    private func eventFiles(_ scene: [String: Any]?) -> [String] {
        let evs = (scene?["events"] as? [String: Any]) ?? [:]
        return evs.values.flatMap { (($0 as? [String: Any])?["files"] as? [Any] ?? []).compactMap { $0 as? String } }
    }
    private func eventBuffer(_ name: String) -> AVAudioPCMBuffer? { Self.fileURL(name).flatMap { load($0) } }

    func setAmbience(_ name: String) {
        ambName = name
        ambTok += 1
        ambNext.removeAll(); ambQueue.removeAll()
        bgmTarget = -1
        guard ready else { return }   // 名字記下來了，finish 會再叫一次
        ambBed.stop()
        guard let sc = ambScene, let bedName = sc["bed"] as? String,
              let url = Bundle.main.url(forResource: (bedName as NSString).deletingPathExtension, withExtension: (bedName as NSString).pathExtension),
              let file = try? AVAudioFile(forReading: url) else { ambFile = nil; return }
        ambFile = file
        // events: decoded once, mono 48k like the slime's samples
        for f in eventFiles(sc) where ambBank[f] == nil { ambBank[f] = eventBuffer(f) }
        startEngine()
        guard engine.isRunning else { return }
        let sr = (ambMeta?["sr"] as? Double) ?? 44_100
        let pad = AVAudioFramePosition(((ambMeta?["pad"] as? Double) ?? 1) * file.processingFormat.sampleRate)
        let loop = AVAudioFramePosition(Double((sc["loopFrames"] as? Int) ?? 0) * file.processingFormat.sampleRate / sr)
        guard loop > 0, pad + loop <= file.length else { return }
        // the first segment starts somewhere in the loop, so each opening sounds different
        let first = AVAudioFramePosition(Double.random(in: 0..<1) * Double(loop))
        let tok = ambTok
        ambBed.scheduleSegment(file, startingFrame: pad + first, frameCount: AVAudioFrameCount(loop - first), at: nil, completionHandler: nil)
        scheduleBedLoop(file, pad: pad, loop: loop, tok: tok)
        ambBed.play()
    }

    /// One more full loop, and when it is consumed the next, so a segment is always queued (gapless).
    private func scheduleBedLoop(_ file: AVAudioFile, pad: AVAudioFramePosition, loop: AVAudioFramePosition, tok: Int) {
        ambBed.scheduleSegment(file, startingFrame: pad, frameCount: AVAudioFrameCount(loop), at: nil, completionHandler: { [weak self] in
            DispatchQueue.main.async {
                guard let self, tok == self.ambTok else { return }
                self.scheduleBedLoop(file, pad: pad, loop: loop, tok: tok)
            }
        })
    }

    private func ambFrame(dt: Double, grabbing: Bool) {
        guard ready else { return }
        let scene = ambName != "lofi" && ambFile != nil
        let duck: Double = snd61 && ambName == "rain" ? 0.3 : 0.6   // v2.61 B1: the rain only; fire and noise stay at 0.6
        let target = scene && !muted ? music * ambRatio * (grabbing ? duck : 1) : 0
        ambLevel += (target - ambLevel) * (1 - exp(-dt / (target < ambLevel ? 0.4 : 1.2)))
        ambMix.outputVolume = Float(ambLevel)
        guard scene, target > 0, ambBed.isPlaying, let evs = ambScene?["events"] as? [String: Any] else { return }
        let t = now
        for (k, v) in evs {
            guard let e = v as? [String: Any] else { continue }
            let perMin = max(0.01, (e["perMin"] as? Double) ?? 1), minGap = (e["minGap"] as? Double) ?? 0
            let gap = { max(minGap, -log(1 - Double.random(in: 0..<1)) * 60 / perMin) }
            guard let next = ambNext[k] else { ambNext[k] = t + gap() * Double.random(in: 0..<1) + 1; continue }
            if t < next { continue }
            ambNext[k] = t + gap()
            let b = (e["burst"] as? [Int]) ?? [1, 1]
            let n = b[0] + Int.random(in: 0...max(0, b[1] - b[0]))
            var at = t
            for _ in 0..<n { ambQueue.append((at: at, kind: k)); at += 0.05 + 0.15 * Double.random(in: 0..<1) }
        }
        let due = ambQueue.filter { $0.at <= t }
        ambQueue.removeAll { $0.at <= t }
        for d in due { if let e = evs[d.kind] as? [String: Any] { ambOne(d.kind, e) } }
    }

    private func ambOne(_ kind: String, _ e: [String: Any]) {
        guard let files = e["files"] as? [String], !files.isEmpty else { return }
        var i = Int.random(in: 0..<files.count)
        if files.count > 1 && i == ambLast[kind] { i = (i + 1) % files.count }
        ambLast[kind] = i
        let t = now
        guard let buf = ambBank[files[i]], let j = ambBusy.firstIndex(where: { $0 <= t }) else { return }   // all six busy: skip this one
        let p = ambEvents[j]
        ambBusy[j] = t + Double(buf.frameLength) / format.sampleRate + 0.05
        p.stop()
        let g = (e["gain"] as? [Double]) ?? [0.5, 0.5], pan = (e["pan"] as? Double) ?? 0
        p.volume = Float(g[0] + Double.random(in: 0..<1) * (g[1] - g[0]))
        p.pan = Float(Double.random(in: -1...1) * pan)
        p.scheduleBuffer(buf, at: nil, options: [], completionHandler: nil)
        p.play()
    }
}
