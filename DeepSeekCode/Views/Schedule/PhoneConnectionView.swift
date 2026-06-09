import SwiftUI

struct PhoneConnectionView: View {
    @State private var phoneStatus = PhoneConnectionStatus.idle
    @State private var isCheckingPhone = false

    var compact: Bool = false

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: phoneStatus.systemImage)
                .font(.system(size: compact ? 15 : 17, weight: .medium))
                .foregroundStyle(phoneStatus.tint)
                .frame(width: compact ? 26 : 28, height: compact ? 26 : 28)
                .background(phoneStatus.tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 7))

            VStack(alignment: .leading, spacing: 3) {
                Text("连接手机")
                    .font(.system(size: compact ? 12 : 13, weight: .semibold))
                Text(phoneStatus.message)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(compact ? 3 : 2)
            }

            Spacer()

            Button {
                checkPhoneConnection()
            } label: {
                if isCheckingPhone {
                    ProgressView()
                        .controlSize(.small)
                        .frame(width: 56)
                } else {
                    Label(phoneStatus.actionTitle, systemImage: "iphone.gen3.radiowaves.left.and.right")
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(isCheckingPhone)
            .help("通过 OpenClaw 检查手机节点；未安装 OpenClaw 时回退到 ADB 设备检查。")
        }
        .padding(10)
        .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.cardBorder))
    }

    private func checkPhoneConnection() {
        isCheckingPhone = true
        phoneStatus = .checking
        Task {
            let status = await PhoneConnector.check()
            await MainActor.run {
                phoneStatus = status
                isCheckingPhone = false
            }
        }
    }
}

struct PhoneConnectionSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Label("连接手机", systemImage: "iphone.gen3.radiowaves.left.and.right")
                    .font(.system(size: 15, weight: .semibold))
                Spacer()
            }
            .padding(16)

            Divider()

            VStack(alignment: .leading, spacing: 14) {
                PhoneConnectionView()
                Text("连接后，自动化可以通过 OpenClaw 手机节点执行移动端操作。")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            .padding(16)

            Spacer()

            Divider()
            HStack {
                Spacer()
                Button("完成") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(12)
        }
        .frame(width: 480, height: 260)
    }
}

// MARK: - Phone connection

private enum PhoneConnectionStatus: Equatable {
    case idle
    case checking
    case connected(String)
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
        case .missingOpenClaw, .disconnected:
            return "iphone.slash"
        case .failed:
            return "exclamationmark.triangle"
        case .idle:
            return "iphone"
        }
    }

    var tint: Color {
        switch self {
        case .connected:
            return .green
        case .failed:
            return .red
        case .checking:
            return Theme.accent
        case .missingOpenClaw, .disconnected:
            return .orange
        case .idle:
            return .secondary
        }
    }
}

private enum PhoneConnector {
    static func check() async -> PhoneConnectionStatus {
        let openClawPath = await shell("command -v openclaw")
        if openClawPath.exitCode == 0 {
            let devices = await shell("openclaw devices 2>&1")
            if devices.exitCode == 0 {
                let output = devices.output.trimmingCharacters(in: .whitespacesAndNewlines)
                if output.isEmpty {
                    return .disconnected("OpenClaw 已安装，但没有返回手机节点。请打开手机端并完成配对。")
                }
                return .connected("OpenClaw 已就绪：\(firstUsefulLine(output))")
            }
            return .failed("OpenClaw 设备检查失败：\(firstUsefulLine(devices.output))")
        }

        let adbPath = await shell("command -v adb")
        guard adbPath.exitCode == 0 else {
            return .missingOpenClaw("未找到 OpenClaw CLI。安装后可通过手机节点接入自动化；当前也未检测到 ADB。")
        }

        let adbDevices = await shell("adb devices 2>&1")
        guard adbDevices.exitCode == 0 else {
            return .failed("ADB 检查失败：\(firstUsefulLine(adbDevices.output))")
        }

        let connectedDevices = adbDevices.output
            .components(separatedBy: .newlines)
            .dropFirst()
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { $0.hasSuffix("\tdevice") || $0.hasSuffix(" device") }

        if let first = connectedDevices.first {
            return .connected("未找到 OpenClaw，但 ADB 已连接：\(first)")
        }
        return .disconnected("未找到 OpenClaw，且 ADB 暂无已授权设备。请连接手机并开启 USB 或无线调试。")
    }

    private static func shell(_ command: String) async -> (exitCode: Int32, output: String) {
        await Task.detached(priority: .userInitiated) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/zsh")
            process.arguments = ["-lc", command]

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

    private static func firstUsefulLine(_ output: String) -> String {
        output
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty } ?? "无输出"
    }
}
