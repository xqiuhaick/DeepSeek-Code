import Foundation

// MARK: - Install target

enum PhoneInstallTarget: String, CaseIterable, Identifiable {
    case feishu
    case lark
    case weixin
    case openClaw

    var id: String { rawValue }

    var label: String {
        switch self {
        case .feishu: return "飞书"
        case .lark: return "Lark"
        case .weixin: return "微信"
        case .openClaw: return "OpenClaw"
        }
    }

    var scanHint: String {
        switch self {
        case .feishu, .lark:
            return "用飞书 / Lark 扫码打开授权页"
        case .weixin:
            return "用微信扫码登录（无需本地桥接服务）"
        case .openClaw:
            return "用手机 OpenClaw App 扫码连接 Gateway"
        }
    }
}

// MARK: - QR session

struct PhoneInstallQRSession: Equatable {
    enum Phase: Equatable {
        case idle, loading, showing, success, error
    }

    var phase: Phase = .idle
    var target: PhoneInstallTarget = .feishu
    var url: String = ""
    var deviceCode: String = ""
    var userCode: String = ""
    var sessionKey: String = ""
    var timeLeft: Int = 0
    var error: String = ""

    var displayUserCode: String {
        let source = userCode.trimmingCharacters(in: .whitespacesAndNewlines)
            .isEmpty ? deviceCode : userCode
        let compact = source
            .replacingOccurrences(of: "[^A-Za-z0-9]", with: "", options: .regularExpression)
            .uppercased()
            .prefix(8)
        guard compact.count > 4 else { return String(compact) }
        let s = String(compact)
        return "\(s.prefix(4))-\(s.dropFirst(4))"
    }
}

struct PhoneInstallStart: Equatable {
    var url: String
    var deviceCode: String
    var userCode: String
    var sessionKey: String
    var pollInterval: TimeInterval
    var expireIn: TimeInterval
    var feishuIsLark: Bool = false
}

enum PhoneInstallError: Error, LocalizedError, Equatable {
    case message(String)

    var errorDescription: String? {
        switch self {
        case .message(let text): return text
        }
    }
}

enum PhoneInstallPollResult: Equatable {
    case pending
    case slowDown
    case completed(provider: PhoneInstallTarget, label: String)
    case failed(String)
}

// MARK: - Service

enum PhoneInstallService {

    static func start(target: PhoneInstallTarget) async -> Result<PhoneInstallStart, PhoneInstallError> {
        switch target {
        case .feishu:
            return await startFeishu(isLark: false)
        case .lark:
            return await startFeishu(isLark: true)
        case .weixin:
            return await startWeixin()
        case .openClaw:
            return await startOpenClawDashboard()
        }
    }

    static func poll(target: PhoneInstallTarget, session: PhoneInstallStart) async -> PhoneInstallPollResult {
        switch target {
        case .feishu, .lark:
            return await pollFeishu(deviceCode: session.deviceCode, isLark: session.feishuIsLark)
        case .weixin:
            return await pollWeixin(session: session)
        case .openClaw:
            return await pollOpenClawNodes()
        }
    }

    // MARK: Feishu / Lark

    private static func startFeishu(isLark: Bool) async -> Result<PhoneInstallStart, PhoneInstallError> {
        let base = isLark ? "https://accounts.larksuite.com" : "https://accounts.feishu.cn"
        let endpoint = "\(base)/oauth/v1/app/registration"
        do {
            _ = try await postForm(endpoint, fields: ["action": "init"])
            let data = try await postForm(endpoint, fields: [
                "action": "begin",
                "archetype": "PersonalAgent",
                "auth_method": "client_secret",
                "request_user_info": "open_id"
            ])
            guard let url = data.string("verification_uri_complete"),
                  let deviceCode = data.string("device_code"),
                  !url.isEmpty, !deviceCode.isEmpty else {
                return .failure(.message(data.string("error_description") ?? data.string("message") ?? "飞书二维码响应不完整"))
            }
            return .success(PhoneInstallStart(
                url: url,
                deviceCode: deviceCode,
                userCode: data.string("user_code") ?? "",
                sessionKey: "",
                pollInterval: TimeInterval(max(3, data.int("interval") ?? 5)),
                expireIn: TimeInterval(max(60, data.int("expire_in") ?? data.int("expires_in") ?? 300)),
                feishuIsLark: isLark
            ))
        } catch {
            return .failure(.message(error.localizedDescription))
        }
    }

    private static func pollFeishu(deviceCode: String, isLark: Bool) async -> PhoneInstallPollResult {
        let base = isLark ? "https://accounts.larksuite.com" : "https://accounts.feishu.cn"
        do {
            let (ok, data) = try await postFormResult("\(base)/oauth/v1/app/registration", fields: [
                "action": "poll",
                "device_code": deviceCode
            ])
            if let error = data.string("error"), !error.isEmpty {
                if error == "authorization_pending" { return .pending }
                if error == "slow_down" { return .slowDown }
                return .failed(data.string("error_description") ?? error)
            }
            guard ok else {
                return .failed(data.string("error_description") ?? data.string("message") ?? "授权失败")
            }
            let appId = data.string("client_id") ?? ""
            let appSecret = data.string("client_secret") ?? ""
            if !appId.isEmpty, !appSecret.isEmpty {
                let provider: PhoneInstallTarget = isLark ? .lark : .feishu
                return .completed(provider: provider, label: "\(provider.label) · \(appId.prefix(8))…")
            }
            return .pending
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    // MARK: WeChat (direct iLink API — no local bridge required)

    private static func startWeixin() async -> Result<PhoneInstallStart, PhoneInstallError> {
        do {
            let result = try await WeixinLoginService.startLogin()
            return .success(PhoneInstallStart(
                url: result.url,
                deviceCode: result.sessionKey,
                userCode: "",
                sessionKey: result.sessionKey,
                pollInterval: 3,
                expireIn: 300,
                feishuIsLark: false
            ))
        } catch {
            return .failure(.message(error.localizedDescription))
        }
    }

    private static func pollWeixin(session: PhoneInstallStart) async -> PhoneInstallPollResult {
        switch await WeixinLoginService.pollLogin(sessionKey: session.sessionKey) {
        case .pending:
            return .pending
        case .completed(let accountId):
            return .completed(provider: .weixin, label: "微信 · \(accountId.prefix(12))")
        case .failed(let message):
            return .failed(message)
        }
    }

    // MARK: OpenClaw dashboard

    private static func startOpenClawDashboard() async -> Result<PhoneInstallStart, PhoneInstallError> {
        let which = await PhoneConnectionService.shell("command -v openclaw")
        guard which.exitCode == 0 else {
            return .failure(.message("未找到 OpenClaw CLI。请先安装 openclaw。"))
        }
        let result = await PhoneConnectionService.shell("openclaw dashboard --no-open 2>&1")
        let url = OpenClawOutputParser.dashboardURL(result.output)
        guard let url, !url.isEmpty else {
            if OpenClawOutputParser.isGatewayDown(result.output) {
                return .failure(.message("OpenClaw Gateway 未运行。请先执行 openclaw gateway。"))
            }
            return .failure(.message(OpenClawOutputParser.firstUsefulLine(result.output)))
        }
        return .success(PhoneInstallStart(
            url: url,
            deviceCode: "openclaw-dashboard",
            userCode: "",
            sessionKey: "",
            pollInterval: 3,
            expireIn: 600,
            feishuIsLark: false
        ))
    }

    private static func pollOpenClawNodes() async -> PhoneInstallPollResult {
        let nodes = await PhoneConnectionService.shell("openclaw nodes status 2>&1")
        if nodes.exitCode == 0, let summary = OpenClawOutputParser.nodesStatusSummary(nodes.output) {
            return .completed(provider: .openClaw, label: "OpenClaw · \(summary)")
        }
        let devices = await PhoneConnectionService.shell("openclaw devices list 2>&1")
        if devices.exitCode == 0, OpenClawOutputParser.pendingDeviceSummary(devices.output) != nil {
            return .pending
        }
        if OpenClawOutputParser.isGatewayDown(nodes.output) || OpenClawOutputParser.isGatewayDown(devices.output) {
            return .failed("Gateway 未运行")
        }
        return .pending
    }

    // MARK: HTTP helpers

    private static func postForm(_ urlString: String, fields: [String: String]) async throws -> JSONDict {
        let (ok, data) = try await postFormResult(urlString, fields: fields)
        guard ok else {
            throw NSError(domain: "PhoneInstall", code: 1, userInfo: [
                NSLocalizedDescriptionKey: data.string("error_description") ?? data.string("message") ?? "HTTP 请求失败"
            ])
        }
        return data
    }

    private static func postFormResult(_ urlString: String, fields: [String: String]) async throws -> (Bool, JSONDict) {
        guard let url = URL(string: urlString) else {
            throw NSError(domain: "PhoneInstall", code: 2, userInfo: [NSLocalizedDescriptionKey: "无效 URL"])
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = fields
            .map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? $0.value)" }
            .joined(separator: "&")
            .data(using: .utf8)
        request.timeoutInterval = 20

        let (data, response) = try await URLSession.shared.data(for: request)
        let http = response as? HTTPURLResponse
        let status = http?.statusCode ?? 0
        let json = try JSONDict.decode(data)
        return (status >= 200 && status < 300, json)
    }

}

// MARK: - Lightweight JSON

private struct JSONDict {
    private let value: [String: Any]

    init(_ value: [String: Any]) { self.value = value }

    static func decode(_ data: Data) throws -> JSONDict {
        let object = try JSONSerialization.jsonObject(with: data)
        guard let dict = object as? [String: Any] else {
            return JSONDict([:])
        }
        return JSONDict(dict)
    }

    func string(_ key: String) -> String? {
        guard let raw = value[key] else { return nil }
        if let s = raw as? String {
            let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        return nil
    }

    func int(_ key: String) -> Int? {
        if let n = value[key] as? Int { return n }
        if let n = value[key] as? Double { return Int(n) }
        if let s = value[key] as? String { return Int(s) }
        return nil
    }

    func bool(_ key: String) -> Bool? {
        if let b = value[key] as? Bool { return b }
        return nil
    }

    func dict(_ key: String) -> JSONDict? {
        guard let raw = value[key] as? [String: Any] else { return nil }
        return JSONDict(raw)
    }
}
