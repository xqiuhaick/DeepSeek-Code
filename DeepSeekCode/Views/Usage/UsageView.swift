import SwiftUI

// MARK: - Usage view
// Recent token usage: headline stats + a contribution-style heatmap, styled to
// match the native macOS card look.

struct UsageView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    var embedded: Bool = false
    @State private var range: Range = .all

    enum Range: String, CaseIterable, Identifiable {
        case all = "全部", d90 = "90天", d30 = "30天", d7 = "7天"
        var id: String { rawValue }
        var days: Int? {
            switch self {
            case .all: return nil
            case .d90: return 90
            case .d30: return 30
            case .d7:  return 7
            }
        }
    }

    private var store: UsageStore { appState.usageStore }

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                VStack(spacing: 18) {
                    statsGrid
                    HeatmapView(store: store, range: range)
                    Text("最近共使用 \(formatTokens(windowTokens)) Token，活跃 \(windowActiveDays) 天。")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(20)
            }
        }
        .frame(width: embedded ? nil : 720, height: embedded ? nil : 600)
    }

    // MARK: Header

    private var header: some View {
        HStack {
            Text("用量").font(.headline)
            Spacer()
            Picker("", selection: $range) {
                ForEach(Range.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .fixedSize()
            if !embedded {
                Button { dismiss() } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                    .buttonStyle(.plain)
            }
        }
        .padding(16)
        .background(embedded ? Color.clear : Color(nsColor: .controlBackgroundColor))
    }

    // MARK: Window-filtered values

    private var windowDays: [UsageDay] {
        guard let limit = range.days else { return Array(store.days.values) }
        let cal = Calendar.current
        let cutoff = cal.date(byAdding: .day, value: -limit, to: Date()) ?? Date()
        return store.days.values.filter { day in
            (UsageStore.key(for: cutoff)...UsageStore.key(for: Date())).contains(day.date)
        }
    }
    private var windowTokens: Int { windowDays.reduce(0) { $0 + $1.totalTokens } }
    private var windowActiveDays: Int { windowDays.filter { $0.totalTokens > 0 }.count }
    private var windowCost: Double { windowDays.reduce(0) { $0 + $1.cost } }
    private var windowSavings: Double { windowDays.reduce(0) { $0 + $1.savings } }

    // MARK: Stats grid

    private var statsGrid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4), spacing: 12) {
            stat("会话", "\(store.totalSessions)")
            stat("消息", "\(store.totalMessages)")
            stat("总 Token", formatTokens(windowTokens))
            stat("活跃天数", "\(windowActiveDays)")
            stat("当前连续", "\(store.currentStreak)天")
            stat("最长连续", "\(store.longestStreak)天")
            stat("费用", formatCost(windowCost))
            stat("节省", formatCost(windowSavings))
            stat("缓存", "\(Int(store.cacheHitRate * 100))%")
        }
    }

    private func stat(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 12)).foregroundStyle(.secondary)
            Text(value).font(.system(size: 20, weight: .semibold)).foregroundStyle(.primary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: Formatting

    private func formatTokens(_ n: Int) -> String {
        if n >= 1_000_000 { return String(format: "%.1fM", Double(n) / 1_000_000) }
        if n >= 1_000 { return String(format: "%.1fk", Double(n) / 1_000) }
        return "\(n)"
    }
    private func formatCost(_ c: Double) -> String {
        c < 1 ? String(format: "¥%.4f", c) : String(format: "¥%.2f", c)
    }
}

// MARK: - Heatmap

private struct HeatmapView: View {
    let store: UsageStore
    let range: UsageView.Range

    private var weeks: Int {
        switch range {
        case .all:
            // Cover the real data span (capped) instead of a fixed window, so "全部"
            // differs from "90天" when more history exists.
            guard let earliest = store.earliestActiveDate else { return 14 }
            let cal = Calendar.current
            let days = cal.dateComponents([.day],
                                          from: cal.startOfDay(for: earliest),
                                          to: cal.startOfDay(for: Date())).day ?? 0
            return min(53, max(6, days / 7 + 2))
        case .d90: return 14
        case .d30: return 6
        case .d7:  return 2
        }
    }

    var body: some View {
        let columns = buildColumns()
        let maxTokens = max(1, columns.flatMap { $0 }.map { store.tokens(on: $0) }.max() ?? 1)
        // Horizontal scroll so a long "全部" span doesn't overflow the pane; anchored
        // to the trailing edge so the most recent weeks are visible first.
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 4) {
                ForEach(columns.indices, id: \.self) { col in
                    VStack(spacing: 4) {
                        ForEach(columns[col], id: \.self) { date in
                            RoundedRectangle(cornerRadius: 3)
                                .fill(color(for: store.tokens(on: date), max: maxTokens))
                                .frame(width: 16, height: 16)
                                .help(date.formatted(date: .abbreviated, time: .omitted))
                        }
                    }
                }
            }
            .padding(.vertical, 1)
        }
        .defaultScrollAnchor(.trailing)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Columns of 7 days (weeks), oldest → newest, aligned so each column starts on Sunday.
    private func buildColumns() -> [[Date]] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let totalDays = weeks * 7
        var dates: [Date] = []
        for offset in stride(from: totalDays - 1, through: 0, by: -1) {
            if let d = cal.date(byAdding: .day, value: -offset, to: today) { dates.append(d) }
        }
        // Pad the front so the first column begins on Sunday.
        let firstWeekday = cal.component(.weekday, from: dates.first ?? today) - 1
        var padded: [Date?] = Array(repeating: nil, count: firstWeekday) + dates.map { Optional($0) }
        var columns: [[Date]] = []
        while !padded.isEmpty {
            let chunk = Array(padded.prefix(7))
            padded.removeFirst(min(7, padded.count))
            columns.append(chunk.compactMap { $0 })
        }
        return columns
    }

    private func color(for tokens: Int, max: Int) -> Color {
        guard tokens > 0 else { return Color.primary.opacity(0.06) }
        let ratio = Double(tokens) / Double(max)
        switch ratio {
        case ..<0.25: return Theme.accent.opacity(0.30)
        case ..<0.5:  return Theme.accent.opacity(0.50)
        case ..<0.75: return Theme.accent.opacity(0.70)
        default:      return Theme.accent
        }
    }
}
