#if os(iOS)
import SwiftData
import SwiftUI
import VaultCardsCore

/// « Cartes » : une bande par tag, celles à revoir d'abord. La recherche trouve les tags et les cartes.
struct ShelfTab: View {
    /// Tag ouvert : « + » y ajoute ses cartes.
    @Binding var path: [Deck]
    let sort: () -> Void
    let review: (ReviewScope) -> Void

    @Query private var cards: [StoredCard]
    @Query private var reviews: [StoredReview]
    @Environment(\.tagBook) private var book
    @State private var searching = false
    @State private var query = ""

    var body: some View {
        NavigationStack(path: $path) {
            VStack(spacing: 0) {
                header
                shelf
            }
            .overlay(alignment: .bottom) { NoticeBubble() }
            .background(Strata.shelf.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .navigationTitle("Cartes")
            .navigationDestination(for: Deck.self) { deck in
                DeckView(deck: deck, show: { path = $0.map { [$0] } ?? [] }, review: review)
            }
        }
        .tint(.primary)
    }

    private var header: some View {
        let drafts = cards.filter { $0.deletedAt == nil && $0.status == CardStatus.draft.rawValue }.count
        return HStack(spacing: Space.s) {
            if searching {
                SearchBar(prompt: "Chercher un tag ou une carte", query: $query, shown: $searching)
            } else {
                Text("Cartes").font(.largeTitle.bold()).lineLimit(1).minimumScaleFactor(0.6)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: Space.xs)
                RoundButton("Chercher", "magnifyingglass") { searching = true }
                if drafts > 0 {
                    Button(action: sort) {
                        Text("\(drafts) à trier").font(.subheadline.weight(.semibold)).lineLimit(1)
                            .padding(.horizontal, Space.l).frame(minHeight: 44).floating(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(cardCount(drafts)) à trier")
                }
            }
        }
        // La hauteur du champ de recherche : l'ouvrir ne déplace pas la liste.
        .frame(minHeight: 48)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .padding(.leading, searching ? Strata.gutter : 20).padding(.trailing, Strata.gutter).padding(.top, Space.xs)
        .column()
    }

    @ViewBuilder private var shelf: some View {
        let live = cards.filter { $0.deletedAt == nil && $0.status == CardStatus.active.rawValue }
        let all = live.map(\.card), history = reviews.compactMap(\.review), now = Date.now.millis
        let tags = Tags.shelf(tagCounts(all, history, now: now), styles: book.styles).filter { Tags.matches($0.name, query) }
        let untagged = query.isEmpty ? all.filter { $0.displayTags.isEmpty } : []
        let found = query.isEmpty ? [] : MyCards.filter(MyCards.index(all).cards, query: query, document: nil).map(\.card.id)
        // Un seul titre pour tous les nombres. Il reste en place, les bandes s'effacent dessous.
        if !tags.isEmpty || !untagged.isEmpty {
            Text("À réviser").font(.footnote.weight(.semibold)).foregroundStyle(Strata.muted)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.trailing, Strata.gutter + 24).padding(.top, Space.m)
                .column()
                // Chaque bande le dit déjà avec son nombre.
                .accessibilityHidden(true)
        }
        ScrollView {
            VStack(spacing: Space.m) {
                if !untagged.isEmpty {
                    NavigationLink(value: Deck.untagged) {
                        Band(style: .untagged, look: .deep, total: untagged.count,
                             today: buildQueue(untagged, history, now: now).count)
                            .stratum(0, fill: Strata.top)
                    }
                    .buttonStyle(.plain)
                }
                LazyVStack(spacing: -Strata.overlap) {
                    ForEach(Array(tags.enumerated()), id: \.element.name) { index, tag in
                        let style = book.style(tag.name)
                        NavigationLink(value: Deck.tag(tag.name)) {
                            Band(style: style, look: .onBand, total: tag.total, today: tag.today)
                                .stratum(index, fill: style.strata.band)
                        }
                        .buttonStyle(.plain)
                        .zIndex(-Double(index))
                    }
                }
                if !found.isEmpty {
                    let byId = Dictionary(live.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
                    RowGroup { CardRows(cards: found.compactMap { byId[$0] }, query: query) }
                }
                if tags.isEmpty && untagged.isEmpty && found.isEmpty { empty }
            }
            .padding(.horizontal, Strata.gutter).padding(.top, Space.s).padding(.bottom, Space.xxl)
            .column()
        }
        .scrollDismissesKeyboard(.immediately)
        .faded(start: 62)
        .ignoresSafeArea(.container, edges: .bottom)
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(searching ? "Aucune carte trouvée" : "Aucune carte").font(.headline)
            Text(searching ? "Essaie avec un seul mot." : "Crée ta première carte avec +, en bas.").font(.subheadline)
        }
        .padding(20)
        .stratum(0, fill: Strata.top)
        .accessibilityElement(children: .combine)
    }
}

/// Recherche à la place de l'en-tête : le clavier s'ouvre tout de suite, ✕ la ferme.
struct SearchBar: View {
    let prompt: String
    @Binding var query: String
    @Binding var shown: Bool
    @FocusState private var typing: Bool

    var body: some View {
        HStack(spacing: Space.s) {
            SearchField(prompt: prompt, query: $query, focus: $typing)
            RoundButton("Fermer la recherche", "xmark") {
                query = ""
                shown = false
            }
        }
        .onAppear { typing = true }
    }
}

/// Bande d'un tag : 72 points visibles, davantage si le texte est grand.
private struct Band: View {
    let style: TagStyle
    let look: TagBadge.Look
    let total: Int
    let today: Int

    var body: some View {
        HStack(spacing: 14) {
            TagBadge(style: style, size: 44, look: look)
            VStack(alignment: .leading, spacing: 2) {
                Text(style.name).font(.headline.bold()).lineLimit(2).multilineTextAlignment(.leading)
                Text(total == 0 ? "Aucune carte" : cardCount(total)).font(.subheadline)
            }
            Spacer(minLength: Space.s)
            if today > 0 {
                Text("\(today)").font(.title2.bold()).monospacedDigit().accessibilityLabel("\(today) à réviser")
            } else if total > 0 {
                Text("À jour").font(.subheadline.weight(.semibold))
            }
        }
        .foregroundStyle(.primary)
        .padding(.leading, 20).padding(.trailing, 24).padding(.vertical, Space.s)
        .frame(minHeight: 72)
        .accessibilityElement(children: .combine)
    }
}

/// Lignes de cartes : question sur 2 lignes, réponse sur 1. Toucher modifie, un appui long propose de supprimer.
struct CardRows: View {
    let cards: [StoredCard]
    var query = ""

    @Environment(\.modelContext) private var context
    @Environment(SyncService.self) private var sync
    @Environment(Notices.self) private var notices
    @State private var editing: StoredCard?

    var body: some View {
        ForEach(cards) { card in
            Button { editing = card } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text(highlighted(card.front, query)).font(.headline).lineLimit(2)
                    Text(highlighted(Found.excerpt(card.back, query: query), query)).font(.subheadline)
                        .foregroundStyle(Strata.muted).lineLimit(1)
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, Space.m)
                .overlay(alignment: .bottom) { if card.id != cards.last?.id { Divider() } }
                .padding(.horizontal, 24)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            .accessibilityHint("Modifier la carte")
            .contextMenu {
                Button("Modifier", systemImage: "pencil") { editing = card }
                Button("Supprimer", systemImage: "trash", role: .destructive) {
                    CardActions.delete(card, as: "Carte supprimée", context, sync, notices)
                }
            }
        }
        .sheet(item: $editing) { EditCardSheet(card: $0) }
    }
}
#endif
