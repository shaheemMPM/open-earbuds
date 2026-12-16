import AppKit
import ServiceManagement
import SwiftUI

/// The standalone window: the same breakdown as the menu, plus the settings.
/// It is how the app is reached while the menubar item is hidden.
final class SettingsWindowController: NSObject, NSWindowDelegate {
    private let monitor: BudsMonitor
    private var window: NSWindow?
    private var reading = false

    init(monitor: BudsMonitor) {
        self.monitor = monitor
    }

    func show() {
        if window == nil {
            let hosting = NSHostingController(rootView: SettingsView(monitor: monitor))
            hosting.sizingOptions = .preferredContentSize
            let window = NSWindow(contentViewController: hosting)
            window.styleMask = [.titled, .closable, .miniaturizable]
            window.title = "Open Earbuds"
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            self.window = window
        }
        AppSettings.shared.firstRun = false
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    // The levels are only read live while the window is in front.
    func windowDidBecomeKey(_ notification: Notification) {
        guard !reading else { return }
        reading = true
        monitor.beginLive()
    }

    func windowDidResignKey(_ notification: Notification) {
        guard reading else { return }
        reading = false
        monitor.endLive()
    }

    func windowWillClose(_ notification: Notification) {
        windowDidResignKey(notification)
    }
}

struct SettingsView: View {
    static let width: CGFloat = 460

    @ObservedObject var monitor: BudsMonitor
    @ObservedObject var settings = AppSettings.shared
    @ObservedObject var noise: NoiseController
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?
    @State private var notificationsBlocked = false

    init(monitor: BudsMonitor) {
        self.monitor = monitor
        noise = monitor.noise
    }

    var body: some View {
        VStack(spacing: 0) {
            status
                .padding(.horizontal, 20)
                .padding(.top, 20)
            Form {
                menuBar
                alerts
                noiseControl
            }
            .formStyle(.grouped)
            .scrollDisabled(true)
            footer
                .padding(.horizontal, 20)
                .padding(.bottom, 16)
        }
        .frame(width: Self.width)
        .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: Status

    /// True until some earbuds have been seen on this Mac.
    private var neverSeen: Bool {
        !monitor.connected && monitor.lastRead == nil
            && [monitor.left, monitor.right, monitor.charger].allSatisfy { $0.level == nil }
    }

    @ViewBuilder private var status: some View {
        Group {
            if neverSeen {
                VStack(spacing: 8) {
                    HStack(spacing: 5) {
                        BudShape().aspectRatio(Glyph.budAspect, contentMode: .fit)
                        BudShape(mirrored: true).aspectRatio(Glyph.budAspect, contentMode: .fit)
                    }
                    .frame(height: 34)
                    .foregroundStyle(.tertiary)
                    Text("No earbuds connected").font(.system(size: 13, weight: .semibold))
                    Text(monitor.bluetoothDenied
                        ? "Bluetooth access is off. Allow it in System Settings › Privacy & Security › Bluetooth."
                        : "Connect Bluetooth earbuds to this Mac and their battery levels show up here and in the menu bar.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 20)
                .frame(maxWidth: .infinity)
            } else {
                MenuView(monitor: monitor, width: Self.width - 40)
                    .padding(.vertical, 4)
            }
        }
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.04)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.08)))
    }

    // MARK: Sections

    private var menuBar: some View {
        Section {
            Picker("Show in the menu bar", selection: $settings.showWhenDisconnected) {
                Text("While earbuds are connected").tag(false)
                Text("Always").tag(true)
            }
            Toggle("Open at login", isOn: Binding(
                get: { launchAtLogin },
                set: { setLaunchAtLogin($0) }))
        } header: {
            Text("Menu bar")
        } footer: {
            Text(loginError ?? (settings.showWhenDisconnected
                ? "The item stays in the menu bar and shows the last known levels when nothing is connected."
                : "The item leaves the menu bar when the earbuds disconnect. Open the app again from Spotlight or Launchpad to get back to this window."))
                .foregroundStyle(loginError == nil ? Color.secondary : Color.red)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var alerts: some View {
        Section {
            Toggle("Notify when a battery is low", isOn: Binding(
                get: { settings.lowBatteryAlerts },
                set: { setAlerts($0) }))
            Picker("Low level", selection: $settings.lowBatteryThreshold) {
                ForEach(AppSettings.thresholds, id: \.self) { Text("\($0)%").tag($0) }
            }
            .disabled(!settings.lowBatteryAlerts)
            Toggle("Show a card when earbuds connect", isOn: $settings.connectCard)
        } header: {
            Text("Alerts")
        } footer: {
            if notificationsBlocked {
                HStack(spacing: 4) {
                    Text("Notifications are off for Open Earbuds.")
                    Button("Open Notification Settings") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                    .buttonStyle(.link)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Text("One notification per bud or case each time it gets low. The case is only read while its lid is open with a bud inside.")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var noiseControl: some View {
        Section {
            LabeledContent("Shortcut to switch mode") {
                HotkeyRecorder(hotkey: $settings.hotkey)
            }
        } header: {
            Text("Noise control")
        } footer: {
            Text(noiseNote).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var noiseNote: String {
        if let model = noise.model {
            return "Works from any app. Each press moves to the next of "
                + model.modes.map(\.title).joined(separator: ", ") + "."
        }
        if monitor.connected, let productID = noise.productID {
            return "These earbuds (product \(productID)) aren't in the list this app can control yet. CONTRIBUTING.md in the repository explains how to add a model."
        }
        return "Works from any app, for the realme, OPPO and OnePlus models this app can control."
    }

    private func setAlerts(_ on: Bool) {
        guard on else {
            settings.lowBatteryAlerts = false
            notificationsBlocked = false
            return
        }
        // macOS asks once. After a no, only System Settings can turn it back on.
        BatteryAlerts.requestPermission { granted in
            settings.lowBatteryAlerts = granted
            notificationsBlocked = !granted
        }
    }

    private var footer: some View {
        HStack {
            Text("Open Earbuds \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")")
            Spacer()
            Button("Quit Open Earbuds") { NSApp.terminate(nil) }
                .buttonStyle(.link)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    private func setLaunchAtLogin(_ on: Bool) {
        do {
            if on {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            loginError = nil
        } catch {
            loginError = "Couldn't change the login setting: \(error.localizedDescription)"
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }
}
