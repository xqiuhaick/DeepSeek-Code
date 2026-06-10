import Foundation

// MARK: - MCP transport layer (stdio persistent + streamable-http)

enum MCPTransportKind: String, Codable, Hashable {
    case stdio
    case streamableHTTP = "streamable-http"
    case sse
}

enum MCPTransportError: LocalizedError {
    case notConnected
    case processFailed(String)
    case rpcError(String)
    case invalidResponse
    case timeout

    var errorDescription: String? {
        switch self {
        case .notConnected: return "MCP transport not connected"
        case .processFailed(let m): return "MCP process failed: \(m)"
        case .rpcError(let m): return "MCP RPC error: \(m)"
        case .invalidResponse: return "Invalid MCP response"
        case .timeout: return "MCP request timed out"
        }
    }
}

protocol MCPTransportSession: AnyObject, Sendable {
    func initialize() async throws
    func request(method: String, params: [String: Any]) async throws -> [String: Any]
    func close()
}

// MARK: - Stdio (newline-delimited JSON-RPC, persistent process)

final class MCPStdioSession: MCPTransportSession, @unchecked Sendable {
    private let config: MCPServerConfig
    private let lock = NSLock()
    private var process: Process?
    private var stdinHandle: FileHandle?
    private var outHandle: FileHandle?
    private var pending: [Int: CheckedContinuation<[String: Any], Error>] = [:]
    private var nextID = 1
    private var lineBuffer = ""
    private var initialized = false

    init(config: MCPServerConfig) {
        self.config = config
    }

    deinit { close() }

    func initialize() async throws {
        try await connectIfNeeded()
        guard !initialized else { return }
        let params: [String: Any] = [
            "protocolVersion": "2024-11-05",
            "capabilities": [:] as [String: Any],
            "clientInfo": ["name": "DeepSeekCode", "version": "1.0"]
        ]
        _ = try await sendRequest(method: "initialize", params: params)
        try await sendNotification(method: "notifications/initialized", params: [:])
        initialized = true
    }

    func request(method: String, params: [String: Any]) async throws -> [String: Any] {
        try await connectIfNeeded()
        if !initialized && method != "initialize" {
            try await initialize()
        }
        return try await sendRequest(method: method, params: params)
    }

    func close() {
        lock.lock()
        outHandle?.readabilityHandler = nil
        outHandle = nil
        for (_, cont) in pending { cont.resume(throwing: MCPTransportError.notConnected) }
        pending.removeAll()
        stdinHandle?.closeFile()
        stdinHandle = nil
        if let proc = process, proc.isRunning {
            proc.terminate()
        }
        process = nil
        initialized = false
        lock.unlock()
    }

    private func connectIfNeeded() async throws {
        let running = lock.withLock { process?.isRunning == true }
        if running { return }

        guard let command = config.command, !command.isEmpty else {
            throw MCPTransportError.processFailed("stdio server requires command")
        }

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: command)
        proc.arguments = config.args
        var environment = ProcessInfo.processInfo.environment
        config.env?.forEach { environment[$0.key] = $0.value }
        proc.environment = environment

        let inPipe = Pipe()
        let outPipe = Pipe()
        proc.standardInput = inPipe
        proc.standardOutput = outPipe
        proc.standardError = Pipe()

        do {
            try proc.run()
        } catch {
            throw MCPTransportError.processFailed(error.localizedDescription)
        }

        lock.withLock {
            process = proc
            stdinHandle = inPipe.fileHandleForWriting
        }

        let handle = outPipe.fileHandleForReading
        outHandle = handle
        handle.readabilityHandler = { [weak self] fh in
            let data = fh.availableData
            guard !data.isEmpty, let self else { return }
            if let text = String(data: data, encoding: .utf8) {
                self.appendText(text)
            }
        }
    }

    private func appendText(_ text: String) {
        lock.lock()
        defer { lock.unlock() }
        lineBuffer += text
        while let newline = lineBuffer.firstIndex(of: "\n") {
            let line = String(lineBuffer[..<newline]).trimmingCharacters(in: .whitespacesAndNewlines)
            lineBuffer = String(lineBuffer[lineBuffer.index(after: newline)...])
            guard !line.isEmpty else { continue }
            handleLine(line)
        }
    }

    private func handleLine(_ line: String) {
        guard let data = line.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        if let id = json["id"] as? Int, let cont = pending.removeValue(forKey: id) {
            if let error = json["error"] as? [String: Any] {
                let msg = error["message"] as? String ?? "unknown"
                cont.resume(throwing: MCPTransportError.rpcError(msg))
            } else {
                cont.resume(returning: json)
            }
        }
    }

    private func sendRequest(method: String, params: [String: Any]) async throws -> [String: Any] {
        let id = lock.withLock {
            nextID += 1
            return nextID
        }

        let body: [String: Any] = [
            "jsonrpc": "2.0",
            "id": id,
            "method": method,
            "params": params
        ]
        try writeJSON(body)

        let timeoutNs = UInt64(max(config.timeoutMs, 5_000)) * 1_000_000
        return try await withCheckedThrowingContinuation { cont in
            lock.withLock {
                pending[id] = cont
            }

            Task {
                try? await Task.sleep(nanoseconds: timeoutNs)
                let pendingCont = lock.withLock { pending.removeValue(forKey: id) }
                pendingCont?.resume(throwing: MCPTransportError.timeout)
            }
        }
    }

    private func sendNotification(method: String, params: [String: Any]) async throws {
        let body: [String: Any] = [
            "jsonrpc": "2.0",
            "method": method,
            "params": params
        ]
        try writeJSON(body)
    }

    private func writeJSON(_ object: [String: Any]) throws {
        lock.lock()
        defer { lock.unlock() }
        guard let handle = stdinHandle else { throw MCPTransportError.notConnected }
        var data = try JSONSerialization.data(withJSONObject: object)
        data.append(10)
        try handle.write(contentsOf: data)
    }
}

// MARK: - Streamable HTTP (POST JSON-RPC)

final class MCPHTTPSession: MCPTransportSession, @unchecked Sendable {
    private let config: MCPServerConfig
    private var sessionID: String?
    private var initialized = false

    init(config: MCPServerConfig) {
        self.config = config
    }

    func initialize() async throws {
        guard !initialized else { return }
        let params: [String: Any] = [
            "protocolVersion": "2024-11-05",
            "capabilities": [:] as [String: Any],
            "clientInfo": ["name": "DeepSeekCode", "version": "1.0"]
        ]
        _ = try await post(method: "initialize", params: params)
        _ = try await post(method: "notifications/initialized", params: [:], isNotification: true)
        initialized = true
    }

    func request(method: String, params: [String: Any]) async throws -> [String: Any] {
        if !initialized && method != "initialize" {
            try await initialize()
        }
        return try await post(method: method, params: params, isNotification: method.hasPrefix("notifications/"))
    }

    func close() {
        sessionID = nil
        initialized = false
    }

    private func post(method: String, params: [String: Any], isNotification: Bool = false) async throws -> [String: Any] {
        guard let urlString = config.url, let url = URL(string: urlString) else {
            throw MCPTransportError.processFailed("HTTP server requires url")
        }

        var body: [String: Any] = [
            "jsonrpc": "2.0",
            "method": method,
            "params": params
        ]
        if !isNotification {
            body["id"] = Int.random(in: 1...Int.max)
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
        config.headers?.forEach { request.setValue($0.value, forHTTPHeaderField: $0.key) }
        if let sid = sessionID {
            request.setValue(sid, forHTTPHeaderField: "Mcp-Session-Id")
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        request.timeoutInterval = TimeInterval(max(config.timeoutMs, 5_000)) / 1000.0

        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse,
           let sid = http.value(forHTTPHeaderField: "Mcp-Session-Id") ?? http.value(forHTTPHeaderField: "mcp-session-id") {
            sessionID = sid
        }

        if isNotification { return [:] }

        // Streamable HTTP may return SSE; try JSON first, then parse first data: line
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let error = json["error"] as? [String: Any] {
                throw MCPTransportError.rpcError(error["message"] as? String ?? "unknown")
            }
            return json
        }

        let text = String(data: data, encoding: .utf8) ?? ""
        for line in text.components(separatedBy: .newlines) {
            if line.hasPrefix("data: ") {
                let payload = String(line.dropFirst(6))
                if let lineData = payload.data(using: .utf8),
                   let json = try? JSONSerialization.jsonObject(with: lineData) as? [String: Any] {
                    if let error = json["error"] as? [String: Any] {
                        throw MCPTransportError.rpcError(error["message"] as? String ?? "unknown")
                    }
                    return json
                }
            }
        }
        throw MCPTransportError.invalidResponse
    }
}

enum MCPTransportFactory {
    static func makeSession(for config: MCPServerConfig) -> MCPTransportSession {
        switch config.transport {
        case .stdio:
            return MCPStdioSession(config: config)
        case .streamableHTTP, .sse:
            return MCPHTTPSession(config: config)
        }
    }
}
