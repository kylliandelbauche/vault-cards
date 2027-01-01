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
    @Environment(CardCreator.self) private var creator
    @State private var screen = Screen.review
    @State private var scope = ReviewScope()
    @State private var path: [Deck] = []
    @State private var composing: Composing?
    @State private var sorting = false
    @State private var followed: Followed?
    /// Page ouverte avant celle-ci.
    @State private var lastPath: [Deck] = []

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
        /// Avec l'IA : contenu gardé, attente ou erreur.
        var ai = false
        /// Tags déjà mis.
        var tags: [String] = []
    }

    /// Depuis un tag ouvert, la carte y va ; ailleurs, elle n'en a pas.
    private var openTags: [String] {
        if screen == .cards, case .tag(let name) = path.last { [name] } else { [] }
    }

    /// Choix de révision avant et après le dernier changement de tag : « Annuler » revient au premier.
    private struct Followed {
        let before: ReviewScope, after: ReviewScope
    }

    var body: some View {
        TabView(selection: Binding(get: { screen }, set: { next in
            if next == .create { composing = Composing(tags: openTags) } else { screen = next }
        })) {
            Tab("Réviser", systemImage: "rectangle.portrait.on.rectangle.portrait", value: Screen.review) {
                ReviewTab(scope: $scope, create: { composing = Composing(writing: true) }, wait: { composing = Composing(ai: true) })
            }
            Tab("Cartes", systemImage: "square.grid.2x2", value: Screen.cards) {
                ShelfTab(path: $path, sort: { sorting = true }) {
                    scope = $0
                    screen = .review
                }
            }
            // Bouton détaché du reste de la barre.
            Tab("Créer", systemImage: "plus", value: Screen.create, role: Self.apart) { Color.clear }
        }
        .tint(Strata.ink)
        .sheet(item: $composing) { request in
            ComposerSheet(writing: request.writing, ai: request.ai, tags: request.tags) { tags in
                notices.show("Carte ajoutée", action: ("Créer une autre", { composing = Composing(writing: true, tags: tags) }))
            } sort: {
                creator.destination = .sort
            } review: {
                composing = nil
                screen = .review
            }
        }
        .fullScreenCover(isPresented: $sorting) {
            SortView {
                scope = ReviewScope()
                screen = .review
            }
        }
        .onChange(of: creator.destination, initial: true) { _, next in
            guard let next else { return }
            creator.destination = nil
            open(next)
        }
        .onChange(of: path) { old, _ in lastPath = old }
        .onReceive(NotificationCenter.default.publisher(for: TagChange.notification)) { note in
            if let change = note.object as? TagChange { follow(change) }
        }
        .environment(\.tagBook, TagBook(storedTags.map(\.style)))
    }

    /// Une feuille se ferme avant que l'autre s'ouvre.
    private func open(_ next: CardCreator.Destination) {
        let wait = composing != nil || sorting
        switch next {
        case .form where composing != nil, .sort where sorting: return
        case .form: sorting = false
        case .sort: composing = nil
        }
        Task {
            if wait { try? await Task.sleep(for: .seconds(0.6)) }
            if next == .sort { sorting = true } else { composing = Composing(ai: true) }
        }
    }

    /// Le choix de révision et la page ouverte suivent un tag renommé, fusionné ou supprimé.
    private func follow(_ change: TagChange) {
        if change.undone {
            if let followed, scope == followed.after { scope = followed.before }
            followed = nil
            if let name = change.names.first, path == [.tag(name)], lastPath == [.tag(change.old)] { path = lastPath }
            return
        }
        var next = scope
        next.tags = Tags.removing(change.old, replacements: change.names, in: scope.tags)
        // Plus aucun tag choisi : tous les tags, dans une nouvelle session.
        if next.isAll && !scope.isAll { next = ReviewScope() }
        followed = Followed(before: scope, after: next)
        scope = next
    }
}
#endif
