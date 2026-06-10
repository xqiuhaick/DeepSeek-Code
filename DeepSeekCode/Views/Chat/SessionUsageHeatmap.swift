import SwiftUI

struct SessionUsageHeatmap: View {
    @Environment(AppState.self) private var appState

    private var recentDays: [UsageDay] {
        appState.usageStore.daysForHeatmap(days: 90)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("近 90 天用量")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
            let cols = 18
            let rows = (recentDays.count + cols - 1) / cols
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(10), spacing: 3), count: cols), spacing: 3) {
                ForEach(recentDays.indices, id: \.self) { i in
                    let day = recentDays[i]
                    RoundedRectangle(cornerRadius: 2)
                        .fill(heatColor(day.totalTokens))
                        .frame(width: 10, height: 10)
                        .help("\(day.date): \(day.totalTokens) tok")
                }
            }
        }
        .padding(.top, 8)
    }

    private func heatColor(_ tokens: Int) -> Color {
        if tokens == 0 { return Theme.subtleFill }
        if tokens < 10_000 { return Theme.accent.opacity(0.25) }
        if tokens < 50_000 { return Theme.accent.opacity(0.5) }
        return Theme.accent.opacity(0.85)
    }
}
