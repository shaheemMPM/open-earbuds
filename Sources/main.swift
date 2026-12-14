import AppKit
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

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let controller = StatusController(monitor: monitor)
monitor.start()
app.run()
