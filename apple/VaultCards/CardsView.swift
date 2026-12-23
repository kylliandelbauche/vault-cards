import SwiftData
import SwiftUI
import VaultCardsCore

/// « Mes cartes » (MyCardsScreen de la PWA) : cartes vivantes, recherche sans accents ni casse, filtre par document
/// importé, « Étudier ces N cartes » quand un filtre est actif, création, modification et suppression douce.
struct CardsView: View {
    @Query(sort: \StoredCard.updatedAt, order: .reverse) private var cards: [StoredCard]
    @Query private var storedReviews: [StoredReview]
    @Environment(\.modelContext) private var context
    @Environment(SyncService.self) private var sync
    @Environment(Notices.self) private var notices
    @State private var search = ""
    @State private var document: String?
    @State private var editing: Editing?
    @State private var studying: Study?

    struct Study: Identifiable {
        let id = UUID()
        let items: [SessionItem]
        let reviews: [Review]
        let scope: Set<String>
    }

    enum Editing: Identifiable {
        case new
        case card(StoredCard)
        var id: String {
            switch self {
            case .new: return "new"
            case .card(let c): return c.id
            }
        }
    }

    private var index: MyCards.Index {
        let updated = Dictionary(cards.map { ($0.id, $0.updatedAt.millis) }, uniquingKeysWith: { a, _ in a })
        return MyCards.index(cards.map(\.card), updatedAt: { updated[$0.id] ?? 0 })
    }

    var body: some View {
        let index = self.index
        let shown = MyCards.filter(index.cards, query: search, document: document)
        let byId = Dictionary(cards.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let filtered = document != nil || !search.trimmingCharacters(in: .whitespaces).isEmpty
        return NavigationStack {
            Group {
                #if os(macOS)
                // Des blocs comme sur l'accueil. Une liste Mac n'a pas de bordure et se lit comme du texte.
                PageColumn {
                    if !index.documents.isEmpty { filters(index.documents) }
                    LazyVStack(spacing: Space.s) {
                        ForEach(shown, id: \.card.id) { item in
                            if let card = byId[item.card.id] {
                                row(card, item.card.displayTags)
                                    .buttonStyle(CardButtonStyle(padding: Space.m, radius: Radius.field))
                            }
                        }
                    }
                }
                #else
                List {
                    if !index.documents.isEmpty {
                        Section {
                            filters(index.documents)
                                .listRowInsets(EdgeInsets())
                                .listRowBackground(Color.clear)
                        }
                    }
                    ForEach(shown, id: \.card.id) { item in
                        if let card = byId[item.card.id] {
                            row(card, item.card.displayTags)
                                .buttonStyle(.plain)
                                .swipeActions {
                                    Button("Supprimer", role: .destructive) { delete(card) }
                                }
                        }
                    }
                }
                #endif
            }
            .overlay {
                if shown.isEmpty {
                    if filtered {
                        ContentUnavailableView("Aucun résultat", systemImage: "magnifyingglass",
                                               description: Text("Essaie un autre mot ou affiche tous les documents."))
                    } else {
                        ContentUnavailableView {
                            Label("Aucune carte", systemImage: "rectangle.stack")
                        } description: {
                            Text("Tes cartes apparaîtront ici. Tu pourras les chercher et les modifier.")
                        } actions: {
                            Button("Créer une carte", systemImage: "plus") { editing = .new }
                                .controlSize(.large)
                                .modifier(PrimaryStyle())
                        }
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                // Filtre actif (document ou recherche) : révision libre des cartes de la liste (#105 de la PWA).
                if filtered && !shown.isEmpty {
                    Button {
                        let picked = shown.map(\.card)
                        let reviews = storedReviews.compactMap(\.review)
                        studying = Study(items: freeQueue(picked, reviews, now: Date.now.millis), reviews: reviews,
                                         scope: Set(picked.map(\.id)))
                    } label: {
                        Text("Étudier \(shown.count == 1 ? "cette carte" : "ces \(shown.count) cartes")")
                            #if os(iOS)
                            .frame(maxWidth: .infinity, minHeight: 34)
                            #endif
                    }
                    .modifier(PrimaryStyle())
                    .controlSize(.large)
                    .padding()
                }
            }
            .searchable(text: $search, prompt: "Rechercher dans mes cartes")
            .navigationTitle("Mes cartes")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        editing = .new
                    } label: {
                        Label("Nouvelle carte", systemImage: "plus")
                    }
                }
            }
            .onChange(of: index.documents) { _, docs in
                if let document, !docs.contains(where: { $0.label == document }) { self.document = nil }
            }
            .sheet(item: $studying, onDismiss: { sync.soon(context) }) { s in
                ReviewSessionView(items: s.items, reviews: s.reviews, free: true, scope: s.scope)
            }
            .sheet(item: $editing) { e in
                switch e {
                case .new: CardEditor(card: nil)
                case .card(let c): CardEditor(card: c)
                }
            }
        }
    }

    private func filters(_ documents: [MyCards.Document]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Space.s) {
                chip("Tous", selected: document == nil) { document = nil }
                ForEach(documents, id: \.label) { doc in
                    chip("\(doc.label) · \(doc.count)", selected: document == doc.label) {
                        document = document == doc.label ? nil : doc.label
                    }
                    .accessibilityLabel("\(doc.label), \(doc.count) carte\(doc.count > 1 ? "s" : "")")
                }
            }
        }
    }

    private func row(_ card: StoredCard, _ tags: [String]) -> some View {
        Button {
            editing = .card(card)
        } label: {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(card.front).font(.headline).lineLimit(2)
                Text(card.back).foregroundStyle(.secondary).lineLimit(1)
                Text(tags.joined(separator: " · ")).font(.subheadline).foregroundStyle(.secondary)
            }
            .padding(.vertical, Space.xs)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .accessibilityHint("Modifier la carte")
        .contextMenu {
            Button("Modifier", systemImage: "pencil") { editing = .card(card) }
            Button("Supprimer", systemImage: "trash", role: .destructive) { delete(card) }
        }
    }

    private func chip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).lineLimit(1) }
            .buttonStyle(.bordered)
            .tint(selected ? .accentColor : .secondary)
            .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func delete(_ card: StoredCard) {
        CardActions.delete(card, as: "Carte supprimée", context, sync, notices)
    }
}
