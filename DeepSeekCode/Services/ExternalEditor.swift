import Foundation
import AppKit

// MARK: - Open files in external editors

enum ExternalEditor: String, CaseIterable, Identifiable {
    case cursor
    case vscode
    case xcode
    case finder

    var id: String { rawValue }

    var label: String {
        switch self {
        case .cursor: return "Cursor"
        case .vscode: return "VS Code"
        case .xcode:  return "Xcode"
        case .finder: return "Finder"
        }
    }

    func open(path: String, line: Int? = nil) {
        switch self {
        case .cursor:
            openApp(bundleID: "com.todesktop.230313mzl4w4u92", path: path, line: line)
        case .vscode:
            openApp(bundleID: "com.microsoft.VSCode", path: path, line: line)
        case .xcode:
            NSWorkspace.shared.open(URL(fileURLWithPath: path))
        case .finder:
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
        }
    }

    private func openApp(bundleID: String, path: String, line: Int?) {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            var args = [path]
            if let line { args.append(":\(line)") }
            let config = NSWorkspace.OpenConfiguration()
            NSWorkspace.shared.open([URL(fileURLWithPath: path)], withApplicationAt: url, configuration: config)
        } else {
            NSWorkspace.shared.open(URL(fileURLWithPath: path))
        }
    }
}
