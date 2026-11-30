import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// The import tab of the right sidebar: a drop zone and the list of runs.
struct ImportPanel: View {
    @Bindable var browser: BrowserModel
    @Environment(ImportQueue.self) private var queue
    @Environment(Library.self) private var library
    @State private var selection: ImportJob.ID?

    var body: some View {
        VStack(spacing: 0) {
            if let problem = queue.problem {
                Label(problem, systemImage: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .symbolRenderingMode(.multicolor)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .background(.orange.opacity(0.12), in: .rect(cornerRadius: 8))
                    .padding(.horizontal, 12)
                    .padding(.bottom, 8)
            }

            ImportDropZone(browser: browser)
                .padding(.horizontal, 12)
                .padding(.bottom, 12)

            Divider()

            if queue.jobs.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "tray")
                        .font(.title3)
                        .foregroundStyle(.tertiary)
                    Text("Noch keine Importe")
                        .font(.callout.weight(.medium))
                        .foregroundStyle(.secondary)
                    Text("Jeder Link und jede Datei wird als eigener Eintrag gespeichert.")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: 220)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityElement(children: .combine)
            } else {
                List(selection: $selection) {
                    ForEach(queue.jobs.reversed()) { job in
                        ImportJobRow(browser: browser, job: job)
                            .tag(job.id)
                    }
                }
                .listStyle(.inset)
                .scrollContentBackground(.hidden)
                .contextMenu(forSelectionType: ImportJob.ID.self) { ids in
                    if let job = queue.jobs.first(where: { ids.contains($0.id) }) {
                        ImportJobMenu(browser: browser, job: job)
                    }
                } primaryAction: { ids in
                    // Double-click or Return opens the saved entry.
                    guard let job = queue.jobs.first(where: { ids.contains($0.id) }),
                          job.status == .succeeded, let id = job.entryID, library.entry(id: id) != nil
                    else { return }
                    browser.open(id)
                }
                .onDeleteCommand {
                    guard let selection, let job = queue.jobs.first(where: { $0.id == selection }) else { return }
                    queue.remove(job)
                }
                .frame(maxHeight: .infinity)

                if queue.hasFinishedJobs {
                    Divider()
                    HStack {
                        Spacer()
                        Button("Erledigte entfernen") { queue.removeFinished() }
                            .controlSize(.small)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                }
            }
        }
        .task { queue.refreshCLIStatus() }
    }
}

/// Click it and press ⌘V, or drop links and files on it. Several links in the clipboard
/// start one import each.
struct ImportDropZone: View {
    @Bindable var browser: BrowserModel
    @Environment(ImportQueue.self) private var queue
    @FocusState private var isFocused: Bool
    @State private var isTargeted = false
    @State private var isFileImporterPresented = false
    @State private var feedback: String?

    private var isHighlighted: Bool { isFocused || isTargeted }

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: isTargeted ? "tray.and.arrow.down.fill" : "tray.and.arrow.down")
                .font(.title2)
                .foregroundStyle(isHighlighted ? Color.accentColor : .secondary)
            Text(isFocused ? "⌘V fügt die Zwischenablage ein" : "Link einfügen oder Dateien ablegen")
                .font(.headline)
                .multilineTextAlignment(.center)
            Text("Mehrere Links in der Zwischenablage werden einzeln importiert.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            HStack(spacing: 8) {
                Button("Einfügen", action: paste)
                Button("Dateien wählen …") { isFileImporterPresented = true }
            }
            .controlSize(.small)
            .padding(.top, 2)
            if let feedback {
                Text(feedback)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .padding(.horizontal, 10)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isHighlighted ? Color.accentColor.opacity(0.1) : Color.secondary.opacity(0.06))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(
                    isHighlighted ? Color.accentColor : Color.secondary.opacity(0.4),
                    style: StrokeStyle(lineWidth: isHighlighted ? 2 : 1, dash: isHighlighted ? [] : [5, 4])
                )
        )
        .contentShape(.rect(cornerRadius: 10))
        .focusable(interactions: .edit)
        .focused($isFocused)
        .focusEffectDisabled()
        .onTapGesture { isFocused = true }
        .onPasteCommand(of: [.fileURL, .url, .plainText]) { _ in paste() }
        .dropDestination(for: URL.self) { urls, _ in
            add(urls.compactMap(ImportInput.make(from:)))
            return true
        } isTargeted: { isTargeted = $0 }
        .fileImporter(isPresented: $isFileImporterPresented, allowedContentTypes: [.image, .movie, .pdf, .item], allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { add(urls.compactMap(ImportInput.make(from:))) }
        }
        .onChange(of: browser.importFocusRequest, initial: true) {
            if browser.importFocusRequest > 0 { isFocused = true }
        }
        .task(id: feedback) {
            guard feedback != nil else { return }
            try? await Task.sleep(for: .seconds(4))
            withAnimation { feedback = nil }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Import-Ablage")
        .accessibilityHint("⌘V fügt Links oder Dateien aus der Zwischenablage ein, Dateien lassen sich hierher ziehen")
        .accessibilityAction(named: "Einfügen", paste)
    }

    private func paste() {
        let pasteboard = NSPasteboard.general
        let fromURLs = (pasteboard.readObjects(forClasses: [NSURL.self]) as? [URL] ?? []).compactMap(ImportInput.make(from:))
        let fromText = pasteboard.string(forType: .string).map(ImportInput.parse) ?? []
        let inputs = fromText.count > fromURLs.count ? fromText : fromURLs
        guard !inputs.isEmpty else {
            withAnimation { feedback = "Keine Links oder Dateien in der Zwischenablage" }
            NSSound.beep()
            return
        }
        add(inputs)
    }

    private func add(_ inputs: [ImportInput]) {
        let added = queue.enqueue(inputs)
        if added > 0 { isFocused = false }
        withAnimation {
            feedback = switch added {
            case 0: "Schon in der Liste oder in der Bibliothek"
            case 1: "1 Import gestartet"
            default: "\(added) Importe gestartet"
            }
        }
    }
}

struct ImportJobRow: View {
    @Bindable var browser: BrowserModel
    @Environment(ImportQueue.self) private var queue
    @Environment(Library.self) private var library
    let job: ImportJob
    @State private var isLogExpanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 8) {
                statusIcon
                    .frame(width: 16, height: 16)
                    .padding(.top, 1)
                VStack(alignment: .leading, spacing: 2) {
                    Text(job.input.title)
                        .font(.callout.weight(.semibold))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(job.input.displayString)
                    activityLine
                    if case .failed(let message) = job.status {
                        Text(message)
                            .font(.caption)
                            .foregroundStyle(.red)
                            .lineLimit(4)
                            .textSelection(.enabled)
                    }
                    actions
                        .padding(.top, 2)
                }
                Spacer(minLength: 0)
                moreMenu
            }
            if isLogExpanded {
                ImportLogView(job: job)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(job.input.title), \(job.activity)")
    }

    private var activityLine: some View {
        HStack(spacing: 4) {
            Text(job.activity)
                .lineLimit(2)
            if case .running(let since) = job.status {
                TimelineView(.periodic(from: since, by: 1)) { context in
                    Text("· \(Self.elapsed(from: since, to: context.date))")
                        .monospacedDigit()
                }
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    @ViewBuilder
    private var statusIcon: some View {
        switch job.status {
        case .queued:
            Image(systemName: "clock").foregroundStyle(.secondary)
        case .running:
            ProgressView().controlSize(.mini)
        case .succeeded:
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        case .failed:
            Image(systemName: "xmark.octagon.fill").foregroundStyle(.red)
        case .cancelled:
            Image(systemName: "stop.circle").foregroundStyle(.secondary)
        }
    }

    private var actions: some View {
        HStack(spacing: 12) {
            switch job.status {
            case .queued, .running:
                Button("Abbrechen") { queue.cancel(job) }
            case .succeeded:
                if let id = job.entryID, library.entry(id: id) != nil {
                    Button("Zeigen") { browser.open(id) }
                }
            case .failed, .cancelled:
                Button("Erneut versuchen") { queue.retry(job) }
            }
            Button(isLogExpanded ? "Protokoll ausblenden" : "Protokoll") {
                withAnimation(.snappy) { isLogExpanded.toggle() }
            }
        }
        .buttonStyle(.link)
        .font(.caption)
    }

    private var moreMenu: some View {
        Menu {
            ImportJobMenu(browser: browser, job: job)
        } label: {
            Image(systemName: "ellipsis")
                .frame(width: 18, height: 16)
        }
        .menuStyle(.button)
        .buttonStyle(.borderless)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Weitere Aktionen")
        .accessibilityLabel("Weitere Aktionen")
    }

    private static func elapsed(from start: Date, to now: Date) -> String {
        Duration.seconds(max(now.timeIntervalSince(start), 0)).formatted(.time(pattern: .minuteSecond))
    }
}

/// Secondary actions for one import, shared by the ⋯ button and the list's context menu.
struct ImportJobMenu: View {
    @Bindable var browser: BrowserModel
    @Environment(ImportQueue.self) private var queue
    @Environment(Library.self) private var library
    let job: ImportJob

    var body: some View {
        if job.status == .succeeded, let id = job.entryID, library.entry(id: id) != nil {
            Button("Eintrag zeigen") { browser.open(id) }
            Divider()
        }
        if !job.status.isActive, job.status != .succeeded, job.entryFolder != nil {
            Button("Unvollständigen Ordner in den Papierkorb") { queue.trashIncompleteFolder(of: job) }
        }
        if let folder = job.entryFolder {
            Button("Ordner im Finder zeigen") { NSWorkspace.shared.activateFileViewerSelecting([folder]) }
        }
        Divider()
        Button("Eingabe kopieren") { Clipboard.copy(text: job.input.displayString) }
        Button("Protokoll kopieren") { Clipboard.copy(text: job.log.map(\.text).joined(separator: "\n")) }
        if let report = job.report {
            Button("Bericht kopieren") { Clipboard.copy(text: report) }
        }
        Button("Befehl zum Fortsetzen kopieren") { Clipboard.copy(text: job.resumeCommand) }
        if !job.status.isActive {
            Divider()
            Button("Aus der Liste entfernen") { queue.remove(job) }
        }
    }
}

/// Opens the import tab; shows how many imports are running.
struct ImportToolbarButton: View {
    @Bindable var browser: BrowserModel
    @Environment(ImportQueue.self) private var queue

    var body: some View {
        Button {
            browser.showImport()
        } label: {
            Label("Importieren", systemImage: queue.activeCount > 0 ? "arrow.down.circle.dotted" : "plus")
        }
        .help(queue.activeCount > 0 ? "\(queue.activeCount) Importe laufen (⌘N)" : "Links oder Dateien importieren (⌘N)")
    }
}

private struct ImportLogView: View {
    let job: ImportJob

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    ForEach(job.log) { line in
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(line.date.formatted(date: .omitted, time: .standard))
                                .foregroundStyle(.tertiary)
                            Image(systemName: symbol(for: line.kind))
                                .foregroundStyle(color(for: line.kind))
                                .frame(width: 12)
                            Text(line.text)
                                .foregroundStyle(line.kind == .output ? .secondary : .primary)
                                .lineLimit(line.kind == .output ? 4 : nil)
                        }
                        .id(line.id)
                    }
                }
                .font(.caption.monospaced())
                .textSelection(.enabled)
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 180)
            .background(.quaternary.opacity(0.4), in: .rect(cornerRadius: 6))
            .onChange(of: job.log.count, initial: true) {
                if let last = job.log.last { proxy.scrollTo(last.id, anchor: .bottom) }
            }
        }
    }

    private func symbol(for kind: ImportJob.LogLine.Kind) -> String {
        switch kind {
        case .step: "arrow.right.circle"
        case .text: "text.bubble"
        case .tool: "hammer"
        case .output: "text.alignleft"
        case .warning: "exclamationmark.triangle"
        case .error: "xmark.octagon"
        }
    }

    private func color(for kind: ImportJob.LogLine.Kind) -> Color {
        switch kind {
        case .warning: .orange
        case .error: .red
        case .step: .accentColor
        default: .secondary
        }
    }
}
