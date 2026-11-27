import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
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
        .frame(width: 520)
        .fixedSize(horizontal: false, vertical: true)
        .fileImporter(isPresented: $isImporterPresented, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result { library.setRoot(url) }
        }
    }
}
