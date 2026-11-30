// Renders the Hikari app icon, a glowing Japanese paper lantern made of frosted glass,
// as an Icon Composer document. macOS adds the glass, specular highlights and the dark and
// tinted variants itself.
// Usage: swift Tools/make-icon.swift Hikari/AppIcon.icon
import AppKit

let output = URL(filePath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.icon")
let assets = output.appending(path: "Assets")
try? FileManager.default.removeItem(at: output)
try! FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)

// MARK: Style

struct Style {
    var background: (top: String, bottom: String)
    var paper: (center: String, middle: String, edge: String)
    var caps: (top: String, bottom: String)
    var handle: String
    var rib: (color: String, opacity: Double)
    var glow: (inner: String, outer: String, opacity: Double)
    var stripeColor: String
    var stripeOpacity: Double
    var translucency: Double
}

/// sRGB hex to the Icon Composer colour notation.
func composerColor(_ hex: String) -> String {
    let value = Int(hex.dropFirst(), radix: 16)!
    let r = Double((value >> 16) & 0xFF) / 255, g = Double((value >> 8) & 0xFF) / 255, b = Double(value & 0xFF) / 255
    return String(format: "extended-srgb:%.5f,%.5f,%.5f,1.00000", r, g, b)
}

// The red of a chōchin as a coral to crimson field behind a pale glass lantern.
let style = Style(
    background: ("#FF6B4A", "#D3172E"),
    paper: (center: "#FFFFFF", middle: "#FFF2CF", edge: "#FFC978"),
    caps: (top: "#FFE6CC", bottom: "#FFB98A"),
    handle: "#FFD9BC",
    rib: ("#F08A5A", 0.3),
    glow: ("#FFF2D6", "#FFB38A", 0.8),
    stripeColor: "#FFE1CF",
    stripeOpacity: 0.32,
    translucency: 0.25
)

let canvas: CGFloat = 1024
let centerX: CGFloat = 512
let lightCenterY: CGFloat = 525

// MARK: Lantern geometry (SVG coordinates, y grows downward)

let bodyTop: CGFloat = 262
let bodyBottom: CGFloat = 790
let neckHalfWidth: CGFloat = 178
let bulge: CGFloat = 172
let capHalfWidth: CGFloat = 214
let capHeight: CGFloat = 62

func controlPoints() -> (CGPoint, CGPoint, CGPoint, CGPoint) {
    let height = bodyBottom - bodyTop
    return (
        CGPoint(x: centerX - neckHalfWidth, y: bodyTop),
        CGPoint(x: centerX - neckHalfWidth - bulge, y: bodyTop + height * 0.1),
        CGPoint(x: centerX - neckHalfWidth - bulge, y: bodyBottom - height * 0.1),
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

// MARK: Diagonal lines that fade in toward the bottom

var stripes = """
<defs>
  <linearGradient id="fade" x1="0" y1="380" x2="0" y2="900" gradientUnits="userSpaceOnUse">
    <stop offset="0" stop-color="\(style.stripeColor)" stop-opacity="0"/>
    <stop offset="1" stop-color="\(style.stripeColor)" stop-opacity="\(f(style.stripeOpacity))"/>
  </linearGradient>
</defs>

"""
let gap = 46.0
var offset = -canvas
while offset < canvas {
    stripes += "<line x1=\"\(f(offset))\" y1=\"\(f(canvas))\" x2=\"\(f(offset + canvas))\" y2=\"0\" "
    stripes += "stroke=\"url(#fade)\" stroke-width=\"8\" stroke-linecap=\"round\"/>\n"
    offset += gap
}
write("stripes.svg", stripes)

// MARK: Light around the lantern

write("glow.svg", """
<defs>
  <radialGradient id="glow" cx="\(f(centerX))" cy="\(f(lightCenterY))" r="470" gradientUnits="userSpaceOnUse">
    <stop offset="0" stop-color="\(style.glow.inner)" stop-opacity="\(f(style.glow.opacity))"/>
    <stop offset="0.55" stop-color="\(style.glow.outer)" stop-opacity="\(f(style.glow.opacity * 0.6))"/>
    <stop offset="1" stop-color="\(style.glow.outer)" stop-opacity="0"/>
  </radialGradient>
</defs>
<circle cx="\(f(centerX))" cy="\(f(lightCenterY))" r="470" fill="url(#glow)"/>
""")

// MARK: Paper body, lit from inside

write("body.svg", """
<defs>
  <radialGradient id="paper" cx="\(f(centerX))" cy="\(f(lightCenterY - 20))" r="360" gradientUnits="userSpaceOnUse">
    <stop offset="0" stop-color="\(style.paper.center)"/>
    <stop offset="0.45" stop-color="\(style.paper.middle)"/>
    <stop offset="1" stop-color="\(style.paper.edge)"/>
  </radialGradient>
</defs>
<path d="\(bodyPath())" fill="url(#paper)"/>
""")

// MARK: Bamboo ribs

var ribs = ""
let ribCount = 8
for index in 1..<ribCount {
    let t = CGFloat(index) / CGFloat(ribCount)
    let left = leftOutline(t)
    let right = CGPoint(x: 2 * centerX - left.x, y: left.y)
    // Seen at eye level: rings above the middle curve up, rings below curve down.
    let offset = (t - 0.5) * 2
    let sag = 30 * offset
    ribs += "<path d=\"M \(f(left.x + 18)) \(f(left.y)) Q \(f(centerX)) \(f(left.y + sag * 2)) \(f(right.x - 18)) \(f(right.y))\" "
    ribs += "fill=\"none\" stroke=\"\(style.rib.color)\" stroke-opacity=\"\(f(style.rib.opacity))\" stroke-width=\"6\" stroke-linecap=\"round\"/>\n"
}
write("ribs.svg", ribs)

// MARK: Caps and handle

func cap(top: CGFloat) -> String {
    "<rect x=\"\(f(centerX - capHalfWidth))\" y=\"\(f(top))\" width=\"\(f(capHalfWidth * 2))\" height=\"\(f(capHeight))\" rx=\"\(f(capHeight / 2))\" fill=\"url(#cap)\"/>"
}
write("caps.svg", """
<defs>
  <linearGradient id="cap" x1="0" y1="0" x2="0" y2="1">
    <stop offset="0" stop-color="\(style.caps.top)"/>
    <stop offset="1" stop-color="\(style.caps.bottom)"/>
  </linearGradient>
</defs>
<path d="M 446 \(f(bodyTop - capHeight + 12)) C 446 112 578 112 578 \(f(bodyTop - capHeight + 12))" fill="none" stroke="\(style.handle)" stroke-width="28" stroke-linecap="round"/>
\(cap(top: bodyTop - capHeight + 16))
\(cap(top: bodyBottom - 16))
""")

// MARK: Icon Composer document (groups and layers are listed front to back)

let document = """
{
  "fill" : {
    "linear-gradient" : [
      "\(composerColor(style.background.top))",
      "\(composerColor(style.background.bottom))"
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
        { "image-name" : "ribs.svg", "name" : "Ribs", "glass" : false },
        { "image-name" : "caps.svg", "name" : "Caps", "glass" : true },
        { "image-name" : "body.svg", "name" : "Body", "glass" : true }
      ],
      "shadow" : { "kind" : "layer-color", "opacity" : 0.5 },
      "translucency" : { "enabled" : true, "value" : \(style.translucency) },
      "specular" : true
    },
    {
      "name" : "Light",
      "layers" : [
        { "image-name" : "glow.svg", "name" : "Glow", "glass" : false },
        { "image-name" : "stripes.svg", "name" : "Stripes", "glass" : false }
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
