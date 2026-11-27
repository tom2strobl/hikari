import AppKit
import SwiftUI

/// Opens the system share picker. `ShareLink` in a macOS toolbar can hang on a spinner,
/// so this anchors an `NSSharingServicePicker` to the button instead.
struct ShareButton: View {
    let items: [Any]
    @State private var anchor = ShareAnchor()

    var body: some View {
        Button {
            anchor.show(items: items)
        } label: {
            Label("Teilen", systemImage: "square.and.arrow.up")
        }
        .help("Teilen")
        .background(ShareAnchorView(anchor: anchor))
    }
}

final class ShareAnchor {
    weak var view: NSView?

    func show(items: [Any]) {
        guard let view, !items.isEmpty else { return }
        NSSharingServicePicker(items: items).show(relativeTo: view.bounds, of: view, preferredEdge: .minY)
    }
}

private struct ShareAnchorView: NSViewRepresentable {
    let anchor: ShareAnchor

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        anchor.view = view
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        anchor.view = view
    }
}
