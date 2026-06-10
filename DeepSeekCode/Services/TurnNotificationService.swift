import Foundation
import UserNotifications

enum TurnNotificationService {
    static func requestPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    static func notifyTurnComplete(threadTitle: String, summary: String) {
        guard UserDefaults.standard.object(forKey: "ds_turnNotifications") as? Bool ?? true else { return }
        let content = UNMutableNotificationContent()
        content.title = threadTitle
        content.body = String(summary.prefix(200))
        content.sound = .default
        let req = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(req)
    }
}
