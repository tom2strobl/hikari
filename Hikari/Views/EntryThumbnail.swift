import SwiftUI

/// The preview image of an entry, rendered off the main thread and cached.
struct EntryThumbnail: View {
    let entry: InspirationEntry
    var cornerRadius: CGFloat = 10

    @State private var image: NSImage?
    @State private var loadedKey: String?

    init(entry: InspirationEntry, cornerRadius: CGFloat = 10) {
        self.entry = entry
        self.cornerRadius = cornerRadius
        // A thumbnail that is already in memory shows in the first frame, so cards scrolling back
        // into view do not flash the placeholder.
        if let file = entry.previewFile, let cached = ThumbnailCache.shared.cached(file) {
            _image = State(initialValue: cached)
            _loadedKey = State(initialValue: file.cacheKey)
        }
    }

    var body: some View {
        let file = entry.previewFile
        Rectangle()
            .fill(.quaternary)
            // Screenshots show their top, videos their middle, like the rendered thumbnails.
            .overlay(alignment: file?.mediaType == .video ? .center : .top) {
                if let image {
                    Image(nsImage: image)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFill()
                        .transition(.opacity)
                } else {
                    placeholder(for: file)
                }
            }
            .clipShape(.rect(cornerRadius: cornerRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(.separator.opacity(0.6), lineWidth: 0.5)
            }
            .task(id: file?.cacheKey) {
                guard let file else {
                    image = nil
                    return
                }
                if loadedKey != file.cacheKey { image = ThumbnailCache.shared.cached(file) }
                if image == nil, let rendered = await ThumbnailCache.shared.thumbnail(for: file) {
                    withAnimation(.easeOut(duration: 0.15)) { image = rendered }
                }
                loadedKey = file.cacheKey
            }
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private func placeholder(for file: EntryFile?) -> some View {
        let symbol = switch entry.status {
        case .saving: "arrow.down.circle.dotted"
        case .unreadable: "exclamationmark.triangle"
        case .ready: file?.isAvailable == false ? "icloud.and.arrow.down" : (entry.kind?.systemImage ?? "photo")
        }
        Image(systemName: symbol)
            .font(.system(size: 28, weight: .light))
            .foregroundStyle(.tertiary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
