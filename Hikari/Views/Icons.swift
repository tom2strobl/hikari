import SwiftUI

/// Platform marks drawn to sit next to SF Symbols; SF Symbols has no brand logos.
struct PlatformIcon: View {
    let platform: Platform
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 13

    var body: some View {
        Group {
            switch platform {
            case .x: XMark()
            case .instagram: InstagramMark()
            case .threads: Image(systemName: "at").resizable().scaledToFit().fontWeight(.medium)
            case .linkedin: LinkedInMark()
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

private struct XMark: View {
    var body: some View {
        Canvas { context, canvas in
            let s = min(canvas.width, canvas.height)
            let line = max(s * 0.1, 1)
            var band = Path()
            band.move(to: CGPoint(x: s * 0.04, y: s * 0.06))
            band.addLine(to: CGPoint(x: s * 0.34, y: s * 0.06))
            band.addLine(to: CGPoint(x: s * 0.96, y: s * 0.94))
            band.addLine(to: CGPoint(x: s * 0.66, y: s * 0.94))
            band.closeSubpath()
            context.stroke(band, with: .foreground, style: StrokeStyle(lineWidth: line, lineJoin: .round))

            var slash = Path()
            slash.move(to: CGPoint(x: s * 0.08, y: s * 0.94))
            slash.addLine(to: CGPoint(x: s * 0.43, y: s * 0.56))
            slash.move(to: CGPoint(x: s * 0.57, y: s * 0.42))
            slash.addLine(to: CGPoint(x: s * 0.9, y: s * 0.06))
            context.stroke(slash, with: .foreground, style: StrokeStyle(lineWidth: line * 1.1, lineCap: .round))
        }
    }
}

private struct InstagramMark: View {
    var body: some View {
        Canvas { context, canvas in
            let s = min(canvas.width, canvas.height)
            let line = max(s * 0.1, 1)
            let frame = CGRect(x: 0, y: 0, width: s, height: s).insetBy(dx: line / 2, dy: line / 2)
            context.stroke(Path(roundedRect: frame, cornerRadius: s * 0.28, style: .continuous), with: .foreground, lineWidth: line)
            context.stroke(Path(ellipseIn: CGRect(x: s * 0.28, y: s * 0.28, width: s * 0.44, height: s * 0.44)), with: .foreground, lineWidth: line)
            context.fill(Path(ellipseIn: CGRect(x: s * 0.69, y: s * 0.17, width: s * 0.13, height: s * 0.13)), with: .foreground)
        }
    }
}

private struct LinkedInMark: View {
    var body: some View {
        GeometryReader { proxy in
            let s = min(proxy.size.width, proxy.size.height)
            ZStack {
                RoundedRectangle(cornerRadius: s * 0.2, style: .continuous)
                Text("in")
                    .font(.system(size: s * 0.72, weight: .heavy, design: .rounded))
                    .offset(x: s * 0.02, y: s * 0.02)
                    .blendMode(.destinationOut)
            }
            .compositingGroup()
            .frame(width: s, height: s)
        }
    }
}

struct PlatformLabel: View {
    let platform: Platform

    var body: some View {
        Label {
            Text(platform.title)
        } icon: {
            PlatformIcon(platform: platform)
        }
    }
}

extension LibraryScope {
    /// Brands get a letter in a circle from SF Symbols, like contacts without a photo.
    static func brandSymbol(for brand: String) -> String {
        guard let letter = brand.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).first,
              letter.isASCII, letter.isLetter
        else { return "circle.dashed" }
        return "\(letter.lowercased()).circle"
    }
}

/// A brand's favicon on a small light tile, like Safari's bookmark icons; without one,
/// the letter in a circle from SF Symbols.
struct BrandIcon: View {
    let brand: String
    let favicon: EntryFile?
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 16

    @State private var image: NSImage?

    /// Sidebar rows are rebuilt often; decoded icons are kept so a row never flashes its letter.
    private static let cache = NSCache<NSString, NSImage>()

    init(brand: String, favicon: EntryFile?) {
        self.brand = brand
        self.favicon = favicon
        if let favicon { _image = State(initialValue: Self.cache.object(forKey: favicon.cacheKey as NSString)) }
    }

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .padding(1.5)
                    .frame(width: size, height: size)
                    .background(.white, in: .rect(cornerRadius: size * 0.25, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: size * 0.25, style: .continuous)
                            .strokeBorder(.black.opacity(0.12), lineWidth: 0.5)
                    }
            } else {
                Image(systemName: LibraryScope.brandSymbol(for: brand))
            }
        }
        .task(id: favicon?.cacheKey) {
            guard let favicon else {
                image = nil
                return
            }
            let key = favicon.cacheKey as NSString
            if let cached = Self.cache.object(forKey: key) {
                image = cached
            } else if let loaded = NSImage(contentsOf: favicon.url) {
                Self.cache.setObject(loaded, forKey: key)
                image = loaded
            } else {
                image = nil
            }
        }
        .accessibilityHidden(true)
    }
}
