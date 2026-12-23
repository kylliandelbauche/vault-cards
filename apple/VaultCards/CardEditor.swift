import SwiftData
import SwiftUI
import VaultCardsCore

/// Formulaire d'une carte. Trois champs obligatoires, chacun avec son titre, son aide et son erreur. « Enregistrer »
/// s'active quand tout est rempli ; la phrase du bas dit ce qui manque.
struct CardEditor: View {
    let card: StoredCard?

    @Environment(\.modelContext) private var context
    @Environment(SyncService.self) private var sync
    @Environment(Notices.self) private var notices
    @Environment(\.dismiss) private var dismiss
    @State private var front: String
    @State private var back: String
    @State private var tags: [String]
    /// Champs déjà quittés : une erreur n'apparaît pas avant que l'utilisateur ait eu le temps d'écrire.
    @State private var visited: Set<CardField> = []
    @State private var failure: String?
    @State private var pickingTags = false
    @State private var confirmingCancel = false
    @FocusState private var focus: CardField?

    init(card: StoredCard?) {
        self.card = card
        _front = State(initialValue: card?.front ?? "")
        _back = State(initialValue: card?.back ?? "")
        _tags = State(initialValue: card?.tags ?? [])
    }

    private var changed: Bool {
        front != (card?.front ?? "") || back != (card?.back ?? "") || tags != (card?.tags ?? [])
    }

    var body: some View {
        let missing = CardForm.missing(front: front, back: back, tags: tags)
        let error: (CardField) -> String? = { field in
            visited.contains(field) && missing.contains(field) ? CardForm.message(field) : nil
        }
        NavigationStack {
            PageColumn {
                FormField(title: "Question", hint: "Une seule idée par carte.", error: error(.front)) {
                    TextField("Question", text: $front, prompt: Text("Ex. : Quelle est la capitale du Japon ?"), axis: .vertical)
                        .lineLimit(2...6)
                        .accessibilityLabel("Question")
                        .focused($focus, equals: .front)
                        .fieldBox(focused: focus == .front, invalid: error(.front) != nil)
                }
                FormField(title: "Réponse", hint: "Courte, pour la retrouver de tête.", error: error(.back)) {
                    TextField("Réponse", text: $back, prompt: Text("Ex. : Tokyo"), axis: .vertical)
                        .lineLimit(4...12)
                        .accessibilityLabel("Réponse")
                        .focused($focus, equals: .back)
                        .fieldBox(focused: focus == .back, invalid: error(.back) != nil)
                }
                FormField(title: "Tags", hint: "1 à \(Tags.maxPerCard) tags. Le premier est le principal.", error: error(.tags)) {
                    HStack(spacing: Space.m) {
                        if tags.isEmpty {
                            Text("Aucun tag").foregroundStyle(.secondary)
                            Spacer(minLength: 0)
                        } else {
                            TagRow(tags: tags)
                        }
                        Button(tags.isEmpty ? "Ajouter des tags" : "Modifier les tags") { pickingTags = true }
                            .buttonStyle(.bordered)
                            .fixedSize()
                    }
                    .fieldBox(invalid: error(.tags) != nil)
                }
                if let failure {
                    Banner(kind: .error, text: failure)
                } else if let summary = CardForm.summary(missing) {
                    Text(summary).font(.callout).foregroundStyle(.secondary)
                }
                if let card {
                    Button("Supprimer la carte", systemImage: "trash", role: .destructive) {
                        CardActions.delete(card, as: "Carte supprimée", context, sync, notices)
                        dismiss()
                    }
                    .buttonStyle(.bordered)
                }
            }
            .navigationTitle(card == nil ? "Nouvelle carte" : "Modifier")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler") {
                        if changed { confirmingCancel = true } else { dismiss() }
                    }
                    .confirmationDialog("Abandonner les modifications ?", isPresented: $confirmingCancel,
                                        titleVisibility: .visible) {
                        Button("Abandonner", role: .destructive) { dismiss() }
                        Button("Continuer", role: .cancel) {}
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer", action: save).disabled(!missing.isEmpty || !changed)
                }
            }
            .sheet(isPresented: $pickingTags, onDismiss: { visited.insert(.tags) }) {
                TagPickerView(initial: tags) { tags = $0 }
            }
            .onChange(of: focus) { left, _ in
                if let left { visited.insert(left) }
            }
            .onAppear {
                if card == nil { focus = .front }
            }
        }
        .interactiveDismissDisabled(changed)
        #if os(macOS)
        .frame(width: 560, height: 580)
        #endif
    }

    private func save() {
        do {
            let names = try validateTags(tags)
            let front = front.trimmingCharacters(in: .whitespacesAndNewlines)
            let back = back.trimmingCharacters(in: .whitespacesAndNewlines)
            if let card {
                card.front = front
                card.back = back
                card.tags = names
                card.touch()
            } else {
                let now = Date.now
                context.insert(StoredCard(Card(id: UUID().uuidString.lowercased(), source: .manual, front: front, back: back,
                                               tags: names, createdAt: now.millis), updatedAt: now))
            }
            try context.save()
            sync.soon(context)
            notices.show(card == nil ? "Carte créée" : "Carte modifiée")
            dismiss()
        } catch {
            failure = error.localizedDescription
        }
    }
}
