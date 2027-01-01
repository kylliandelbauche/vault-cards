#if os(iOS)
import SwiftData
import SwiftUI
import VaultCardsCore

/// « Réviser » : la file du jour, une carte à la fois (`ReviewCard`), puis l'écran de fin.
///
/// « 3 sur 23 » compte les cartes sorties de la file. Une carte notée « À revoir » y reste et n'avance pas ce compte : la
/// session peut donc donner plus de notes que de cartes.
struct ReviewTab: View {
    @Binding var scope: ReviewScope
    let create: () -> Void
    /// Revenir à l'écran d'attente.
    let wait: () -> Void

    @Environment(CardCreator.self) private var creator
    @Environment(\.modelContext) private var context
    @Environment(SyncService.self) private var sync
    @Environment(Notices.self) private var notices
    @Environment(\.tagBook) private var book
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Query private var cards: [StoredCard]
    @Query private var reviews: [StoredReview]

    /// La carte affichée est la première.
    @State private var queue: [SessionItem] = []
    /// Cartes sorties de la file.
    @State private var finished = 0
    /// Carte rendue par « Annuler » : elle revient avec sa réponse ouverte.
    @State private var reopened: String?
    @State private var hand = Hand()
    /// Cartes notées qui finissent de sortir de l'écran.
    @State private var gone: [SessionItem] = []
    @State private var tally = SessionTally()
    /// Cartes notées « À revoir » dans cette session : elles restent en file avant leur échéance.
    @State private var lapsed: Set<String> = []
    @State private var undo: Undo?
    @State private var started = false
    @State private var next: Millis?
    /// Cartes à revoir dans les tags qui ne sont pas choisis.
    @State private var others = 0

    @State private var choosingTags = false
    @State private var showingSettings = false
    @State private var editing: StoredCard?
    @State private var tagging: StoredCard?
    @State private var viewing: Deck?
    @State private var confirmingDelete = false

    private struct Undo {
        let review: String
        let queue: [SessionItem]
        let finished: Int
        let tally: SessionTally
        let lapsed: Set<String>
    }

    private struct Change: Equatable {
        let cards: [Date]
        let reviews: Int
    }

    private var hasCards: Bool { cards.contains { $0.deletedAt == nil && $0.status == CardStatus.active.rawValue } }

    private var strata: Strata {
        queue.first.map { book.strata($0.card.displayTags) } ?? Strata(TagTint(hasCards ? .green : .blue))
    }

    var body: some View {
        ZStack {
            strata.page.ignoresSafeArea().animation(.smooth(duration: 0.4), value: strata)
            VStack(spacing: Space.l) {
                // Au-dessus : une carte notée passe derrière les boutons.
                header.zIndex(1)
                ZStack {
                    if queue.isEmpty, started { ending }
                    VStack(spacing: Space.m) {
                        ZStack {
                            ForEach(pile, id: \.key) { card(key: $0.key, $0.item, $0.role) }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .overlay(alignment: .bottom) { if !queue.isEmpty { BottomMessages() } }
                        // Au-dessus aussi : une carte notée passe derrière ces boutons.
                        if let item = queue.first { RatingBar(item: item, hand: hand).zIndex(1) } else { Color.clear.frame(height: 70) }
                    }
                    .allowsHitTesting(!queue.isEmpty)
                }
            }
        }
        .onAppear { if !started { start() } }
        .onDisappear(perform: release)
        .onChange(of: scope.id) { start() }
        .onChange(of: Change(cards: cards.map(\.updatedAt), reviews: reviews.count)) { refresh() }
        .onChange(of: phase) { _, now in
            if now == .active { refresh() }
            if now == .background { release() }
        }
        .onReceive(NotificationCenter.default.publisher(for: TagChange.notification)) { note in
            // Un renommage annulé depuis la page ouverte par-dessus la révision.
            if let change = note.object as? TagChange, change.undone, let name = change.names.first, viewing == .tag(name) {
                viewing = .tag(change.old)
            }
        }
        // « Moyen » revient après quelques minutes : la carte réapparaît sans rouvrir l'app.
        .task(id: queue.isEmpty) {
            while queue.isEmpty, !Task.isCancelled {
                try? await Task.sleep(for: .seconds(20))
                if !Task.isCancelled { refresh() }
            }
        }
        .sheet(isPresented: $choosingTags) { ReviewTagsSheet(current: scope) { scope = $0 } }
        .sheet(isPresented: $showingSettings) { SettingsSheet() }
        .sheet(item: $editing) { EditCardSheet(card: $0) }
        .sheet(item: $tagging) { card in
            CardTagsSheet(tags: Binding(get: { card.tags }, set: { CardActions.set($0, on: [card], context, sync) }))
        }
        .sheet(item: $viewing) { deck in
            NavigationStack {
                DeckView(deck: deck, close: { viewing = nil }, show: { viewing = $0 }) {
                    viewing = nil
                    scope = $0
                }
            }
            .tint(.primary)
        }
        .alert("Supprimer cette carte ?", isPresented: $confirmingDelete) {
            Button("Annuler", role: .cancel) {}
            Button("Supprimer", role: .destructive) {
                if let card = queue.first.flatMap({ stored($0.card.id) }) {
                    CardActions.delete(card, as: "Carte supprimée", context, sync, notices)
                }
            }
        } message: {
            Text("Son historique de révision est gardé.")
        }
    }

    // MARK: Cartes

    private struct Placed {
        let item: SessionItem
        let role: CardRole
        var key: String { ReviewTab.key(item) }
    }

    private static func key(_ item: SessionItem) -> String { "\(item.card.id)-\(item.state.reps)" }

    /// De dessous à dessus : la suivante, celle du moment, celles qui partent.
    private var pile: [Placed] {
        queue.prefix(2).enumerated().map { Placed(item: $1, role: $0 == 0 ? .front : .next) }.reversed()
            + gone.map { Placed(item: $0, role: .gone) }
    }

    private func card(key: String, _ item: SessionItem, _ role: CardRole) -> some View {
        ReviewCard(item: item, role: role, hand: hand, opened: role == .front && reopened == item.card.id) {
            scope = ReviewScope(tags: [$0])
        } browse: {
            viewing = .tag($0)
        } addTag: {
            tagging = stored(item.card.id)
        } edit: {
            editing = stored(item.card.id)
        } delete: {
            confirmingDelete = true
        } rate: {
            record(item, $0)
        }
        .transition(.identity)
        .zIndex(role == .next ? 1 : role == .front ? 2 : 3)
    }

    @ViewBuilder private var ending: some View {
        if hasCards {
            ReviewEnd(scope: scope, tally: tally, next: next, others: others) {
                var again = ReviewScope(tags: scope.tags, untagged: scope.untagged)
                again.free = true
                scope = again
            } choose: {
                choosingTags = true
            }
            .transition(tally.total > 0 && !reduceMotion ? .identity : .opacity)
        } else {
            Welcome(create: create, restore: sync.folderName == nil ? { showingSettings = true } : nil)
        }
    }

    // MARK: En-tête

    private var header: some View {
        HStack(spacing: Space.s) {
            if creator.working {
                Button(action: wait) {
                    HStack(spacing: Space.s) {
                        WaitRing(size: 18, line: 2.5, color: .primary, track: .primary.opacity(0.2))
                        Text("Création…").font(.headline).lineLimit(1).fixedSize()
                    }
                    .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .accessibilityHint("Revenir à l'attente")
            } else if !queue.isEmpty {
                Text("\(finished + 1) sur \(finished + queue.count)")
                    .font(.headline).monospacedDigit().lineLimit(1).fixedSize()
                    .contentTransition(.numericText())
                    .accessibilityLabel("Carte \(finished + 1) sur \(finished + queue.count)")
            }
            Spacer(minLength: Space.xs)
            if undo != nil {
                RoundButton("Annuler la dernière note", "arrow.uturn.backward", action: takeBack)
                    .transition(.scale.combined(with: .opacity))
            }
            if hasCards {
                Button { choosingTags = true } label: {
                    HStack(spacing: 6) {
                        Text(scope.title).lineLimit(1).truncationMode(.tail)
                        Image(systemName: "chevron.down").font(.caption2.weight(.bold))
                    }
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, Space.l).frame(minHeight: 44)
                    .floating(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Tags à réviser : \(scope.title)")
            }
            RoundButton("Réglages", "gearshape") { showingSettings = true }
                .overlay(alignment: .topTrailing) {
                    if sync.error != nil || sync.needsUpdate {
                        Circle().fill(.red).frame(width: 12, height: 12).accessibilityLabel("Problème de synchro")
                    }
                }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .padding(.leading, 20).padding(.trailing, Strata.gutter).padding(.top, Space.xs)
        .column()
    }

    // MARK: Notes

    private func record(_ item: SessionItem, _ rating: Rating) {
        guard queue.first?.card.id == item.card.id else { return }
        let review = Review(id: UUID().uuidString.lowercased(), cardId: item.card.id, rating: rating,
                            reviewedAt: Date.now.millis, free: scope.free)
        let before = Undo(review: review.id, queue: queue, finished: finished, tally: tally, lapsed: lapsed)
        sync.heldReview = review.id
        context.insert(StoredReview(review))
        try? context.save()
        let history = allReviews().filter { $0.cardId == item.card.id }
        let after = afterRating(queue, rating: rating, cardHistory: history)
        if after.contains(where: { $0.card.id == item.card.id }) {
            lapsed.insert(item.card.id)
        } else {
            lapsed.remove(item.card.id)
        }
        tally.add(rating)
        reopened = nil
        hand.pull = 0
        if !reduceMotion {
            let key = Self.key(item)
            gone.append(item)
            Task {
                try? await Task.sleep(for: .seconds(0.7))
                gone.removeAll { Self.key($0) == key }
            }
        }
        withAnimation(.smooth) {
            // Avec la file : sinon « 2 sur 11 » s'affiche un instant avant « 2 sur 10 ».
            finished += queue.count - after.count
            queue = after
            undo = before
        }
        updateNext()
    }

    /// Annule la dernière note tant qu'elle n'est pas dans le journal de synchro.
    private func takeBack() {
        guard let undo else { return }
        let id = undo.review
        if let review = try? context.fetch(FetchDescriptor<StoredReview>(predicate: #Predicate { $0.id == id })).first,
           !review.journaled {
            context.delete(review)
            try? context.save()
            // Elle revient d'où elle est, même encore en route.
            gone = []
            withAnimation(.smooth) {
                queue = undo.queue
                finished = undo.finished
                reopened = undo.queue.first?.card.id
                tally = undo.tally
                lapsed = undo.lapsed
            }
        }
        release()
    }

    /// La dernière note ne s'annule plus : elle peut partir à la synchro.
    private func release() {
        guard undo != nil else { return }
        withAnimation(.smooth) { undo = nil }
        sync.heldReview = nil
        sync.soon(context)
    }

    // MARK: File

    private func allReviews() -> [Review] {
        ((try? context.fetch(FetchDescriptor<StoredReview>())) ?? []).compactMap(\.review)
    }

    /// Cartes du choix en cours, avec leur dernier contenu enregistré.
    private func scoped() -> [Card] {
        let all = ((try? context.fetch(FetchDescriptor<StoredCard>())) ?? []).map(\.card)
        return scope.cards(in: all)
    }

    private func start() {
        release()
        let cards = scoped(), history = allReviews(), now = Date.now.millis
        queue = scope.free ? freeQueue(cards, history, now: now) : buildQueue(cards, history, now: now)
        finished = 0
        reopened = nil
        gone = []
        hand.pull = 0
        tally = SessionTally()
        lapsed = []
        started = true
        updateNext()
    }

    /// Une synchro, une modification ou une échéance change la file sans interrompre la carte affichée.
    private func refresh() {
        guard started else { return }
        let cards = scoped(), history = allReviews()
        let due = scope.free ? [] : buildQueue(cards, history, now: Date.now.millis)
        var keep = scope.free ? Set(queue.map(\.card.id)) : lapsed
        if let shown = queue.first { keep.insert(shown.card.id) }
        let after = refreshed(queue, with: due, cards: cards, history, keep: keep)
        if after != queue { withAnimation(.smooth) { queue = after } }
        updateNext()
    }

    private func updateNext() {
        guard queue.isEmpty else { return }
        let all = ((try? context.fetch(FetchDescriptor<StoredCard>())) ?? []).map(\.card), history = allReviews()
        next = nextDue(scope.cards(in: all), history, now: Date.now.millis)
        others = scope.isAll ? 0 : buildQueue(all, history, now: Date.now.millis).count
    }

    private func stored(_ id: String) -> StoredCard? { cards.first { $0.id == id } }
}
#endif
