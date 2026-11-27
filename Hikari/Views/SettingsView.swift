import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    var body: some View {
        TabView {
            Tab("Allgemein", systemImage: "gearshape") {
                GeneralSettingsView()
            }
            Tab("Import", systemImage: "tray.and.arrow.down") {
                ImportSettingsView()
            }
        }
        .frame(width: 560)
    }
}

private struct GeneralSettingsView: View {
    @Environment(Library.self) private var library
    @State private var isImporterPresented = false
    @AppStorage("appearance") private var appearance = AppAppearance.system

    var body: some View {
        Form {
            Section {
                LabeledContent("Bibliotheksordner") {
                    VStack(alignment: .trailing, spacing: 6) {
                        Text(library.rootURL.path(percentEncoded: false))
                            .textSelection(.enabled)
                            .truncationMode(.middle)
                            .lineLimit(1)
                        HStack {
                            Button("Standard") {
                                library.setRoot(URL(filePath: (Library.defaultRootPath as NSString).expandingTildeInPath, directoryHint: .isDirectory))
                            }
                            Button("Wählen …") { isImporterPresented = true }
                        }
                    }
                }
            } footer: {
                Text("Hikari liest jeden Unterordner im Format JJJJ-MM-TT_HH-MM-SS als Eintrag und aktualisiert die Ansicht, sobald sich darin etwas ändert.")
                    .foregroundStyle(.secondary)
            }

            Section {
                Picker("Erscheinungsbild", selection: $appearance) {
                    ForEach(AppAppearance.allCases) { option in
                        Text(option.title).tag(option)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
        .fileImporter(isPresented: $isImporterPresented, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result { library.setRoot(url) }
        }
    }
}

private struct ImportSettingsView: View {
    @Environment(ImportQueue.self) private var queue
    @AppStorage(ImportQueue.executableDefaultsKey) private var executablePath = ""
    @AppStorage(ImportQueue.modelDefaultsKey) private var model = ImportModel.standard
    @AppStorage(ImportQueue.permissionDefaultsKey) private var permissionMode = ImportPermissionMode.allowlist
    @AppStorage(ImportQueue.concurrencyDefaultsKey) private var concurrency = 1

    var body: some View {
        Form {
            Section {
                LabeledContent("Programm") {
                    VStack(alignment: .trailing, spacing: 4) {
                        TextField(
                            "Claude-Programm",
                            text: $executablePath,
                            prompt: Text(ImportQueue.detectedExecutable?.path(percentEncoded: false) ?? "nicht gefunden")
                        )
                        .labelsHidden()
                        .multilineTextAlignment(.trailing)
                        .onSubmit { queue.refreshCLIStatus() }
                        if let status = queue.authStatus {
                            Label(status.message, systemImage: status.isLoggedIn ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                                .font(.caption)
                                .foregroundStyle(status.isLoggedIn ? .secondary : Color.orange)
                        }
                        if let version = queue.cliVersion {
                            Text(version)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        if let expires = queue.authStatus?.expiresAt {
                            Text("Anmeldung gültig bis \(expires.formatted(date: .abbreviated, time: .shortened))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                Picker("Modell", selection: $model) {
                    ForEach(ImportModel.allCases) { option in
                        Text(option.title).tag(option)
                    }
                }
                Stepper(value: $concurrency, in: 1...3) {
                    LabeledContent("Gleichzeitige Importe", value: "\(concurrency)")
                }
            } header: {
                Text("Claude Code")
            } footer: {
                Text("Hikari startet für jeden Import „claude -p /inspiration …“ mit deinem Claude-Abo. API-Schlüssel aus der Umgebung werden dabei entfernt. Website-Erfassungen dauern mehrere Minuten; mehr als ein Import gleichzeitig belastet die Nutzungslimits schneller.")
                    .foregroundStyle(.secondary)
            }

            Section {
                Picker("Berechtigungen", selection: $permissionMode) {
                    ForEach(ImportPermissionMode.allCases) { option in
                        Text(option.title).tag(option)
                    }
                }
                .pickerStyle(.radioGroup)
            } footer: {
                Text(permissionMode.explanation)
                    .foregroundStyle(.secondary)
            }

            Section {
                LabeledContent("Skill") {
                    Text(ClaudeCLI.isSkillInstalled ? "~/.claude/skills/inspiration" : "nicht installiert")
                        .foregroundStyle(ClaudeCLI.isSkillInstalled ? .secondary : Color.orange)
                }
                LabeledContent("Arbeitsordner") {
                    Button(ImportQueue.workspace.path(percentEncoded: false)) {
                        NSWorkspace.shared.activateFileViewerSelecting([ImportQueue.workspace])
                    }
                    .buttonStyle(.link)
                    .lineLimit(1)
                    .truncationMode(.middle)
                }
            }
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
        .task { queue.refreshCLIStatus() }
        .onChange(of: executablePath) { queue.refreshCLIStatus() }
    }
}
