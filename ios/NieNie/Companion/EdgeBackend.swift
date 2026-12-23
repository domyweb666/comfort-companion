import CryptoKit
import DeviceCheck
import Foundation
import Security

/// 真的後端（docs/API.md）。網址寫在 Info.plist 的 CompanionBackendURL，空的就用假後端。App 裡沒有任何金鑰
enum BackendConfig {
    static func make() -> ChatBackend {
        guard let s = Bundle.main.object(forInfoDictionaryKey: "CompanionBackendURL") as? String, let u = URL(string: s), u.scheme == "https", u.host != nil else { return FakeBackend() }
        return EdgeBackend(base: u)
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

/// App Attest：第一次產生鑰匙並註冊，之後每則訊息簽一次
actor Attestor {
    private let base: URL, session: URLSession
    init(base: URL, session: URLSession) { self.base = base; self.session = session }

    func headers(for body: Data) async throws -> [String: String] {
        let s = DCAppAttestService.shared
        guard s.isSupported else { throw ChatFailure.attest }   // 模擬器沒有
        let key = try await registered(s)
        do {
            let a = try await s.generateAssertion(key, clientDataHash: Data(SHA256.hash(data: body)))
            return ["X-Device-Id": DeviceID.current, "X-Key-Id": key, "X-Assertion": a.base64EncodedString()]
        } catch let e as DCError where e.code == .invalidKey {
            DeviceID.set("key", nil)
            throw ChatFailure.attest
        }
    }
    func forget() { DeviceID.set("key", nil) }

    private func registered(_ s: DCAppAttestService) async throws -> String {
        if let k = DeviceID.get("key") { return k }
        let id = DeviceID.current
        let c = try await post("attest/challenge", ["device_id": id])
        guard let text = c["challenge"] as? String, let challenge = Data(base64Encoded: text) else { throw ChatFailure.attest }
        let key = try await s.generateKey()
        let a = try await s.attestKey(key, clientDataHash: Data(SHA256.hash(data: challenge)))
        let r = try await post("attest/register", ["device_id": id, "key_id": key, "attestation": a.base64EncodedString(), "challenge": text])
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
                    do { try await run(r, c) }
                    catch ChatFailure.attest {   // 後端不認得這把鑰匙（換過環境、清過資料）：重新註冊一次
                        await attestor.forget()
                        try await run(r, c)
                    }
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

    private func run(_ r: ChatRequest, _ c: AsyncThrowingStream<ChatEvent, Error>.Continuation) async throws {
        let body = try JSONEncoder().encode(r)
        var q = URLRequest(url: base.appendingPathComponent("chat"))
        q.httpMethod = "POST"; q.httpBody = body
        q.setValue("application/json", forHTTPHeaderField: "Content-Type"); q.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        for (k, v) in try await attestor.headers(for: body) { q.setValue(v, forHTTPHeaderField: k) }
        let (bytes, resp) = try await session.bytes(for: q)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else {
            var d = Data()
            for try await b in bytes { d.append(b); if d.count > 2000 { break } }
            let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any]
            throw (o?["error"] as? String).flatMap(ChatFailure.init) ?? (code == 401 ? ChatFailure.attest : (code == 429 ? ChatFailure.dailyLimit : ChatFailure.upstream))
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
