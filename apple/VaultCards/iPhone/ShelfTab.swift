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
    @State private var motion = ShelfMotion()
    @State private var bar: CGFloat = 0
    /// Hauteur de la barre du bas, que la liste traverse.
    @State private var under: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var opening

    var body: some View {
        NavigationStack(path: $path) {
            VStack(spacing: 0) {
                header
                shelf
            }
            .background {
                // Haut de la barre du bas. Le clavier ne compte pas : ouvrir la recherche ne déplace pas la pile.
                Color.clear.onGeometryChange(for: [CGFloat].self) { [$0.frame(in: .global).maxY, $0.safeAreaInsets.bottom] }
                    action: { (bar, under) = ($0[0], $0[1]) }
                    .ignoresSafeArea(.keyboard)
            }
            .overlay(alignment: .bottom) { NoticeBubble() }
            .background(Strata.shelf.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .navigationTitle("Cartes")
            .navigationDestination(for: Deck.self) { deck in
                DeckView(deck: deck, rises: true, show: { path = $0.map { [$0] } ?? [] }, review: review)
                    // La page sort de la bande ; la tirer vers le bas ou depuis le bord gauche l'y ramène.
                    .navigationTransition(.zoom(sourceID: deck, in: opening))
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
        let bands = motion.line(up: tags.map(\.name))
        // La pile passerait sur les cartes trouvées.
        let piles = found.isEmpty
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
                            .matchedTransitionSource(id: Deck.untagged, in: opening)
                    }
                    .buttonStyle(.plain)
                }
                // Pas de `LazyVStack` : la pile du bas montre des bandes dont la place est encore sous l'écran.
                VStack(spacing: -Strata.overlap) {
                    ForEach(Array(tags.enumerated()), id: \.element.name) { index, tag in
                        let style = book.style(tag.name)
                        NavigationLink(value: Deck.tag(tag.name)) {
                            Band(style: style, look: .onBand, total: tag.total, today: tag.today)
                                .modifier(Elastic(index: index, fill: style.strata.band, band: bands[index], motion: motion))
                                .matchedTransitionSource(id: Deck.tag(tag.name), in: opening)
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
            .padding(.horizontal, Strata.gutter).padding(.top, Space.s)
            .padding(.bottom, under + (piles ? ShelfMotion.pile + 14 : Space.l))
            .column()
            .coordinateSpace(.named(ShelfMotion.space))
        }
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { motion.scrolled(to: $1) }
        .gesture(FingerHeight { motion.finger = $0 })
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { motion.top = $0 }
        .onChange(of: Setup(bar: bar, piles: piles, calm: reduceMotion, tags: tags.map(\.name)), initial: true) { _, now in
            (motion.bar, motion.piles, motion.calm) = (now.bar, now.piles, now.calm)
            motion.wake()
        }
        .scrollDismissesKeyboard(.immediately)
        .faded(start: 62)
        .ignoresSafeArea(.container, edges: .bottom)
    }

    private struct Setup: Equatable {
        let bar: CGFloat, piles: Bool, calm: Bool, tags: [String]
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

/// Mouvement d'une bande. Chaque bande lit le sien : l'écran ne se redessine pas pendant le défilement.
@MainActor @Observable private final class BandMotion {
    /// Retard sur le défilement, plus l'écartement quand on tire au-delà du haut.
    fileprivate(set) var shift: CGFloat = 0
    /// Contenu de la bande, effacé quand il n'en reste qu'un bord de couleur.
    fileprivate(set) var opacity = 1.0
    /// Sous la pile : cachée, sinon les ombres s'additionnent.
    fileprivate(set) var hidden = false
    @ObservationIgnored var frame = CGRect.zero
    @ObservationIgnored var lag = Spring()

    /// Ressort d'Apple, avancé à la main par pas de 4 ms : sa vitesse est gardée quand le défilement le pousse.
    struct Spring {
        var value: CGFloat = 0
        var velocity: CGFloat = 0

        /// Vrai tant qu'il bouge.
        mutating func step(to target: CGFloat, duration: CGFloat, bounce: CGFloat, _ time: CGFloat) -> Bool {
            let stiffness = pow(2 * .pi / duration, 2), damping = 4 * .pi * (1 - bounce) / duration
            var left = time
            while left > 0 {
                let dt = min(left, 0.004)
                velocity += (stiffness * (target - value) - damping * velocity) * dt
                value += velocity * dt
                left -= dt
            }
            if abs(target - value) > 0.05 || abs(velocity) > 0.5 { return true }
            (value, velocity) = (target, 0)
            return false
        }
    }
}

/// « Élastique + pile » : plus une bande est loin du doigt, plus elle suit en retard. En bas, les suivantes s'empilent.
@MainActor @Observable private final class ShelfMotion: NSObject {
    nonisolated static let space = "shelf"
    /// Hauteur de la pile au repos.
    nonisolated static let pile: CGFloat = 64

    /// Bas de la dernière bande entière. La pile finit 14 points au-dessus de la barre.
    private(set) var limit = CGFloat.infinity
    /// Hauteur de la pile, avec le souffle du défilement.
    private(set) var depth = ShelfMotion.pile

    /// Haut de la liste et haut de la barre du bas, à l'écran.
    @ObservationIgnored var top: CGFloat = 0 { didSet { wake() } }
    @ObservationIgnored var bar: CGFloat = 0
    @ObservationIgnored var piles = true
    /// Réduire les animations : la pile reste, elle ne dépend que de la position.
    @ObservationIgnored var calm = false
    /// Hauteur du doigt dans la liste, gardée après le lever.
    @ObservationIgnored var finger: CGFloat = 200
    @ObservationIgnored private var scroll: CGFloat = 0
    @ObservationIgnored private var last: CGFloat = 0
    @ObservationIgnored private var breath = BandMotion.Spring()
    @ObservationIgnored private var all: [String: BandMotion] = [:]
    @ObservationIgnored private var bands: [BandMotion] = []
    @ObservationIgnored private var link: CADisplayLink?
    @ObservationIgnored private var time: CFTimeInterval = 0

    func line(up tags: [String]) -> [BandMotion] {
        bands = tags.map { tag in
            if let band = all[tag] { return band }
            let band = BandMotion()
            all[tag] = band
            return band
        }
        return bands
    }

    func scrolled(to scroll: CGFloat) {
        self.scroll = scroll
        wake()
    }

    func wake() {
        guard link == nil else { return }
        time = 0
        link = CADisplayLink(target: self, selector: #selector(tick))
        link?.add(to: .main, forMode: .common)
    }

    /// Place d'une bande sous la limite : de plus en plus serrée.
    nonisolated static func piled(_ y: CGFloat, limit: CGFloat, depth: CGFloat) -> CGFloat {
        y > limit ? limit + depth * (1 - exp(-(y - limit) / depth)) : y
    }

    @objc private func tick(_ link: CADisplayLink) {
        let dt = time == 0 ? 1 / 60 : min(0.034, link.timestamp - time)
        time = link.timestamp
        let moved = scroll - last
        last = scroll
        var busy = moved != 0

        let bottom = piles && bar > top ? bar - top - Self.pile - 14 : .infinity
        if limit != bottom { limit = bottom }
        busy = breath.step(to: calm ? 0 : min(22, max(-22, moved / dt / 90)), duration: 0.45, bounce: 0.3, dt) || busy
        if depth != Self.pile + breath.value { depth = Self.pile + breath.value }

        var above = -CGFloat.infinity
        for (index, band) in bands.enumerated() {
            let rest = band.frame.maxY - scroll
            if calm || rest < -200 || rest > bar - top + 400 {
                band.lag = .init()
            } else {
                let half = (band.frame.height - (index == 0 ? 0 : Strata.overlap)) / 2
                let part = min(0.5, abs(rest - half - finger) / 1_500)
                band.lag.value += min(2_600 * dt, max(-2_600 * dt, moved)) * part
                busy = band.lag.step(to: 0, duration: 0.5, bounce: 0.22, dt) || busy
            }
            let shift = band.lag.value + (calm ? 0 : max(0, -scroll) * CGFloat(min(index, 12)) * 0.07)
            if band.shift != shift { band.shift = shift }
            let y = Self.piled(rest + shift, limit: limit, depth: depth), gap = y - above
            above = y
            let opacity = y > limit && index > 0 ? min(1, max(0, (gap - 34) / 24)) : 1
            if band.opacity != opacity { band.opacity = opacity }
            let hidden = y > limit && index > 0 && gap < 3
            if band.hidden != hidden { band.hidden = hidden }
        }
        if !busy {
            self.link?.invalidate()
            self.link = nil
        }
    }
}

private struct Elastic: ViewModifier {
    let index: Int
    let fill: Color
    let band: BandMotion
    let motion: ShelfMotion

    func body(content: Content) -> some View {
        let (shift, limit, depth) = (band.shift, motion.limit, motion.depth)
        content
            .opacity(band.opacity)
            .stratum(index, fill: fill)
            .opacity(band.hidden ? 0 : 1)
            // Calculé avec la position du moment : la pile ne tremble pas pendant le défilement.
            .visualEffect { view, place in
                let y = place.frame(in: .scrollView(axis: .vertical)).maxY
                return view.offset(y: ShelfMotion.piled(y + shift, limit: limit, depth: depth) - y)
            }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(ShelfMotion.space)) } action: {
                band.frame = $0
                motion.wake()
            }
    }
}

/// Hauteur du doigt dans la liste, sans gêner le défilement ni le toucher.
private struct FingerHeight: UIGestureRecognizerRepresentable {
    let moved: (CGFloat) -> Void

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let touch = UILongPressGestureRecognizer()
        touch.minimumPressDuration = 0
        touch.allowableMovement = .greatestFiniteMagnitude
        touch.cancelsTouchesInView = false
        touch.delaysTouchesEnded = false
        touch.delegate = context.coordinator
        return touch
    }

    func handleUIGestureRecognizerAction(_ touch: UILongPressGestureRecognizer, context: Context) {
        if touch.state == .began || touch.state == .changed { moved(context.converter.localLocation.y) }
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
    /// Les premières lignes montent l'une après l'autre.
    var arriving = false

    @Environment(\.modelContext) private var context
    @Environment(SyncService.self) private var sync
    @Environment(Notices.self) private var notices
    @State private var editing: StoredCard?

    var body: some View {
        ForEach(Array(cards.enumerated()), id: \.element.id) { index, card in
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
            .modifier(Arrival(rank: index, waits: arriving && index < 8))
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

/// Ligne d'un tiroir qui s'ouvre : elle monte en fondu, d'autant plus tard qu'elle est basse.
private struct Arrival: ViewModifier {
    let rank: Int
    @State private var here: Bool

    init(rank: Int, waits: Bool) {
        self.rank = rank
        _here = State(initialValue: !waits)
    }

    func body(content: Content) -> some View {
        content
            .opacity(here ? 1 : 0)
            .offset(y: here ? 0 : 25 + 20 * CGFloat(rank))
            .onAppear {
                if !here { withAnimation(.spring(duration: 0.42 + 0.09 * Double(rank), bounce: 0.21)) { here = true } }
            }
    }
}
#endif
