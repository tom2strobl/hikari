import AppKit
import AVFoundation
import SwiftUI

/// Shown over a video card while the pointer hovers it: the horizontal pointer position
/// picks the frame, a vertical line marks the position.
///
/// The card keeps its cached still image; a muted player is only created for the hovered
/// card and torn down when the pointer leaves, so a large grid never holds more than one.
struct HoverScrubOverlay: View {
    let file: EntryFile
    /// Pointer position as a fraction of the card width.
    let fraction: Double

    @State private var controller: PlaybackController?

    var body: some View {
        GeometryReader { proxy in
            let x = proxy.size.width * fraction
            ZStack(alignment: .topLeading) {
                if let controller {
                    ScrubSurface(player: controller.player, videoAspect: file.aspectRatio)
                }
                Rectangle()
                    .fill(.white)
                    .frame(width: 1.5)
                    .shadow(color: .black.opacity(0.5), radius: 1)
                    .offset(x: min(max(x - 0.75, 0), proxy.size.width - 1.5))
                if let controller, controller.duration > 0 {
                    Text(Self.format(controller.duration * fraction))
                        .font(.caption2.monospacedDigit().weight(.semibold))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(.black.opacity(0.6), in: .capsule)
                        .foregroundStyle(.white)
                        .fixedSize()
                        .offset(x: min(max(x - 20, 4), proxy.size.width - 44), y: 6)
                }
            }
        }
        .allowsHitTesting(false)
        .onAppear {
            let controller = PlaybackController(url: file.url, duration: file.duration)
            controller.isMuted = true
            self.controller = controller
            seek()
        }
        .onDisappear {
            controller?.pause()
            controller = nil
        }
        .onChange(of: fraction) { seek() }
        .onChange(of: controller?.duration) { seek() }
        .accessibilityHidden(true)
    }

    private func seek() {
        guard let controller, controller.duration > 0 else { return }
        controller.seek(to: controller.duration * fraction)
    }

    private static func format(_ seconds: Double) -> String {
        Duration.seconds(max(seconds, 0)).formatted(.time(pattern: .minuteSecond))
    }
}

/// An `AVPlayerLayer` that fills its view and keeps the middle of tall videos, like the card thumbnails.
private struct ScrubSurface: NSViewRepresentable {
    let player: AVPlayer
    let videoAspect: Double?

    func makeNSView(context: Context) -> ScrubSurfaceView {
        let view = ScrubSurfaceView()
        view.playerLayer.player = player
        view.videoAspect = videoAspect
        return view
    }

    func updateNSView(_ view: ScrubSurfaceView, context: Context) {
        if view.playerLayer.player !== player { view.playerLayer.player = player }
        view.videoAspect = videoAspect
    }

    static func dismantleNSView(_ view: ScrubSurfaceView, coordinator: ()) {
        view.playerLayer.player = nil
    }
}

final class ScrubSurfaceView: NSView {
    let playerLayer = AVPlayerLayer()
    var videoAspect: Double? {
        didSet { needsLayout = true }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = true
        playerLayer.videoGravity = .resize
        layer?.addSublayer(playerLayer)
    }

    required init?(coder: NSCoder) { nil }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        let aspect = videoAspect ?? (bounds.height > 0 ? bounds.width / bounds.height : 1)
        let scale = max(bounds.width / aspect, bounds.height)
        let size = CGSize(width: scale * aspect, height: scale)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        playerLayer.frame = CGRect(
            x: (bounds.width - size.width) / 2,
            y: (bounds.height - size.height) / 2,
            width: size.width,
            height: size.height
        )
        CATransaction.commit()
    }
}
