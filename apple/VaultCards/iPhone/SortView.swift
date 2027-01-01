#if os(iOS)
import SwiftData
import SwiftUI
import VaultCardsCore

/// « À trier » : les cartes proposées par l'IA, une par une. À gauche jeter, à droite garder. Le dernier geste s'annule : il
/// n'est enregistré qu'au geste suivant ou en quittant, car une carte synchronisée comme gardée ne redevient jamais un brouillon.
struct SortView: View {
    /// « Réviser », à la fin.
    let review: () -> Void

    @Query private var cards: [StoredCard]

    @Environment(\.modelContext) private var context
    @Environment(SyncService.self) private var sync
    @Environment(\.dismiss) private var dismiss
    @Environment(\.tagBook) private var book
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var last: Step?
    @State private var kept = 0
    @State private var thrown = 0
    @State private var editing: StoredCard?
    @State private var hand = Hand()
    /// Cartes triées qui finissent de sortir de l'écran.
    @State private var gone: [StoredCard] = []
    /// Couleur gardée sur l'écran de fin.
    @State private var lastTags: [String] = []

    private struct Step {
        let cards: [StoredCard]
        let keep: Bool
        let ids: Set<String>
    }

    private var drafts: [StoredCard] {
        cards.filter { $0.deletedAt == nil && $0.status == CardStatus.draft.rawValue && last?.ids.contains($0.id) != true }
            .sorted { ($0.createdAt ?? .distantPast, $0.id) < ($1.createdAt ?? .distantPast, $1.id) }
    }

    var body: some View {
        let drafts = self.drafts
        let strata = book.strata(drafts.first?.card.displayTags ?? lastTags)
        VStack(spacing: Space.m) {
            header(drafts)
            ZStack {
                if drafts.isEmpty { end(strata).transition(.opacity) }
                VStack(spacing: 0) {
                    ZStack {
                        ForEach(pile(drafts), id: \.draft.id) { card($0.draft, $0.role) }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    // Au-dessus : une carte triée passe derrière les boutons.
                    if let draft = drafts.first { bar(draft).zIndex(1) }
                }
                .allowsHitTesting(!drafts.isEmpty)
            }
        }
        .background(strata.page.ignoresSafeArea().animation(.smooth(duration: 0.4), value: strata))
        .onChange(of: drafts.first?.card.displayTags, initial: true) { _, tags in if let tags { lastTags = tags } }
        .onChange(of: phase) { _, now in if now == .background { commit() } }
        .onDisappear(perform: commit)
        .sheet(item: $editing) { EditCardSheet(card: $0) }
    }

    /// De dessous à dessus : la suivante, celle du moment, celles qui partent.
    private func pile(_ drafts: [StoredCard]) -> [(draft: StoredCard, role: CardRole)] {
        let here = drafts.prefix(2).enumerated().map { (draft: $1, role: $0 == 0 ? CardRole.front : .next) }.reversed()
        // Gardée puis synchronisée, une carte n'est jamais aussi dans la file.
        return here + gone.filter { left in !drafts.prefix(2).contains { $0.id == left.id } }.map { (draft: $0, role: .gone) }
    }

    private func header(_ drafts: [StoredCard]) -> some View {
        HStack(spacing: Space.s) {
            VStack(alignment: .leading, spacing: 0) {
                Text("À trier").font(.title.bold()).lineLimit(1).minimumScaleFactor(0.6).accessibilityAddTraits(.isHeader)
                Text(drafts.isEmpty ? "Terminé" : cardCount(drafts.count)).font(.subheadline).contentTransition(.numericText())
            }
            Spacer(minLength: Space.xs)
            if last != nil {
                RoundButton("Annuler le dernier geste", "arrow.uturn.backward", action: takeBack).transition(.scale.combined(with: .opacity))
            }
            if !drafts.isEmpty {
                Button { decide(drafts, keep: true) } label: {
                    Text("Tout garder").font(.subheadline.weight(.semibold)).lineLimit(1).padding(.horizontal, Space.l)
                        .frame(minHeight: 44).floating(Capsule())
                }
                .buttonStyle(.plain)
            }
            RoundButton("Fermer", "xmark") { dismiss() }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .padding(.leading, 20).padding(.trailing, Strata.gutter).padding(.top, Space.s).column()
    }

    private func card(_ draft: StoredCard, _ role: CardRole) -> some View {
        SortCard(draft: draft, role: role, hand: hand) { decide([draft], keep: $0) }
            .transition(.identity)
            .zIndex(role == .next ? 1 : role == .front ? 2 : 3)
    }

    private func bar(_ draft: StoredCard) -> some View {
        HStack(spacing: 9) {
            action("Jeter", "trash", side: .left) { hand.send(.leave(.left)) }
            action("Modifier", "pencil", side: nil) { editing = draft }
            action("Garder", "checkmark", side: .right) { hand.send(.leave(.right)) }
        }
        .padding(.horizontal, Strata.gutter).padding(.vertical, Space.s).column()
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .sensoryFeedback(.selection, trigger: hand.aimed)
    }

    private func end(_ strata: Strata) -> some View {
        VStack(spacing: Space.m) {
            ScrollView {
                StrataStack {
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Image(systemName: "checkmark").font(.headline).foregroundStyle(.white).frame(width: 42, height: 42)
                            .background(strata.badge, in: RoundedRectangle(cornerRadius: 15)).accessibilityHidden(true)
                            .padding(.bottom, Space.m)
                        Text("C'est trié").font(.title.bold()).accessibilityAddTraits(.isHeader)
                        if kept > 0 { Text(kept > 1 ? "Tes cartes sont prêtes à réviser." : "Ta carte est prête à réviser.").font(.subheadline) }
                    }
                    .padding(24)
                    .stratum(0, fill: Strata.top)
                    total("Gardées", kept, 1, strata)
                    total("Jetées", thrown, 2, strata)
                }
                .padding(.horizontal, Strata.gutter).padding(.bottom, Space.xl).column()
            }
            .scrollBounceBehavior(.basedOnSize)
            InkButton(title: "Réviser") {
                commit()
                dismiss()
                review()
            }
            .padding(.horizontal, Strata.gutter).padding(.bottom, Space.s).column()
        }
    }

    private func total(_ title: String, _ count: Int, _ depth: Int, _ strata: Strata) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text("\(count)").monospacedDigit()
        }
        .font(.headline)
        .padding(.horizontal, 24).padding(.vertical, 14)
        .stratum(depth, fill: strata.layer(0))
        .accessibilityElement(children: .combine)
    }

    private func action(_ title: String, _ icon: String, side: CardLaunch.Side?, _ run: @escaping () -> Void) -> some View {
        let active = side != nil && hand.aimed == side
        return Button(action: run) {
            VStack(spacing: 3) {
                Image(systemName: icon).font(.headline).accessibilityHidden(true)
                Text(title).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.6)
            }
            .foregroundStyle(active ? Strata.onInk : Color.primary)
            .frame(maxWidth: .infinity, minHeight: 62)
            .raised(RoundedRectangle(cornerRadius: 24), fill: active ? Strata.ink : Strata.top)
        }
        .buttonStyle(PressStyle())
        .bumped(side.map(hand.lift) ?? 0)
    }

    private func decide(_ cards: [StoredCard], keep: Bool) {
        commit()
        hand.pull = 0
        if !reduceMotion, cards.count == 1, let card = cards.first {
            gone.append(card)
            Task {
                try? await Task.sleep(for: .seconds(0.7))
                gone.removeAll { $0.id == card.id }
            }
        }
        withAnimation(.smooth) {
            last = Step(cards: cards, keep: keep, ids: Set(cards.map(\.id)))
            if keep { kept += cards.count } else { thrown += cards.count }
        }
    }

    private func takeBack() {
        guard let step = last else { return }
        withAnimation(.smooth) {
            last = nil
            gone = []
            if step.keep { kept -= step.cards.count } else { thrown -= step.cards.count }
        }
    }

    /// Enregistre le dernier geste : il ne s'annule plus.
    private func commit() {
        guard let step = last else { return }
        last = nil
        if step.keep { CardActions.accept(step.cards, context, sync) } else { CardActions.discard(step.cards, context, sync) }
    }
}

/// Une carte proposée, avec ses tags. Elle se lance comme dans « Réviser ».
private struct SortCard: View {
    let draft: StoredCard
    let role: CardRole
    let hand: Hand
    /// Vrai : garder.
    let decide: (Bool) -> Void

    @Environment(\.modelContext) private var context
    @Environment(SyncService.self) private var sync
    @Environment(\.tagBook) private var book
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drag: CGFloat = 0
    @State private var flight: Flight?
    @State private var horizontal: Bool?
    @State private var width: CGFloat = 400
    @GestureState private var touching = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                StrataStack {
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Text(draft.card.displayTitle).font(.subheadline).foregroundStyle(Strata.muted).lineLimit(1)
                        Text(draft.front).font(.title2.bold()).fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 24).padding(.top, 20).padding(.bottom, 22)
                    .stratum(0, fill: Strata.top)
                    Text(AnswerText.display(draft.back)).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 24).padding(.vertical, 18)
                        .stratum(1, fill: book.strata(draft.card.displayTags).layer(0))
                }
                TagBlock(title: "", tags: Binding(get: { draft.card.displayTags }, set: { CardActions.set($0, on: [draft], context, sync) }))
            }
            .padding(.horizontal, Strata.gutter).padding(.bottom, Space.xl).column()
            .compositingGroup()
            .launching(role, hand: hand, x: drag, middle: 0.5)
            .simultaneousGesture(DragGesture(minimumDistance: 14, coordinateSpace: .global)
                .updating($touching) { _, state, _ in state = true }
                .onChanged { value in
                    guard role == .front else { return }
                    if horizontal == nil { horizontal = abs(value.translation.width) > abs(value.translation.height) }
                    guard horizontal == true else { return }
                    drag = value.translation.width
                    hand.pull = drag
                    hand.held = true
                }
                .onEnded { value in
                    let swiped = horizontal == true
                    horizontal = nil
                    guard role == .front, swiped else { return }
                    if let side = CardLaunch.release(at: drag, velocity: value.velocity.width) {
                        leave(side, speed: value.velocity.width)
                    } else {
                        back(value.velocity.width)
                    }
                })
        }
        .scrollDisabled(horizontal == true)
        .scrollBounceBehavior(.basedOnSize)
        .scrollClipDisabled(role != .front || drag != 0)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .onChange(of: touching) { _, now in
            // Geste interrompu par le système.
            if !now, horizontal == true, role == .front {
                horizontal = nil
                back()
            }
        }
        .onChange(of: hand.ask) { _, ask in
            if role == .front, case .leave(let side) = ask?.order { leave(side, speed: CardLaunch.tap) }
        }
        .onChange(of: role) { _, now in
            switch now {
            // Rendue par « Annuler » alors qu'elle partait encore.
            case .front: withAnimation(reduceMotion ? nil : .spring(duration: 0.5, bounce: 0.3)) { drag = 0 }
            case .next: drag = 0
            case .gone: if let flight { withAnimation(flight.animation) { drag = flight.x } }
            }
        }
    }

    private func back(_ speed: CGFloat = 0) {
        hand.held = false
        withAnimation(reduceMotion ? nil : .thrown(0.5, bounce: 0.3, speed: speed, left: -drag)) {
            drag = 0
            hand.pull = 0
        }
    }

    private func leave(_ side: CardLaunch.Side, speed: CGFloat) {
        hand.held = false
        flight = Flight(side, from: drag, speed: speed, width: width)
        decide(side == .right)
    }
}
#endif
