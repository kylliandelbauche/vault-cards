#if os(iOS)
import SwiftData
import SwiftUI
import VaultCardsCore

/// Ce que l'onglet « Réviser » doit montrer. Chaque demande a son identité : relancer le même tag relance la session.
struct ReviewScope: Equatable {
    let id = UUID()
    var tags: [String] = []
    /// Les cartes sans tag.
    var untagged = false
    /// Révision libre : toutes les cartes, même celles qui ne sont pas à revoir.
    var free = false

    var isAll: Bool { tags.isEmpty && !untagged }

    var title: String {
        switch tags.count + (untagged ? 1 : 0) {
        case 0: "Tous les tags"
        case 1: tags.first ?? TagStyle.untagged.name
        case let count: "\(count) tags"
        }
    }

    func cards(in all: [Card]) -> [Card] { inScope(all, tags: tags, untagged: untagged) }
}

/// iPhone : deux onglets, « Réviser » et « Cartes ». « + », à part de la barre, ouvre une feuille sans quitter l'onglet.
struct PhoneRoot: View {
    enum Screen: Hashable { case review, cards, create }

    @Query private var storedTags: [StoredTag]
    @Environment(Notices.self) private var notices
    @State private var screen = Screen.review
    @State private var scope = ReviewScope()
    @State private var composing: Composing?
    @State private var sorting = false

    private static var apart: TabRole {
        #if compiler(>=6.4)
        if #available(iOS 27, *) { return .prominent }
        #endif
        return .search
    }

    private struct Composing: Identifiable {
        let id = UUID()
        /// À la main, clavier ouvert.
        var writing = false
    }

    var body: some View {
        TabView(selection: Binding(get: { screen }, set: { next in
            if next == .create { composing = Composing() } else { screen = next }
        })) {
            Tab("Réviser", systemImage: "rectangle.portrait.on.rectangle.portrait", value: Screen.review) {
                ReviewTab(scope: $scope, create: { composing = Composing(writing: true) })
            }
            Tab("Cartes", systemImage: "square.grid.2x2", value: Screen.cards) {
                ShelfTab(sort: { sorting = true }) {
                    scope = $0
                    screen = .review
                }
            }
            // Bouton détaché du reste de la barre.
            Tab("Créer", systemImage: "plus", value: Screen.create, role: Self.apart) { Color.clear }
        }
        .tint(Strata.ink)
        .sheet(item: $composing) { request in
            ComposerSheet(writing: request.writing) {
                notices.show("Carte ajoutée", action: ("Créer une autre", { composing = Composing(writing: true) }))
            } sort: {
                // La feuille se ferme avant l'ouverture du tri.
                composing = nil
                Task {
                    try? await Task.sleep(for: .seconds(0.5))
                    sorting = true
                }
            }
        }
        .fullScreenCover(isPresented: $sorting) { SortView() }
        .environment(\.tagBook, TagBook(storedTags.map(\.style)))
    }
}
#endif
