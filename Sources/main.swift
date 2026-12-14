import AppKit
import SwiftUI

let monitor = BudsMonitor()
let arguments = CommandLine.arguments

// `--snapshot <png> [sample]` renders the menu with fixed values, to check the layout.
if let flag = arguments.firstIndex(of: "--snapshot"), arguments.count > flag + 1 {
    monitor.loadSample(arguments.count > flag + 2 ? arguments[flag + 2] : "all")
    MainActor.assumeIsolated {
        let view = MenuView(monitor: monitor)
            .background(Color(nsColor: .windowBackgroundColor))
            .environment(\.colorScheme, arguments.contains("--dark") ? .dark : .light)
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
