// Renders the Hikari app icon into the AppIcon asset catalog.
// Usage: swift Tools/make-icon.swift Hikari/Assets.xcassets/AppIcon.appiconset
import AppKit

let output = URL(filePath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".")

func render(size: Int) -> Data {
    let pixels = CGFloat(size)
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0
    )!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let context = NSGraphicsContext.current!.cgContext
    context.scaleBy(x: pixels / 1024, y: pixels / 1024)

    // macOS icon grid: 824 pt body centred on a 1024 pt canvas.
    let body = CGRect(x: 100, y: 100, width: 824, height: 824)
    let shape = CGPath(roundedRect: body, cornerWidth: 186, cornerHeight: 186, transform: nil)

    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: NSColor.black.withAlphaComponent(0.28).cgColor)
    context.addPath(shape)
    context.setFillColor(NSColor.black.cgColor)
    context.fillPath()
    context.restoreGState()

    context.saveGState()
    context.addPath(shape)
    context.clip()
    let colors = [
        NSColor(srgbRed: 0.10, green: 0.08, blue: 0.20, alpha: 1).cgColor,
        NSColor(srgbRed: 0.42, green: 0.16, blue: 0.38, alpha: 1).cgColor,
        NSColor(srgbRed: 0.98, green: 0.52, blue: 0.26, alpha: 1).cgColor,
    ] as CFArray
    let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors, locations: [0, 0.55, 1])!
    context.drawLinearGradient(gradient, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])

    // Soft glow behind the light.
    let glowColors = [
        NSColor(srgbRed: 1, green: 0.92, blue: 0.72, alpha: 0.85).cgColor,
        NSColor(srgbRed: 1, green: 0.80, blue: 0.50, alpha: 0).cgColor,
    ] as CFArray
    let glow = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: glowColors, locations: [0, 1])!
    context.drawRadialGradient(glow, startCenter: CGPoint(x: 512, y: 520), startRadius: 0,
                               endCenter: CGPoint(x: 512, y: 520), endRadius: 360, options: [])

    // Four-pointed spark.
    let spark = CGMutablePath()
    let center = CGPoint(x: 512, y: 520)
    let long: CGFloat = 270, short: CGFloat = 46
    spark.move(to: CGPoint(x: center.x, y: center.y + long))
    spark.addQuadCurve(to: CGPoint(x: center.x + long, y: center.y), control: CGPoint(x: center.x + short, y: center.y + short))
    spark.addQuadCurve(to: CGPoint(x: center.x, y: center.y - long), control: CGPoint(x: center.x + short, y: center.y - short))
    spark.addQuadCurve(to: CGPoint(x: center.x - long, y: center.y), control: CGPoint(x: center.x - short, y: center.y - short))
    spark.addQuadCurve(to: CGPoint(x: center.x, y: center.y + long), control: CGPoint(x: center.x - short, y: center.y + short))
    context.addPath(spark)
    context.setFillColor(NSColor(srgbRed: 1, green: 0.98, blue: 0.93, alpha: 1).cgColor)
    context.fillPath()

    // Small companion spark.
    let small = CGMutablePath()
    let c2 = CGPoint(x: 730, y: 740)
    let l2: CGFloat = 78, s2: CGFloat = 14
    small.move(to: CGPoint(x: c2.x, y: c2.y + l2))
    small.addQuadCurve(to: CGPoint(x: c2.x + l2, y: c2.y), control: CGPoint(x: c2.x + s2, y: c2.y + s2))
    small.addQuadCurve(to: CGPoint(x: c2.x, y: c2.y - l2), control: CGPoint(x: c2.x + s2, y: c2.y - s2))
    small.addQuadCurve(to: CGPoint(x: c2.x - l2, y: c2.y), control: CGPoint(x: c2.x - s2, y: c2.y - s2))
    small.addQuadCurve(to: CGPoint(x: c2.x, y: c2.y + l2), control: CGPoint(x: c2.x - s2, y: c2.y + s2))
    context.addPath(small)
    context.setFillColor(NSColor(srgbRed: 1, green: 0.95, blue: 0.85, alpha: 0.9).cgColor)
    context.fillPath()
    context.restoreGState()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for size in [16, 32, 64, 128, 256, 512, 1024] {
    try! render(size: size).write(to: output.appending(path: "icon_\(size).png"))
}
print("Wrote icons to \(output.path)")
