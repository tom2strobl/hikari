import AppKit
import SwiftUI

extension InspirationMetadata.PaletteColor {
    var color: Color { Color(.sRGB, red: red, green: green, blue: blue) }

    var accessibilityDescription: String {
        var text = "\(family.title), \(hex)"
        if let share { text += ", \(share.formatted(.percent.precision(.fractionLength(0))))" }
        return text
    }
}

extension ColorFamily {
    var color: Color { Color(.sRGB, red: swatch.red, green: swatch.green, blue: swatch.blue) }

    /// Menus render SwiftUI symbols as templates, so colour swatches are drawn as bitmaps.
    var menuSwatch: NSImage {
        if let cached = Self.swatchCache[self] { return cached }
        let (red, green, blue) = swatch
        let image = NSImage(size: NSSize(width: 14, height: 14), flipped: false) { rect in
            let path = NSBezierPath(ovalIn: rect.insetBy(dx: 1.5, dy: 1.5))
            NSColor(srgbRed: red, green: green, blue: blue, alpha: 1).setFill()
            path.fill()
            NSColor.black.withAlphaComponent(0.25).setStroke()
            path.lineWidth = 1
            path.stroke()
            return true
        }
        image.isTemplate = false
        image.accessibilityDescription = title
        Self.swatchCache[self] = image
        return image
    }

    private static var swatchCache: [ColorFamily: NSImage] = [:]
}

/// The dominant colours as one proportional bar.
struct PaletteStrip: View {
    let colors: [InspirationMetadata.PaletteColor]

    var body: some View {
        GeometryReader { proxy in
            let total = colors.reduce(0) { $0 + max($1.share ?? 0, 0) }
            HStack(spacing: 0) {
                ForEach(Array(colors.enumerated()), id: \.offset) { _, color in
                    let share = total > 0 ? max(color.share ?? 0, 0) / total : 1 / Double(colors.count)
                    Rectangle()
                        .fill(color.color)
                        .frame(width: proxy.size.width * share)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Farbpalette")
        .accessibilityValue(colors.prefix(4).map(\.family.title).joined(separator: ", "))
    }
}
