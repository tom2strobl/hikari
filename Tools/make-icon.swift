// Renders the Hikari app icon, a glowing Japanese paper lantern made of frosted glass,
// as an Icon Composer document. macOS adds the glass, specular highlights and the dark and
// tinted variants itself.
// Usage: swift Tools/make-icon.swift Hikari/AppIcon.icon
import AppKit

let output = URL(filePath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.icon")
let assets = output.appending(path: "Assets")
try? FileManager.default.removeItem(at: output)
try! FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)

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

// MARK: Rings of light spreading from the lantern

var rings = ""
for (index, radius) in [330.0, 420, 515, 615, 720].enumerated() {
    let opacity = 0.42 - Double(index) * 0.06
    rings += "<circle cx=\"\(f(centerX))\" cy=\"\(f(lightCenterY))\" r=\"\(f(radius))\" fill=\"none\" "
    rings += "stroke=\"#FFF4C8\" stroke-opacity=\"\(f(opacity))\" stroke-width=\"5\"/>\n"
}
write("rings.svg", rings)

// MARK: Warm light around the lantern

write("glow.svg", """
<defs>
  <radialGradient id="glow" cx="\(f(centerX))" cy="\(f(lightCenterY))" r="470" gradientUnits="userSpaceOnUse">
    <stop offset="0" stop-color="#FFF8DC" stop-opacity="1"/>
    <stop offset="0.55" stop-color="#FFE28E" stop-opacity="0.6"/>
    <stop offset="1" stop-color="#FFD070" stop-opacity="0"/>
  </radialGradient>
</defs>
<circle cx="\(f(centerX))" cy="\(f(lightCenterY))" r="470" fill="url(#glow)"/>
""")

// MARK: Paper body, lit from inside

write("body.svg", """
<defs>
  <radialGradient id="paper" cx="\(f(centerX))" cy="\(f(lightCenterY - 20))" r="360" gradientUnits="userSpaceOnUse">
    <stop offset="0" stop-color="#FFFFFF"/>
    <stop offset="0.45" stop-color="#FFF2CF"/>
    <stop offset="1" stop-color="#FFC978"/>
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
    ribs += "fill=\"none\" stroke=\"#F4AE57\" stroke-opacity=\"0.28\" stroke-width=\"6\" stroke-linecap=\"round\"/>\n"
}
write("ribs.svg", ribs)

// MARK: Caps and handle

func cap(top: CGFloat) -> String {
    "<rect x=\"\(f(centerX - capHalfWidth))\" y=\"\(f(top))\" width=\"\(f(capHalfWidth * 2))\" height=\"\(f(capHeight))\" rx=\"\(f(capHeight / 2))\" fill=\"url(#amber)\"/>"
}
write("caps.svg", """
<defs>
  <linearGradient id="amber" x1="0" y1="0" x2="0" y2="1">
    <stop offset="0" stop-color="#FFF1D2"/>
    <stop offset="1" stop-color="#FFC877"/>
  </linearGradient>
</defs>
<path d="M 446 \(f(bodyTop - capHeight + 12)) C 446 112 578 112 578 \(f(bodyTop - capHeight + 12))" fill="none" stroke="#FFE3AE" stroke-width="28" stroke-linecap="round"/>
\(cap(top: bodyTop - capHeight + 16))
\(cap(top: bodyBottom - 16))
""")

// MARK: Icon Composer document (groups and layers are listed front to back)

let document = """
{
  "fill" : {
    "linear-gradient" : [
      "extended-srgb:1.00000,0.74000,0.24000,1.00000",
      "extended-srgb:1.00000,0.40000,0.20000,1.00000"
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
      "translucency" : { "enabled" : true, "value" : 0.25 },
      "specular" : true
    },
    {
      "name" : "Light",
      "layers" : [
        { "image-name" : "glow.svg", "name" : "Glow", "glass" : false },
        { "image-name" : "rings.svg", "name" : "Rings", "glass" : false }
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
