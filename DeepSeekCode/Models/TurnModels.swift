import Foundation

extension UUID {
    /// A deterministic UUID derived from a seed string. The same seed always yields
    /// the same UUID, so re-projecting the timeline on every streamed token produces
    /// stable view identities (no teardown/rebuild → no scroll flicker).
    init(stableSeed seed: String) {
        func fnv1a(_ string: String) -> UInt64 {
            var hash: UInt64 = 14_695_981_039_346_656_037
            for byte in string.utf8 {
                hash ^= UInt64(byte)
                hash = hash &* 1_099_511_628_211
            }
            return hash
        }
        let hi = fnv1a(seed).bigEndian
        let lo = fnv1a(seed + "·salt").bigEndian
        let hb = withUnsafeBytes(of: hi) { Array($0) }
        let lb = withUnsafeBytes(of: lo) { Array($0) }
        self = UUID(uuid: (hb[0], hb[1], hb[2], hb[3], hb[4], hb[5], hb[6], hb[7],
                           lb[0], lb[1], lb[2], lb[3], lb[4], lb[5], lb[6], lb[7]))
    }
}

enum TurnState: String, Codable, CaseIterable {
    case active
    case completed
    case interrupted
}

enum TurnBlockKind: String, Codable, CaseIterable {
    case user
    case assistant
    case reasoning
    case tool
    case approval
    case event
}

struct TurnBlock: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var kind: TurnBlockKind
    var messageID: UUID?
    var eventID: UUID?
    var title: String?
    var text: String
    var isStreaming: Bool
    var summary: String?
    var detail: String?
    var diffText: String?
    var toolCall: ToolCall?
    var timestamp: Date = Date()

    // MARK: Rich tool / approval rendering (all optional; default nil → backward compatible)

    /// Live status of the tool this block represents (drives the approval card + status colour).
    var toolStatus: ToolStatus?
    /// Approval metadata + run telemetry (risk, cwd, exit code, duration, …). See ToolApprovalInfo.
    var metadata: [String: String]?
    /// Absolute path the tool acted on, for "open file".
    var resolvedPath: String?
    /// Structured grep hits for a clickable result list.
    var grepMatches: [GrepMatch]?
}

struct Turn: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var index: Int
    var startedAt: Date
    var endedAt: Date?
    var state: TurnState
    var messageIDs: [UUID]
    var blocks: [TurnBlock]
    var eventIDs: [UUID]
    var summary: String?

    var isInterrupted: Bool { state == .interrupted }
    var isActive: Bool { state == .active }
}
