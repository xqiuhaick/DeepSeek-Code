import SwiftUI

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

    // Code-block surface — light gray in light mode, graphite in dark mode (editor style).
    static var codeSurface: Color {
        dynamic(light: NSColor(white: 0.96, alpha: 1), dark: NSColor(white: 0.145, alpha: 1))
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

    // MARK: Surfaces (system semantic colours)

    /// The base window / main work-area background.
    static var appBackground: Color { Color(nsColor: .windowBackgroundColor) }
    /// Slightly raised panel (plan panel, settings detail).
    static var panelBackground: Color { Color(nsColor: .controlBackgroundColor) }
    /// Composer / card fill — reads as paper on top of the window.
    static var elevatedBackground: Color { Color(nsColor: .textBackgroundColor) }
    static var headerBackground: Color { Color(nsColor: .underPageBackgroundColor) }

    /// Very soft fill for quick-action cards & hover states.
    static let subtleFill = Color.primary.opacity(0.04)
    static let hoverFill = Color.primary.opacity(0.06)
    /// Native low-contrast selection (neutral, not blue).
    static let selectionFill = Color.primary.opacity(0.08)
    /// Hairline border — the primary structural element in the line-based look.
    static let hairline = Color.primary.opacity(0.10)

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

// MARK: - Toolbar icon button

/// Unified-toolbar icon button: no chrome by default, soft rounded fill on hover.
struct ToolbarIconButton: View {
    let systemImage: String
    var active: Bool = false
    var help: String = ""
    var action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 15, weight: .regular))
                .foregroundStyle(active ? Theme.accent : Color.secondary)
                .frame(width: 30, height: 28)
                .background(hovering ? Theme.hoverFill : .clear, in: RoundedRectangle(cornerRadius: 7))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help)
    }
}
