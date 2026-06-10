import SwiftUI
import AppKit

struct PluginMarketplaceView: View {
    @Environment(AppState.self) private var appState
    @State private var installedMessage: String?

    private var mcpEntries: [MarketplaceEntry] {
        MarketplaceEntry.recommended.filter { $0.category == "MCP" }
    }

    private var skillEntries: [MarketplaceEntry] {
        MarketplaceEntry.recommended.filter { $0.category == "Skill" }
    }

    private var discoveredSkills: [DiscoveredSkill] {
        SkillDiscovery.discover(
            workspacePath: appState.selectedThread?.workspacePath,
            extraRoots: appState.agentSettings.skillExtraRoots
        )
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                header

                marketplaceSection(title: "MCP 服务器", subtitle: "扩展模型上下文协议工具") {
                    ForEach(mcpEntries) { entry in
                        marketplaceRow(entry)
                    }
                }

                marketplaceSection(title: "Skill 模板", subtitle: "一键安装常用技能") {
                    ForEach(skillEntries) { entry in
                        marketplaceRow(entry)
                    }
                }

                marketplaceSection(
                    title: "已发现 Skills",
                    subtitle: "扫描 ~/.agents/skills、~/.cursor/skills-cursor、~/.codex/skills"
                ) {
                    if discoveredSkills.isEmpty {
                        Text("当前未发现 Skill。可从上方模板安装，或在上述目录添加 SKILL.md。")
                            .font(.system(size: 12))
                            .foregroundStyle(.tertiary)
                            .padding(.vertical, 4)
                    } else {
                        ForEach(discoveredSkills) { skill in
                            discoveredSkillRow(skill)
                        }
                    }
                }

                if let msg = installedMessage {
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(Theme.success)
                        Text(msg)
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.success)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Theme.success.opacity(0.08), in: RoundedRectangle(cornerRadius: Theme.rSmall))
                }
            }
            .frame(maxWidth: 820, alignment: .leading)
            .padding(.horizontal, 40)
            .padding(.vertical, 32)
        }
        .scrollContentBackground(.hidden)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("插件市场")
                .font(.system(size: 28, weight: .semibold))
            Text("安装 MCP 服务器与 Skill，扩展智能体能力。")
                .font(.system(size: 14))
                .foregroundStyle(.secondary)
        }
    }

    private func marketplaceSection<Content: View>(
        title: String,
        subtitle: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 15, weight: .semibold))
                Text(subtitle).font(.system(size: 11)).foregroundStyle(.secondary)
            }
            VStack(spacing: 8) {
                content()
            }
        }
    }

    private func marketplaceRow(_ entry: MarketplaceEntry) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(entry.name).font(.system(size: 13, weight: .medium))
                    HeaderTag(text: entry.category)
                }
                Text(entry.summary)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            HStack(spacing: 8) {
                if entry.category == "MCP" {
                    subtleButton("安装") { installMCP(entry) }
                    subtleButton("配置") {
                        NSWorkspace.shared.activateFileViewerSelecting([MCPService.shared.configURL()])
                    }
                } else {
                    subtleButton("安装") { installSkill(entry) }
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(Theme.panelBackground, in: RoundedRectangle(cornerRadius: Theme.rCard))
        .overlay(RoundedRectangle(cornerRadius: Theme.rCard).stroke(Theme.hairline, lineWidth: 1))
    }

    private func discoveredSkillRow(_ skill: DiscoveredSkill) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(skill.name).font(.system(size: 13, weight: .medium))
                Text(skill.summary)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 8)
            Text(skill.slashCommand)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(Theme.skill)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Theme.subtleFill, in: Capsule())
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(Theme.panelBackground, in: RoundedRectangle(cornerRadius: Theme.rCard))
        .overlay(RoundedRectangle(cornerRadius: Theme.rCard).stroke(Theme.hairline, lineWidth: 1))
    }

    private func subtleButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Theme.subtleFill, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func installMCP(_ entry: MarketplaceEntry) {
        Task { @MainActor in
            do {
                installedMessage = try MCPMarketplaceTemplates.install(id: entry.id)
            } catch {
                installedMessage = "安装失败：\(error.localizedDescription)"
            }
        }
    }

    private func installSkill(_ entry: MarketplaceEntry) {
        do {
            installedMessage = try SkillDiscovery.installTemplate(id: entry.id)
            SkillRuntime.shared.refresh()
        } catch {
            installedMessage = "安装失败：\(error.localizedDescription)"
        }
    }
}
