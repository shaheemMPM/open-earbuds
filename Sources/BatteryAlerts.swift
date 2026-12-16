import Combine
import Foundation
import UserNotifications

/// Sends one notification when a bud or the case drops to the low level, and
/// stays quiet until that battery has been charged above it again.
final class BatteryAlerts: NSObject, UNUserNotificationCenterDelegate {
    private let monitor: BudsMonitor
    private let settings = AppSettings.shared
    private var subscription: AnyCancellable?
    /// The slots that have already been reported as low.
    private var reported: Set<String> = []

    init(monitor: BudsMonitor) {
        self.monitor = monitor
        super.init()
        UNUserNotificationCenter.current().delegate = self
        subscription = monitor.$lastRead.sink { [weak self] _ in
            DispatchQueue.main.async { self?.check() }
        }
    }

    /// Asks macOS for permission. The answer is false when the user has turned notifications off.
    static func requestPermission(_ done: @escaping (Bool) -> Void) {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, _ in
            DispatchQueue.main.async { done(granted) }
        }
    }

    private func check() {
        let slots = [("left", "Left bud", monitor.left), ("right", "Right bud", monitor.right),
                     ("case", "Case", monitor.charger)]
        var low: [String] = []
        for (key, name, slot) in slots {
            guard slot.live, let level = slot.level else { continue }
            if level > settings.lowBatteryThreshold || slot.charging {
                reported.remove(key)
            } else if !reported.contains(key) {
                reported.insert(key)
                low.append("\(name) \(level)%")
            }
        }
        guard settings.lowBatteryAlerts, monitor.connected, !low.isEmpty else { return }
        let content = UNMutableNotificationContent()
        content.title = "\(monitor.deviceName) battery is low"
        content.body = low.joined(separator: " · ")
        content.sound = .default
        // One identifier, so a newer alert replaces the older one instead of stacking.
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: "low-battery", content: content, trigger: nil))
    }

    /// Shows the banner even when the settings window is in front.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }
}
