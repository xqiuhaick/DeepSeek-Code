import SwiftUI

private struct TerminalTab: Identifiable {
    let id = UUID()
    var title: String
    var lines: [TerminalLine] = []
    var draft: String = ""

    static func new(title: String = "DeepSeek Code") -> TerminalTab {
        TerminalTab(title: title)
    }
}

struct TerminalPanelView: View {
    @Environment(AppState.self) private var appState
    @Bindable var thread: ChatThread
    var embeddedInRail: Bool = false

    @State private var tabs: [TerminalTab] = [TerminalTab.new()]
    @State private var selectedTabID: UUID?
    @State private var isRunning = false
    @FocusState private var inputFocused: Bool

    private var selectedTabIndex: Int {
        guard let id = selectedTabID ?? tabs.first?.id,
              let idx = tabs.firstIndex(where: { $0.id == id }) else { return 0 }
        return idx
    }

    var body: some View {
        VStack(spacing: 0) {
            if embeddedInRail {
                embeddedChrome
                Divider().opacity(0.5)
            } else {
                header
                Divider()
            }

            terminalBody
        }
        .modifier(RailPanelFrame(embeddedInRail: embeddedInRail, minWidth: 320, idealWidth: 420, maxWidth: 560))
        .background(embeddedInRail ? Theme.panelBackground : Theme.panelBackground)
        .onAppear {
            if selectedTabID == nil { selectedTabID = tabs.first?.id }
            if !embeddedInRail, tabs[selectedTabIndex].lines.isEmpty {
                append(.system("DeepSeek Code 终端 · \(workspaceLabel)"))
            }
            inputFocused = true
        }
    }

    // MARK: - Embedded chrome

    private var embeddedChrome: some View {
        HStack(spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(tabs) { tab in
                        TerminalTabPill(
                            title: tab.title,
                            isSelected: tab.id == (selectedTabID ?? tabs.first?.id)
                        ) {
                            selectedTabID = tab.id
                            inputFocused = true
                        } onClose: {
                            closeTab(tab.id)
                        }
                    }
                }
                .padding(.vertical, 2)
            }

            Button {
                tabs.append(TerminalTab.new())
                selectedTabID = tabs.last?.id
                inputFocused = true
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.plain)
            .help("新建终端")

            Spacer(minLength: 0)

            TerminalChromeIcon(systemImage: "arrow.up.left.and.arrow.down.right", help: "全屏") {
                // Reserved for future full-screen terminal.
            }

            TerminalChromeIcon(systemImage: "rectangle.split.2x1", help: "分屏") {
                // Reserved for future split terminal.
            }

            Button {
                withAnimation(.easeOut(duration: 0.18)) {
                    appState.closeActiveRightTool()
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.plain)
            .help("关闭终端")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Theme.rightToolRailSurface)
    }

    private var terminalBody: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(tabs[selectedTabIndex].lines) { line in
                            Text(line.text)
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(line.color)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .id(line.id)
                        }

                        promptRow
                            .id("prompt")
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                }
                .background(embeddedInRail ? Theme.panelBackground : Theme.codeSurface)
                .onChange(of: tabs[selectedTabIndex].lines.count) {
                    withAnimation(.easeOut(duration: 0.12)) {
                        proxy.scrollTo("prompt", anchor: .bottom)
                    }
                }
            }
        }
    }

    private var promptRow: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(shellPrompt)
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(.primary)

            TextField("", text: draftBinding, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 12, design: .monospaced))
                .lineLimit(1...4)
                .focused($inputFocused)
                .onSubmit(runCommand)
                .disabled(isRunning)

            if isRunning {
                ProgressView()
                    .controlSize(.small)
                    .padding(.leading, 6)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var draftBinding: Binding<String> {
        Binding(
            get: { tabs[selectedTabIndex].draft },
            set: { tabs[selectedTabIndex].draft = $0 }
        )
    }

    // MARK: - Standalone header

    private var header: some View {
        HStack {
            Label("终端", systemImage: "terminal")
                .font(.system(size: 13, weight: .semibold))
            Spacer()
            Button { tabs[selectedTabIndex].lines.removeAll() } label: {
                Image(systemName: "trash")
                    .font(.system(size: 11))
            }
            .buttonStyle(.plain)
            .help("清屏")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    // MARK: - Shell

    private var shellPrompt: String {
        let user = NSUserName()
        let host = ProcessInfo.processInfo.hostName
            .components(separatedBy: ".")
            .first?
            .replacingOccurrences(of: " ", with: "") ?? "localhost"
        return "\(user)@\(host) \(workspaceLabel) % "
    }

    private var workspaceLabel: String {
        if let path = thread.workspacePath, !path.isEmpty {
            return (path as NSString).lastPathComponent
        }
        return "DeepSeek Code"
    }

    private func closeTab(_ id: UUID) {
        guard tabs.count > 1 else {
            withAnimation(.easeOut(duration: 0.18)) { appState.closeActiveRightTool() }
            return
        }
        tabs.removeAll { $0.id == id }
        if selectedTabID == id { selectedTabID = tabs.first?.id }
    }

    private func runCommand() {
        let command = tabs[selectedTabIndex].draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !command.isEmpty, !isRunning else { return }
        tabs[selectedTabIndex].draft = ""
        append(.plain("\(shellPrompt)\(command)"))
        isRunning = true

        let cwd = thread.workspacePath ?? FileManager.default.homeDirectoryForCurrentUser.path
        Task {
            let result = await TerminalRunner.run(command: command, in: cwd)
            await MainActor.run {
                if !result.stdout.isEmpty {
                    append(.output(result.stdout))
                }
                if !result.stderr.isEmpty {
                    append(.error(result.stderr))
                }
                isRunning = false
                inputFocused = true
            }
        }
    }

    private func append(_ line: TerminalLine) {
        tabs[selectedTabIndex].lines.append(line)
    }
}

// MARK: - Chrome widgets

private struct TerminalTabPill: View {
    let title: String
    let isSelected: Bool
    var onSelect: () -> Void
    var onClose: () -> Void

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "terminal")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.secondary)

            Button(action: onSelect) {
                Text(title)
                    .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                    .lineLimit(1)
                    .foregroundStyle(isSelected ? .primary : .secondary)
            }
            .buttonStyle(.plain)

            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(.tertiary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(isSelected ? Theme.subtleFill : Color.clear, in: Capsule())
        .overlay(Capsule().stroke(isSelected ? Theme.hairline : Color.clear, lineWidth: 1))
    }
}

private struct TerminalChromeIcon: View {
    let systemImage: String
    var help: String = ""
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 22, height: 22)
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

// MARK: - Line model

private struct TerminalLine: Identifiable {
    let id = UUID()
    let text: String
    let color: Color

    static func plain(_ text: String) -> TerminalLine {
        TerminalLine(text: text, color: .primary)
    }

    static func command(_ text: String) -> TerminalLine {
        TerminalLine(text: text, color: Theme.accent)
    }

    static func output(_ text: String) -> TerminalLine {
        TerminalLine(text: text, color: Theme.codeText)
    }

    static func error(_ text: String) -> TerminalLine {
        TerminalLine(text: text, color: Theme.failure)
    }

    static func system(_ text: String) -> TerminalLine {
        TerminalLine(text: text, color: .secondary)
    }
}

// MARK: - Runner

private enum TerminalRunner {
    struct Result {
        let stdout: String
        let stderr: String
        let exitCode: Int32
    }

    static func run(command: String, in cwd: String) async -> Result {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/bin/zsh")
                process.arguments = ["-l", "-c", command]
                process.currentDirectoryURL = URL(fileURLWithPath: cwd)
                process.standardInput = FileHandle.nullDevice

                let outPipe = Pipe()
                let errPipe = Pipe()
                process.standardOutput = outPipe
                process.standardError = errPipe

                do {
                    try process.run()
                } catch {
                    continuation.resume(returning: Result(
                        stdout: "",
                        stderr: error.localizedDescription,
                        exitCode: 1
                    ))
                    return
                }

                let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
                let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()

                let stdout = String(data: outData, encoding: .utf8) ?? ""
                let stderr = String(data: errData, encoding: .utf8) ?? ""
                continuation.resume(returning: Result(
                    stdout: truncate(stdout),
                    stderr: truncate(stderr),
                    exitCode: process.terminationStatus
                ))
            }
        }
    }

    private static func truncate(_ text: String, limit: Int = 32_000) -> String {
        guard text.count > limit else { return text }
        return String(text.prefix(limit)) + "\n…(truncated)"
    }
}
