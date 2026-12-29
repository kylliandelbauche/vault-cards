#if os(iOS)
import SwiftData
import SwiftUI
import VaultCardsCore

/// « Réviser » : la question, puis la réponse, une couche par paragraphe. On note avec les trois boutons ou en
/// glissant la carte.
struct ReviewTab: View {
    @Binding var scope: ReviewScope
    let create: () -> Void

    @Environment(\.modelContext) private var context
    @Environment(SyncService.self) private var sync
    @Environment(Notices.self) private var notices
    @Environment(\.tagBook) private var book
    @Environment(\.scenePhase) private var phase
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Query private var cards: [StoredCard]
    @Query private var reviews: [StoredReview]

    /// La carte affichée est la première.
    @State private var queue: [SessionItem] = []
    /// Cartes sorties de la file.
    @State private var finished = 0
    /// Parties de la réponse ouvertes. 0 : la question seule.
    @State private var opened = 0
    @State private var tally = SessionTally()
    /// Cartes notées « À revoir » dans cette session : elles restent en file avant leur échéance.
    @State private var lapsed: Set<String> = []
    @State private var undo: Undo?
    @State private var started = false
    @State private var next: Millis?

    @State private var drag: CGSize = .zero
    @State private var axis: Axis?
    @State private var leaving = false
    @State private var fits = true
    @State private var scrolled = false
    @GestureState private var touching = false

    @State private var choosingTags = false
    @State private var showingSettings = false
    @State private var editing: StoredCard?
    @State private var confirmingDelete = false

    private struct Undo {
        let review: String
        let queue: [SessionItem]
        let finished: Int
        let opened: Int
        let tally: SessionTally
        let lapsed: Set<String>
    }

    private struct Change: Equatable {
        let cards: [Date]
        let reviews: Int
    }

    private var hasCards: Bool { cards.contains { $0.deletedAt == nil && $0.status == CardStatus.active.rawValue } }

    private var style: TagStyle {
        guard let item = queue.first else { return TagStyle(name: "", color: (hasCards ? TagColor.green : .blue).rawValue) }
        return cardStyle(item.card)
    }

    private func cardStyle(_ card: Card) -> TagStyle {
        card.displayTags.first.map(book.style) ?? TagStyle(name: "Sans tag", color: TagColor.gray.rawValue)
    }

    var body: some View {
        ZStack {
            style.strata.page.ignoresSafeArea().animation(.smooth(duration: 0.4), value: style.strata)
            VStack(spacing: Space.m) {
                header
                if let item = queue.first {
                    card(item)
                } else if started {
                    ScrollView {
                        Group {
                            if hasCards { done } else { welcome }
                        }
                        .padding(.horizontal, Strata.gutter).padding(.bottom, Space.xl).column()
                    }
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
        // « Moyen » revient après quelques minutes : la carte réapparaît sans rouvrir l'app.
        .task(id: queue.isEmpty) {
            while queue.isEmpty, !Task.isCancelled {
                try? await Task.sleep(for: .seconds(20))
                if !Task.isCancelled { refresh() }
            }
        }
        .sheet(isPresented: $choosingTags) { ReviewTagsSheet(current: scope.tags) { scope = $0 } }
        .sheet(isPresented: $showingSettings) { SettingsSheet() }
        .sheet(item: $editing) { EditCardSheet(card: $0) }
        .confirmationDialog("Supprimer cette carte ?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Supprimer", role: .destructive) {
                if let card = queue.first.flatMap({ stored($0.card.id) }) {
                    CardActions.delete(card, as: "Carte supprimée", context, sync, notices)
                }
            }
        } message: {
            Text("Son historique de révision est gardé.")
        }
    }

    // MARK: En-tête

    private var scopeTitle: String {
        if scope.ids != nil { return "Cartes choisies" }
        switch scope.tags.count {
        case 0: return "Tous les tags"
        case 1: return scope.tags[0]
        default: return "\(scope.tags.count) tags"
        }
    }

    private var header: some View {
        HStack(spacing: Space.s) {
            if !queue.isEmpty {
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
                        Text(scopeTitle).lineLimit(1)
                        Image(systemName: "chevron.down").font(.caption2.weight(.bold))
                    }
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, Space.l).frame(minHeight: 44)
                    .floating(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Tags à réviser : \(scopeTitle)")
            }
            RoundButton("Réglages", "gearshape") { showingSettings = true }
                .overlay(alignment: .topTrailing) {
                    if sync.error != nil || sync.needsUpdate {
                        Circle().fill(.red).frame(width: 12, height: 12).accessibilityLabel("Problème de synchro")
                    }
                }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .padding(.horizontal, Strata.gutter + 4).padding(.top, Space.s)
        .column()
    }

    // MARK: Carte

    /// Note visée par le geste. Vers le haut seulement si la carte tient à l'écran : sinon, ce geste fait défiler.
    private var aimed: Rating? {
        guard opened > 0 else { return nil }
        if axis == .vertical { return fits && drag.height < -90 ? .hard : nil }
        return drag.width < -80 ? .again : drag.width > 80 ? .good : nil
    }

    private func card(_ item: SessionItem) -> some View {
        let layers = AnswerLayers.split(item.card.back)
        return ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    StrataStack {
                        question(item)
                        answer(item, layers)
                    }
                    Color.clear.frame(height: Space.xl).id("end")
                }
                .padding(.horizontal, Strata.gutter)
                .column()
                .contentShape(Rectangle())
                .onTapGesture { open(layers.count) }
                .offset(drag)
                .rotationEffect(reduceMotion ? .zero : .degrees(Double(drag.width / 28)), anchor: .bottom)
                .simultaneousGesture(swipe(item))
            }
            .id("\(item.card.id)-\(item.state.reps)")
            .scrollDisabled(axis == .horizontal)
            .scrollBounceBehavior(.basedOnSize)
            .scrollClipDisabled(axis != nil || leaving)
            .onScrollGeometryChange(for: Bool.self) {
                $0.contentSize.height <= $0.containerSize.height - $0.contentInsets.top - $0.contentInsets.bottom + 1
            } action: { _, now in fits = now }
            .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top > 2 } action: { _, now in scrolled = now }
            .onChange(of: opened) { _, now in
                // La partie ouverte reste visible quand la réponse dépasse l'écran.
                guard now > 1 else { return }
                Task {
                    // Après la mise en page : la fin n'existe pas encore au moment du toucher.
                    try? await Task.sleep(for: .milliseconds(60))
                    withAnimation(.smooth) { proxy.scrollTo("end", anchor: .bottom) }
                }
            }
            .mask { FadedTop(active: scrolled && axis == nil && !leaving) }
            .safeAreaInset(edge: .bottom) { bar(item, layers.count) }
        }
        .sensoryFeedback(.selection, trigger: aimed)
    }

    private func question(_ item: SessionItem) -> some View {
        let style = cardStyle(item.card)
        return VStack(alignment: .leading, spacing: Space.l) {
            HStack(spacing: Space.m) {
                TagBadge(style: style)
                VStack(alignment: .leading, spacing: 0) {
                    Text(style.name).font(.headline).lineLimit(1)
                    if item.card.displayTags.count > 1 {
                        Text(item.card.displayTags.dropFirst().joined(separator: ", "))
                            .font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                Menu {
                    Button("Modifier", systemImage: "pencil") { editing = stored(item.card.id) }
                    Button("Supprimer", systemImage: "trash", role: .destructive) { confirmingDelete = true }
                } label: {
                    Image(systemName: "ellipsis").font(.headline).frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .foregroundStyle(.secondary)
                .accessibilityLabel("Actions de la carte")
            }
            Text(item.card.front).font(.title2.bold()).fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
        }
        .padding(.leading, 24).padding(.trailing, Space.m).padding(.top, 20).padding(.bottom, 24)
        .stratum(0, fill: Strata.top)
    }

    @ViewBuilder private func answer(_ item: SessionItem, _ layers: [String]) -> some View {
        let strata = cardStyle(item.card).strata
        let short = AnswerLayers.isShort(layers)
        ForEach(Array(layers.prefix(opened).enumerated()), id: \.offset) { index, text in
            Group {
                if short {
                    ShortAnswer(text: text)
                } else {
                    Text(text).font(.body).lineSpacing(5).fixedSize(horizontal: false, vertical: true)
                        .padding(.vertical, 18)
                }
            }
            .padding(.horizontal, 24)
            .stratum(index + 1, fill: strata.layer(index))
            .transition(layerTransition)
        }
        let left = layers.count - opened
        if left > 0 {
            Text(opened > 0 ? "Touche pour voir la suite, \(left) partie\(left > 1 ? "s" : "")"
                 : layers.count > 1 ? "Réponse en \(layers.count) parties" : "Touche pour voir la réponse")
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 24).padding(.vertical, 15)
                .stratum(opened + 1, fill: strata.layer(opened))
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { open(layers.count) }
        }
    }

    private var layerTransition: AnyTransition {
        reduceMotion ? .opacity : .asymmetric(insertion: .offset(y: -40).combined(with: .opacity), removal: .identity)
    }

    // MARK: Notes

    private func bar(_ item: SessionItem, _ parts: Int) -> some View {
        Group {
            if opened == 0 {
                InkButton(title: "Voir la réponse") { open(parts) }
                    .keyboardShortcut(.space, modifiers: [])
            } else {
                let now = Date.now.millis
                let due = previewDue(item.state, now: now)
                // Très grand texte : une note par ligne, sinon les libellés sont coupés.
                let large = typeSize.isAccessibilitySize
                let bar = large ? AnyLayout(VStackLayout(spacing: Space.s)) : AnyLayout(HStackLayout(spacing: Space.s))
                let label = large ? AnyLayout(HStackLayout(spacing: Space.m)) : AnyLayout(VStackLayout(spacing: 1))
                bar {
                    ForEach(Rating.allCases, id: \.self) { rating in
                        let on = aimed == rating
                        let delay = delayLabel(from: now, to: due[rating] ?? now)
                        Button { send(item, rating) } label: {
                            label {
                                Text(rating.label).font(.headline).lineLimit(1).minimumScaleFactor(0.7)
                                Text(delay).font(.footnote).lineLimit(1).opacity(0.75)
                            }
                            .foregroundStyle(on ? Strata.onInk : Color.primary)
                            .frame(maxWidth: .infinity, minHeight: large ? 52 : 62)
                            .floating(RoundedRectangle(cornerRadius: 24), active: on)
                        }
                        .buttonStyle(.plain)
                        .keyboardShortcut(KeyEquivalent(Character(String(rating.rawValue))), modifiers: [])
                        .accessibilityLabel("\(rating.label), dans \(delay)")
                    }
                }
                .dynamicTypeSize(...DynamicTypeSize.accessibility2)
            }
        }
        .padding(.horizontal, Strata.gutter).padding(.vertical, Space.s)
        .column()
        .disabled(leaving)
    }

    private func swipe(_ item: SessionItem) -> some Gesture {
        DragGesture(minimumDistance: 14)
            .updating($touching) { _, state, _ in state = true }
            .onChanged { value in
                guard opened > 0, !leaving else { return }
                let move = value.translation
                if axis == nil { axis = abs(move.width) > abs(move.height) ? .horizontal : .vertical }
                if axis == .horizontal {
                    drag = CGSize(width: move.width, height: 0)
                } else if fits {
                    drag = CGSize(width: 0, height: min(0, move.height))
                }
            }
            .onEnded { _ in
                if let rating = aimed { send(item, rating) } else { settle() }
            }
    }

    private func settle() {
        guard !leaving else { return }
        withAnimation(.bouncy) { drag = .zero }
        axis = nil
    }

    private func open(_ parts: Int) {
        guard !leaving, opened < parts else { return }
        withAnimation(reduceMotion ? .default : .bouncy(duration: 0.4)) { opened += 1 }
    }

    /// La carte part dans le sens de sa note, puis la note est enregistrée.
    private func send(_ item: SessionItem, _ rating: Rating) {
        guard opened > 0, !leaving else { return }
        leaving = true
        guard !reduceMotion else { return record(item, rating) }
        withAnimation(.easeIn(duration: 0.18)) {
            drag = rating == .again ? CGSize(width: -700, height: 0)
                : rating == .good ? CGSize(width: 700, height: 0) : CGSize(width: 0, height: -1000)
        } completion: {
            record(item, rating)
        }
    }

    private func record(_ item: SessionItem, _ rating: Rating) {
        let review = Review(id: UUID().uuidString.lowercased(), cardId: item.card.id, rating: rating,
                            reviewedAt: Date.now.millis, free: scope.free)
        let before = Undo(review: review.id, queue: queue, finished: finished, opened: opened, tally: tally, lapsed: lapsed)
        sync.heldReview = review.id
        context.insert(StoredReview(review))
        try? context.save()
        let history = allReviews().filter { $0.cardId == item.card.id }
        let after = afterRating(queue, rating: rating, cardHistory: history)
        finished += queue.count - after.count
        if after.contains(where: { $0.card.id == item.card.id }) {
            lapsed.insert(item.card.id)
        } else {
            lapsed.remove(item.card.id)
        }
        tally.add(rating)
        drag = .zero
        axis = nil
        opened = 0
        fits = true
        withAnimation(.smooth) {
            queue = after
            undo = before
        }
        leaving = false
        updateNext()
    }

    /// Annule la dernière note tant qu'elle n'est pas dans le journal de synchro.
    private func takeBack() {
        guard let undo, !leaving else { return }
        let id = undo.review
        if let review = try? context.fetch(FetchDescriptor<StoredReview>(predicate: #Predicate { $0.id == id })).first,
           !review.journaled {
            context.delete(review)
            try? context.save()
            withAnimation(.smooth) {
                queue = undo.queue
                finished = undo.finished
                opened = undo.opened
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
        return inScope(inScope(all, ids: scope.ids), tags: scope.tags)
    }

    private func start() {
        release()
        let cards = scoped(), history = allReviews(), now = Date.now.millis
        queue = scope.free ? freeQueue(cards, history, now: now) : buildQueue(cards, history, now: now)
        finished = 0
        opened = 0
        tally = SessionTally()
        lapsed = []
        started = true
        updateNext()
    }

    /// Une synchro, une modification ou une échéance change la file sans interrompre la carte affichée.
    private func refresh() {
        guard started, !leaving else { return }
        let cards = scoped(), history = allReviews()
        let due = scope.free ? [] : buildQueue(cards, history, now: Date.now.millis)
        var keep = scope.free ? Set(queue.map(\.card.id)) : lapsed
        if let shown = queue.first { keep.insert(shown.card.id) }
        let before = queue.first
        let after = refreshed(queue, with: due, cards: cards, history, keep: keep)
        if after != queue {
            withAnimation(.smooth) { queue = after }
            if after.first?.card.id != before?.card.id || after.first?.card.back != before?.card.back { opened = 0 }
        }
        updateNext()
    }

    private func updateNext() {
        next = queue.isEmpty ? nextDue(scoped(), allReviews(), now: Date.now.millis) : nil
    }

    private func stored(_ id: String) -> StoredCard? { cards.first { $0.id == id } }

    // MARK: Fin et premier lancement

    private var done: some View {
        let strata = Strata(color: .green)
        return VStack(spacing: Space.xl) {
            StrataStack {
                VStack(alignment: .leading, spacing: Space.s) {
                    Text(tally.total > 0 ? "C'est tout pour l'instant" : "Rien à revoir").font(.title.bold())
                        .accessibilityAddTraits(.isHeader)
                    Text(next.map { "Prochaine carte dans \(delayLabel(from: Date.now.millis, to: $0))." }
                         ?? "Aucune carte en attente.")
                }
                .padding(24)
                .stratum(0, fill: Strata.top)
                if tally.total > 0 {
                    ForEach(Array([(Rating.good, tally.good), (.hard, tally.hard), (.again, tally.again)].enumerated()),
                            id: \.offset) { index, row in
                        HStack {
                            Text(row.0.label).font(.headline)
                            Spacer()
                            Text("\(row.1)").font(.title2.bold()).monospacedDigit()
                        }
                        .padding(.horizontal, 24).padding(.vertical, Space.l)
                        .stratum(index + 1, fill: strata.layer(index))
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            VStack(spacing: Space.m) {
                InkButton(title: "Réviser à nouveau") { scope = ReviewScope(tags: scope.tags, ids: scope.ids, free: true) }
                Button { choosingTags = true } label: {
                    Text("Choisir des tags").font(.headline).frame(maxWidth: .infinity, minHeight: 56).floating(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.top, Space.s)
    }

    private var welcome: some View {
        let strata = Strata(color: .blue)
        let steps = [("Crée des cartes", "Une question, une réponse et un tag de ton choix."),
                     ("Révise chaque jour", "Réponds de tête, puis ouvre la réponse."),
                     ("Note ta réponse", "L'app choisit quand te remontrer la carte.")]
        return VStack(spacing: Space.xl) {
            StrataStack {
                Text("Retiens ce que tu apprends").font(.title.bold()).padding(24)
                    .stratum(0, fill: Strata.top)
                    .accessibilityAddTraits(.isHeader)
                ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(step.0).font(.headline)
                        Text(step.1).font(.subheadline)
                    }
                    .padding(.horizontal, 24).padding(.vertical, 18)
                    .stratum(index + 1, fill: strata.layer(index))
                    .accessibilityElement(children: .combine)
                }
            }
            VStack(spacing: Space.m) {
                InkButton(title: "Créer une carte", action: create)
                if sync.folderName == nil {
                    Button { showingSettings = true } label: {
                        Text("Retrouver mes cartes").font(.headline).frame(maxWidth: .infinity, minHeight: 56)
                            .floating(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.top, Space.s)
    }
}

/// Sous l'en-tête, une réponse qui défile s'efface au lieu d'être coupée net.
private struct FadedTop: View {
    let active: Bool

    var body: some View {
        VStack(spacing: 0) {
            LinearGradient(colors: [active ? .clear : .black, .black], startPoint: .top, endPoint: .bottom).frame(height: 14)
            Color.black
        }
        .ignoresSafeArea()
        .padding(.horizontal, -400)
    }
}

/// Réponse d'un ou de quelques mots, en très grand.
private struct ShortAnswer: View {
    let text: String
    @ScaledMetric(relativeTo: .largeTitle) private var size: CGFloat = 52

    var body: some View {
        Text(text).font(.system(size: min(size, 84), weight: .bold)).tracking(-1)
            .lineLimit(3).minimumScaleFactor(0.45)
            .padding(.vertical, 44)
    }
}
#endif
