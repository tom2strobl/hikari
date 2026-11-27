import Foundation

/// Coarse colour groups used to filter entries by their palette.
nonisolated enum ColorFamily: String, CaseIterable, Identifiable, Hashable, Sendable {
    case red, orange, yellow, green, teal, blue, purple, pink, brown, black, gray, white

    var id: String { rawValue }

    var title: String {
        switch self {
        case .red: "Rot"
        case .orange: "Orange"
        case .yellow: "Gelb"
        case .green: "Grün"
        case .teal: "Türkis"
        case .blue: "Blau"
        case .purple: "Violett"
        case .pink: "Pink"
        case .brown: "Braun"
        case .black: "Schwarz"
        case .gray: "Grau"
        case .white: "Weiß"
        }
    }

    /// A representative colour for swatches in menus and tokens.
    var swatch: (red: Double, green: Double, blue: Double) {
        switch self {
        case .red: (0.86, 0.20, 0.18)
        case .orange: (0.96, 0.55, 0.16)
        case .yellow: (0.98, 0.82, 0.20)
        case .green: (0.30, 0.70, 0.32)
        case .teal: (0.16, 0.70, 0.72)
        case .blue: (0.18, 0.42, 0.88)
        case .purple: (0.52, 0.30, 0.80)
        case .pink: (0.92, 0.36, 0.64)
        case .brown: (0.50, 0.33, 0.20)
        case .black: (0.08, 0.08, 0.08)
        case .gray: (0.56, 0.56, 0.56)
        case .white: (0.97, 0.97, 0.97)
        }
    }

    static func classify(red: Double, green: Double, blue: Double) -> ColorFamily {
        let maxValue = max(red, green, blue)
        let minValue = min(red, green, blue)
        let chroma = maxValue - minValue
        let brightness = maxValue
        let saturation = maxValue == 0 ? 0 : chroma / maxValue

        if brightness < 0.16 { return .black }
        if saturation < 0.12 || chroma < 0.06 {
            if brightness > 0.86 { return .white }
            if brightness < 0.24 { return .black }
            return .gray
        }

        var hue: Double
        if maxValue == red {
            hue = ((green - blue) / chroma).truncatingRemainder(dividingBy: 6)
        } else if maxValue == green {
            hue = (blue - red) / chroma + 2
        } else {
            hue = (red - green) / chroma + 4
        }
        hue *= 60
        if hue < 0 { hue += 360 }

        if hue >= 10, hue < 50, brightness < 0.65 { return .brown }
        switch hue {
        case ..<14, 345...: return .red
        case 14..<42: return .orange
        case 42..<68: return .yellow
        case 68..<165: return .green
        case 165..<195: return .teal
        case 195..<255: return .blue
        case 255..<290: return .purple
        default: return .pink
        }
    }
}
