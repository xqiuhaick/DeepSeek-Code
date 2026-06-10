import Foundation

// MARK: - Background schedule daemon (launchd helper)
// Writes a LaunchAgent plist that runs `deepseekcode-schedule` helper or
// pings the app's internal schedule endpoint. Falls back to in-app engine when disabled.

enum BackgroundScheduleService {

    static var launchAgentLabel: String { "com.deepseekcode.schedule" }

    static var plistURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(launchAgentLabel).plist")
    }

    static var isInstalled: Bool {
        FileManager.default.fileExists(atPath: plistURL.path)
    }

    static func install(port: Int = 8788, secret: String) throws {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("DeepSeekCode", isDirectory: true)
        try FileManager.default.createDirectory(at: appSupport, withIntermediateDirectories: true)
        let scriptURL = appSupport.appendingPathComponent("schedule-daemon.sh")
        let script = """
        #!/bin/bash
        SECRET=\(secret)
        while true; do
          curl -s -X POST "http://127.0.0.1:\(port)/v1/schedule/tick" \\
            -H "Authorization: Bearer $SECRET" >/dev/null 2>&1
          sleep 30
        done
        """
        try script.write(to: scriptURL, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)

        let plist: [String: Any] = [
            "Label": launchAgentLabel,
            "ProgramArguments": ["/bin/bash", scriptURL.path],
            "RunAtLoad": true,
            "KeepAlive": true,
            "StandardOutPath": appSupport.appendingPathComponent("schedule-daemon.log").path,
            "StandardErrorPath": appSupport.appendingPathComponent("schedule-daemon.err").path
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try data.write(to: plistURL)
        _ = shell("launchctl unload \(plistURL.path) 2>/dev/null; launchctl load \(plistURL.path)")
    }

    static func uninstall() {
        _ = shell("launchctl unload \(plistURL.path) 2>/dev/null")
        try? FileManager.default.removeItem(at: plistURL)
    }

    @discardableResult
    private static func shell(_ command: String) -> Int32 {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/bash")
        proc.arguments = ["-c", command]
        try? proc.run()
        proc.waitUntilExit()
        return proc.terminationStatus
    }
}
