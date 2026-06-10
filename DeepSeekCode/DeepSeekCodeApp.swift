import SwiftUI

@main
struct DeepSeekCodeApp: App {

    @State private var appState = AppState()
    @AppStorage("ds_colorScheme") private var colorScheme = "system"

    private var preferredScheme: ColorScheme? {
        switch colorScheme {
        case "light": return .light
        case "dark":  return .dark
        default:      return nil
        }
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(appState)
                .frame(minWidth: Theme.windowMinWidth, minHeight: Theme.windowMinHeight)
                .preferredColorScheme(preferredScheme)
        }
        .windowStyle(.hiddenTitleBar)
        .windowToolbarStyle(.unifiedCompact(showsTitle: false))
        .defaultSize(width: 1280, height: 800)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .sidebar) {
                Button("切换侧栏") {
                    appState.showSidebar.toggle()
                }
                .keyboardShortcut("s", modifiers: [.command, .control])
            }

            CommandGroup(after: .sidebar) {
                Button("搜索对话") {
                    appState.openConversationSearch()
                }
                .keyboardShortcut("k", modifiers: [.command])

                Button("浏览器") {
                    if let thread = appState.selectedThread {
                        appState.toggleRightTool(.browser, in: thread)
                    }
                }
                .keyboardShortcut("t", modifiers: [.command])

                Button("终端") {
                    if let thread = appState.selectedThread {
                        appState.toggleRightTool(.terminal, in: thread)
                    }
                }
                .keyboardShortcut("`", modifiers: [.control])

            }

            // New Chat shortcut
            CommandGroup(after: .newItem) {
                Button("新对话") {
                    appState.newThread(mode: .code)
                }
                .keyboardShortcut("n", modifiers: [.command])

                Button("新计划") {
                    appState.newThread(mode: .plan)
                }
                .keyboardShortcut("n", modifiers: [.command, .shift])
            }

            // Remove default "Help" menu items we don't use
            CommandGroup(replacing: .help) {}
        }
    }
}
