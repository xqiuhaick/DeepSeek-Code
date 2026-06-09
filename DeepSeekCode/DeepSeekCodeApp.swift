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
                .frame(minWidth: 920, minHeight: 600)
                .preferredColorScheme(preferredScheme)
        }
        .windowStyle(.hiddenTitleBar)
        .windowToolbarStyle(.unified(showsTitle: false))
        .defaultSize(width: 1280, height: 800)
        .commands {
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
