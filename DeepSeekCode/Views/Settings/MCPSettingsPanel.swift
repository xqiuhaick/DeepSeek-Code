import SwiftUI
import AppKit

struct MCPSettingsPanel: View {
    @Environment(AppState.self) private var appState
    @State private var servers: [MCPServerConfig] = []
    @State private var jsonText: String = ""
    @State private var statusMessage: String?
    @State private var showRawJSON = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("MCP 服务器")
                    .font(.system(size: 15, weight: .semibold))
                Spacer()
                Button("刷新") { reload() }
                    .controlSize(.small)
                Button("添加") { addServer() }
                    .controlSize(.small)
            }

            Toggle("启用 MCP", isOn: Binding(
                get: { appState.agentSettings.mcpEnabled },
                set: { appState.agentSettings.mcpEnabled = $0 }
            ))
            .toggleStyle(.switch)

            Text("配置文件：\(MCPService.shared.configURL().path)")
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.secondary)
                .textSelection(.enabled)

            if showRawJSON {
                TextEditor(text: $jsonText)
                    .font(.system(size: 11, design: .monospaced))
                    .frame(minHeight: 160)
                HStack {
                    Button("保存 JSON") { saveJSON() }
                    Button("取消") { showRawJSON = false }
                }
            } else {
                ForEach(servers) { server in
                    mcpServerRow(server)
                }
                if servers.isEmpty {
                    Text("暂无 MCP 服务器。点击「添加」或从插件市场安装。")
                        .font(.system(size: 12))
                        .foregroundStyle(.tertiary)
                }
                Button("编辑原始 JSON") { openRawJSON() }
                    .font(.system(size: 12))
            }

            if let msg = statusMessage {
                Text(msg).font(.system(size: 12)).foregroundStyle(Theme.success)
            }
        }
        .onAppear { reload() }
    }

    private func mcpServerRow(_ server: MCPServerConfig) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Toggle(isOn: bindingEnabled(server)) {
                    Text(server.name).font(.system(size: 13, weight: .medium))
                }
                .toggleStyle(.switch)
                Spacer()
                Text(server.transport.rawValue)
                    .font(.system(size: 10, weight: .medium))
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Theme.subtleFill, in: Capsule())
                Button(role: .destructive) { removeServer(server) } label: {
                    Image(systemName: "trash").font(.system(size: 11))
                }
                .buttonStyle(.plain)
            }
            if server.transport == .stdio {
                Text("\(server.command ?? "") \(server.args.joined(separator: " "))")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            } else {
                Text(server.url ?? "")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(10)
        .background(Theme.elevatedBackground, in: RoundedRectangle(cornerRadius: 8))
    }

    private func bindingEnabled(_ server: MCPServerConfig) -> Binding<Bool> {
        Binding(
            get: { servers.first(where: { $0.name == server.name })?.enabled ?? false },
            set: { newVal in
                if let idx = servers.firstIndex(where: { $0.name == server.name }) {
                    servers[idx].enabled = newVal
                    persist()
                }
            }
        )
    }

    private func reload() {
        MCPService.shared.reloadConfig()
        servers = MCPService.shared.servers
    }

    private func persist() {
        do {
            try MCPService.shared.saveConfig(servers)
            MCPService.shared.invalidateCache()
            statusMessage = "已保存"
        } catch {
            statusMessage = "保存失败：\(error.localizedDescription)"
        }
    }

    private func addServer() {
        let name = "server-\(servers.count + 1)"
        servers.append(MCPServerConfig(name: name, transport: .stdio, command: "npx", args: ["-y"]))
        persist()
    }

    private func removeServer(_ server: MCPServerConfig) {
        servers.removeAll { $0.name == server.name }
        persist()
    }

    private func openRawJSON() {
        var dict: [String: Any] = [:]
        for s in servers { dict[s.name] = s.toJSONDict() }
        let root: [String: Any] = ["mcpServers": dict]
        if let data = try? JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys]),
           let text = String(data: data, encoding: .utf8) {
            jsonText = text
            showRawJSON = true
        }
    }

    private func saveJSON() {
        guard let data = jsonText.data(using: .utf8),
              let _ = try? JSONSerialization.jsonObject(with: data) else {
            statusMessage = "JSON 格式无效"
            return
        }
        do {
            try data.write(to: MCPService.shared.configURL(), options: .atomic)
            reload()
            showRawJSON = false
            statusMessage = "JSON 已保存"
        } catch {
            statusMessage = error.localizedDescription
        }
    }
}
