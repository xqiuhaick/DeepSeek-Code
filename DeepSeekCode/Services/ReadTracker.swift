import Foundation

final class ReadTracker: @unchecked Sendable {
    private let lock = NSLock()
    private var readScopes: Set<String> = []

    func reset() {
        lock.lock()
        readScopes.removeAll()
        lock.unlock()
    }

    func recordRead(_ path: String?) {
        guard let key = Self.normalize(path) else { return }
        lock.lock()
        readScopes.insert(key)
        lock.unlock()
    }

    func hasRead(_ path: String?) -> Bool {
        guard let key = Self.normalize(path) else { return false }
        lock.lock()
        defer { lock.unlock() }
        return readScopes.contains(key)
    }

    private static func normalize(_ path: String?) -> String? {
        let trimmed = (path ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return (trimmed as NSString).standardizingPath
    }
}
