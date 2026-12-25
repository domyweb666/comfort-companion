import CryptoKit
import DeviceCheck
import Foundation
import Security

/// 真的後端（docs/API.md）。網址寫在 Info.plist 的 CompanionBackendURL，空的就用假後端。App 裡沒有任何金鑰
enum BackendConfig {
    static func make() -> ChatBackend {
        // 模擬器沒有 App Attest，連不上真的後端：一律用固定回覆，雲端截圖也靠它
        #if targetEnvironment(simulator)
        return FakeBackend()
        #else
        guard let s = Bundle.main.object(forInfoDictionaryKey: "CompanionBackendURL") as? String, let u = URL(string: s), u.scheme == "https", u.host != nil else { return FakeBackend() }
        return EdgeBackend(base: u)
        #endif
    }
}

/// 匿名裝置代號：一串亂數，放鑰匙圈，只給後端算每日則數。跟人、跟 Apple 帳號都沒有關係
enum DeviceID {
    private static let service = "companion.device"
    static func get(_ account: String) -> String? {
        var out: CFTypeRef?
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account, kSecReturnData as String: true]
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }
    static func set(_ account: String, _ value: String?) {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
        SecItemDelete(q as CFDictionary)
        guard let value else { return }
        var add = q
        add[kSecValueData as String] = Data(value.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        SecItemAdd(add as CFDictionary, nil)
    }
    static var current: String {
        if let v = get("id") { return v }
        let v = UUID().uuidString.lowercased()
        set("id", v)
        return v
    }
}

/// App Attest：第一次產生鑰匙並註冊，之後每則訊息簽一次。伺服器的規矩寫在 app-servers 的 docs/手機要接的.md
actor Attestor {
    private let base: URL, session: URLSession
    /// 伺服器時間減手機時間（秒）。手機時間不準被退回時才會改
    private var skew = 0
    private var busy = false, waiters: [CheckedContinuation<Void, Never>] = []
    init(base: URL, session: URLSession) { self.base = base; self.session = session }

    /// 伺服器用計數器擋重放，計數器小的晚到會被拒絕：簽名到送出要一個一個來
    func enter() async {
        if busy { await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in waiters.append(c) } } else { busy = true }
    }
    func leave() { if waiters.isEmpty { busy = false } else { waiters.removeFirst().resume() } }

    var now: Int { Int(Date().timeIntervalSince1970) + skew }
    func correct(serverNow: Int) { skew = serverNow - Int(Date().timeIntervalSince1970) }

    func headers(for body: Data) async throws -> [String: String] {
        let s = DCAppAttestService.shared
        guard s.isSupported else { throw ChatFailure.attest }   // 模擬器沒有
        let key = try await registered(s)
        do {
            let a = try await s.generateAssertion(key, clientDataHash: Data(SHA256.hash(data: body)))
            return ["X-Key-Id": key, "X-Assertion": a.base64EncodedString()]
        } catch let e as DCError where e.code == .invalidKey {
            DeviceID.set("key", nil)
            throw ChatFailure.attest
        }
    }
    func forget() { DeviceID.set("key", nil) }

    private func registered(_ s: DCAppAttestService) async throws -> String {
        if let k = DeviceID.get("key") { return k }
        let c = try await post("attest/challenge", [:])
        // challenge 是一般字串，簽的是它的 UTF-8，不解 base64
        guard let text = c["challenge"] as? String, !text.isEmpty else { throw ChatFailure.attest }
        let key = try await s.generateKey()
        let a = try await s.attestKey(key, clientDataHash: Data(SHA256.hash(data: Data(text.utf8))))
        let r = try await post("attest/register", ["keyId": key, "attestation": a.base64EncodedString(), "challenge": text])
        guard r["ok"] as? Bool == true else { throw ChatFailure.attest }
        DeviceID.set("key", key)
        return key
    }
    private func post(_ path: String, _ body: [String: String]) async throws -> [String: Any] {
        var q = URLRequest(url: base.appendingPathComponent(path), timeoutInterval: 10)
        q.httpMethod = "POST"; q.setValue("application/json", forHTTPHeaderField: "Content-Type"); q.httpBody = try JSONEncoder().encode(body)
        let (d, r) = try await session.data(for: q)
        guard (r as? HTTPURLResponse)?.statusCode == 200, let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else { throw ChatFailure.attest }
        return o
    }
}

/// 手機時間跟伺服器差太多被退回：補正之後重簽再送一次，使用者不用知道
private struct ClockOff: Error {}

struct EdgeBackend: ChatBackend {
    var isFake: Bool { false }
    private let base: URL, session: URLSession, attestor: Attestor

    init(base: URL) {
        let c = URLSessionConfiguration.ephemeral   // 不留快取、不留 cookie
        c.urlCache = nil; c.httpCookieStorage = nil; c.timeoutIntervalForRequest = 20
        let s = URLSession(configuration: c)
        self.base = base; session = s; attestor = Attestor(base: base, session: s)
    }

    func stream(_ r: ChatRequest) -> AsyncThrowingStream<ChatEvent, Error> {
        AsyncThrowingStream { c in
            let job = Task {
                do {
                    try await attempts(r, c)
                    c.finish()
                } catch let e as ChatFailure { c.finish(throwing: e) }
                catch is CancellationError { c.finish(throwing: CancellationError()) }
                catch let e as URLError {
                    if e.code == .cancelled { c.finish(throwing: CancellationError()) }
                    else if e.code == .timedOut { c.finish(throwing: ChatFailure.timeout) }
                    else { c.finish(throwing: ChatFailure.offline) }
                }
                catch { c.finish(throwing: ChatFailure.upstream) }
            }
            c.onTermination = { _ in job.cancel() }
        }
    }

    /// 被退回時的重送：時間不準補正一次；簽章不被認得，先用同一把鑰匙重簽，還是不行才重新註冊
    private func attempts(_ r: ChatRequest, _ c: AsyncThrowingStream<ChatEvent, Error>.Continuation) async throws {
        var clockFixed = false, resigned = false, reregistered = false
        while true {
            do { try await run(r, c); return }
            catch is ClockOff {
                if clockFixed { throw ChatFailure.upstream }
                clockFixed = true
            }
            catch ChatFailure.attest {
                if !resigned { resigned = true }
                else if !reregistered { reregistered = true; await attestor.forget() }
                else { throw ChatFailure.attest }
            }
        }
    }

    /// 伺服器多要兩個欄位：ts（現在幾秒）和 account（匿名裝置代號）
    private func body(_ r: ChatRequest) async throws -> Data {
        guard var o = try JSONSerialization.jsonObject(with: JSONEncoder().encode(r)) as? [String: Any] else { throw ChatFailure.badRequest }
        o["ts"] = await attestor.now
        o["account"] = DeviceID.current
        return try JSONSerialization.data(withJSONObject: o)
    }

    private func run(_ r: ChatRequest, _ c: AsyncThrowingStream<ChatEvent, Error>.Continuation) async throws {
        var q = URLRequest(url: base.appendingPathComponent("chat"))
        q.httpMethod = "POST"
        q.setValue("application/json", forHTTPHeaderField: "Content-Type"); q.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        // 從簽名到伺服器開始回，中間不讓別的請求插隊
        await attestor.enter()
        let bytes: URLSession.AsyncBytes, resp: URLResponse
        do {
            let data = try await body(r)
            q.httpBody = data   // 簽的和送的要是同一份
            for (k, v) in try await attestor.headers(for: data) { q.setValue(v, forHTTPHeaderField: k) }
            let got = try await session.bytes(for: q)
            bytes = got.0; resp = got.1
        } catch {
            await attestor.leave()
            throw error
        }
        await attestor.leave()
        let http = resp as? HTTPURLResponse
        let code = http?.statusCode ?? 0
        if let s = http?.value(forHTTPHeaderField: "x-companion-now"), let n = Int(s) { await attestor.correct(serverNow: n) }
        guard code == 200 else {
            var d = Data()
            for try await b in bytes { d.append(b); if d.count > 2000 { break } }
            let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any]
            let name = o?["error"] as? String
            // 400 加 upstream 加 now：手機時間不準。其他的 upstream（太快、上一則還在回、花費上限）用手機自己的句子
            if code == 400, name == ChatFailure.upstream.rawValue, let n = (o?["now"] as? NSNumber)?.intValue {
                await attestor.correct(serverNow: n)
                throw ClockOff()
            }
            throw name.flatMap(ChatFailure.init) ?? (code == 401 ? ChatFailure.attest : (code == 429 ? ChatFailure.dailyLimit : ChatFailure.upstream))
        }
        var p = SSEParser(), ended = false
        func take(_ o: SSEParser.Out?) throws {
            switch o {
            case .event(let e): if case .result = e { ended = true }; c.yield(e)
            case .failure(let f): throw f == .attest ? ChatFailure.upstream : f   // 已經開始串流就不重來
            case .done: ended = true
            case nil: break
            }
        }
        for try await l in bytes.lines { try take(p.line(l)) }
        try take(p.finish())
        if !ended { throw ChatFailure.offline }
    }
}
