import AppKit
import AVFoundation
import SwiftUI

/// Playback state for one video, observed by the controls below the picture.
@Observable
final class PlaybackController {
    let player: AVPlayer
    private(set) var currentTime: Double = 0
    private(set) var duration: Double
    private(set) var isPlaying = false
    var isMuted = false {
        didSet { player.isMuted = isMuted }
    }
    var rate: Float = 1 {
        didSet { if isPlaying { player.rate = rate } }
    }
    var isScrubbing = false

    @ObservationIgnored private var timeObserver: Any?
    @ObservationIgnored private var statusObservation: NSKeyValueObservation?
    @ObservationIgnored private var pendingSeek: CMTime?
    @ObservationIgnored private var isSeeking = false

    init(url: URL, duration: Double?) {
        player = AVPlayer(url: url)
        player.actionAtItemEnd = .pause
        self.duration = duration ?? 0

        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(value: 1, timescale: 30),
            queue: .main
        ) { [weak self] time in
            MainActor.assumeIsolated {
                guard let self, !self.isScrubbing, !self.isSeeking else { return }
                self.currentTime = time.seconds
            }
        }
        statusObservation = player.observe(\.timeControlStatus, options: [.initial, .new]) { [weak self] player, _ in
            let playing = player.timeControlStatus != .paused
            Task { @MainActor in self?.isPlaying = playing }
        }
        if self.duration <= 0 {
            let asset = player.currentItem?.asset
            Task { [weak self] in
                guard let seconds = try? await asset?.load(.duration).seconds, seconds.isFinite else { return }
                self?.duration = seconds
            }
        }
    }

    isolated deinit {
        statusObservation?.invalidate()
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        player.pause()
    }

    func togglePlayback() {
        if isPlaying {
            player.pause()
        } else {
            if duration > 0, currentTime >= duration - 0.05 { seek(to: 0) }
            player.playImmediately(atRate: rate)
        }
    }

    func pause() { player.pause() }

    /// Seeks frame-accurately; while a seek runs only the latest target is kept.
    func seek(to seconds: Double) {
        let clamped = min(max(seconds, 0), max(duration, 0))
        currentTime = clamped
        pendingSeek = CMTime(seconds: clamped, preferredTimescale: 600)
        seekToPendingTime()
    }

    func seek(by seconds: Double) { seek(to: currentTime + seconds) }

    private func seekToPendingTime() {
        guard !isSeeking, let target = pendingSeek else { return }
        pendingSeek = nil
        isSeeking = true
        player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor in
                self?.isSeeking = false
                self?.seekToPendingTime()
            }
        }
    }
}

/// A video with its controls below the picture instead of on top of it.
struct VideoPlayerView: View {
    let file: EntryFile
    var maxHeight: CGFloat = 720
    var menuActions: () -> [MediaAction] = { [] }
    var onQuickLook: () -> Void = {}

    @State private var controller: PlaybackController?

    var body: some View {
        let aspect = file.aspectRatio ?? 16 / 9
        VStack(spacing: 8) {
            Group {
                if file.isAvailable, let controller {
                    PlayerSurface(
                        controller: controller,
                        fileURL: file.url,
                        dragImage: ThumbnailCache.shared.cached(file),
                        menuActions: menuActions,
                        onDoubleClick: onQuickLook
                    )
                } else {
                    Rectangle()
                        .fill(.quaternary)
                        .overlay { MediaPlaceholder(file: file) }
                }
            }
            .aspectRatio(aspect, contentMode: .fit)
            .clipShape(.rect(cornerRadius: 8, style: .continuous))
            .accessibilityElement()
            .accessibilityLabel("Video \(file.name)")
            .accessibilityValue([file.durationText, file.dimensionsText].compactMap(\.self).joined(separator: ", "))
            .accessibilityAddTraits(.startsMediaSession)
            .accessibilityAction { controller?.togglePlayback() }

            if let controller {
                PlaybackControls(controller: controller, onQuickLook: onQuickLook)
            }
        }
        .frame(maxWidth: aspect * maxHeight)
        .task(id: file.cacheKey) {
            guard file.isAvailable else {
                controller = nil
                return
            }
            if controller == nil { controller = PlaybackController(url: file.url, duration: file.duration) }
        }
        .onDisappear {
            controller?.pause()
            controller = nil
        }
    }
}

private struct PlaybackControls: View {
    @Bindable var controller: PlaybackController
    let onQuickLook: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button {
                controller.togglePlayback()
            } label: {
                Image(systemName: controller.isPlaying ? "pause.fill" : "play.fill")
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 16)
            }
            .help(controller.isPlaying ? "Pause" : "Wiedergabe")
            .accessibilityLabel(controller.isPlaying ? "Pause" : "Wiedergabe")

            Text(Self.format(controller.currentTime))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)

            Slider(
                value: Binding(
                    get: { controller.currentTime },
                    set: { controller.seek(to: $0) }
                ),
                in: 0...max(controller.duration, 0.01)
            ) { editing in
                controller.isScrubbing = editing
            }
            .controlSize(.small)
            .accessibilityLabel("Position")
            .accessibilityValue("\(Self.format(controller.currentTime)) von \(Self.format(controller.duration))")

            Text(Self.format(controller.duration))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)

            Menu {
                Picker("Geschwindigkeit", selection: $controller.rate) {
                    ForEach([Float(0.25), 0.5, 1, 1.5, 2], id: \.self) { rate in
                        Text("\(rate.formatted())×").tag(rate)
                    }
                }
                .pickerStyle(.inline)
            } label: {
                Text("\(controller.rate.formatted())×")
                    .monospacedDigit()
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Wiedergabegeschwindigkeit")
            .accessibilityLabel("Geschwindigkeit")

            Button {
                controller.isMuted.toggle()
            } label: {
                Image(systemName: controller.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .frame(width: 18)
            }
            .help(controller.isMuted ? "Ton an" : "Ton aus")
            .accessibilityLabel(controller.isMuted ? "Ton an" : "Ton aus")

            Button(action: onQuickLook) {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
            }
            .help("Groß ansehen (Quick Look)")
            .accessibilityLabel("Groß ansehen")
        }
        .buttonStyle(.borderless)
        .font(.callout)
    }

    static func format(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds > 0 else { return "0:00" }
        return Duration.seconds(seconds).formatted(.time(pattern: seconds >= 3600 ? .hourMinuteSecond : .minuteSecond))
    }
}

/// The picture itself. Vertical scrolling passes through to the page, horizontal
/// scrolling scrubs, a click toggles playback and dragging exports the file.
private struct PlayerSurface: NSViewRepresentable {
    let controller: PlaybackController
    let fileURL: URL
    let dragImage: NSImage?
    let menuActions: () -> [MediaAction]
    let onDoubleClick: () -> Void

    func makeNSView(context: Context) -> PlayerSurfaceView {
        let view = PlayerSurfaceView()
        update(view)
        return view
    }

    func updateNSView(_ view: PlayerSurfaceView, context: Context) {
        update(view)
    }

    private func update(_ view: PlayerSurfaceView) {
        if view.playerLayer.player !== controller.player { view.playerLayer.player = controller.player }
        view.fileURL = fileURL
        view.dragImage = dragImage
        view.onClick = { [controller] in controller.togglePlayback() }
        view.onDoubleClick = onDoubleClick
        view.menuActions = menuActions
        view.onHorizontalScroll = { [controller] delta, width in
            guard controller.duration > 0, width > 0 else { return }
            controller.seek(by: -delta * controller.duration / width)
        }
    }

    static func dismantleNSView(_ view: PlayerSurfaceView, coordinator: ()) {
        view.playerLayer.player = nil
    }
}

final class PlayerSurfaceView: NSView, NSDraggingSource {
    let playerLayer = AVPlayerLayer()
    var fileURL: URL?
    var dragImage: NSImage?
    var onClick: () -> Void = {}
    var onDoubleClick: () -> Void = {}
    var onHorizontalScroll: (CGFloat, CGFloat) -> Void = { _, _ in }
    var menuActions: () -> [MediaAction] = { [] }

    private var mouseDownLocation: NSPoint?
    private var didDrag = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        playerLayer.videoGravity = .resizeAspect
        layer?.addSublayer(playerLayer)
    }

    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        playerLayer.frame = bounds
        CATransaction.commit()
    }

    override func scrollWheel(with event: NSEvent) {
        let horizontal = abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) * 1.5
        guard horizontal, event.scrollingDeltaX != 0 else {
            // SwiftUI does not route the event up the responder chain to its scroll view.
            if let scrollView = enclosingScrollView {
                scrollView.scrollWheel(with: event)
            } else {
                super.scrollWheel(with: event)
            }
            return
        }
        let delta = event.hasPreciseScrollingDeltas ? event.scrollingDeltaX : event.scrollingDeltaX * 8
        onHorizontalScroll(delta, bounds.width)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let actions = menuActions()
        return actions.isEmpty ? nil : MediaAction.menu(for: actions)
    }

    override func mouseDown(with event: NSEvent) {
        mouseDownLocation = convert(event.locationInWindow, from: nil)
        didDrag = false
        if event.clickCount == 2 {
            mouseDownLocation = nil
            onDoubleClick()
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard !didDrag, let start = mouseDownLocation, let fileURL else { return }
        let location = convert(event.locationInWindow, from: nil)
        guard hypot(location.x - start.x, location.y - start.y) > 4 else { return }
        didDrag = true
        let item = NSDraggingItem(pasteboardWriter: fileURL as NSURL)
        let image = dragImage ?? NSWorkspace.shared.icon(forFile: fileURL.path(percentEncoded: false))
        let size = Self.dragSize(for: image)
        item.setDraggingFrame(NSRect(x: location.x - size.width / 2, y: location.y - size.height / 2, width: size.width, height: size.height), contents: image)
        beginDraggingSession(with: [item], event: event, source: self)
    }

    override func mouseUp(with event: NSEvent) {
        defer { mouseDownLocation = nil }
        guard mouseDownLocation != nil, !didDrag, event.clickCount == 1 else { return }
        onClick()
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        .copy
    }

    private static func dragSize(for image: NSImage) -> NSSize {
        let size = image.size
        guard size.width > 0, size.height > 0 else { return NSSize(width: 64, height: 64) }
        let scale = min(200 / size.width, 200 / size.height, 1)
        return NSSize(width: size.width * scale, height: size.height * scale)
    }
}
