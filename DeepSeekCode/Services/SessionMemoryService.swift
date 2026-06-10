import Foundation

// MARK: - Cross-session memory (simple key-value store)

enum SessionMemoryService {
    private static let key = "ds_agent_memory"

    static func read(key memKey: String) -> String? {
        let all = load()
        return all[memKey]
    }

    static func write(key memKey: String, value: String) {
        var all = load()
        all[memKey] = value
        save(all)
    }

    static func list() -> [String: String] { load() }

    static func delete(key memKey: String) {
        var all = load()
        all.removeValue(forKey: memKey)
        save(all)
    }

    private static func load() -> [String: String] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let dict = try? JSONDecoder().decode([String: String].self, from: data) else { return [:] }
        return dict
    }

    private static func save(_ dict: [String: String]) {
        if let data = try? JSONEncoder().encode(dict) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}
