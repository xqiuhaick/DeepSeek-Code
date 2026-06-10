import SwiftUI

struct RuntimeDiagnosticsView: View {
    @Environment(AppState.self) private var appState
    @State private var mcpTools: [MCPToolDescriptor] = []
    @State private var skills: [DiscoveredSkill] = []
    @State private var skillDiag: SkillRuntimeDiagnostics?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Group {
                Text("运行时诊断").font(.system(size: 15, weight: .semibold))
                diagRow("MCP 服务器", "\(MCPService.shared.servers.filter(\.enabled).count)")
                diagRow("MCP 工具", "\(mcpTools.count)")
                diagRow("MCP 刷新", MCPService.shared.diagnostics.lastRefresh.map { formatDate($0) } ?? "未刷新")
                if let err = MCPService.shared.diagnostics.lastError {
                    Text(err).font(.system(size: 11)).foregroundStyle(.orange)
                }
                ForEach(MCPService.shared.diagnostics.serverHealth.sorted(by: { $0.key < $1.key }), id: \.key) { name, status in
                    diagRow("  \(name)", status)
                }
                diagRow("Skills", "\(skills.count)")
                if let sd = skillDiag {
                    diagRow("Skill 注入", "\(sd.lastInjectedBytes) bytes")
                    if !sd.lastActivations.isEmpty {
                        diagRow("上次激活", sd.lastActivations.map(\.skillId).joined(separator: ", "))
                    }
                    ForEach(sd.validationErrors.indices, id: \.self) { i in
                        let e = sd.validationErrors[i]
                        Text("⚠ \(e.root): \(e.message)")
                            .font(.system(size: 11))
                            .foregroundStyle(.orange)
                    }
                }
                diagRow("调度 HTTP", appState.scheduleServer.isRunning ? "运行中 :\(appState.scheduleServer.port)" : "未启动")
                diagRow("Claw Webhook", ClawWebhookServer.shared.isRunning ? "运行中 :\(ClawWebhookServer.shared.port)" : "未启动")
                diagRow("省电阻止", PowerSaveBlocker.isActive ? "活跃" : "关闭")
            }
            Divider()
            HStack {
                Text("MCP 配置").font(.system(size: 13, weight: .medium))
                Spacer()
                Button("刷新目录") {
                    Task {
                        mcpTools = await MCPService.shared.refreshCatalog()
                        refreshSkills()
                    }
                }
                .controlSize(.small)
            }
            Text(MCPService.shared.configURL().path)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
        }
        .padding(16)
        .task {
            mcpTools = await MCPService.shared.allTools()
            refreshSkills()
        }
    }

    private func refreshSkills() {
        let ws = appState.selectedThread?.workspacePath
        let roots = SkillDiscovery.configuredRoots(workspacePath: ws, extraRoots: appState.agentSettings.skillExtraRoots)
        SkillRuntime.shared.refresh(roots: roots)
        skills = SkillDiscovery.discover(workspacePath: ws, extraRoots: appState.agentSettings.skillExtraRoots)
        skillDiag = SkillRuntime.shared.diagnostics(
            enabled: appState.agentSettings.skillsEnabled,
            roots: roots.map(\.path)
        )
    }

    private func diagRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).font(.system(size: 13))
            Spacer()
            Text(value).font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary)
        }
    }

    private func formatDate(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateStyle = .none
        f.timeStyle = .medium
        return f.string(from: date)
    }
}
