import Foundation

// MARK: - OpenClaw computer-use bridge

/// Delegates desktop / browser automation to a local OpenClaw agent turn.
enum OpenClawService {

    struct RunResult: Sendable {
        var success: Bool
        var text: String
        var detail: String?
        var durationMs: Int?
        var transport: String?
    }

    // MARK: Availability

    static func cliPath() async -> String? {
        let which = await PhoneConnectionService.shell("command -v openclaw")
        guard which.exitCode == 0 else { return nil }
        let path = which.output.trimmingCharacters(in: .whitespacesAndNewlines)
        return path.isEmpty ? nil : path
    }

    static func gatewayStatusMessage() async -> String {
        guard await cliPath() != nil else {
            return "未安装 OpenClaw CLI"
        }
        let health = await PhoneConnectionService.shell("openclaw health 2>&1")
        if health.exitCode == 0 { return "Gateway 已连接" }
        if OpenClawOutputParser.isGatewayDown(health.output) {
            return "Gateway 未运行（请执行 openclaw gateway install && openclaw gateway start）"
        }
        return OpenClawOutputParser.firstUsefulLine(health.output)
    }

    // MARK: Computer use

    static func runComputerUse(
        task: String,
        threadID: UUID,
        agentID: String,
        timeout: TimeInterval
    ) async -> RunResult {
        let trimmed = task.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return RunResult(success: false, text: "Missing task.", detail: nil, durationMs: nil, transport: nil)
        }

        guard let cli = await cliPath() else {
            return RunResult(
                success: false,
                text: "OpenClaw CLI not found. Install from https://openclaw.ai and run openclaw onboard.",
                detail: nil, durationMs: nil, transport: nil
            )
        }

        let sessionID = "deepseek-code:\(threadID.uuidString)"
        let timeoutSec = max(30, Int(timeout))
        let started = Date()

        let (exitCode, stdout, stderr) = await runAgentProcess(
            cli: cli,
            agentID: agentID,
            sessionID: sessionID,
            message: trimmed,
            timeoutSec: timeoutSec
        )

        let durationMs = Int(Date().timeIntervalSince(started) * 1000)
        let combinedErr = stderr.trimmingCharacters(in: .whitespacesAndNewlines)

        if let parsed = OpenClawAgentResponseParser.parse(stdout) {
            let reply = parsed.text.trimmingCharacters(in: .whitespacesAndNewlines)
            let ok = exitCode == 0 && !reply.isEmpty
            var detail = parsed.detail
            if !combinedErr.isEmpty {
                detail = [detail, combinedErr].compactMap { $0?.isEmpty == false ? $0 : nil }.joined(separator: "\n")
            }
            return RunResult(
                success: ok,
                text: ok ? reply : (reply.isEmpty ? OpenClawOutputParser.firstUsefulLine(combinedErr.isEmpty ? stdout : combinedErr) : reply),
                detail: detail,
                durationMs: parsed.durationMs ?? durationMs,
                transport: parsed.transport
            )
        }

        let fallback = stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        if exitCode == 0, !fallback.isEmpty {
            return RunResult(success: true, text: fallback, detail: combinedErr.nilIfEmpty, durationMs: durationMs, transport: nil)
        }

        let errText = combinedErr.isEmpty ? fallback : combinedErr
        let friendly = friendlyError(errText)
        return RunResult(success: false, text: friendly, detail: errText.nilIfEmpty, durationMs: durationMs, transport: nil)
    }

    // MARK: Process

    private static func runAgentProcess(
        cli: String,
        agentID: String,
        sessionID: String,
        message: String,
        timeoutSec: Int
    ) async -> (exitCode: Int32, stdout: String, stderr: String) {
        await Task.detached(priority: .userInitiated) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: cli)
            process.arguments = [
                "agent",
                "--agent", agentID,
                "--session-id", sessionID,
                "--message", message,
                "--json",
                "--timeout", String(timeoutSec)
            ]
            process.environment = shellEnvironment()

            let outPipe = Pipe()
            let errPipe = Pipe()
            process.standardOutput = outPipe
            process.standardError = errPipe

            do {
                try process.run()
                process.waitUntilExit()
                let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
                let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
                return (
                    process.terminationStatus,
                    String(data: outData, encoding: .utf8) ?? "",
                    String(data: errData, encoding: .utf8) ?? ""
                )
            } catch {
                return (1, "", error.localizedDescription)
            }
        }.value
    }

    private static func shellEnvironment() -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let extraPaths = [
            "/opt/homebrew/bin",
            "/usr/local/bin",
            "\(home)/.npm-global/bin",
            "\(home)/.local/bin"
        ]
        let currentPath = env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
        env["PATH"] = (extraPaths + [currentPath]).joined(separator: ":")
        return env
    }

    private static func friendlyError(_ raw: String) -> String {
        if OpenClawOutputParser.isGatewayDown(raw) {
            return "OpenClaw Gateway 未运行。请在终端执行：openclaw gateway install && openclaw gateway start"
        }
        if raw.contains("ENOENT") && raw.contains("/home/node") {
            return "OpenClaw 工作区配置异常（指向 /home/node）。请运行 openclaw configure 将工作区改为本机路径，并启动 Gateway。"
        }
        if raw.contains("Computer Use") || raw.contains("computer-use") {
            return "OpenClaw Computer Use 未就绪。在 OpenClaw 中执行 /codex computer-use install，并确保已授予 macOS 辅助功能与屏幕录制权限。"
        }
        return OpenClawOutputParser.firstUsefulLine(raw)
    }
}

// MARK: - JSON response parser

enum OpenClawAgentResponseParser {

    struct Parsed {
        var text: String
        var detail: String?
        var durationMs: Int?
        var transport: String?
    }

    static func parse(_ stdout: String) -> Parsed? {
        let trimmed = stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        // CLI may prefix diagnostics; try each line from the bottom for JSON.
        let candidates = trimmed.components(separatedBy: "\n").reversed() + [trimmed]
        for candidate in candidates {
            let line = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
            guard line.hasPrefix("{"), let data = line.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            else { continue }
            return parseObject(obj)
        }
        return nil
    }

    private static func parseObject(_ obj: [String: Any]) -> Parsed? {
        var texts: [String] = []
        if let payloads = obj["payloads"] as? [[String: Any]] {
            for p in payloads {
                if let t = p["text"] as? String, !t.isEmpty { texts.append(t) }
            }
        }
        if texts.isEmpty, let t = obj["text"] as? String { texts.append(t) }
        if texts.isEmpty, let result = obj["result"] as? [String: Any],
           let payloads = result["payloads"] as? [[String: Any]] {
            for p in payloads {
                if let t = p["text"] as? String, !t.isEmpty { texts.append(t) }
            }
        }

        let meta = (obj["meta"] as? [String: Any]) ?? (obj["result"] as? [String: Any]).flatMap { $0["meta"] as? [String: Any] }
        let durationMs = meta?["durationMs"] as? Int
        let transport = meta?["transport"] as? String

        let joined = texts.joined(separator: "\n\n")
        guard !joined.isEmpty || meta != nil else { return nil }
        return Parsed(text: joined, detail: nil, durationMs: durationMs, transport: transport)
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
