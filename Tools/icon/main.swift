import AppKit

// Renders the app icon into an .iconset folder: make-icon <iconset-dir> [preview-dir]

func png(pixels: Int, draw: (CGContext, CGFloat) -> Void) -> Data {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0)!
    let graphics = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = graphics
    draw(graphics.cgContext, CGFloat(pixels))
    graphics.flushGraphics()
    return rep.representation(using: .png, properties: [:])!
}

func color(_ hex: UInt32) -> CGColor {
    CGColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
}

func drawIcon(_ context: CGContext, _ size: CGFloat) {
    let scale = size / 1024
    context.scaleBy(x: scale, y: scale)
    let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
    let shape = CGPath(roundedRect: tile, cornerWidth: 186, cornerHeight: 186, transform: nil)

    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: CGColor(gray: 0, alpha: 0.28))
    context.addPath(shape)
    context.setFillColor(color(0x24262B))
    context.fillPath()
    context.restoreGState()

    context.saveGState()
    context.addPath(shape)
    context.clip()
    let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                              colors: [color(0x3A3D45), color(0x17181C)] as CFArray, locations: [0, 1])!
    context.drawLinearGradient(gradient, start: CGPoint(x: 512, y: tile.maxY), end: CGPoint(x: 512, y: tile.minY), options: [])
    context.restoreGState()

    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -8), blur: 18, color: CGColor(gray: 0, alpha: 0.4))
    context.beginTransparencyLayer(auxiliaryInfo: nil)
    Glyph.drawPair(in: CGRect(x: 262, y: 356, width: 500, height: 400), context: context, color: color(0xF5F5F7))
    context.endTransparencyLayer()
    context.restoreGState()

    // A level bar under the buds.
    let track = CGRect(x: 342, y: 248, width: 340, height: 40)
    context.addPath(CGPath(roundedRect: track, cornerWidth: 20, cornerHeight: 20, transform: nil))
    context.setFillColor(CGColor(gray: 1, alpha: 0.16))
    context.fillPath()
    let level = CGRect(x: track.minX, y: track.minY, width: track.width * 0.7, height: track.height)
    context.addPath(CGPath(roundedRect: level, cornerWidth: 20, cornerHeight: 20, transform: nil))
    context.setFillColor(color(0x34C759))
    context.fillPath()
}

let arguments = CommandLine.arguments
guard arguments.count >= 2 else { fatalError("usage: make-icon <iconset-dir> [preview-dir]") }
let iconset = URL(fileURLWithPath: arguments[1])
for (name, pixels) in [
    ("icon_16x16", 16), ("icon_16x16@2x", 32), ("icon_32x32", 32), ("icon_32x32@2x", 64),
    ("icon_128x128", 128), ("icon_128x128@2x", 256), ("icon_256x256", 256), ("icon_256x256@2x", 512),
    ("icon_512x512", 512), ("icon_512x512@2x", 1024),
] {
    try png(pixels: pixels, draw: drawIcon).write(to: iconset.appendingPathComponent("\(name).png"))
}

if arguments.count >= 3 {
    let preview = URL(fileURLWithPath: arguments[2])
    let glyphs = png(pixels: 480) { context, size in
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: size, height: size))
        Glyph.drawPair(in: CGRect(x: 20, y: 260, width: 200, height: 180), context: context, color: CGColor(gray: 0, alpha: 1))
        Glyph.drawPair(in: CGRect(x: 250, y: 260, width: 200, height: 180), context: context,
                       leftAlpha: 0.35, color: CGColor(gray: 0, alpha: 1))
        context.addPath(Glyph.chargingCase(in: CGRect(x: 40, y: 60, width: 200, height: 160)))
        context.setFillColor(CGColor(gray: 0, alpha: 1))
        context.fillPath(using: .evenOdd)
        // Actual menubar size, for a sense of scale.
        Glyph.drawPair(in: CGRect(x: 300, y: 120, width: 40, height: 28), context: context, color: CGColor(gray: 0, alpha: 1))
        Glyph.drawPair(in: CGRect(x: 380, y: 120, width: 20, height: 14), context: context, color: CGColor(gray: 0, alpha: 1))
    }
    try glyphs.write(to: preview.appendingPathComponent("glyphs.png"))
    try png(pixels: 512, draw: drawIcon).write(to: preview.appendingPathComponent("icon.png"))
}
