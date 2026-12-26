import BudsProtocol
import Foundation
@preconcurrency import UserNotifications

/// Turns battery reports into at most one notification per earbud and discharge.
@MainActor
final class LowBatteryNotifier {
    nonisolated static let defaultsKey = "lowBatteryNotifications"

    struct Alert: Equatable {
        let title: String
        let body: String
    }

    private var monitor = LowBatteryMonitor()
    private let isEnabled: @MainActor () -> Bool
    private let deliver: @MainActor (Alert) -> Void

    init(isEnabled: @escaping @MainActor () -> Bool = { UserDefaults.standard.object(forKey: defaultsKey) as? Bool ?? true },
         deliver: @escaping @MainActor (Alert) -> Void = LowBatteryNotifier.postNotification) {
        self.isEnabled = isEnabled
        self.deliver = deliver
    }

    func update(_ battery: BatteryStatus) {
        // Track every report, so enabling the setting does not announce an old discharge.
        let low = monitor.update(battery)
        guard isEnabled() else { return }
        for position in low {
            guard let level = position == .left ? battery.left : battery.right else { continue }
            deliver(Alert(title: tr("Low battery"), body: tr("%@ earbud is at %d%%.", position.title, level.percent)))
        }
    }

    /// Another pair of earbuds has its own discharge history.
    func reset() { monitor = LowBatteryMonitor() }

    private static func postNotification(_ alert: Alert) {
        // UNUserNotificationCenter requires a bundled app.
        guard Bundle.main.bundleURL.pathExtension == "app" else { return }
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = alert.title
            content.body = alert.body
            center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
        }
    }
}
