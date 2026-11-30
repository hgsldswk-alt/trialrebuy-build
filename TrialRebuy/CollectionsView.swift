import SwiftUI

struct CollectionsView: View {
    @EnvironmentObject private var model: LibraryModel
    @EnvironmentObject private var commerce: Commerce
    @State private var name = ""
    @State private var editing: UUID?

    var body: some View {
        Screen {
            Text(L.t("collections.intro")).font(.subheadline).foregroundStyle(Theme.muted)
            Label(L.t("collections.default"), systemImage: "square.stack")
                .frame(maxWidth: .infinity, alignment: .leading).padding(12).whiteCard()
            ForEach(model.library.collections) { collection in
                Button {
                    editing = collection.id
                    name = collection.name
                } label: {
                    Label(collection.name, systemImage: "square.stack")
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .padding(.horizontal, 12).whiteCard()
                }
                .buttonStyle(.plain)
            }
            TextField(L.t("collections.field"), text: $name)
                .padding(12).whiteCard().accessibilityIdentifier("collections.name")
            PrimaryButton(title: L.t(editing == nil ? "collections.add" : "action.save"),
                          symbol: editing == nil ? "plus" : "checkmark", id: "collections.save") { save() }
                .disabled(cleanName.isEmpty)
            if editing != nil {
                PrimaryButton(title: L.t("action.cancel"), symbol: "xmark", id: "collections.cancel", secondary: true) {
                    editing = nil
                    name = ""
                }
            }
            StorageNotice()
        }
        .navigationTitle(L.t("collections.title")).navigationBarTitleDisplayMode(.inline)
    }

    private var cleanName: String { String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(60)) }

    private func save() {
        let label = cleanName
        guard !label.isEmpty else { return }
        commerce.updateClock()
        if editing == nil && !commerce.hasPro {
            commerce.showingPaywall = true
            return
        }
        model.update { library in
            var collections = library.collections
            if let editing {
                guard let index = collections.firstIndex(where: { $0.id == editing }) else { return }
                collections[index].name = label
            } else {
                collections.append(ProductCollection(name: label))
            }
            library.savedCollections = collections
        }
        name = ""
        editing = nil
    }
}
