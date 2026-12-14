import AppKit

/// The earbud and case shapes, shared by the menubar icon, the menu and the app icon.
enum Glyph {
    /// Width divided by height of one bud.
    static let budAspect: CGFloat = 54.0 / 100.0
    /// Width divided by height of the case.
    static let caseAspect: CGFloat = 100.0 / 80.0

    /// A stemmed earbud. `mirrored` gives the opposite ear; `flipped` is for
    /// coordinate systems whose y axis points down.
    static func bud(in rect: CGRect, mirrored: Bool, flipped: Bool = false) -> CGPath {
        let path = CGMutablePath()
        path.addEllipse(in: CGRect(x: 0, y: 46, width: 48, height: 54))
        path.addRoundedRect(in: CGRect(x: 30, y: 0, width: 24, height: 76), cornerWidth: 12, cornerHeight: 12)
        return fit(path, unit: CGSize(width: 54, height: 100), in: rect, mirrored: mirrored, flipped: flipped)
    }

    /// The charging case with a lid seam and a status light. Fill with the even-odd rule.
    static func chargingCase(in rect: CGRect, flipped: Bool = false) -> CGPath {
        let path = CGMutablePath()
        path.addRoundedRect(in: CGRect(x: 0, y: 0, width: 100, height: 80), cornerWidth: 28, cornerHeight: 28)
        path.addRect(CGRect(x: 0, y: 50, width: 100, height: 5))
        path.addEllipse(in: CGRect(x: 44.5, y: 23, width: 11, height: 11))
        return fit(path, unit: CGSize(width: 100, height: 80), in: rect, mirrored: false, flipped: flipped)
    }

    private static func fit(_ path: CGPath, unit: CGSize, in rect: CGRect, mirrored: Bool, flipped: Bool) -> CGPath {
        var transform = CGAffineTransform(translationX: rect.minX, y: rect.minY)
            .scaledBy(x: rect.width / unit.width, y: rect.height / unit.height)
        if mirrored { transform = transform.translatedBy(x: unit.width, y: 0).scaledBy(x: -1, y: 1) }
        if flipped { transform = transform.translatedBy(x: 0, y: unit.height).scaledBy(x: 1, y: -1) }
        return path.copy(using: &transform) ?? path
    }

    /// Draws the pair of buds side by side, centred in `rect`.
    static func drawPair(in rect: CGRect, context: CGContext, leftAlpha: CGFloat = 1, rightAlpha: CGFloat = 1, color: CGColor) {
        let height = rect.height
        let width = height * budAspect
        let gap = height * 0.2
        let startX = rect.midX - (width * 2 + gap) / 2
        let leftRect = CGRect(x: startX, y: rect.minY, width: width, height: height)
        let rightRect = leftRect.offsetBy(dx: width + gap, dy: 0)
        for (budRect, mirrored, alpha) in [(leftRect, false, leftAlpha), (rightRect, true, rightAlpha)] {
            context.saveGState()
            context.setAlpha(alpha)
            context.setFillColor(color)
            context.addPath(bud(in: budRect, mirrored: mirrored))
            context.fillPath()
            context.restoreGState()
        }
    }

    /// The menubar icon. A bud that is not reporting is drawn faded.
    static func menuBarImage(leftAlpha: CGFloat, rightAlpha: CGFloat) -> NSImage {
        let image = NSImage(size: NSSize(width: 20, height: 16), flipped: false) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            drawPair(in: rect.insetBy(dx: 0, dy: 1), context: context,
                     leftAlpha: leftAlpha, rightAlpha: rightAlpha, color: NSColor.black.cgColor)
            return true
        }
        image.isTemplate = true
        return image
    }
}
