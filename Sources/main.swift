import AppKit
import Combine
import SwiftUI

let monitor = BudsMonitor()
let arguments = CommandLine.arguments

// `--snapshot <png> [sample]` renders the menu with fixed values, to check the layout.
if let flag = arguments.firstIndex(of: "--snapshot"), arguments.count > flag + 1 {
    monitor.loadSample(arguments.count > flag + 2 ? arguments[flag + 2] : "all")
    MainActor.assumeIsolated {
        let dark = arguments.contains("--dark")
        let level = monitor.menuBarLevel.map { "\($0)%" } ?? ""
        let icon = Glyph.menuBarImage(
            leftAlpha: monitor.left.live ? 1 : 0.35, rightAlpha: monitor.right.live ? 1 : 0.35)
        let card = Color(nsColor: dark ? NSColor(white: 0.16, alpha: 1) : NSColor(white: 0.97, alpha: 1))
        // The menubar item above the open menu, on a transparent canvas.
        let view = VStack(alignment: .trailing, spacing: 8) {
            HStack(spacing: 5) {
                Image(nsImage: icon).renderingMode(.template)
                Text(level).font(.system(size: 13)).monospacedDigit()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Capsule().fill(card))
            MenuView(monitor: monitor)
                .padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(card))
        }
        .foregroundStyle(.primary)
        .padding(16)
        .environment(\.colorScheme, dark ? .dark : .light)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        guard let image = renderer.nsImage, let tiff = image.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
        else { exit(1) }
        try? png.write(to: URL(fileURLWithPath: arguments[flag + 1]))
    }
    exit(0)
}

/// Starts the pieces and decides when the settings window opens by itself.
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var status: StatusController?
    private var alerts: BatteryAlerts?
    private var connectSubscription: AnyCancellable?
    private lazy var settingsWindow = SettingsWindowController(monitor: monitor)

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = Self.mainMenu()
        monitor.start()
        alerts = BatteryAlerts(monitor: monitor)
        status = StatusController(monitor: monitor) { [weak self] in self?.settingsWindow.show() }

        Toast.shared.anchor = { [weak self] in self?.status?.itemFrame }
        monitor.noise.onCycle = { mode in
            if let mode {
                Toast.shared.show(NoiseCard(symbol: mode.symbol, title: mode.title, detail: monitor.deviceName))
            } else {
                Toast.shared.show(NoiseCard(
                    symbol: "exclamationmark.circle", title: "Can't switch noise control",
                    detail: monitor.connected ? "These earbuds didn't answer" : "No earbuds connected"))
            }
        }
        connectSubscription = monitor.connectedReading.sink { [weak self] in
            // The menubar item has to be back on screen for the card to drop from it.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self?.showConnectCard() }
        }
        HotkeyCenter.shared.action = { monitor.noise.cycle() }
        HotkeyCenter.shared.register(AppSettings.shared.hotkey)

        // With nothing in the menu bar the window is the only sign the app opened.
        // At login it stays out of the way.
        let hidden = !monitor.connected && !AppSettings.shared.showWhenDisconnected
        if AppSettings.shared.firstRun || (hidden && !Self.launchedAtLogin) {
            settingsWindow.show()
        }
    }

    private func showConnectCard() {
        guard AppSettings.shared.connectCard, monitor.connected else { return }
        Toast.shared.show(ConnectCard(
            name: monitor.deviceName, left: monitor.left, right: monitor.right, charger: monitor.charger), for: 3.5)
    }

    /// Opening the app while it is running brings up the window.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        settingsWindow.show()
        return true
    }

    private static var launchedAtLogin: Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent,
              event.eventID == kAEOpenApplication else { return false }
        return event.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
    }

    /// The app has no menu bar of its own, but the window still needs the usual shortcuts.
    private static func mainMenu() -> NSMenu {
        let main = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Quit Open Earbuds", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        main.addItem(appItem)
        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowItem.submenu = windowMenu
        main.addItem(windowItem)
        return main
    }
}

// `--snapshot-settings <png> [sample] [--dark]` renders the settings window the same way.
if let flag = arguments.firstIndex(of: "--snapshot-settings"), arguments.count > flag + 1 {
    let sample = arguments.count > flag + 2 ? arguments[flag + 2] : "all"
    if sample != "empty" { monitor.loadSample(sample) }
    let app = NSApplication.shared
    app.appearance = NSAppearance(named: arguments.contains("--dark") ? .darkAqua : .aqua)
    let hosting = NSHostingController(
        rootView: SettingsView(monitor: monitor).background(Color(nsColor: .windowBackgroundColor)))
    let window = NSWindow(contentViewController: hosting)
    window.styleMask = [.titled, .closable, .miniaturizable]
    let view = hosting.view
    view.frame.size = view.fittingSize
    window.setContentSize(view.fittingSize)
    view.layoutSubtreeIfNeeded()
    guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { exit(1) }
    view.cacheDisplay(in: view.bounds, to: bitmap)
    try? bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: arguments[flag + 1]))
    exit(0)
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = AppDelegate()
app.delegate = delegate
app.run()
