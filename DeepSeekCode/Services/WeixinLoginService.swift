import Foundation

// WeChat iLink QR login — product flow inspired by DeepSeek GUI (DeepseekIDE).
// Native Swift reimplementation; no local RPC bridge on :18790 required.
// See ATTRIBUTION.md for third-party integration notes.

enum WeixinLoginService {

    private static let apiBase = "https://ilinkai.weixin.qq.com"
    private static let appId = "bot"
    private static let appVersion = "2.4.3"
    private static let loginTTL: TimeInterval = 5 * 60
    private static let store = LoginStore()

    struct StartResult: Equatable {
        var url: String
        var sessionKey: String
        var qrcode: String
    }

    enum PollResult: Equatable {
        case pending
        case completed(accountId: String)
        case failed(String)
    }

    static func startLogin() async throws -> StartResult {
        let sessionKey = UUID().uuidString
        let qr = try await fetchQRCode()
        guard let qrcode = qr.string("qrcode"),
              let qrcodeUrl = qr.string("qrcode_img_content") ?? qr.string("qrcodeUrl"),
              !qrcode.isEmpty, !qrcodeUrl.isEmpty else {
            throw WeixinLoginError.message(qr.string("message") ?? "微信二维码响应不完整")
        }
        await store.save(LoginSession(
            sessionKey: sessionKey,
            qrcode: qrcode,
            qrcodeUrl: qrcodeUrl,
            startedAt: Date(),
            apiBaseURL: apiBase
        ))
        return StartResult(url: qrcodeUrl, sessionKey: sessionKey, qrcode: qrcode)
    }

    static func pollLogin(sessionKey: String) async -> PollResult {
        guard let session = await store.session(for: sessionKey) else {
            return .failed("当前没有进行中的微信登录，请重新生成二维码。")
        }
        guard Date().timeIntervalSince(session.startedAt) < loginTTL else {
            await store.remove(sessionKey: sessionKey)
            return .failed("二维码已过期，请重新生成。")
        }

        do {
            let status = try await fetchQRStatus(baseURL: session.apiBaseURL, qrcode: session.qrcode)
            switch status.string("status")?.lowercased() {
            case "wait", "scaned", "scaned_but_redirect":
                if status.string("status") == "scaned_but_redirect",
                   let host = status.string("redirect_host"), !host.isEmpty {
                    await store.updateBaseURL(sessionKey: sessionKey, baseURL: "https://\(host)")
                }
                return .pending
            case "need_verifycode":
                return .failed("微信要求输入手机验证码。请重新生成二维码后再试。")
            case "expired", "verify_code_blocked":
                await store.remove(sessionKey: sessionKey)
                return .failed("二维码已过期，请重新生成。")
            case "binded_redirect":
                await store.remove(sessionKey: sessionKey)
                return .completed(accountId: String(sessionKey.prefix(12)))
            case "confirmed":
                let accountId = status.string("ilink_bot_id") ?? sessionKey
                let token = status.string("bot_token") ?? ""
                if token.isEmpty {
                    await store.remove(sessionKey: sessionKey)
                    return .failed("登录失败：服务器未返回完整账号信息。")
                }
                saveCredential(accountId: accountId, token: token, baseURL: status.string("baseurl") ?? apiBase)
                await store.remove(sessionKey: sessionKey)
                return .completed(accountId: accountId)
            default:
                return .pending
            }
        } catch let error as WeixinLoginError {
            return .failed(error.localizedDescription)
        } catch {
            if (error as NSError).code == NSURLErrorTimedOut {
                return .pending
            }
            return .failed(error.localizedDescription)
        }
    }

    // MARK: - API

    private static func fetchQRCode() async throws -> WeixinJSON {
        let url = URL(string: "\(apiBase)/ilink/bot/get_bot_qrcode?bot_type=3")!
        return try await postJSON(url: url, body: ["local_token_list": [] as [String]])
    }

    private static func fetchQRStatus(baseURL: String, qrcode: String) async throws -> WeixinJSON {
        let encoded = qrcode.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? qrcode
        let url = URL(string: "\(baseURL)/ilink/bot/get_qrcode_status?qrcode=\(encoded)")!
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 12
        for (key, value) in commonHeaders() {
            request.setValue(value, forHTTPHeaderField: key)
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode >= 200, http.statusCode < 300 else {
            throw WeixinLoginError.message("微信状态查询失败")
        }
        return try WeixinJSON.decode(data)
    }

    private static func postJSON(url: URL, body: [String: Any]) async throws -> WeixinJSON {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 20
        for (key, value) in weixinHeaders() {
            request.setValue(value, forHTTPHeaderField: key)
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode >= 200, http.statusCode < 300 else {
            let json = (try? WeixinJSON.decode(data)) ?? WeixinJSON([:])
            throw WeixinLoginError.message(json.string("message") ?? "微信接口请求失败")
        }
        return try WeixinJSON.decode(data)
    }

    private static func weixinHeaders() -> [String: String] {
        var headers = commonHeaders()
        headers["Content-Type"] = "application/json"
        headers["AuthorizationType"] = "ilink_bot_token"
        headers["X-WECHAT-UIN"] = randomWechatUIN()
        return headers
    }

    private static func commonHeaders() -> [String: String] {
        [
            "iLink-App-Id": appId,
            "iLink-App-ClientVersion": String(clientVersion)
        ]
    }

    private static var clientVersion: Int {
        let parts = appVersion.split(separator: ".").map { Int($0) ?? 0 }
        let major = parts.count > 0 ? parts[0] : 0
        let minor = parts.count > 1 ? parts[1] : 0
        let patch = parts.count > 2 ? parts[2] : 0
        return ((major & 0xff) << 16) | ((minor & 0xff) << 8) | (patch & 0xff)
    }

    private static func randomWechatUIN() -> String {
        let value = UInt32.random(in: 0...UInt32.max)
        return Data(String(value).utf8).base64EncodedString()
    }

    private static func saveCredential(accountId: String, token: String, baseURL: String) {
        WeixinCredential.save(accountId: accountId, token: token, baseUrl: baseURL)
    }
}

// MARK: - Session store

private struct LoginSession {
    let sessionKey: String
    let qrcode: String
    let qrcodeUrl: String
    let startedAt: Date
    var apiBaseURL: String
}

private actor LoginStore {
    private var sessions: [String: LoginSession] = [:]

    func save(_ session: LoginSession) {
        sessions[session.sessionKey] = session
    }

    func session(for key: String) -> LoginSession? {
        sessions[key]
    }

    func updateBaseURL(sessionKey: String, baseURL: String) {
        guard var session = sessions[sessionKey] else { return }
        session.apiBaseURL = baseURL
        sessions[sessionKey] = session
    }

    func remove(sessionKey: String) {
        sessions.removeValue(forKey: sessionKey)
    }
}

// MARK: - Errors / JSON

private enum WeixinLoginError: LocalizedError {
    case message(String)
    var errorDescription: String? {
        switch self {
        case .message(let text): return text
        }
    }
}

private struct WeixinJSON {
    private let value: [String: Any]

    init(_ value: [String: Any]) { self.value = value }

    static func decode(_ data: Data) throws -> WeixinJSON {
        let object = try JSONSerialization.jsonObject(with: data)
        guard let dict = object as? [String: Any] else { return WeixinJSON([:]) }
        return WeixinJSON(dict)
    }

    func string(_ key: String) -> String? {
        guard let raw = value[key] else { return nil }
        if let s = raw as? String {
            let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        return nil
    }
}
