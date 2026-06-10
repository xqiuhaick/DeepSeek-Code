import Foundation
import IOKit.pwr_mgt

enum PowerSaveBlocker {
    private final class Storage: @unchecked Sendable {
        let lock = NSLock()
        var assertionID: IOPMAssertionID = 0
    }

    private static let storage = Storage()

    static var isActive: Bool {
        storage.lock.lock()
        defer { storage.lock.unlock() }
        return storage.assertionID != 0
    }

    static func acquire(reason: String = "DeepSeek Code automation") {
        storage.lock.lock()
        defer { storage.lock.unlock() }
        guard storage.assertionID == 0 else { return }
        var id: IOPMAssertionID = 0
        let result = IOPMAssertionCreateWithName(
            kIOPMAssertionTypeNoDisplaySleep as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            reason as CFString,
            &id
        )
        if result == kIOReturnSuccess { storage.assertionID = id }
    }

    static func release() {
        storage.lock.lock()
        defer { storage.lock.unlock() }
        guard storage.assertionID != 0 else { return }
        IOPMAssertionRelease(storage.assertionID)
        storage.assertionID = 0
    }
}
