import Combine
import Foundation

/// A global keyboard shortcut: the key, its modifiers and how it reads on screen.
struct Hotkey: Codable, Equatable {
    var keyCode: UInt32
    /// Carbon modifier flags (cmdKey, optionKey, controlKey, shiftKey).
    var modifiers: UInt32
    var label: String
}

/// The user's choices, kept in UserDefaults.
final class AppSettings: ObservableObject {
    static let shared = AppSettings()
    static let thresholds = [10, 20, 30]

    /// Keeps the menubar item on screen when no earbuds are connected.
    @Published var showWhenDisconnected: Bool { didSet { defaults.set(showWhenDisconnected, forKey: "showWhenDisconnected") } }
    @Published var lowBatteryAlerts: Bool { didSet { defaults.set(lowBatteryAlerts, forKey: "lowBatteryAlerts") } }
    /// A bud or the case at or under this level counts as low.
    @Published var lowBatteryThreshold: Int { didSet { defaults.set(lowBatteryThreshold, forKey: "lowBatteryThreshold") } }
    /// Shows a small card with the levels when the earbuds connect.
    @Published var connectCard: Bool { didSet { defaults.set(connectCard, forKey: "connectCard") } }
    /// Switches to the next noise control mode from anywhere.
    @Published var hotkey: Hotkey? {
        didSet { defaults.set(hotkey.flatMap { try? JSONEncoder().encode($0) }, forKey: "hotkey") }
    }

    private let defaults = UserDefaults.standard

    /// True the first time the app runs, until the settings window has been shown once.
    var firstRun: Bool {
        get { !defaults.bool(forKey: "welcomed") }
        set { defaults.set(!newValue, forKey: "welcomed") }
    }

    private init() {
        defaults.register(defaults: ["connectCard": true, "lowBatteryThreshold": 20])
        showWhenDisconnected = defaults.bool(forKey: "showWhenDisconnected")
        lowBatteryAlerts = defaults.bool(forKey: "lowBatteryAlerts")
        lowBatteryThreshold = defaults.integer(forKey: "lowBatteryThreshold")
        connectCard = defaults.bool(forKey: "connectCard")
        hotkey = defaults.data(forKey: "hotkey").flatMap { try? JSONDecoder().decode(Hotkey.self, from: $0) }
    }
}
