import SwiftUI

struct ChatStarterGrid: View {
    let onSelect: (String) -> Void

    private let starters: [(icon: String, title: String, prompt: String)] = [
        ("hammer", "实现功能", "帮我实现一个具体功能，先读代码再动手。"),
        ("ant", "调试问题", "帮我定位并修复一个 bug，先复现再分析根因。"),
        ("checklist", "制定计划", "/plan 请为当前任务制定分步实现计划。"),
        ("checkmark.seal", "代码审查", "/review uncommitted"),
        ("terminal", "运行测试", "运行项目的测试套件并修复失败项。"),
        ("doc.text", "解释代码", "解释这个仓库的核心架构和关键模块。")
    ]

    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
            ForEach(starters, id: \.title) { s in
                Button { onSelect(s.prompt) } label: {
                    HStack(spacing: 8) {
                        Image(systemName: s.icon)
                            .font(.system(size: 13))
                            .frame(width: 18)
                        Text(s.title)
                            .font(.system(size: 13, weight: .medium))
                        Spacer()
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(Theme.elevatedBackground, in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.cardBorder))
                }
                .buttonStyle(.plain)
            }
        }
    }
}
