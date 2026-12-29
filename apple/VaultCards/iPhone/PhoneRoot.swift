#if os(iOS)
import SwiftData
import SwiftUI
import VaultCardsCore

/// Ce que l'onglet « Réviser » doit montrer. Chaque demande a son identité : relancer le même tag relance la session.
struct ReviewScope: Equatable {
    let id = UUID()
    var tags: [String] = []
    /// Cartes choisies par une recherche.
    var ids: Set<String>?
    /// Révision libre : toutes les cartes, même celles qui ne sont pas à revoir.
    var free = false
}

/// iPhone : deux onglets, « Réviser » et « Cartes ». « Créer » ouvre une feuille sans quitter l'onglet.
struct PhoneRoot: View {
    enum Screen: Hashable { case review, cards, create }

    @Query private var storedTags: [StoredTag]
    @State private var screen = Screen.review
    @State private var scope = ReviewScope()
    @State private var creating = false
    @State private var sorting = false

    var body: some View {
        TabView(selection: Binding(get: { screen }, set: { next in
            if next == .create { creating = true } else { screen = next }
        })) {
            Tab("Réviser", systemImage: "rectangle.portrait.on.rectangle.portrait", value: Screen.review) {
                ReviewTab(scope: $scope, create: { creating = true })
            }
            Tab("Cartes", systemImage: "square.grid.2x2", value: Screen.cards) {
                ShelfTab(sort: { sorting = true }) {
                    scope = $0
                    screen = .review
                }
            }
            Tab("Créer", systemImage: "plus", value: Screen.create) { Color.clear }
        }
        .tint(Strata.ink)
        .sheet(isPresented: $creating) {
            ComposerSheet {
                // La feuille se ferme avant l'ouverture du tri.
                creating = false
                Task {
                    try? await Task.sleep(for: .seconds(0.5))
                    sorting = true
                }
            }
        }
        .fullScreenCover(isPresented: $sorting) { SortView() }
        .modifier(NoticeOverlay())
        .environment(\.tagBook, TagBook(storedTags.map(\.style)))
    }
}
#endif
