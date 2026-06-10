import SwiftUI

struct SessionHeaderView: View {
    @Bindable var thread: ChatThread

    var body: some View {
        HStack(spacing: 12) {
            if thread.forkParentId != nil {
                Label("分叉", systemImage: "arrow.triangle.branch")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            if let goal = thread.goal, !goal.isEmpty {
                HStack(spacing: 4) {
                    Image(systemName: "target")
                        .font(.system(size: 10))
                    Text(goal)
                        .lineLimit(1)
                    if thread.goalPaused {
                        Text("暂停").font(.system(size: 9)).foregroundStyle(.orange)
                    }
                }
                .font(.system(size: 11))
                .foregroundStyle(Theme.accent)
            }
            Spacer()
        }
        .padding(.horizontal, 24)
        .padding(.top, 8)
        .padding(.bottom, 4)
        .frame(maxWidth: 780)
        .frame(maxWidth: .infinity)
    }
}
