import SwiftUI
import AppKit

// MARK: - Custom window title bar

struct WindowTitleBar: View {
    @Environment(AppState.self) private var appState

    private var title: String? {
        if appState.showPluginsPanel { return "插件" }
        if appState.showAutomationPanel { return "自动化" }
        if appState.showPhoneConnectionPanel { return "连接手机" }
        if let thread = appState.selectedThread { return displayTitle(for: thread) }
        return nil
    }

    private func displayTitle(for thread: ChatThread) -> String {
        let raw = thread.title
        if raw.hasPrefix("微信 ") {
            if let sep = raw.range(of: " · ") {
                return String(raw[sep.upperBound...])
            }
            return "微信"
        }
        return raw
    }

    private var showChatActions: Bool {
        !appState.isMainPanelOpen && appState.selectedThread != nil
    }

    var body: some View {
        HStack(spacing: 10) {
            if !appState.showSidebar {
                TrafficLightButtons()
                    .padding(.leading, 12)
            }

            if !appState.showSidebar {
                WindowNavigationControls()
                    .padding(.leading, 0)
            }

            HStack(spacing: 6) {
                if let title {
                    Text(title)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                }

                WindowDragRegion()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .padding(.leading, appState.showSidebar ? 16 : 8)
            .frame(maxWidth: .infinity)

            if showChatActions {
                TitleBarIconButton(
                    systemImage: "sidebar.trailing",
                    help: appState.showRightToolRail ? "隐藏右侧功能区" : "显示右侧功能区",
                    isActive: appState.showRightToolRail
                ) {
                    withAnimation(.easeOut(duration: 0.18)) {
                        appState.showRightToolRail.toggle()
                    }
                }
            }
        }
        .padding(.trailing, 12)
        .frame(height: Theme.titleBarHeight)
        .background(Theme.appBackground)
    }
}

// MARK: - Traffic lights (custom-drawn close / minimize / zoom)

struct TrafficLightButtons: View {
    var body: some View {
        HStack(spacing: 8) {
            TrafficLightButton(
                color: Color(red: 1.0, green: 0.37, blue: 0.34),
                symbol: "xmark",
                help: "关闭"
            ) {
                NSApp.keyWindow?.performClose(nil)
            }
            TrafficLightButton(
                color: Color(red: 1.0, green: 0.74, blue: 0.18),
                symbol: "minus",
                help: "最小化"
            ) {
                NSApp.keyWindow?.miniaturize(nil)
            }
            TrafficLightButton(
                color: Color(red: 0.16, green: 0.78, blue: 0.25),
                symbol: "plus",
                help: "最大化"
            ) {
                NSApp.keyWindow?.zoom(nil)
            }
        }
    }
}

private struct TrafficLightButton: View {
    let color: Color
    let symbol: String
    let help: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(color)
                    .frame(width: 12, height: 12)
                    .overlay(
                        Circle()
                            .stroke(Color.black.opacity(0.12), lineWidth: 0.5)
                    )
                if hovering {
                    Image(systemName: symbol)
                        .font(.system(size: 6.5, weight: .black))
                        .foregroundStyle(Color.black.opacity(0.55))
                }
            }
            .frame(width: 12, height: 12)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help)
    }
}

// MARK: - Sidebar / navigation chrome (lives in the left sidebar when visible)

struct WindowNavigationControls: View {
    @Environment(AppState.self) private var appState
    /// Lighter hover when drawn on the white sidebar surface.
    var useSidebarChromeStyle: Bool = false

    private var chromeHover: Color {
        useSidebarChromeStyle ? Theme.sidebarRowHover : Theme.hoverFill
    }

    var body: some View {
        HStack(spacing: 2) {
            TitleBarIconButton(
                systemImage: "sidebar.left",
                help: appState.showSidebar ? "隐藏侧栏" : "显示侧栏",
                isActive: appState.showSidebar,
                hoverFill: chromeHover,
                useSubtleChrome: useSidebarChromeStyle
            ) {
                withAnimation(.easeOut(duration: 0.18)) {
                    appState.showSidebar.toggle()
                }
            }

            TitleBarNavButton(
                systemImage: "chevron.left",
                help: "后退",
                disabled: !appState.canNavigateBack,
                hoverFill: chromeHover,
                useSubtleChrome: useSidebarChromeStyle
            ) {
                withAnimation(.easeOut(duration: 0.18)) {
                    appState.navigateBack()
                }
            }
            .keyboardShortcut("[", modifiers: [.command])

            TitleBarNavButton(
                systemImage: "chevron.right",
                help: "前进",
                disabled: !appState.canNavigateForward,
                hoverFill: chromeHover,
                useSubtleChrome: useSidebarChromeStyle
            ) {
                withAnimation(.easeOut(duration: 0.18)) {
                    appState.navigateForward()
                }
            }
            .keyboardShortcut("]", modifiers: [.command])
        }
    }
}

// MARK: - Title bar components

struct TitleBarNavButton: View {
    let systemImage: String
    var help: String = ""
    var disabled: Bool = false
    var hoverFill: Color = Theme.hoverFill
    var useSubtleChrome: Bool = false
    var action: () -> Void
    @State private var hovering = false

    private var iconColor: Color {
        if disabled { return Color.secondary.opacity(0.35) }
        return Color.secondary.opacity(useSubtleChrome ? 0.55 : 0.9)
    }

    private var resolvedHoverFill: Color {
        useSubtleChrome ? Theme.chromeIconHover : hoverFill
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(iconColor)
                .frame(width: 24, height: 22)
                .background(
                    hovering && !disabled ? resolvedHoverFill : .clear,
                    in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .onHover { hovering = $0 }
        .help(help)
    }
}

struct TitleBarIconButton: View {
    let systemImage: String
    var help: String = ""
    var isActive: Bool = false
    var hoverFill: Color = Theme.hoverFill
    var useSubtleChrome: Bool = false
    var action: () -> Void
    @State private var hovering = false

    private var iconColor: Color {
        if useSubtleChrome { return Color.secondary.opacity(0.55) }
        return isActive ? Color.primary : Color.secondary.opacity(0.9)
    }

    private var resolvedHoverFill: Color {
        useSubtleChrome ? Theme.chromeIconHover : hoverFill
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 12.5, weight: .medium))
                .symbolVariant(isActive && !useSubtleChrome ? .fill : .none)
                .foregroundStyle(iconColor)
                .frame(width: 28, height: 22)
                .background(
                    hovering ? resolvedHoverFill : .clear,
                    in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help)
    }
}

// MARK: - Window chrome

struct WindowChromeConfigurator: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        DispatchQueue.main.async { configure(view.window) }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async { configure(nsView.window) }
    }

    private func configure(_ window: NSWindow?) {
        guard let window else { return }
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.styleMask.insert(.fullSizeContentView)
        if !window.styleMask.contains(.resizable) {
            window.styleMask.insert(.resizable)
        }
        window.isMovableByWindowBackground = false
        window.toolbar?.isVisible = false
        window.backgroundColor = Theme.windowBackgroundNSColor
        window.isOpaque = true
        window.contentMinSize = NSSize(
            width: Theme.windowMinWidth,
            height: Theme.windowMinHeight
        )

        // Hide system traffic lights — we draw our own in the title bar.
        for type: NSWindow.ButtonType in [.closeButton, .miniaturizeButton, .zoomButton] {
            window.standardWindowButton(type)?.isHidden = true
        }
    }
}

private struct WindowDragRegion: NSViewRepresentable {
    func makeNSView(context: Context) -> WindowDragView { WindowDragView() }
    func updateNSView(_ nsView: WindowDragView, context: Context) {}
}

private final class WindowDragView: NSView {
    override func mouseDown(with event: NSEvent) {
        window?.performDrag(with: event)
    }
}
