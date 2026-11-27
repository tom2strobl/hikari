import SwiftUI
import UniformTypeIdentifiers

/// The import window: paste or drop links and files, then follow each Claude Code run.
struct ImportView: View {
    @Environment(ImportQueue.self) private var queue
    @State private var text = ""
    @State private var isDropTargeted = false
    @State private var isFileImporterPresented = false

    private var parsed: [ImportInput] { ImportInput.parse(text) }

    var body: some View {
        VStack(spacing: 0) {
            composer
                .padding(16)
            Divider()
            jobs
            Divider()
            footer
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
        }
        .frame(minWidth: 520, minHeight: 440)
        .background {
            if isDropTargeted {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.accentColor, lineWidth: 3)
                    .padding(4)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            queue.enqueue(urls.compactMap(ImportInput.make(from:))) > 0
        } isTargeted: { isDropTargeted = $0 }
        .fileImporter(isPresented: $isFileImporterPresented, allowedContentTypes: [.image, .movie, .pdf, .item], allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { queue.enqueue(urls.compactMap(ImportInput.make(from:))) }
        }
        .task { queue.refreshCLIStatus() }
    }

    // MARK: Composer

    private var composer: some View {
        VStack(alignment: .leading, spacing: 10) {
            PlainTextEditor(text: $text, onSubmit: submit)
                .frame(height: 76)
                .background(.background, in: .rect(cornerRadius: 8))
                .overlay {
                    RoundedRectangle(cornerRadius: 8).strokeBorder(.separator)
                }
                .overlay(alignment: .topLeading) {
                    if text.isEmpty {
                        Text("Links oder Dateipfade einfügen, einer pro Zeile. Dateien und Links lassen sich auch hierher ziehen.")
                            .foregroundStyle(.tertiary)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 6)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }

            HStack {
                Button("Dateien wählen …") { isFileImporterPresented = true }
                Spacer()
                if !text.isEmpty {
                    Text(parsed.count == 1 ? "1 Eintrag erkannt" : "\(parsed.count) Einträge erkannt")
                        .font(.callout)
                        .foregroundStyle(parsed.isEmpty ? .orange : .secondary)
                }
                Button("Importieren", action: submit)
                .keyboardShortcut(.return, modifiers: .command)
                .buttonStyle(.borderedProminent)
                .disabled(parsed.isEmpty)
                .help("Importieren (⌘↩)")
            }
        }
    }

    private func submit() {
        let inputs = parsed
        guard !inputs.isEmpty else { return }
        queue.enqueue(inputs)
        text = ""
    }

    // MARK: Jobs

    @ViewBuilder
    private var jobs: some View {
        if queue.jobs.isEmpty {
            ContentUnavailableView {
                Label("Noch keine Importe", systemImage: "tray.and.arrow.down")
            } description: {
                Text("Jeder Link und jede Datei läuft als eigener Import über Claude Code mit dem Skill /inspiration. Der neue Eintrag erscheint in der Bibliothek, sobald er gespeichert ist.")
            }
            .frame(maxHeight: .infinity)
        } else {
            List {
                ForEach(queue.jobs.reversed()) { job in
                    ImportJobRow(job: job)
                }
            }
            .listStyle(.inset)
        }
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 8) {
            if queue.isCheckingCLI {
                ProgressView().controlSize(.small)
                Text("Prüft Claude Code …").foregroundStyle(.secondary)
            } else if let status = queue.authStatus {
                Image(systemName: status.isLoggedIn ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(status.isLoggedIn ? .green : .orange)
                Text(footerText(status))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .textSelection(.enabled)
            }
            Spacer()
            Button("Erneut prüfen") { queue.refreshCLIStatus() }
                .buttonStyle(.borderless)
            if queue.hasFinishedJobs {
                Button("Erledigte entfernen") { queue.removeFinished() }
            }
        }
        .font(.callout)
    }

    private func footerText(_ status: ClaudeCLI.AuthStatus) -> String {
        var parts: [String] = []
        if let version = queue.cliVersion { parts.append(version) }
        parts.append(status.message)
        if let ends = status.signInEnds { parts.append("Anmeldung läuft ab: \(ends)") }
        return parts.joined(separator: " · ")
    }
}

struct ImportJobRow: View {
    @Environment(ImportQueue.self) private var queue
    @Environment(Library.self) private var library
    let job: ImportJob
    @State private var isLogExpanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 10) {
                statusIcon
                    .frame(width: 18, height: 18)
                VStack(alignment: .leading, spacing: 2) {
                    Text(job.input.title)
                        .font(.headline)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    HStack(spacing: 6) {
                        Text(job.activity)
                            .lineLimit(2)
                        if case .running(let since) = job.status {
                            TimelineView(.periodic(from: since, by: 1)) { context in
                                Text("· \(Self.elapsed(from: since, to: context.date))")
                                    .monospacedDigit()
                            }
                        }
                    }
                    .font(.callout)
                    .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                actions
            }

            if case .failed(let message) = job.status, !job.log.contains(where: { $0.text == message }) {
                Text(message)
                    .font(.callout)
                    .foregroundStyle(.red)
                    .textSelection(.enabled)
            }

            Button {
                withAnimation(.snappy) { isLogExpanded.toggle() }
            } label: {
                Label(
                    isLogExpanded ? "Protokoll ausblenden" : "Protokoll zeigen (\(job.log.count))",
                    systemImage: isLogExpanded ? "chevron.down" : "chevron.right"
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)

            if isLogExpanded {
                ImportLogView(job: job)
            }
        }
        .padding(.vertical, 4)
        .contextMenu {
            Button("Eingabe kopieren") { Clipboard.copy(text: job.input.displayString) }
            Button("Protokoll kopieren") { Clipboard.copy(text: job.log.map(\.text).joined(separator: "\n")) }
            Button("Befehl zum Fortsetzen kopieren") { Clipboard.copy(text: job.resumeCommand) }
            if let report = job.report {
                Button("Bericht kopieren") { Clipboard.copy(text: report) }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(job.input.title), \(job.activity)")
    }

    @ViewBuilder
    private var statusIcon: some View {
        switch job.status {
        case .queued:
            Image(systemName: "clock").foregroundStyle(.secondary)
        case .running:
            ProgressView().controlSize(.small)
        case .succeeded:
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        case .failed:
            Image(systemName: "xmark.octagon.fill").foregroundStyle(.red)
        case .cancelled:
            Image(systemName: "stop.circle").foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var actions: some View {
        HStack(spacing: 6) {
            switch job.status {
            case .queued, .running:
                Button("Abbrechen") { queue.cancel(job) }
            case .succeeded:
                if let id = job.entryID, library.entry(id: id) != nil {
                    Button("Eintrag zeigen") { library.requestShow(entryID: id) }
                        .buttonStyle(.borderedProminent)
                }
                Button("Entfernen") { queue.remove(job) }
            case .failed, .cancelled:
                if job.entryFolder != nil {
                    Button("Ordner in den Papierkorb") { queue.trashIncompleteFolder(of: job) }
                        .help("Den unvollständigen Eintragsordner in den Papierkorb legen")
                }
                Button("Erneut versuchen") { queue.retry(job) }
                Button("Entfernen") { queue.remove(job) }
            }
        }
        .controlSize(.small)
    }

    private static func elapsed(from start: Date, to now: Date) -> String {
        Duration.seconds(max(now.timeIntervalSince(start), 0)).formatted(.time(pattern: .minuteSecond))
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
            .frame(height: 200)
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

/// Opens the import window; shows how many imports are running.
struct ImportToolbarButton: View {
    @Environment(ImportQueue.self) private var queue
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button {
            openWindow(id: ImportWindow.id)
        } label: {
            Label("Importieren", systemImage: queue.activeCount > 0 ? "arrow.down.circle.dotted" : "plus")
        }
        .badge(queue.activeCount)
        .help(queue.activeCount > 0 ? "\(queue.activeCount) Importe laufen (⌘N)" : "Links oder Dateien importieren (⌘N)")
    }
}
