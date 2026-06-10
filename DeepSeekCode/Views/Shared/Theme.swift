import SwiftUI
#if os(macOS)
import AppKit
#endif

// MARK: - Theme
// A small, consistent design-token system so the whole app reads like a native
// macOS 26 client: low-contrast surfaces, soft fills, unified radii & spacing.

enum Theme {

    // Monochrome accent — neutral ink to match the settings surface (black / white / gray).
    // Adapts automatically between light & dark mode via the system label color.
    static var accent: Color { Color(nsColor: .labelColor) }
    static let accentSoft = Color.primary.opacity(0.08)
    static var accentStrong: Color { Color(nsColor: .labelColor) }

    // Base ink / surface tokens (#1a1c1f on #ffffff).
    static let ink = Color(red: 0.102, green: 0.110, blue: 0.122)
    static let surface = Color(red: 1.000, green: 1.000, blue: 1.000)

    // Graphite "gray" used by the user message bubble. Fixed in both light & dark
    // mode so light-on-graphite text stays legible.
    static let bubbleGraphiteLight = Color(white: 0.26)
    static let bubbleGraphiteDark = Color(white: 0.17)
    static var bubbleGraphite: LinearGradient {
        LinearGradient(colors: [bubbleGraphiteLight, bubbleGraphiteDark],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// Appearance-adaptive color: resolves to `light` in light mode, `dark` in dark mode.
    static func dynamic(light: NSColor, dark: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
        })
    }

    // Code-block surface — white card on #fbfbfb canvas in light mode.
    static var codeSurface: Color {
        dynamic(light: NSColor(white: 1.0, alpha: 1), dark: NSColor(white: 0.145, alpha: 1))
    }
    static var codeText: Color {
        dynamic(light: NSColor(white: 0.17, alpha: 1), dark: NSColor(white: 0.92, alpha: 1))
    }
    static var codeBorder: Color {
        dynamic(light: NSColor(white: 0, alpha: 0.10), dark: NSColor(white: 1, alpha: 0.10))
    }
    static var codeDivider: Color {
        dynamic(light: NSColor(white: 0, alpha: 0.08), dark: NSColor(white: 1, alpha: 0.10))
    }

    // Tool-card status colours.
    static let success = Color(red: 0.000, green: 0.635, blue: 0.251)
    static let running = Color(red: 0.95, green: 0.62, blue: 0.18)
    static let failure = Color(red: 0.729, green: 0.149, blue: 0.137)
    static let pending = Color.secondary
    static let muted = Color.secondary.opacity(0.95)

    // Skill accent (#924ff7).
    static let skill = Color(red: 0.573, green: 0.310, blue: 0.969)

    // Diff colours — diffAdded #00a240, diffRemoved #ba2623.
    static let diffAdd = Color(red: 0.000, green: 0.635, blue: 0.251)
    static let diffRemove = Color(red: 0.729, green: 0.149, blue: 0.137)
    static let diffAddBg = Color(red: 0.000, green: 0.635, blue: 0.251).opacity(0.12)
    static let diffRemoveBg = Color(red: 0.729, green: 0.149, blue: 0.137).opacity(0.12)

    // MARK: Surfaces (custom — avoid system gray chrome)

    /// Workspace canvas — #fbfbfb ("Dr. White"): sidebar, title bar, and chat surface.
    private static let canvasBackgroundLight = NSColor(red: 251 / 255, green: 251 / 255, blue: 251 / 255, alpha: 1)

    static var sheetBackground: Color {
        dynamic(light: canvasBackgroundLight, dark: NSColor(white: 0.105, alpha: 1))
    }

    static var appBackground: Color { sheetBackground }
    /// Left sidebar — #ecedef in light mode.
    static var sidebarBackground: Color {
        dynamic(light: NSColor(red: 236 / 255, green: 237 / 255, blue: 239 / 255, alpha: 1),
                dark: NSColor(white: 0.105, alpha: 1))
    }
    static var titleBarBackground: Color { sheetBackground }

    /// Accent for the mobile-connection nav item (Codex-style blue icon).
    static let mobileAccent = Color(red: 0.0, green: 0.478, blue: 1.0)

    /// Slightly inset panels / cards — white with border, not controlBackground gray.
    static var panelBackground: Color {
        dynamic(light: NSColor(white: 1.0, alpha: 1), dark: NSColor(white: 0.12, alpha: 1))
    }

    /// Composer / input fill.
    static var elevatedBackground: Color {
        dynamic(light: NSColor(white: 1.0, alpha: 1), dark: NSColor(white: 0.14, alpha: 1))
    }

    /// AppKit window fill — keep in sync with `sheetBackground`.
    static var windowBackgroundNSColor: NSColor {
        NSColor(name: "ds.sheetBackground", dynamicProvider: { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
                ? NSColor(white: 0.105, alpha: 1)
                : canvasBackgroundLight
        })
    }

    /// User message bubble on the #fbfbfb canvas.
    static var userBubbleFill: Color {
        dynamic(light: NSColor(white: 0, alpha: 0.06), dark: NSColor(white: 1, alpha: 0.10))
    }

    /// Very soft fill for quick-action cards & hover states.
    static let subtleFill = Color.primary.opacity(0.04)
    static let hoverFill = Color.primary.opacity(0.06)
    /// Composer toolbar pill hover (attach, permission, model, send).
    static let composerControlHover = Color.primary.opacity(0.09)
    /// Native low-contrast selection (neutral, not blue).
    static let selectionFill = Color.primary.opacity(0.08)
    /// Sidebar row interaction on the sidebar surface.
    static let sidebarRowHover = Color.black.opacity(0.04)
    static let sidebarRowSelected = Color.black.opacity(0.07)
    /// Title-bar chrome icons (sidebar toggle, back/forward) — outline gray, barely-there hover.
    static let chromeIconHover = Color.primary.opacity(0.04)
    /// Hairline border — the primary structural element in the line-based look.
    static let hairline = Color.primary.opacity(0.10)
    /// Panel splitters — one physical pixel, lower contrast than card borders.
    static let panelDivider = Color.primary.opacity(0.06)
    /// Codex-style table row rules.
    static let tableRule = Color.primary.opacity(0.11)
    static let tableRuleStrong = Color.primary.opacity(0.15)
    static let tableCellPaddingV: CGFloat = 14
    static let tableFirstColumnWidth: CGFloat = 32
    static var panelDividerThickness: CGFloat {
        #if os(macOS)
        let scale = NSScreen.main?.backingScaleFactor ?? 2
        return scale > 0 ? 1 / scale : 0.5
        #else
        return 0.5
        #endif
    }

    /// Custom-drawn title bar (includes traffic lights).
    static let titleBarHeight: CGFloat = 38
    /// Minimum window content size (points).
    static let windowMinWidth: CGFloat = 700
    static let windowMinHeight: CGFloat = 740

    /// Left sidebar width range (user-resizable).
    static let sidebarMinWidth: CGFloat = 240
    static let sidebarMaxWidth: CGFloat = 300
    static let sidebarDefaultWidth: CGFloat = 280
    /// Outer inset for sidebar row selection pills (edge-to-edge feel).
    static let sidebarRowInset: CGFloat = 8
    /// Inner text padding inside a sidebar row pill.
    static let sidebarRowContentPadding: CGFloat = 10
    /// Extra leading inset for threads nested under a project folder.
    static let sidebarThreadNestInset: CGFloat = 18
    /// Right tool rail width range (collapsed + expanded in-place panels).
    static let rightToolRailMinWidth: CGFloat = 320
    static let rightToolRailMaxWidth: CGFloat = 695
    /// Default width before the user resizes (also used on first launch).
    static let rightToolRailDefaultWidth: CGFloat = 320

    /// Outer right tool rail background — white canvas (matches chat area).
    static var rightToolRailSurface: Color { sheetBackground }
    /// Card / panel fill inside the right tool rail — light gray.
    static var rightToolRailCardFill: Color { sidebarBackground }

    // MARK: Radii

    static let rSmall: CGFloat = 9       // small buttons / fills
    static let rSelected: CGFloat = 10   // sidebar selection
    static let rCard: CGFloat = 14       // quick-action / content cards
    static let rComposer: CGFloat = 21   // composer
    static let rPanel: CGFloat = 18
    static let rThread: CGFloat = 16

    // MARK: Typography (codex-theme-v1: UI 14px, code 12px)

    /// Base UI font size.
    static let uiFontSize: CGFloat = 14
    /// Base code / monospace font size.
    static let codeFontSize: CGFloat = 12

    /// UI font used for standard interface text.
    static func ui(_ size: CGFloat = uiFontSize, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight)
    }

    // Monospace font used across tool cards and code.
    static func mono(_ size: CGFloat = codeFontSize, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }

    // Backwards-compatible aliases used by existing cards.
    static var cardBackground: Color { panelBackground }
    static var cardBorder: Color { hairline }
    static var composerBackground: Color { elevatedBackground }
    static var composerBorder: Color { hairline }
    static let composerRadius: CGFloat = 21
    static var sendButton: Color { accent }

    /// Approval card primary action — ink fill, inverted label.
    static var approvalPrimaryFill: Color {
        dynamic(light: NSColor(white: 0.12, alpha: 1), dark: NSColor(white: 0.90, alpha: 1))
    }
    static var approvalPrimaryLabel: Color {
        dynamic(light: NSColor(white: 0.98, alpha: 1), dark: NSColor(white: 0.10, alpha: 1))
    }
}

// MARK: - Approval button styles

struct ApprovalPrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(Theme.approvalPrimaryLabel)
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .background(
                Theme.approvalPrimaryFill.opacity(configuration.isPressed ? 0.82 : 1),
                in: RoundedRectangle(cornerRadius: Theme.rSmall, style: .continuous)
            )
    }
}

struct ApprovalSecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(.primary)
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .background(
                configuration.isPressed ? Theme.hoverFill : Theme.subtleFill,
                in: RoundedRectangle(cornerRadius: Theme.rSmall, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Theme.rSmall, style: .continuous)
                    .stroke(Theme.hairline, lineWidth: 1)
            )
    }
}

// MARK: - Panel divider

struct PanelDivider: View {
    var axis: Axis = .vertical

    var body: some View {
        Rectangle()
            .fill(Theme.panelDivider)
            .frame(
                width: axis == .vertical ? Theme.panelDividerThickness : nil,
                height: axis == .horizontal ? Theme.panelDividerThickness : nil
            )
            .frame(
                maxWidth: axis == .vertical ? Theme.panelDividerThickness : .infinity,
                maxHeight: axis == .horizontal ? Theme.panelDividerThickness : .infinity
            )
    }
}

// MARK: - Card container

/// A rounded, bordered surface matching the native card look.
struct Card<Content: View>: View {
    var padding: CGFloat = 0
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: Theme.rCard))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.rCard)
                    .stroke(Theme.cardBorder, lineWidth: 1)
            )
    }
}

// MARK: - Status pill

struct StatusPill: View {
    let text: String
    let color: Color
    var systemImage: String? = nil

    var body: some View {
        HStack(spacing: 4) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: 9, weight: .bold))
            }
            Text(text)
                .font(.system(size: 10, weight: .semibold))
        }
        .foregroundStyle(color)
        .padding(.horizontal, 7)
        .padding(.vertical, 2)
        .background(color.opacity(0.14), in: Capsule())
    }
}

struct DotBadge: View {
    let color: Color
    var body: some View {
        // Flat dot, no glow — keeps the line-based aesthetic clean.
        Circle()
            .fill(color)
            .frame(width: 7, height: 7)
    }
}

struct HeaderTag: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Theme.subtleFill, in: Capsule())
    }
}

// MARK: - Chrome icon button (flat, no system toolbar pill)

struct ChromeIconButton: View {
    let systemImage: String
    var help: String = ""
    var isActive: Bool = false
    var action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 13, weight: .medium))
                .symbolVariant(isActive ? .fill : .none)
                .foregroundStyle(isActive ? Color.primary : Color.secondary)
                .frame(width: 28, height: 24)
                .background(
                    hovering ? Theme.hoverFill : .clear,
                    in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help)
    }
}

// MARK: - Toolbar icon button

/// Thin wrapper around the system toolbar button style.
struct ToolbarIconButton: View {
    let systemImage: String
    var active: Bool = false
    var help: String = ""
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(help.isEmpty ? "Toolbar" : help, systemImage: systemImage)
                .labelStyle(.iconOnly)
                .symbolVariant(active ? .fill : .none)
        }
        .help(help)
    }
}

// MARK: - Right rail chrome

/// Gray capsule badge used in right-rail panel headers (icon + title).
struct RailChromeBadge: View {
    let systemImage: String
    let title: String

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: systemImage)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.secondary)
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.primary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Theme.rightToolRailCardFill, in: Capsule())
        .overlay(Capsule().stroke(Theme.hairline, lineWidth: 1))
    }
}

/// Neutral gray segmented control — replaces system blue `.segmented` pickers in the rail.
struct RailSegmentedControl<Tab: Hashable & Identifiable>: View {
    let tabs: [Tab]
    let label: (Tab) -> String
    @Binding var selection: Tab

    var body: some View {
        HStack(spacing: 2) {
            ForEach(tabs) { tab in
                let isSelected = selection.id == tab.id
                Button {
                    selection = tab
                } label: {
                    Text(label(tab))
                        .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                        .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                        .padding(.horizontal, 10)
                        .background(
                            isSelected ? Theme.panelBackground : Color.clear,
                            in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(Theme.rightToolRailCardFill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(Theme.hairline, lineWidth: 1)
        )
    }
}

// MARK: - Right rail embedded panels

struct RailPanelFrame: ViewModifier {
    var embeddedInRail: Bool
    var minWidth: CGFloat
    var idealWidth: CGFloat
    var maxWidth: CGFloat

    func body(content: Content) -> some View {
        if embeddedInRail {
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            content.frame(minWidth: minWidth, idealWidth: idealWidth, maxWidth: maxWidth)
        }
    }
}

