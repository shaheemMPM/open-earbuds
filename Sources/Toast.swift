import AppKit
import SwiftUI

/// A small card that drops in under the menubar item for a moment. It never
/// takes focus and clicks pass through it.
final class Toast {
    static let shared = Toast()
    /// Where the menubar item is, when it is on screen.
    var anchor: (() -> NSRect?)?
    private var panel: NSPanel?
    private var hideTimer: Timer?

    func show<Content: View>(_ content: Content, for duration: TimeInterval = 2.5) {
        let panel = self.panel ?? makePanel()
        self.panel = panel
        let hosting = NSHostingView(rootView: content.padding(.horizontal, 14).padding(.vertical, 10))
        let size = hosting.fittingSize
        hosting.frame = NSRect(origin: .zero, size: size)
        hosting.autoresizingMask = [.width, .height]
        guard let effect = panel.contentView else { return }
        effect.subviews.forEach { $0.removeFromSuperview() }
        effect.addSubview(hosting)
        panel.setFrame(frame(for: size), display: true)
        panel.invalidateShadow()

        if !panel.isVisible {
            panel.alphaValue = 0
            panel.orderFrontRegardless()
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.18
            panel.animator().alphaValue = 1
        }
        hideTimer?.invalidate()
        let timer = Timer(timeInterval: duration, repeats: false) { [weak self] _ in self?.hide() }
        RunLoop.main.add(timer, forMode: .common)
        hideTimer = timer
    }

    private func hide() {
        guard let panel else { return }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.3
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            // A newer card may have come up while this one faded.
            if self?.hideTimer?.isValid != true { panel.orderOut(nil) }
        })
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .statusBar
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle, .fullScreenAuxiliary]
        let effect = NSVisualEffectView()
        effect.material = .popover
        effect.state = .active
        effect.blendingMode = .behindWindow
        effect.wantsLayer = true
        effect.layer?.cornerRadius = 12
        effect.layer?.cornerCurve = .continuous
        effect.layer?.masksToBounds = true
        panel.contentView = effect
        return panel
    }

    /// Under the menubar item when it is showing, otherwise the top right corner.
    private func frame(for size: NSSize) -> NSRect {
        let margin: CGFloat = 8
        if let anchor = anchor?(), let screen = NSScreen.screens.first(where: { $0.frame.intersects(anchor) }) {
            let visible = screen.visibleFrame
            let x = min(max(anchor.midX - size.width / 2, visible.minX + margin), visible.maxX - size.width - margin)
            return NSRect(x: x, y: anchor.minY - size.height - margin, width: size.width, height: size.height)
        }
        let visible = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame ?? .zero
        return NSRect(x: visible.maxX - size.width - margin * 2, y: visible.maxY - size.height - margin,
                      width: size.width, height: size.height)
    }
}

/// The card shown when the noise control shortcut is pressed.
struct NoiseCard: View {
    let symbol: String
    let title: String
    let detail: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 18)).frame(width: 24)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 13, weight: .semibold))
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
        }
        .fixedSize()
    }
}

/// The card shown when the earbuds connect: the name and the levels just read.
struct ConnectCard: View {
    let name: String
    let left: Slot
    let right: Slot
    let charger: Slot

    var body: some View {
        HStack(spacing: 12) {
            HStack(spacing: 4) {
                BudShape().aspectRatio(Glyph.budAspect, contentMode: .fit)
                    .opacity(left.live ? 1 : 0.35)
                BudShape(mirrored: true).aspectRatio(Glyph.budAspect, contentMode: .fit)
                    .opacity(right.live ? 1 : 0.35)
            }
            .frame(height: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.system(size: 13, weight: .semibold))
                Text(levels).font(.caption).foregroundStyle(.secondary).monospacedDigit()
            }
        }
        .fixedSize()
    }

    private var levels: String {
        let parts = [("Left", left), ("Right", right), ("Case", charger)].compactMap { name, slot in
            slot.live ? slot.level.map { "\(name) \($0)%" } : nil
        }
        return parts.isEmpty ? "Connected" : parts.joined(separator: " · ")
    }
}
