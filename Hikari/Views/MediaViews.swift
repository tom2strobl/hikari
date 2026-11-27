import SwiftUI

/// An image in full resolution. The decoded bitmap is dropped when the view scrolls away.
struct FullImageView: View {
    let file: EntryFile
    /// Pixels per point of the source; website captures are recorded at 2×.
    var pixelScale: CGFloat = 1
    var cornerRadius: CGFloat = 8
    var onActivate: () -> Void = {}

    @State private var image: RenderedImage?
    @State private var failed = false

    var body: some View {
        let aspect = file.aspectRatio ?? image.map { Double($0.cgImage.width) / Double($0.cgImage.height) } ?? 1.5
        let naturalWidth = file.width.map { CGFloat($0) / pixelScale }

        ZStack {
            if let image {
                Image(decorative: image.cgImage, scale: pixelScale)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
            } else {
                Rectangle()
                    .fill(.quaternary)
                    .aspectRatio(aspect, contentMode: .fit)
                    .overlay { MediaPlaceholder(file: file, failed: failed) }
            }
        }
        .frame(maxWidth: naturalWidth ?? .infinity)
        .clipShape(.rect(cornerRadius: cornerRadius, style: .continuous))
        .contentShape(.rect)
        .onTapGesture(perform: onActivate)
        .onDrag {
            FileDrag.itemProvider(for: file)
        } preview: {
            if let image {
                Image(decorative: image.cgImage, scale: pixelScale)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: 220, maxHeight: 220)
            }
        }
        .task(id: file.cacheKey) {
            failed = false
            guard file.isAvailable else { return }
            image = await ImageRendering.fullImage(url: file.url)
            failed = image == nil && !Task.isCancelled
        }
        .onDisappear { image = nil }
        .accessibilityElement()
        .accessibilityLabel("Bild \(file.name)")
        .accessibilityValue(file.dimensionsText ?? "")
        .accessibilityAddTraits(.isImage)
        .accessibilityAction(named: "Quick Look", onActivate)
        .help("Klicken für Quick Look, ziehen zum Exportieren")
    }
}

struct MediaPlaceholder: View {
    let file: EntryFile
    var failed = false

    var body: some View {
        if failed {
            Label("Bild kann nicht geladen werden", systemImage: "exclamationmark.triangle")
                .foregroundStyle(.secondary)
        } else if file.isAvailable {
            ProgressView()
                .controlSize(.small)
        } else {
            VStack(spacing: 6) {
                Image(systemName: "icloud.and.arrow.down")
                    .font(.title2)
                Text("Wird noch von Dropbox geladen")
                    .font(.callout)
                Text(file.name)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            .foregroundStyle(.secondary)
            .padding()
        }
    }
}

/// Files that are neither image nor video, shown with their system thumbnail.
struct OtherFileView: View {
    let entry: InspirationEntry
    let file: EntryFile
    var onActivate: () -> Void

    var body: some View {
        HStack(spacing: 16) {
            EntryThumbnail(entry: entry)
                .frame(width: 160, height: 120)
            VStack(alignment: .leading, spacing: 6) {
                Text(file.name)
                    .font(.headline)
                if let bytes = file.bytes {
                    Text(bytes.formatted(.byteCount(style: .file)))
                        .foregroundStyle(.secondary)
                }
                HStack {
                    Button("Quick Look", action: onActivate)
                    Button("Öffnen") { NSWorkspace.shared.open(file.url) }
                }
                .disabled(!file.isAvailable)
            }
        }
    }
}
