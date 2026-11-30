import SwiftUI

/// The name prompt for new and renamed collections, and the delete confirmation.
struct CollectionPrompts: ViewModifier {
    @Bindable var browser: BrowserModel
    @State private var name = ""

    private var isPromptPresented: Binding<Bool> {
        Binding(get: { browser.collectionPrompt != nil }, set: { if !$0 { browser.collectionPrompt = nil } })
    }

    private var isDeletionPresented: Binding<Bool> {
        Binding(get: { browser.collectionPendingDeletion != nil }, set: { if !$0 { browser.collectionPendingDeletion = nil } })
    }

    func body(content: Content) -> some View {
        content
            .alert(promptTitle, isPresented: isPromptPresented, presenting: browser.collectionPrompt) { prompt in
                TextField("Name", text: $name)
                Button(prompt.isRename ? "Umbenennen" : "Anlegen") { commit(prompt) }
                    .keyboardShortcut(.defaultAction)
                Button("Abbrechen", role: .cancel) {}
            } message: { prompt in
                if case .create(let items) = prompt, !items.isEmpty {
                    Text(items.count == 1 ? "Der Eintrag kommt in die neue Collection." : "Die \(items.count) Einträge kommen in die neue Collection.")
                }
            }
            .onChange(of: browser.collectionPrompt) {
                if case .rename(let id) = browser.collectionPrompt {
                    name = browser.library.collections.collection(id: id)?.name ?? ""
                } else {
                    name = ""
                }
            }
            .confirmationDialog(
                "Collection „\(browser.collectionPendingDeletion?.name ?? "")“ löschen?",
                isPresented: isDeletionPresented,
                presenting: browser.collectionPendingDeletion
            ) { collection in
                Button("Löschen", role: .destructive) { browser.deleteCollection(collection) }
                Button("Abbrechen", role: .cancel) {}
            } message: { _ in
                Text("Die Einträge bleiben in der Bibliothek, nur die Collection und ihre Notizen werden entfernt.")
            }
    }

    private var promptTitle: String {
        browser.collectionPrompt?.isRename == true ? "Collection umbenennen" : "Neue Collection"
    }

    private func commit(_ prompt: BrowserModel.CollectionPrompt) {
        switch prompt {
        case .create(let items):
            browser.createCollection(named: name, items: items)
        case .rename(let id):
            browser.library.collections.rename(id, to: name)
        }
    }
}

extension BrowserModel.CollectionPrompt {
    var isRename: Bool {
        if case .rename = self { true } else { false }
    }
}

/// "Zu Collection hinzufügen" and, inside a collection, "Aus … entfernen".
struct CollectionMenuItems: View {
    let browser: BrowserModel
    let entries: [InspirationEntry]

    var body: some View {
        let ids = entries.map(\.id)
        let collections = browser.library.collections.collections
        Menu("Zu Collection hinzufügen") {
            ForEach(collections) { collection in
                let containsAll = ids.allSatisfy(collection.items.contains)
                Button {
                    browser.library.collections.add(ids, to: collection.id)
                } label: {
                    if containsAll {
                        Label(collection.name, systemImage: "checkmark")
                    } else {
                        Text(collection.name)
                    }
                }
                .disabled(containsAll)
            }
            if !collections.isEmpty { Divider() }
            Button("Neue Collection …") { browser.collectionPrompt = .create(items: ids) }
        }
        if let current = browser.currentCollection {
            Button("Aus „\(current.name)“ entfernen") {
                browser.library.collections.remove(ids, from: current.id)
                browser.selection.subtract(ids)
            }
        }
    }
}
