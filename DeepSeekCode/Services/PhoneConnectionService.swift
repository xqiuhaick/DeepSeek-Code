import Foundation

// MARK: - Phone connection status

enum PhoneConnectionStatus: Equatable {
    case idle
    case checking
    case connected(String)
    case gatewayDown(String)
    case pendingApproval(String)
    case missingOpenClaw(String)
    case disconnected(String)
    case failed(String)

    var message: String {
        switch self {
        case .idle:
            return "使用 OpenClaw 手机节点；也会检测本机 ADB 连接。"
        case .checking:
            return "正在检查 OpenClaw 与手机连接状态…"
        case .connected(let detail):
            return detail
        case .gatewayDown(let detail):
            return detail
        case .pendingApproval(let detail):
            return detail
        case .missingOpenClaw(let detail):
            return detail
        case .disconnected(let detail):
            return detail
        case .failed(let detail):
            return detail
        }
    }

    var actionTitle: String {
        switch self {
        case .connected:
            return "重新检查"
        default:
            return "连接手机"
        }
    }

    var systemImage: String {
        switch self {
        case .connected:
            return "iphone.gen3.radiowaves.left.and.right"
        case .checking:
            return "antenna.radiowaves.left.and.right"
        case .gatewayDown, .pendingApproval, .missingOpenClaw, .disconnected:
            return "iphone.slash"
        case .failed:
            return "exclamationmark.triangle"
        case .idle:
            return "iphone"
        }
    }

    var isConnected: Bool {
        if case .connected = self { return true }
        return false
    }
}

// MARK: - Phone connection service

enum PhoneConnectionService {

    static func check() async -> PhoneConnectionStatus {
        let openClawPath = await shell("command -v openclaw")
        if openClawPath.exitCode == 0 {
            return await checkOpenClaw()
        }
        return await checkAdbFallback(openClawInstalled: false)
    }

    // MARK: OpenClaw

    private static func checkOpenClaw() async -> PhoneConnectionStatus {
        let nodes = await shell("openclaw nodes status 2>&1")
        if nodes.exitCode == 0 {
            if let summary = OpenClawOutputParser.nodesStatusSummary(nodes.output) {
                return .connected("OpenClaw 节点已连接：\(summary)")
            }
        }

        let devices = await shell("openclaw devices list 2>&1")
        if devices.exitCode == 0 {
            if let pending = OpenClawOutputParser.pendingDeviceSummary(devices.output) {
                return .pendingApproval(
                    "有待批准的手机配对：\(pending)。在终端执行 openclaw devices approve --latest。"
                )
            }
            if let paired = OpenClawOutputParser.pairedDeviceSummary(devices.output) {
                return .connected("OpenClaw 已配对设备：\(paired)")
            }
        }

        let gatewayDown = OpenClawOutputParser.isGatewayDown(nodes.output)
            || OpenClawOutputParser.isGatewayDown(devices.output)
        if gatewayDown {
            let adbStatus = await checkAdbFallback(openClawInstalled: true)
            if adbStatus.isConnected { return adbStatus }
            return .gatewayDown(
                "OpenClaw 已安装，但 Gateway 未运行。请在终端执行 openclaw gateway；也可通过 ADB 连接 Android。"
            )
        }

        let adbStatus = await checkAdbFallback(openClawInstalled: true)
        if adbStatus.isConnected { return adbStatus }

        if devices.exitCode == 0 {
            return .disconnected("OpenClaw Gateway 已就绪，但暂无已连接的手机节点。请打开手机端 App 并完成配对。")
        }

        if nodes.exitCode != 0 {
            return .failed("OpenClaw 节点检查失败：\(OpenClawOutputParser.firstUsefulLine(nodes.output))")
        }
        return .failed("OpenClaw 设备检查失败：\(OpenClawOutputParser.firstUsefulLine(devices.output))")
    }

    // MARK: ADB fallback

    private static func checkAdbFallback(openClawInstalled: Bool) async -> PhoneConnectionStatus {
        let adbPath = await shell("command -v adb")
        guard adbPath.exitCode == 0 else {
            if openClawInstalled {
                return .disconnected("未检测到 ADB。若使用 Android，请安装 platform-tools 并开启 USB 调试。")
            }
            return .missingOpenClaw(
                "未找到 OpenClaw CLI。安装后可通过手机节点接入自动化；当前也未检测到 ADB。"
            )
        }

        let adbDevices = await shell("adb devices 2>&1")
        guard adbDevices.exitCode == 0 else {
            return .failed("ADB 检查失败：\(OpenClawOutputParser.firstUsefulLine(adbDevices.output))")
        }

        let connected = OpenClawOutputParser.parseAdbDevices(adbDevices.output)
        if let first = connected.first {
            let prefix = openClawInstalled ? "OpenClaw 节点暂不可用，但" : "未找到 OpenClaw，但"
            return .connected("\(prefix) ADB 已连接：\(first)")
        }

        if openClawInstalled {
            return .disconnected("ADB 暂无已授权设备。请连接手机并开启 USB 或无线调试。")
        }
        return .disconnected("未找到 OpenClaw，且 ADB 暂无已授权设备。请连接手机并开启 USB 或无线调试。")
    }

    // MARK: Shell

    static func shell(_ command: String) async -> (exitCode: Int32, output: String) {
        await Task.detached(priority: .userInitiated) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/zsh")
            process.arguments = ["-l", "-c", command]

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
            process.environment = env

            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = pipe

            do {
                try process.run()
                process.waitUntilExit()
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                return (process.terminationStatus, String(data: data, encoding: .utf8) ?? "")
            } catch {
                return (1, error.localizedDescription)
            }
        }.value
    }
}

// MARK: - Output parsing

enum OpenClawOutputParser {

    static func isGatewayDown(_ output: String) -> Bool {
        let lower = output.lowercased()
        return lower.contains("gateway closed")
            || lower.contains("failed to start cli")
            || lower.contains("econnrefused")
            || lower.contains("gateway target:")
    }

    static func nodesStatusSummary(_ output: String) -> String? {
        let lines = usefulLines(output)
        guard !lines.isEmpty else { return nil }

        let connected = lines.filter {
            let lower = $0.lowercased()
            return lower.contains("connected")
                || lower.contains("paired")
                || lower.contains("online")
        }
        if let first = connected.first {
            return first
        }

        let skipped = Set(["usage:", "nodes", "status", "no nodes", "none"])
        let candidates = lines.filter { line in
            let lower = line.lowercased()
            return !skipped.contains(where: { lower.hasPrefix($0) })
        }
        return candidates.first
    }

    static func pendingDeviceSummary(_ output: String) -> String? {
        let lines = usefulLines(output)
        let pending = lines.filter { $0.lowercased().contains("pending") }
        if let first = pending.first { return first }

        let requestLines = lines.filter {
            let lower = $0.lowercased()
            return lower.contains("request") || lower.contains("approve")
        }
        return requestLines.first
    }

    static func pairedDeviceSummary(_ output: String) -> String? {
        let lines = usefulLines(output)
        let paired = lines.filter {
            let lower = $0.lowercased()
            return lower.contains("paired") || lower.contains("device")
        }
        if let first = paired.first { return first }
        return lines.first
    }

    static func parseAdbDevices(_ output: String) -> [String] {
        output
            .components(separatedBy: .newlines)
            .dropFirst()
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { $0.hasSuffix("\tdevice") || $0.hasSuffix(" device") }
    }

    static func firstUsefulLine(_ output: String) -> String {
        usefulLines(output).first ?? "无输出"
    }

    static func dashboardURL(_ output: String) -> String? {
        if let match = output.range(of: #"https?://[^\s]+"#, options: .regularExpression) {
            return String(output[match]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return nil
    }

    private static func usefulLines(_ output: String) -> [String] {
        output
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { line in
                guard !line.isEmpty else { return false }
                if line.hasPrefix("[openclaw]") { return true }
                let lower = line.lowercased()
                return !lower.hasPrefix("usage:")
                    && !lower.hasPrefix("options:")
                    && !lower.hasPrefix("commands:")
            }
    }
}
