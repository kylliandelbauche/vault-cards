#if os(iOS)
import SwiftData
import SwiftUI
import VaultCardsCore

enum Deck: Hashable, Identifiable {
    case tag(String), untagged
    var id: Self { self }
}

/// Les cartes d'un tag, rangées en quatre tiroirs selon leur prochaine révision. Un seul tiroir s'ouvre à la fois.
struct DeckView: View {
    let deck: Deck
    /// Ouvert par-dessus une révision : ✕ y revient. nil : le bouton retour suffit.
    var close: (() -> Void)?
    /// Ouvert depuis sa bande : les tiroirs montent l'un après l'autre.
    var rises = false
    /// Le tag a changé de nom ou n'existe plus : page à montrer à la place, nil pour revenir à la liste.
    let show: (Deck?) -> Void
    let review: (ReviewScope) -> Void

    @Environment(\.modelContext) private var context
    @Environment(SyncService.self) private var sync
    @Environment(Notices.self) private var notices
    @Environment(\.tagBook) private var book
    @Environment(\.dynamicTypeSize) private var typeSize
    @Query private var cards: [StoredCard]
    @Query private var reviews: [StoredReview]
    @State private var open: Drawer?
    @State private var arrived = false
    /// Dernier tiroir touché : les autres bougent d'autant plus tard qu'ils en sont loin.
    @State private var touched = Drawer.now
    /// Tiroir qui vient de s'ouvrir : ses premières cartes montent l'une après l'autre.
    @State private var arriving: Drawer?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var searching = false
    @State private var query = ""
    @State private var editing: TagStyle?
    @State private var tagging = false

    private var style: TagStyle {
        if case .tag(let name) = deck { return book.style(name) }
        return .untagged
    }

    private var scope: ReviewScope {
        if case .tag(let name) = deck { return ReviewScope(tags: [name]) }
        return ReviewScope(untagged: true)
    }

    var body: some View {
        let strata = deck == .untagged ? Strata.neutral : style.strata
        let live = cards.filter { $0.deletedAt == nil && $0.status == CardStatus.active.rawValue }
        let kept = Set(scope.cards(in: live.map(\.card)).map(\.id))
        let shown = live.filter { kept.contains($0.id) }
        let history = reviews.compactMap(\.review), now = Date.now.millis
        let due = buildQueue(shown.map(\.card), history, now: now).count
        VStack(spacing: Space.l) {
            if searching {
                SearchBar(prompt: "Chercher dans ce tag", query: $query, shown: $searching).padding(.top, Space.xs)
                results(shown)
            } else {
                title(shown.count)
                sections(drawers(shown.map(\.card), history, now: now),
                         Dictionary(shown.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }), strata)
                if !shown.isEmpty {
                    InkButton(title: due == 0 ? "Réviser quand même" : "Réviser \(cardCount(due))") {
                        var scope = scope
                        scope.free = due == 0
                        review(scope)
                    }
                }
            }
        }
        .padding(.horizontal, Strata.gutter).padding(.bottom, Space.s)
        .column()
        .background(strata.page.ignoresSafeArea())
        .onAppear { arrived = true }
        .navigationTitle(style.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(searching ? .hidden : .automatic, for: .navigationBar)
        .toolbar { tools }
        .sheet(item: $editing) { tag in
            TagEditorSheet(editing: tag) { outcome in
                switch outcome {
                case .saved(let name): if name != tag.name { show(.tag(name)) }
                case .merged(let name): show(.tag(name))
                case .deleted: show(nil)
                }
            }
        }
        .sheet(isPresented: $tagging) {
            TagPickSheet(title: "Ajouter des tags", note: "\(shown.count > 1 ? "Ces \(shown.count) cartes prendront" : "Cette carte prendra") les tags choisis. Le premier de A à Z sera le principal.",
                         action: "Ajouter à \(cardCount(shown.count))") { tags in
                CardActions.tag(shown, tags, context, sync, notices)
                show(nil)
            }
        }
    }

    @ToolbarContentBuilder private var tools: some ToolbarContent {
        // Le titre est sur la page ; celui de la barre ne sert qu'à VoiceOver et au bouton retour.
        ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1).accessibilityHidden(true) }
        if let close {
            ToolbarItem(placement: .cancellationAction) {
                Button("Fermer", systemImage: "xmark", action: close).labelStyle(.iconOnly)
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button("Chercher dans ce tag", systemImage: "magnifyingglass") { searching = true }.labelStyle(.iconOnly)
        }
        #if compiler(>=6.2)
        if #available(iOS 26, *) { ToolbarSpacer(.fixed, placement: .topBarTrailing) }
        #endif
        ToolbarItem(placement: .topBarTrailing) {
            if deck == .untagged {
                // Un Label n'afficherait que son icône dans la barre.
                Button { tagging = true } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "plus")
                        Text("Ajouter un tag")
                    }
                    .font(.subheadline.weight(.semibold))
                }
                .accessibilityLabel("Ajouter un tag")
            } else {
                Button("Modifier le tag", systemImage: "pencil") { editing = style }.labelStyle(.iconOnly)
            }
        }
    }

    private func title(_ count: Int) -> some View {
        HStack(spacing: Space.l) {
            TagBadge(style: style, size: 66)
            VStack(alignment: .leading, spacing: 2) {
                Text(style.name).font(.title2.bold()).lineLimit(2).accessibilityAddTraits(.isHeader)
                Text(count == 0 ? "Aucune carte" : cardCount(count)).font(.subheadline)
            }
            Spacer(minLength: 0)
        }
        // Deux lignes de titre au plus, et toujours la même place : les tiroirs ne bougent pas d'un tag à l'autre.
        .frame(minHeight: 78)
        .padding(.leading, Space.xs)
    }

    // MARK: Tiroirs

    @ViewBuilder private func sections(_ content: [Drawer: [Card]], _ stored: [String: StoredCard], _ strata: Strata) -> some View {
        let stack = StrataStack {
            ForEach(Array(Drawer.allCases.enumerated()), id: \.element) { index, drawer in
                let far = abs(index - (Drawer.allCases.firstIndex(of: touched) ?? 0))
                section(drawer, (content[drawer] ?? []).compactMap { stored[$0.id] })
                    // Pendant l'ouverture, les cartes voyagent avec leur titre et ne dépassent pas de leur tiroir.
                    .geometryGroup()
                    .clipped()
                    .stratum(index, fill: index == 0 ? Strata.top : strata.layer(index - 1))
                    .animation(reduceMotion ? nil : .spring(duration: 0.42 + 0.06 * Double(far), bounce: 0.25), value: open)
                    .offset(y: arrived || !rises || reduceMotion ? 0 : 40 + 46 * CGFloat(index))
                    .animation(.spring(duration: 0.38 + 0.09 * Double(index), bounce: 0.24), value: arrived)
            }
        }
        // Très grand texte : toute la page défile, le tiroir ouvert montre toutes ses cartes.
        Group {
            if typeSize.isAccessibilitySize { ScrollView { stack }.faded() } else { stack }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .overlay(alignment: .bottom) { NoticeBubble() }
    }

    private func section(_ drawer: Drawer, _ cards: [StoredCard]) -> some View {
        let isOpen = open == drawer && !cards.isEmpty
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                toggle(drawer, isOpen)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: Space.m) {
                        Text(drawer.label)
                        Spacer(minLength: Space.s)
                        Text("\(cards.count)").monospacedDigit()
                        Image(systemName: "chevron.down").font(.caption.weight(.bold))
                            .rotationEffect(.degrees(isOpen ? 180 : 0)).opacity(cards.isEmpty ? 0.25 : 1)
                    }
                    .font(.headline.bold())
                    if open == nil, let first = cards.first { Text(first.front).font(.subheadline).lineLimit(1) }
                }
                .padding(.horizontal, 24).padding(.top, Space.l).padding(.bottom, isOpen ? Space.xs : open == nil ? 18 : 14)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .allowsHitTesting(!cards.isEmpty)
            .accessibilityLabel("\(drawer.label), \(cardCount(cards.count))")
            .accessibilityValue(isOpen ? "Ouvert" : "")
            if isOpen {
                if typeSize.isAccessibilitySize {
                    LazyVStack(spacing: 0) { CardRows(cards: cards, arriving: arriving == drawer) }.padding(.bottom, Space.s)
                } else {
                    FittedScroll(guess: 65 * CGFloat(cards.count)) { LazyVStack(spacing: 0) { CardRows(cards: cards, arriving: arriving == drawer) } }.padding(.bottom, Space.s)
                }
            }
        }
    }

    private func toggle(_ drawer: Drawer, _ isOpen: Bool) {
        touched = drawer
        arriving = isOpen || reduceMotion ? nil : drawer
        open = isOpen ? nil : drawer
        guard arriving != nil else { return }
        Task {
            try? await Task.sleep(for: .seconds(0.5))
            // Une carte qui arrive plus tard, en faisant défiler, est déjà en place.
            if arriving == drawer { arriving = nil }
        }
    }

    @ViewBuilder private func results(_ shown: [StoredCard]) -> some View {
        let byId = Dictionary(shown.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let found = MyCards.filter(MyCards.index(shown.map(\.card)).cards, query: query, document: nil).compactMap { byId[$0.card.id] }
        ScrollView {
            RowGroup {
                if found.isEmpty {
                    Text("Aucune carte trouvée").font(.headline).frame(maxWidth: .infinity, alignment: .leading).padding(20)
                } else {
                    CardRows(cards: found, query: query)
                }
            }
            .padding(.bottom, Space.xl)
        }
        .scrollDismissesKeyboard(.immediately)
        .faded()
    }
}

private extension Drawer {
    var label: String {
        switch self {
        case .now: "Maintenant"
        case .week: "D'ici 7 jours"
        case .later: "Plus tard"
        case .fresh: "Nouvelles"
        }
    }
}

/// Défilement qui prend la hauteur de son contenu, sans dépasser la place disponible.
struct FittedScroll<Content: View>: View {
    @ViewBuilder let content: () -> Content
    @State private var height: CGFloat

    /// `guess` : hauteur probable, pour s'ouvrir d'un seul mouvement avant d'avoir mesuré le contenu.
    init(guess: CGFloat = 0, @ViewBuilder content: @escaping () -> Content) {
        self.content = content
        _height = State(initialValue: guess)
    }

    var body: some View {
        ScrollView(content: content)
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentSize.height } action: { height = $1 }
            .faded()
            .frame(maxHeight: max(height, 1))
            .animation(.spring(duration: 0.42, bounce: 0.25), value: height)
    }
}
#endif
