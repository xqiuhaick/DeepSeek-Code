import SwiftUI

struct SkillSettingsPanel: View {
    @Environment(AppState.self) private var appState
    @State private var skills: [DiscoveredSkill] = []
    @State private var newRoot: String = ""
    @State private var statusMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Skills")
                .font(.system(size: 15, weight: .semibold))

            Toggle("启用 Skills", isOn: Binding(
                get: { appState.agentSettings.skillsEnabled },
                set: { appState.agentSettings.skillsEnabled = $0 }
            ))
            .toggleStyle(.switch)

            Text("自动扫描 ~/.agents/skills、~/.cursor/skills-cursor、~/.codex/skills 及项目内 skills 目录")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)

            ForEach(scanRoots(), id: \.path) { root in
                Text(root.path)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.tertiary)
            }

            HStack {
                TextField("额外 Skill 根目录 (~/.my/skills)", text: $newRoot)
                    .textFieldStyle(.roundedBorder)
                Button("添加") { addRoot() }
                    .controlSize(.small)
            }

            ForEach(appState.agentSettings.skillExtraRoots, id: \.self) { root in
                HStack {
                    Text(root).font(.system(size: 11, design: .monospaced))
                    Spacer()
                    Button(role: .destructive) { removeRoot(root) } label: {
                        Image(systemName: "xmark.circle").font(.system(size: 11))
                    }
                    .buttonStyle(.plain)
                }
            }

            Divider()

            Text("已发现 \(skills.count) 个 Skill")
                .font(.system(size: 13, weight: .medium))

            ForEach(skills) { skill in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(skill.name).font(.system(size: 13, weight: .medium))
                        Text(skill.summary).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(2)
                    }
                    Spacer()
                    Text(skill.slashCommand)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(Theme.skill)
                }
                .padding(8)
                .background(Theme.subtleFill, in: RoundedRectangle(cornerRadius: 6))
            }

            if let msg = statusMessage {
                Text(msg).font(.system(size: 12)).foregroundStyle(Theme.success)
            }
        }
        .onAppear { refreshSkills() }
    }

    private func scanRoots() -> [URL] {
        let ws = appState.selectedThread?.workspacePath
        return SkillDiscovery.configuredRoots(workspacePath: ws, extraRoots: appState.agentSettings.skillExtraRoots)
    }

    private func refreshSkills() {
        let ws = appState.selectedThread?.workspacePath
        skills = SkillDiscovery.discover(workspacePath: ws, extraRoots: appState.agentSettings.skillExtraRoots)
        SkillRuntime.shared.refresh(roots: scanRoots())
    }

    private func addRoot() {
        let trimmed = newRoot.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var roots = appState.agentSettings.skillExtraRoots
        guard !roots.contains(trimmed) else { return }
        roots.append(trimmed)
        appState.agentSettings.skillExtraRoots = roots
        newRoot = ""
        refreshSkills()
        statusMessage = "已添加根目录"
    }

    private func removeRoot(_ root: String) {
        appState.agentSettings.skillExtraRoots = appState.agentSettings.skillExtraRoots.filter { $0 != root }
        refreshSkills()
    }
}
