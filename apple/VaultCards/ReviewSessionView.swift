import SwiftData
import SwiftUI
import VaultCardsCore

/// Session de révision (ReviewScreen de la PWA) : titre de la source et tags, question, puis réponse, puis une note
/// parmi Je ne sais pas / Moyen / Très bien. Menu ⋯ : modifier ou supprimer la carte. Bilan à la fin.
struct ReviewSessionView: View {
    /// Révision libre (« Réviser à nouveau ») : les notes sont marquées `free`.
    let free: Bool
    /// Session limitée à un tag : titre, et « Réviser à nouveau » reste dans le tag.
    let tag: String?
    /// Session limitée à une liste de cartes (« Étudier ces N cartes ») : « Réviser à nouveau » reste dans la liste.
    let scope: Set<String>?

    @Environment(\.modelContext) private var context
    @Environment(SyncService.self) private var sync
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    /// File restante : la carte affichée est la première. Une carte notée « Je ne sais pas » revient en fin de file.
    @State private var queue: [SessionItem]
    /// Historique connu (toutes les révisions), complété à chaque note pour recalculer l'état d'une carte remise en file.
    @State private var history: [Review]
    @State private var tally = SessionTally()
    @State private var showBack = false
    @State private var editing: StoredCard?
    @State private var confirmingDelete = false
    @State private var restartedFree: Bool?
    /// Nombre de cartes au départ, pour la barre de progression.
    @State private var total: Int

    init(items: [SessionItem], reviews: [Review], free: Bool, tag: String? = nil, scope: Set<String>? = nil) {
        self.free = free
        self.tag = tag
        self.scope = scope
        _queue = State(initialValue: items)
        _total = State(initialValue: items.count)
        _history = State(initialValue: reviews)
    }

    private var isFree: Bool { restartedFree ?? free }

    private var title: String {
        if queue.isEmpty { return "Terminé" }
        return tag ?? (scope != nil ? "Cartes choisies" : isFree ? "Révision libre" : "Révision du jour")
    }

    var body: some View {
        NavigationStack {
            Group {
                if let item = queue.first {
                    card(item)
                } else {
                    doneView
                }
            }
            .padding(Space.l)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Palette.page)
            .navigationTitle(title)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer") { dismiss() }
                }
            }
            .sheet(item: $editing, onDismiss: refreshShown) { CardEditor(card: $0) }
            .confirmationDialog("Supprimer cette carte ?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button("Supprimer", role: .destructive) { deleteShown() }
                Button("Annuler", role: .cancel) {}
            } message: {
                Text("Elle disparaît de la révision et de « Mes cartes ». Son historique est gardé.")
            }
        }
        #if os(macOS)
        .frame(width: 640, height: 600)
        #endif
    }

    private func card(_ item: SessionItem) -> some View {
        VStack(spacing: Space.l) {
            VStack(alignment: .leading, spacing: Space.s) {
                ProgressView(value: Double(max(0, total - queue.count)), total: Double(max(1, total)))
                    .accessibilityHidden(true)
                Text(queue.count > 1 ? "\(queue.count) cartes restantes" : "Dernière carte")
                    .font(.callout).foregroundStyle(.secondary).monospacedDigit()
            }
            VStack(alignment: .leading, spacing: Space.m) {
                HStack {
                    Text(item.card.displayTitle).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                    Spacer()
                    Menu {
                        Button { editing = stored(item.card.id) } label: { Label("Modifier", systemImage: "pencil") }
                        Button(role: .destructive) { confirmingDelete = true } label: {
                            Label("Supprimer", systemImage: "trash")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle").imageScale(.large)
                            #if os(iOS)
                            .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
                            #endif
                    }
                    .menuIndicator(.hidden)
                    .buttonStyle(.borderless)
                    .fixedSize()
                    .accessibilityLabel("Actions de la carte")
                }
                let tags = item.card.displayTags
                if !tags.isEmpty { TagRow(tags: tags) }
                ScrollView {
                    VStack(alignment: .leading, spacing: Space.l) {
                        Text(item.card.front).font(.title2.weight(.semibold))
                        if showBack {
                            Divider()
                            Text(item.card.back).font(.title3)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                }
            }
            .cardSurface(padding: Space.l)
            answerBar(item)
        }
    }

    /// Une seule zone, à la même place et de la même hauteur avant et après la réponse.
    @ViewBuilder private func answerBar(_ item: SessionItem) -> some View {
        VStack(spacing: Space.s) {
            if showBack {
                let now = Date.now.millis
                let due = previewDue(item.state, now: now)
                // Très grand texte : trois lignes, sinon les libellés sont coupés.
                let large = typeSize.isAccessibilitySize
                let bar = large ? AnyLayout(VStackLayout(spacing: Space.s)) : AnyLayout(HStackLayout(spacing: Space.m))
                let label = large ? AnyLayout(HStackLayout(spacing: Space.m)) : AnyLayout(VStackLayout(spacing: 2))
                bar {
                    ForEach(Rating.allCases, id: \.self) { rating in
                        Button {
                            rate(item, rating)
                        } label: {
                            label {
                                Text(rating.label).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                                Text(delayLabel(from: now, to: due[rating] ?? now)).font(.subheadline)
                            }
                            // La couleur reste sur le fond : orange ou vert sur leur propre teinte se lisent mal.
                            .foregroundStyle(Color.primary)
                            .frame(maxWidth: .infinity, minHeight: 48)
                        }
                        .buttonStyle(.bordered)
                        // Clavier (Mac, iPad) : 1, 2, 3, comme la PWA.
                        .keyboardShortcut(KeyEquivalent(Character(String(rating.rawValue))), modifiers: [])
                        .tint(rating == .again ? .red : rating == .hard ? .orange : .green)
                    }
                }
            } else {
                Button {
                    showBack = true
                } label: {
                    Text("Voir la réponse").font(.headline).frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.space, modifiers: [])
            }
            #if os(macOS)
            Text(showBack ? "Touches 1, 2 et 3 pour noter" : "Barre d'espace pour voir la réponse")
                .font(.callout).foregroundStyle(.secondary)
            #endif
        }
    }

    /// Bilan (DoneScreen de la PWA) : notes données, prochaine échéance, réviser à nouveau ou revenir.
    private var doneView: some View {
        let now = Date.now.millis
        let next = nextDue(scopedCards(), history, now: now, tag: tag)
        return VStack(spacing: Space.xl) {
            VStack(spacing: Space.s) {
                Image(systemName: "checkmark.circle.fill").font(.largeTitle).foregroundStyle(.green).accessibilityHidden(true)
                Text("Session terminée").font(.title.bold())
                Text(next.map { "Prochaine révision dans \(delayLabel(from: now, to: $0))." } ?? "Aucune carte en attente.")
                    .foregroundStyle(.secondary)
            }
            // Aucune note (rien à réviser, cartes supprimées) : pas de bilan « 0 0 0 ».
            if tally.total > 0 {
                VStack(spacing: Space.m) {
                    tallyRow(.good, tally.good, "checkmark", .green)
                    tallyRow(.hard, tally.hard, "minus", .orange)
                    tallyRow(.again, tally.again, "xmark", .red)
                }
                .cardSurface()
                .frame(maxWidth: 360)
            }
            VStack(spacing: Space.m) {
                Button { dismiss() } label: { Text("Terminer").frame(maxWidth: 240, minHeight: 34) }
                    .modifier(PrimaryStyle())
                    .keyboardShortcut(.defaultAction)
                Button("Réviser à nouveau") { restart() }.buttonStyle(.bordered)
            }
            .controlSize(.large)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func tallyRow(_ rating: Rating, _ count: Int, _ icon: String, _ color: Color) -> some View {
        HStack(spacing: Space.m) {
            Image(systemName: icon).foregroundStyle(color).frame(width: 20).accessibilityHidden(true)
            Text(rating.label)
            Spacer()
            Text("\(count)").bold().monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }

    private func rate(_ item: SessionItem, _ rating: Rating) {
        let review = Review(id: UUID().uuidString.lowercased(), cardId: item.card.id, rating: rating,
                            reviewedAt: Date.now.millis, free: isFree)
        context.insert(StoredReview(review))
        try? context.save()
        history.append(review)
        queue = afterRating(queue, rating: rating, cardHistory: history.filter { $0.cardId == item.card.id })
        tally.add(rating)
        showBack = false
    }

    /// Le bilan et « Réviser à nouveau » portent sur la même liste, même après une modification.
    private func scopedCards() -> [Card] {
        let cards = ((try? context.fetch(FetchDescriptor<StoredCard>())) ?? []).map(\.card)
        return inScope(cards, ids: scope)
    }

    private func stored(_ id: String) -> StoredCard? {
        try? context.fetch(FetchDescriptor<StoredCard>(predicate: #Predicate { $0.id == id })).first
    }

    /// Après « Modifier » : la carte affichée reprend son contenu enregistré.
    private func refreshShown() {
        guard let first = queue.first, let card = stored(first.card.id)?.card else { return }
        if card.isLive {
            for i in queue.indices where queue[i].card.id == card.id { queue[i].card = card }
        } else {
            queue.removeAll { $0.card.id == card.id }
            total = max(total - 1, queue.count)
            showBack = false
        }
    }

    /// Suppression douce (menu ⋯) : la carte sort de la file, son historique reste.
    private func deleteShown() {
        guard let id = queue.first?.card.id, let card = stored(id) else { return }
        card.deletedAt = .now
        card.touch()
        try? context.save()
        sync.soon(context)
        queue.removeAll { $0.card.id == id }
        total = max(total - 1, queue.count)
        showBack = false
    }

    /// « Réviser à nouveau » : révision libre du même périmètre (tout, le tag, ou la liste choisie).
    private func restart() {
        queue = freeQueue(scopedCards(), history, now: Date.now.millis, tag: tag)
        total = queue.count
        restartedFree = true
        tally = SessionTally()
        showBack = false
    }
}
