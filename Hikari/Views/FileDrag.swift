import AppKit
import UniformTypeIdentifiers

/// Item providers that hand the original media file to other apps (Finder, Figma, Mail …).
enum FileDrag {
    static func itemProvider(for file: EntryFile?) -> NSItemProvider {
        guard let file, file.isAvailable else { return NSItemProvider() }
        let provider = NSItemProvider(contentsOf: file.url) ?? NSItemProvider(object: file.url as NSURL)
        provider.suggestedName = file.name
        return provider
    }
}
