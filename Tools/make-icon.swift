// Renders the Hikari app icon, a glowing Japanese paper lantern, as an Icon Composer document.
// macOS adds the glass, specular highlights and the dark and tinted variants itself.
// Usage: swift Tools/make-icon.swift Hikari/AppIcon.icon
import AppKit
import CoreText

let output = URL(filePath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.icon")
let assets = output.appending(path: "Assets")
try? FileManager.default.removeItem(at: output)
try! FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)

let canvas: CGFloat = 1024
let centerX: CGFloat = 512

// MARK: Lantern geometry (SVG coordinates, y grows downward)

let bodyTop: CGFloat = 262
let bodyBottom: CGFloat = 778
let neckHalfWidth: CGFloat = 160
let bulge: CGFloat = 150

func controlPoints() -> (CGPoint, CGPoint, CGPoint, CGPoint) {
    let height = bodyBottom - bodyTop
    return (
        CGPoint(x: centerX - neckHalfWidth, y: bodyTop),
        CGPoint(x: centerX - neckHalfWidth - bulge, y: bodyTop + height * 0.12),
        CGPoint(x: centerX - neckHalfWidth - bulge, y: bodyBottom - height * 0.12),
        CGPoint(x: centerX - neckHalfWidth, y: bodyBottom)
    )
}

/// Point on the left outline of the lantern body, t from 0 (top) to 1 (bottom).
func leftOutline(_ t: CGFloat) -> CGPoint {
    let (p0, p1, p2, p3) = controlPoints()
    let u = 1 - t
    let a = u * u * u, b = 3 * u * u * t, c = 3 * u * t * t, d = t * t * t
    return CGPoint(x: a * p0.x + b * p1.x + c * p2.x + d * p3.x, y: a * p0.y + b * p1.y + c * p2.y + d * p3.y)
}

func f(_ value: CGFloat) -> String { String(format: "%.1f", value) }

func bodyPath() -> String {
    let (p0, p1, p2, p3) = controlPoints()
    func mirror(_ x: CGFloat) -> CGFloat { 2 * centerX - x }
    var d = "M \(f(p0.x)) \(f(p0.y)) "
    d += "C \(f(p1.x)) \(f(p1.y)) \(f(p2.x)) \(f(p2.y)) \(f(p3.x)) \(f(p3.y)) "
    d += "L \(f(mirror(p3.x))) \(f(p3.y)) "
    d += "C \(f(mirror(p2.x))) \(f(p2.y)) \(f(mirror(p1.x))) \(f(p1.y)) \(f(mirror(p0.x))) \(f(p0.y)) Z"
    return d
}

func write(_ name: String, _ content: String) {
    let size = Int(canvas)
    let document = """
    <svg xmlns="http://www.w3.org/2000/svg" width="\(size)" height="\(size)" viewBox="0 0 \(size) \(size)">
    \(content)
    </svg>

    """
    try! document.write(to: assets.appending(path: name), atomically: true, encoding: .utf8)
}

// MARK: Glow behind the lantern

write("glow.svg", """
<defs>
  <radialGradient id="g" cx="512" cy="520" r="520" gradientUnits="userSpaceOnUse">
    <stop offset="0" stop-color="#FFC46A" stop-opacity="0.95"/>
    <stop offset="0.38" stop-color="#FF9442" stop-opacity="0.55"/>
    <stop offset="0.7" stop-color="#E8603A" stop-opacity="0.18"/>
    <stop offset="1" stop-color="#E8603A" stop-opacity="0"/>
  </radialGradient>
</defs>
<circle cx="512" cy="520" r="520" fill="url(#g)"/>
""")

// MARK: Paper body, lit from inside

write("body.svg", """
<defs>
  <radialGradient id="light" cx="512" cy="500" r="330" gradientUnits="userSpaceOnUse">
    <stop offset="0" stop-color="#FFE6A3"/>
    <stop offset="0.32" stop-color="#FFB050"/>
    <stop offset="0.68" stop-color="#F0582A"/>
    <stop offset="1" stop-color="#B42019"/>
  </radialGradient>
</defs>
<path d="\(bodyPath())" fill="url(#light)"/>
""")

// MARK: Bamboo ribs

var ribs = ""
let ribCount = 11
for index in 1..<ribCount {
    let t = CGFloat(index) / CGFloat(ribCount)
    let left = leftOutline(t)
    let right = CGPoint(x: 2 * centerX - left.x, y: left.y)
    // Seen at eye level: rings above the middle curve up, rings below curve down.
    let offset = (t - 0.5) * 2
    let sag = 34 * offset
    let opacity = 0.2 + 0.18 * abs(offset)
    ribs += "<path d=\"M \(f(left.x + 4)) \(f(left.y)) Q \(f(centerX)) \(f(left.y + sag * 2)) \(f(right.x - 4)) \(f(right.y))\" "
    ribs += "fill=\"none\" stroke=\"#7A1410\" stroke-opacity=\"\(f(opacity))\" stroke-width=\"6\" stroke-linecap=\"round\"/>\n"
}
write("ribs.svg", ribs)

// MARK: The character 光 (hikari, light), brushed onto the paper

func glyphPath(_ character: String, fontName: String, size: CGFloat) -> (String, CGRect) {
    let font = CTFontCreateWithName(fontName as CFString, size, nil)
    var characters = Array(character.utf16)
    var glyphs = [CGGlyph](repeating: 0, count: characters.count)
    CTFontGetGlyphsForCharacters(font, &characters, &glyphs, characters.count)
    let path = CTFontCreatePathForGlyph(font, glyphs[0], nil)!
    var commands = ""
    path.applyWithBlock { element in
        let p = element.pointee.points
        switch element.pointee.type {
        case .moveToPoint: commands += "M \(f(p[0].x)) \(f(p[0].y)) "
        case .addLineToPoint: commands += "L \(f(p[0].x)) \(f(p[0].y)) "
        case .addQuadCurveToPoint: commands += "Q \(f(p[0].x)) \(f(p[0].y)) \(f(p[1].x)) \(f(p[1].y)) "
        case .addCurveToPoint: commands += "C \(f(p[0].x)) \(f(p[0].y)) \(f(p[1].x)) \(f(p[1].y)) \(f(p[2].x)) \(f(p[2].y)) "
        case .closeSubpath: commands += "Z "
        @unknown default: break
        }
    }
    return (commands, path.boundingBoxOfPath)
}

// Glyph space has y growing upward, so the path is flipped around the glyph's centre.
let (kanji, kanjiBounds) = glyphPath("光", fontName: "HiraMinProN-W6", size: 290)
let kanjiCenterY: CGFloat = 522
write("kanji.svg", """
<path transform="translate(\(f(centerX - kanjiBounds.midX)) \(f(kanjiCenterY + kanjiBounds.midY))) scale(1 -1)" \
d="\(kanji)" fill="#3A0B07" fill-opacity="0.86"/>
""")

// MARK: Lacquered caps and handle

let capHalfWidth = neckHalfWidth + 26
func cap(top: CGFloat, height: CGFloat) -> String {
    """
    <rect x="\(f(centerX - capHalfWidth))" y="\(f(top))" width="\(f(capHalfWidth * 2))" height="\(f(height))" rx="16" fill="url(#lacquer)"/>
    <rect x="\(f(centerX - capHalfWidth + 14))" y="\(f(top + 9))" width="\(f(capHalfWidth * 2 - 28))" height="5" rx="2.5" fill="#FFFFFF" fill-opacity="0.18"/>
    """
}
write("caps.svg", """
<defs>
  <linearGradient id="lacquer" x1="0" y1="0" x2="0" y2="1">
    <stop offset="0" stop-color="#3A3A44"/>
    <stop offset="1" stop-color="#121218"/>
  </linearGradient>
</defs>
<path d="M 448 214 C 448 132 576 132 576 214" fill="none" stroke="#1C1C24" stroke-width="20" stroke-linecap="round"/>
\(cap(top: 206, height: 66))
\(cap(top: 768, height: 66))
""")

// MARK: Icon Composer document (groups and layers are listed front to back)

let document = """
{
  "fill" : {
    "linear-gradient" : [
      "extended-srgb:0.06000,0.07000,0.19000,1.00000",
      "extended-srgb:0.29000,0.12000,0.30000,1.00000"
    ],
    "orientation" : {
      "start" : { "x" : 0.5, "y" : 0 },
      "stop" : { "x" : 0.5, "y" : 1 }
    }
  },
  "groups" : [
    {
      "name" : "Lantern",
      "layers" : [
        { "image-name" : "kanji.svg", "name" : "Kanji", "glass" : false },
        { "image-name" : "caps.svg", "name" : "Caps" },
        { "image-name" : "ribs.svg", "name" : "Ribs", "glass" : false },
        { "image-name" : "body.svg", "name" : "Body" }
      ],
      "shadow" : { "kind" : "layer-color", "opacity" : 0.5 },
      "translucency" : { "enabled" : false, "value" : 0.5 },
      "specular" : true
    },
    {
      "name" : "Glow",
      "layers" : [
        { "image-name" : "glow.svg", "name" : "Glow", "glass" : false }
      ],
      "translucency" : { "enabled" : false, "value" : 0.5 },
      "specular" : false
    }
  ],
  "supported-platforms" : {
    "squares" : "shared"
  }
}

"""
try! document.write(to: output.appending(path: "icon.json"), atomically: true, encoding: .utf8)
print("Wrote \(output.path)")
