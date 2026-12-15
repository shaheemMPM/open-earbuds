import AppKit
import Combine
import ServiceManagement
import SwiftUI

/// Owns the menubar item and its menu.
final class StatusController: NSObject, NSMenuDelegate {
    private let monitor: BudsMonitor
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let hosting: NSHostingView<MenuView>
    private let loginItem = NSMenuItem(title: "Launch at Login", action: #selector(toggleLogin), keyEquivalent: "")
    private var subscription: AnyCancellable?
    private var noiseSubscription: AnyCancellable?

    init(monitor: BudsMonitor) {
        self.monitor = monitor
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
        loginItem.target = self
        menu.addItem(loginItem)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit Open Earbuds", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        statusItem.menu = menu

        statusItem.button?.imagePosition = .imageLeading
        statusItem.button?.font = .monospacedDigitSystemFont(ofSize: 13, weight: .regular)
        subscription = monitor.objectWillChange.sink { [weak self] in
            DispatchQueue.main.async { self?.update() }
        }
        // The menu grows when the noise control switch appears.
        noiseSubscription = monitor.noise.objectWillChange.sink { [weak self] in
            DispatchQueue.main.async { self?.update() }
        }
        update()
    }

    private func update() {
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
        monitor.menuOpened()
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
        hosting.frame.size = hosting.fittingSize
    }

    func menuDidClose(_ menu: NSMenu) {
        monitor.menuClosed()
    }

    @objc private func refreshNow() {
        monitor.refresh()
    }

    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            let alert = NSAlert()
            alert.messageText = "Couldn't change the login setting"
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
    }
}
