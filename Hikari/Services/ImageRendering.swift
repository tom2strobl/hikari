import AppKit
import AVFoundation
import CryptoKit
import ImageIO
import QuickLookThumbnailing
import UniformTypeIdentifiers

/// `CGImage` is immutable, so handing it across isolation domains is safe.
nonisolated struct RenderedImage: @unchecked Sendable {
    let cgImage: CGImage
}

/// Bounds how many large images are decoded at the same time.
actor DecodeLimiter {
    static let shared = DecodeLimiter(limit: 4)

    private let limit: Int
    private var running = 0
    private var waiting: [CheckedContinuation<Void, Never>] = []

    init(limit: Int) {
        self.limit = limit
    }

    func acquire() async {
        if running < limit {
            running += 1
            return
        }
        await withCheckedContinuation { waiting.append($0) }
    }

    func release() {
        if waiting.isEmpty {
            running -= 1
        } else {
            waiting.removeFirst().resume()
        }
    }
}

nonisolated enum ImageRendering {
    /// Thumbnails are this many pixels wide; tall images keep their top part.
    static let thumbnailWidth = 720
    static let thumbnailMaxAspect = 1.4
    /// Bump to regenerate cached thumbnails after changing how they are rendered.
    static let thumbnailVersion = "3|"

    static let cacheDirectory: URL = {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let directory = base
            .appending(path: Bundle.main.bundleIdentifier ?? "dev.hikari.Hikari", directoryHint: .isDirectory)
            .appending(path: "Thumbnails", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }()

    @concurrent
    static func thumbnail(for file: EntryFile) async -> RenderedImage? {
        guard file.isAvailable else { return nil }
        let cacheURL = cacheDirectory.appending(path: cacheName(for: file.cacheKey), directoryHint: .notDirectory)
        if FileManager.default.fileExists(atPath: cacheURL.path(percentEncoded: false)),
           let cached = decode(url: cacheURL, maxPixel: nil) {
            return cached
        }
        guard !Task.isCancelled else { return nil }

        await DecodeLimiter.shared.acquire()
        guard !Task.isCancelled else {
            await DecodeLimiter.shared.release()
            return nil
        }
        let rendered: RenderedImage?
        switch file.mediaType {
        case .image: rendered = imageThumbnail(url: file.url, file: file)
        case .video: rendered = await videoThumbnail(url: file.url, duration: file.duration)
        case .other: rendered = await quickLookThumbnail(url: file.url)
        }
        await DecodeLimiter.shared.release()

        if let rendered { write(rendered.cgImage, to: cacheURL) }
        return rendered
    }

    /// Decodes an image in full resolution.
    @concurrent
    static func fullImage(url: URL) async -> RenderedImage? {
        guard !Task.isCancelled else { return nil }
        await DecodeLimiter.shared.acquire()
        let image = Task.isCancelled ? nil : decode(url: url, maxPixel: nil)
        await DecodeLimiter.shared.release()
        return image
    }

    static func decode(url: URL, maxPixel: Int?) -> RenderedImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else {
            return nil
        }
        let image: CGImage?
        if let maxPixel {
            image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixel,
            ] as CFDictionary)
        } else {
            image = CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
        }
        return image.map(RenderedImage.init)
    }

    private static func imageThumbnail(url: URL, file: EntryFile) -> RenderedImage? {
        var aspect = file.aspectRatio
        if aspect == nil,
           let source = CGImageSourceCreateWithURL(url as CFURL, nil),
           let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
           let width = properties[kCGImagePropertyPixelWidth] as? Double,
           let height = properties[kCGImagePropertyPixelHeight] as? Double, height > 0 {
            aspect = width / height
        }
        // Size the long side so the short width still reaches `thumbnailWidth` for tall screenshots.
        let ratio = aspect ?? 1
        let longSide = ratio < 1 ? Double(thumbnailWidth) / ratio : Double(thumbnailWidth)
        guard let decoded = decode(url: url, maxPixel: Int(min(longSide, 4096))) else { return nil }
        return cropTop(decoded.cgImage)
    }

    /// Tall screenshots keep their top, where a page starts.
    private static func cropTop(_ image: CGImage) -> RenderedImage {
        crop(image, centered: false)
    }

    /// Tall videos keep their middle, where the subject usually is.
    private static func cropCenter(_ image: CGImage) -> RenderedImage {
        crop(image, centered: true)
    }

    private static func crop(_ image: CGImage, centered: Bool) -> RenderedImage {
        let maxHeight = Int(Double(image.width) * thumbnailMaxAspect)
        let top = centered ? (image.height - maxHeight) / 2 : 0
        guard image.height > maxHeight,
              let cropped = image.cropping(to: CGRect(x: 0, y: top, width: image.width, height: maxHeight))
        else { return RenderedImage(cgImage: image) }
        return RenderedImage(cgImage: cropped)
    }

    private static func videoThumbnail(url: URL, duration: Double?) async -> RenderedImage? {
        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: thumbnailWidth, height: thumbnailWidth * 2)
        // Long GOPs would otherwise snap back to the first keyframe, which is often a blank intro frame.
        generator.requestedTimeToleranceBefore = CMTime(seconds: 0.25, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.5, preferredTimescale: 600)
        var length = duration ?? 0
        if length <= 0, let loaded = try? await asset.load(.duration) { length = loaded.seconds }
        let seconds = length.isFinite && length > 0 ? min(length * 0.15, 2.5) : 0
        let times = [CMTime(seconds: seconds, preferredTimescale: 600), .zero]
        for time in times {
            if let image = try? await generator.image(at: time).image {
                return cropCenter(image)
            }
        }
        return nil
    }

    private static func quickLookThumbnail(url: URL) async -> RenderedImage? {
        let request = QLThumbnailGenerator.Request(
            fileAt: url,
            size: CGSize(width: 360, height: 270),
            scale: 2,
            representationTypes: .thumbnail
        )
        guard let representation = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request) else {
            return nil
        }
        return RenderedImage(cgImage: representation.cgImage)
    }

    private static func cacheName(for key: String) -> String {
        let digest = SHA256.hash(data: Data((thumbnailVersion + key).utf8))
        return digest.map { String(format: "%02x", $0) }.joined() + ".img"
    }

    private static func write(_ image: CGImage, to url: URL) {
        let hasAlpha: Bool = switch image.alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast: false
        default: true
        }
        let type = hasAlpha ? UTType.png : UTType.jpeg
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil) else {
            return
        }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        CGImageDestinationFinalize(destination)
    }
}

/// In-memory cache in front of `ImageRendering.thumbnail(for:)`.
final class ThumbnailCache {
    static let shared = ThumbnailCache()

    private let cache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 600
        return cache
    }()

    func cached(_ file: EntryFile) -> NSImage? {
        cache.object(forKey: file.cacheKey as NSString)
    }

    func thumbnail(for file: EntryFile) async -> NSImage? {
        if let cached = cached(file) { return cached }
        guard let rendered = await ImageRendering.thumbnail(for: file) else { return nil }
        let image = NSImage(cgImage: rendered.cgImage, size: .zero)
        cache.setObject(image, forKey: file.cacheKey as NSString)
        return image
    }
}
