#if os(iOS)
import SwiftData
import SwiftUI
import VaultCardsCore

/// « Cartes » : une bande par tag, celles à revoir d'abord. La recherche porte sur toutes les cartes.
struct ShelfTab: View {
    let sort: () -> Void
    let review: (ReviewScope) -> Void

    @Query(sort: \StoredCard.updatedAt, order: .reverse) private var cards: [StoredCard]
    @Query private var reviews: [StoredReview]
    @Environment(\.tagBook) private var book
    @State private var query = ""
    @State private var creatingTag = false

    private var live: [StoredCard] {
        cards.filter { $0.deletedAt == nil && $0.status == CardStatus.active.rawValue }
    }

    var body: some View {
        let live = self.live
        let drafts = cards.filter { $0.deletedAt == nil && $0.status == CardStatus.draft.rawValue }.count
        let searching = !query.trimmingCharacters(in: .whitespaces).isEmpty
        NavigationStack {
            Group {
                if searching { results(live) } else { shelf(live) }
            }
            .background(Strata.shelf.ignoresSafeArea())
            .navigationTitle("Cartes")
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .automatic),
                        prompt: "Question, réponse, tag ou document")
            .toolbar {
                if drafts > 0 {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("\(drafts) à trier", action: sort)
                            .accessibilityLabel("\(drafts) carte\(drafts > 1 ? "s" : "") à trier")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Nouveau tag", systemImage: "plus") { creatingTag = true }.labelStyle(.iconOnly)
                }
            }
            .navigationDestination(for: Deck.self) { DeckView(deck: $0, review: review) }
            .sheet(isPresented: $creatingTag) { TagEditorSheet() }
        }
        .tint(.primary)
    }

    private func shelf(_ live: [StoredCard]) -> some View {
        let counts = tagCounts(live.map(\.card), reviews.compactMap(\.review), now: Date.now.millis)
        let tags = Tags.shelf(counts, styles: book.styles)
        let untagged = live.filter { $0.card.displayTags.isEmpty }.count
        return ScrollView {
            LazyVStack(spacing: -Strata.overlap) {
                ForEach(Array(tags.enumerated()), id: \.element.name) { index, tag in
                    NavigationLink(value: Deck.tag(tag.name)) {
                        Band(style: book.style(tag.name), name: tag.name, total: tag.total, today: tag.today)
                            .stratum(index, fill: book.style(tag.name).strata.band)
                    }
                    .buttonStyle(.plain)
                    .zIndex(-Double(index))
                }
                if untagged > 0 {
                    NavigationLink(value: Deck.untagged) {
                        Band(style: TagStyle(name: "?", color: TagColor.gray.rawValue), name: "Sans tag", total: untagged, today: 0)
                            .stratum(tags.count, fill: Strata(color: .gray).band)
                    }
                    .buttonStyle(.plain)
                    .zIndex(-Double(tags.count))
                }
            }
            .padding(.horizontal, Strata.gutter).padding(.top, Space.s).padding(.bottom, Space.xxl)
            .column()
            if tags.isEmpty && untagged == 0 {
                ContentUnavailableView("Aucun tag", systemImage: "tag",
                                       description: Text("Crée un tag avec +, ou ajoute une carte."))
            }
        }
    }

    private func results(_ live: [StoredCard]) -> some View {
        let index = MyCards.index(live.map(\.card))
        let found = MyCards.filter(index.cards, query: query, document: nil).map(\.card.id)
        let byId = Dictionary(live.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return CardList(cards: found.compactMap { byId[$0] }, empty: "Aucune carte pour cette recherche")
            .safeAreaInset(edge: .bottom) {
                if !found.isEmpty {
                    InkButton(title: found.count > 1 ? "Réviser ces \(found.count) cartes" : "Réviser cette carte") {
                        review(ReviewScope(ids: Set(found), free: true))
                    }
                    .padding(.horizontal, Strata.gutter).padding(.vertical, Space.s).column()
                }
            }
    }
}

/// Bande d'un tag. Elle grandit avec la taille du texte.
private struct Band: View {
    let style: TagStyle
    let name: String
    let total: Int
    let today: Int

    var body: some View {
        HStack(spacing: Space.m) {
            TagBadge(style: style, size: 54, onBand: true)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.headline).lineLimit(2).multilineTextAlignment(.leading)
                Text(total == 0 ? "Aucune carte" : "\(total) carte\(total > 1 ? "s" : "")").font(.subheadline)
            }
            Spacer(minLength: Space.s)
            if today > 0 {
                Text("\(today)").font(.title2.bold()).monospacedDigit()
                    .accessibilityLabel("\(today) à revoir")
            } else if total > 0 {
                Text("À jour").font(.subheadline.weight(.semibold))
            }
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 20).padding(.vertical, 21)
        .accessibilityElement(children: .combine)
    }
}

enum Deck: Hashable {
    case tag(String), untagged
}

/// Les cartes d'un tag, sur sa couleur.
struct DeckView: View {
    let deck: Deck
    let review: (ReviewScope) -> Void

    @Query(sort: \StoredCard.updatedAt, order: .reverse) private var cards: [StoredCard]
    @Query private var reviews: [StoredReview]
    @Environment(\.tagBook) private var book
    @Environment(\.dismiss) private var dismiss
    @State private var editing: TagStyle?

    private var name: String {
        if case .tag(let name) = deck { return name }
        return "Sans tag"
    }

    private var style: TagStyle {
        if case .tag(let name) = deck { return book.style(name) }
        return TagStyle(name: "Sans tag", color: TagColor.gray.rawValue)
    }

    var body: some View {
        let shown = cards.filter { card in
            guard card.deletedAt == nil, card.status == CardStatus.active.rawValue else { return false }
            if case .tag(let name) = deck { return card.card.hasTag(name) }
            return card.card.displayTags.isEmpty
        }
        let due = buildQueue(shown.map(\.card), reviews.compactMap(\.review), now: Date.now.millis).count
        CardList(cards: shown, empty: "Aucune carte dans ce tag")
            .background(style.strata.page.ignoresSafeArea())
            .navigationTitle(name)
            .toolbar {
                if case .tag = deck {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Modifier le tag", systemImage: "pencil") { editing = style }.labelStyle(.iconOnly)
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                if !shown.isEmpty {
                    InkButton(title: due == 0 ? "Tout est à jour, réviser quand même"
                              : due > 1 ? "Réviser \(due) cartes" : "Réviser 1 carte") {
                        if case .tag(let name) = deck {
                            review(ReviewScope(tags: [name], free: due == 0))
                        } else {
                            review(ReviewScope(ids: Set(shown.map(\.id)), free: due == 0))
                        }
                    }
                    .padding(.horizontal, Strata.gutter).padding(.vertical, Space.s).column()
                }
            }
            // Un tag renommé, fusionné ou supprimé n'a plus d'écran : retour à la liste.
            .sheet(item: $editing) { TagEditorSheet(editing: $0) { dismiss() } }
    }
}

extension TagStyle: @retroactive Identifiable {
    public var id: String { Tags.key(name) }
}

/// Liste de cartes : toucher pour modifier, glisser pour supprimer.
struct CardList: View {
    let cards: [StoredCard]
    let empty: String

    @Environment(\.modelContext) private var context
    @Environment(SyncService.self) private var sync
    @Environment(Notices.self) private var notices
    @State private var editing: StoredCard?

    var body: some View {
        List(cards) { card in
            Button { editing = card } label: {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(card.front).font(.headline).lineLimit(3)
                    Text(card.back).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20).padding(.vertical, Space.l)
                .background(Strata.top, in: RoundedRectangle(cornerRadius: 24))
                .contentShape(RoundedRectangle(cornerRadius: 24))
            }
            .buttonStyle(PressStyle())
            .accessibilityHint("Modifier la carte")
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 4, leading: Strata.gutter, bottom: 4, trailing: Strata.gutter))
            .swipeActions {
                Button("Supprimer", systemImage: "trash", role: .destructive) {
                    CardActions.delete(card, as: "Carte supprimée", context, sync, notices)
                }
                .tint(.red)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .overlay {
            if cards.isEmpty { ContentUnavailableView(empty, systemImage: "rectangle.stack") }
        }
        .sheet(item: $editing) { EditCardSheet(card: $0) }
    }
}
#endif
