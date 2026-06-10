import Foundation

// MARK: - Credential

struct WeixinCredential: Codable, Equatable {
    var accountId: String
    var token: String
    var baseUrl: String

    private static let storageKey = "ds_weixinCredential"

    static func load() -> WeixinCredential? {
        guard let data = UserDefaults.standard.data(forKey: storageKey) else { return nil }
        if let cred = try? JSONDecoder().decode(WeixinCredential.self, from: data) {
            return cred.token.isEmpty ? nil : cred
        }
        guard let dict = try? JSONSerialization.jsonObject(with: data) as? [String: String],
              let accountId = dict["accountId"],
              let token = dict["token"],
              let baseUrl = dict["baseUrl"],
              !token.isEmpty else { return nil }
        return WeixinCredential(accountId: accountId, token: token, baseUrl: baseUrl)
    }

    static func save(accountId: String, token: String, baseUrl: String) {
        let cred = WeixinCredential(accountId: accountId, token: token, baseUrl: baseUrl)
        if let data = try? JSONEncoder().encode(cred) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }

    static func loadSyncBuf(accountId: String) -> String {
        UserDefaults.standard.string(forKey: syncBufKey(accountId: accountId)) ?? ""
    }

    static func saveSyncBuf(accountId: String, buf: String) {
        UserDefaults.standard.set(buf, forKey: syncBufKey(accountId: accountId))
    }

    static func contextToken(accountId: String, userId: String) -> String? {
        let tokens = loadContextTokens(accountId: accountId)
        return tokens[userId]
    }

    static func setContextToken(accountId: String, userId: String, token: String) {
        var tokens = loadContextTokens(accountId: accountId)
        tokens[userId] = token
        if let data = try? JSONEncoder().encode(tokens) {
            UserDefaults.standard.set(data, forKey: contextTokensKey(accountId: accountId))
        }
    }

    private static func syncBufKey(accountId: String) -> String {
        "ds_weixinSyncBuf_\(accountId)"
    }

    private static func contextTokensKey(accountId: String) -> String {
        "ds_weixinContextTokens_\(accountId)"
    }

    private static func loadContextTokens(accountId: String) -> [String: String] {
        guard let data = UserDefaults.standard.data(forKey: contextTokensKey(accountId: accountId)),
              let tokens = try? JSONDecoder().decode([String: String].self, from: data) else {
            return [:]
        }
        return tokens
    }
}

// MARK: - Message monitor

@MainActor
final class WeixinMessageService {
    static let shared = WeixinMessageService()

    private weak var appState: AppState?
    private var monitorTask: Task<Void, Never>?

    private init() {}

    func attach(appState: AppState) {
        self.appState = appState
        startIfNeeded()
    }

    func startIfNeeded() {
        guard WeixinCredential.load() != nil else { return }
        guard monitorTask == nil || monitorTask?.isCancelled == true else { return }
        guard let appState else { return }
        monitorTask = Task.detached(priority: .utility) {
            await Self.runMonitor(appState: appState)
        }
    }

    func stop() {
        monitorTask?.cancel()
        monitorTask = nil
    }

    // MARK: - Monitor loop

    nonisolated private static func runMonitor(appState: AppState) async {
        guard let cred = WeixinCredential.load() else { return }

        await notifyStart(cred)
        var getUpdatesBuf = WeixinCredential.loadSyncBuf(accountId: cred.accountId)
        var nextTimeout: TimeInterval = 35
        var consecutiveFailures = 0

        while !Task.isCancelled {
            do {
                let response = try await getUpdates(cred, buf: getUpdatesBuf, timeout: nextTimeout)
                if let ms = response["longpolling_timeout_ms"] as? NSNumber, ms.doubleValue > 0 {
                    nextTimeout = ms.doubleValue / 1000
                }

                let ret = (response["ret"] as? NSNumber)?.intValue ?? 0
                let errcode = (response["errcode"] as? NSNumber)?.intValue ?? 0
                if ret != 0 || errcode != 0 {
                    consecutiveFailures += 1
                    try await sleep(consecutiveFailures >= 3 ? 30 : 2)
                    if consecutiveFailures >= 3 { consecutiveFailures = 0 }
                    continue
                }
                consecutiveFailures = 0

                if let nextBuf = response["get_updates_buf"] as? String, !nextBuf.isEmpty {
                    getUpdatesBuf = nextBuf
                    WeixinCredential.saveSyncBuf(accountId: cred.accountId, buf: nextBuf)
                }

                let messages = response["msgs"] as? [[String: Any]] ?? []
                for message in messages {
                    if Task.isCancelled { return }
                    try await handleMessage(message, cred: cred, appState: appState)
                }
            } catch let error as URLError where error.code == .timedOut {
                continue
            } catch {
                if Task.isCancelled { return }
                consecutiveFailures += 1
                try? await sleep(consecutiveFailures >= 3 ? 30 : 2)
                if consecutiveFailures >= 3 { consecutiveFailures = 0 }
            }
        }

        await notifyStop(cred)
    }

    nonisolated private static func handleMessage(
        _ message: [String: Any],
        cred: WeixinCredential,
        appState: AppState
    ) async throws {
        let messageType = (message["message_type"] as? NSNumber)?.intValue ?? 0
        if messageType == 2 { return } // bot echo

        guard let fromUserId = message["from_user_id"] as? String, !fromUserId.isEmpty else { return }
        let text = textFromItemList(message["item_list"])
        guard !text.isEmpty else { return }

        let channel = await appState.clawService.channel(for: .wechat)
        await appState.clawService.mirror(channel: channel, userId: fromUserId, text: text, direction: .inbound)

        if let slash = await appState.clawService.handleSlash(text, channel: channel) {
            if slash == "__CLEAR_THREAD__" {
                await appState.clearWeixinThread(for: fromUserId)
                return
            }
            try await sendMessage(cred, to: fromUserId, text: slash, contextToken: nil)
            return
        }

        if let token = message["context_token"] as? String, !token.isEmpty {
            WeixinCredential.setContextToken(accountId: cred.accountId, userId: fromUserId, token: token)
        }

        let contextToken = WeixinCredential.contextToken(accountId: cred.accountId, userId: fromUserId)
        let reply = await appState.replyToWeixinMessage(text, from: fromUserId)
        guard !reply.isEmpty else { return }

        await appState.clawService.mirror(channel: channel, userId: fromUserId, text: reply, direction: .outbound)
        try await sendMessage(cred, to: fromUserId, text: reply, contextToken: contextToken)
    }

    // MARK: - iLink API

    nonisolated private static func notifyStart(_ cred: WeixinCredential) async {
        _ = try? await post(cred, path: "ilink/bot/msg/notifystart", body: ["base_info": baseInfo()], timeout: 10)
    }

    nonisolated private static func notifyStop(_ cred: WeixinCredential) async {
        _ = try? await post(cred, path: "ilink/bot/msg/notifystop", body: ["base_info": baseInfo()], timeout: 10)
    }

    nonisolated private static func getUpdates(_ cred: WeixinCredential, buf: String, timeout: TimeInterval) async throws -> [String: Any] {
        do {
            return try await post(
                cred,
                path: "ilink/bot/getupdates",
                body: [
                    "get_updates_buf": buf,
                    "base_info": baseInfo()
                ],
                timeout: timeout + 5
            )
        } catch let error as URLError where error.code == .timedOut {
            return ["ret": 0, "msgs": [] as [[String: Any]], "get_updates_buf": buf]
        }
    }

    nonisolated private static func sendMessage(
        _ cred: WeixinCredential,
        to userId: String,
        text: String,
        contextToken: String?
    ) async throws {
        let messageId = "deepseek-code-weixin-\(UUID().uuidString)"
        var msg: [String: Any] = [
            "from_user_id": "",
            "to_user_id": userId,
            "client_id": messageId,
            "message_type": 2,
            "message_state": 2,
            "item_list": [
                ["type": 1, "text_item": ["text": text]]
            ]
        ]
        if let contextToken, !contextToken.isEmpty {
            msg["context_token"] = contextToken
        }
        _ = try await post(
            cred,
            path: "ilink/bot/sendmessage",
            body: ["msg": msg, "base_info": baseInfo()],
            timeout: 15
        )
    }

    nonisolated private static func post(
        _ cred: WeixinCredential,
        path: String,
        body: [String: Any],
        timeout: TimeInterval
    ) async throws -> [String: Any] {
        let base = cred.baseUrl.hasSuffix("/") ? cred.baseUrl : cred.baseUrl + "/"
        guard let url = URL(string: base + path) else {
            throw URLError(.badURL)
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = timeout
        for (key, value) in Self.authHeaders(token: cred.token) {
            request.setValue(value, forHTTPHeaderField: key)
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }
        let json = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        guard http.statusCode >= 200, http.statusCode < 300 else {
            let message = (json["message"] as? String) ?? "HTTP \(http.statusCode)"
            throw NSError(domain: "WeixinIM", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: message])
        }
        return json
    }

    nonisolated private static func baseInfo() -> [String: String] {
        ["channel_version": "2.4.3", "bot_agent": "DeepSeekCode/1.0"]
    }

    nonisolated private static func authHeaders(token: String) -> [String: String] {
        var headers = Self.commonHeaders()
        headers["Content-Type"] = "application/json"
        headers["AuthorizationType"] = "ilink_bot_token"
        headers["Authorization"] = "Bearer \(token)"
        headers["X-WECHAT-UIN"] = randomWechatUIN()
        return headers
    }

    nonisolated private static func commonHeaders() -> [String: String] {
        [
            "iLink-App-Id": "bot",
            "iLink-App-ClientVersion": String(clientVersion)
        ]
    }

    nonisolated private static var clientVersion: Int {
        let version = "2.4.3"
        let parts = version.split(separator: ".").map { Int($0) ?? 0 }
        let major = parts.count > 0 ? parts[0] : 0
        let minor = parts.count > 1 ? parts[1] : 0
        let patch = parts.count > 2 ? parts[2] : 0
        return ((major & 0xff) << 16) | ((minor & 0xff) << 8) | (patch & 0xff)
    }

    nonisolated private static func randomWechatUIN() -> String {
        let value = UInt32.random(in: 0...UInt32.max)
        return Data(String(value).utf8).base64EncodedString()
    }

    nonisolated private static func textFromItemList(_ itemList: Any?) -> String {
        guard let items = itemList as? [[String: Any]] else { return "" }
        for item in items {
            let type = (item["type"] as? NSNumber)?.intValue ?? 0
            if type == 1, let text = (item["text_item"] as? [String: Any])?["text"] as? String {
                let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { return trimmed }
            }
            if type == 3, let text = (item["voice_item"] as? [String: Any])?["text"] as? String {
                let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { return trimmed }
            }
        }
        return ""
    }

    nonisolated private static func sleep(_ seconds: TimeInterval) async throws {
        try await Task.sleep(for: .seconds(seconds))
        if Task.isCancelled { throw CancellationError() }
    }
}
