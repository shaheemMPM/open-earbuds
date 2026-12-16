import AppKit
import Combine
import SwiftUI

/// Owns the menubar item and its menu.
final class StatusController: NSObject, NSMenuDelegate {
    private let monitor: BudsMonitor
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let hosting: NSHostingView<MenuView>
    private let devicesItem = NSMenuItem(title: "Show Levels For", action: nil, keyEquivalent: "")
    private let disconnectItem = NSMenuItem(title: "Disconnect", action: #selector(disconnect), keyEquivalent: "")
    private let openSettings: () -> Void
    private var subscriptions: Set<AnyCancellable> = []
    private var hideTimer: Timer?
    /// How long the item stays after the earbuds disconnect, so a short drop doesn't make it jump.
    private static let hideDelay: TimeInterval = 5

    /// Where the item is on screen, when it is showing.
    var itemFrame: NSRect? {
        guard statusItem.isVisible, let window = statusItem.button?.window else { return nil }
        return window.frame
    }

    init(monitor: BudsMonitor, openSettings: @escaping () -> Void) {
        self.monitor = monitor
        self.openSettings = openSettings
        hosting = NSHostingView(rootView: MenuView(monitor: monitor))
        super.init()

        let menu = NSMenu()
        menu.delegate = self
        let breakdown = NSMenuItem()
        breakdown.view = hosting
        menu.addItem(breakdown)
        menu.addItem(.separator())
        let refresh = NSMenuItem(title: "Refresh Now", action: #selector(refreshNow), keyEquivalent: "r")
        refresh.target = self
        menu.addItem(refresh)
        devicesItem.submenu = NSMenu()
        menu.addItem(devicesItem)
        disconnectItem.target = self
        menu.addItem(disconnectItem)
        menu.addItem(.separator())
        let settings = NSMenuItem(title: "Settings…", action: #selector(showSettings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit Open Earbuds", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        statusItem.menu = menu

        statusItem.button?.imagePosition = .imageLeading
        statusItem.button?.font = .monospacedDigitSystemFont(ofSize: 13, weight: .regular)
        // The menu grows when the noise control switch appears.
        Publishers.Merge3(
            monitor.objectWillChange, monitor.noise.objectWillChange, AppSettings.shared.objectWillChange
        )
        .sink { [weak self] in DispatchQueue.main.async { self?.update() } }
        .store(in: &subscriptions)
        statusItem.isVisible = monitor.connected || AppSettings.shared.showWhenDisconnected
        update()
    }

    /// Shows the item while earbuds are connected, or always when the user asked for that.
    private func updateVisibility() {
        let wanted = monitor.connected || AppSettings.shared.showWhenDisconnected
        if wanted {
            hideTimer?.invalidate()
            hideTimer = nil
            if !statusItem.isVisible { statusItem.isVisible = true }
        } else if statusItem.isVisible, hideTimer == nil {
            let timer = Timer(timeInterval: Self.hideDelay, repeats: false) { [weak self] _ in
                guard let self else { return }
                self.hideTimer = nil
                if !(self.monitor.connected || AppSettings.shared.showWhenDisconnected) {
                    self.statusItem.isVisible = false
                }
            }
            RunLoop.main.add(timer, forMode: .common)
            hideTimer = timer
        }
    }

    private func update() {
        updateVisibility()
        guard let button = statusItem.button else { return }
        let anyLive = monitor.left.live || monitor.right.live
        let alpha: (Slot) -> CGFloat = { [monitor] slot in
            if !monitor.connected { return 0.4 }
            return slot.live || !anyLive ? 1 : 0.35
        }
        button.image = Glyph.menuBarImage(leftAlpha: alpha(monitor.left), rightAlpha: alpha(monitor.right))
        if monitor.connected, let level = monitor.menuBarLevel {
            button.title = " \(level)%"
        } else {
            button.title = ""
        }
        button.toolTip = tooltip
        hosting.frame.size = hosting.fittingSize
    }

    private var tooltip: String {
        guard monitor.connected else { return "\(monitor.deviceName): not connected" }
        let parts = [("Left", monitor.left), ("Right", monitor.right), ("Case", monitor.charger)]
            .compactMap { name, slot in slot.live ? slot.level.map { "\(name) \($0)%" } : nil }
        return parts.isEmpty ? monitor.deviceName : parts.joined(separator: " · ")
    }

    func menuWillOpen(_ menu: NSMenu) {
        monitor.beginLive()
        rebuildDevices()
        hosting.frame.size = hosting.fittingSize
    }

    func menuDidClose(_ menu: NSMenu) {
        monitor.endLive()
    }

    @objc private func refreshNow() {
        monitor.refresh()
    }

    /// The picker only appears when more than one audio device is connected.
    private func rebuildDevices() {
        disconnectItem.isHidden = !monitor.connected
        disconnectItem.title = "Disconnect \(monitor.deviceName)"
        devicesItem.isHidden = monitor.devices.count < 2
        guard let submenu = devicesItem.submenu else { return }
        submenu.removeAllItems()
        for device in monitor.devices {
            let item = NSMenuItem(title: device.name, action: #selector(pickDevice(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = device.id
            item.state = device.id == monitor.selectedAddress ? .on : .off
            submenu.addItem(item)
        }
    }

    @objc private func pickDevice(_ sender: NSMenuItem) {
        if let address = sender.representedObject as? String { monitor.select(address) }
    }

    @objc private func disconnect() {
        monitor.disconnect()
    }

    @objc private func showSettings() {
        openSettings()
    }
}
