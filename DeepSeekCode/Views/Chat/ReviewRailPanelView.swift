import SwiftUI

/// Unified review tool: file changes + code review findings in one rail panel.
struct ReviewRailPanelView: View {
    @Environment(AppState.self) private var appState
    @Bindable var thread: ChatThread

    enum Tab: String, CaseIterable, Identifiable {
        case changes = "变更"
        case findings = "问题"
        var id: String { rawValue }
    }

    @State private var tab: Tab = .changes
    @State private var changesScope: ChangesPanelView.Scope = .all

    private var changesMetrics: ChangesPanelView.Metrics {
        ChangesPanelView.metrics(for: thread, scope: changesScope)
    }

    var body: some View {
        VStack(spacing: 0) {
            chrome
            Divider().opacity(0.5)

            Group {
                switch tab {
                case .changes:
                    ChangesPanelView(
                        thread: thread,
                        embeddedInRail: true,
                        externalScope: $changesScope
                    )
                case .findings:
                    CodeReviewPanelView(thread: thread, embeddedInRail: true, hideChrome: true)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Theme.panelBackground)
        .onAppear { syncInitialTab() }
        .onChange(of: appState.showReviewPanel) { _, open in
            if open { tab = .findings }
        }
    }

    private var chrome: some View {
        HStack(spacing: 8) {
            RailSegmentedControl(tabs: Tab.allCases, label: \.rawValue, selection: $tab)
                .frame(maxWidth: 130)

            if tab == .changes {
                ChangesScopeMenu(scope: $changesScope)
                ChangesDiffStats(
                    additions: changesMetrics.additions,
                    deletions: changesMetrics.deletions
                )
                if changesMetrics.hasPending {
                    Button("全部接受") {
                        let turnID = changesScope == .thisTurn ? thread.turns.last?.id : nil
                        appState.acceptAllChanges(in: thread, turnID: turnID)
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.primary)
                }
            } else if !thread.reviewFindings.isEmpty {
                Text("\(thread.reviewFindings.count) 项")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 0)

            Button {
                withAnimation(.easeOut(duration: 0.18)) { appState.closeActiveRightTool() }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.plain)
            .help("关闭审查")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Theme.rightToolRailCardFill)
    }

    private func syncInitialTab() {
        if appState.showReviewPanel || (!thread.reviewFindings.isEmpty && thread.changedFileCount == 0) {
            tab = .findings
        } else {
            tab = .changes
        }
    }
}
