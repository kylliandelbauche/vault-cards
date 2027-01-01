#if os(iOS)
import SwiftUI
import VaultCardsCore

/// La question reste en place ; la réponse glisse dessous. Tirer vers le bas ou toucher l'ouvre, glisser vers le haut la
/// fait défiler puis la replie. Ouverte, la carte se note avec les trois boutons, ou en glissant à gauche ou à droite.
struct ReviewCard: View {
    let item: SessionItem
    let role: CardRole
    let hand: Hand
    let review: (String) -> Void
    let browse: (String) -> Void
    let addTag: () -> Void
    let edit: () -> Void
    let delete: () -> Void
    let rate: (Rating) -> Void

    @Environment(\.tagBook) private var book
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .title2) private var questionLine: CGFloat = 28

    @State private var opened: Bool
    /// Hauteur de réponse cachée sous la question. nil : repliée.
    @State private var hidden: Double?
    /// Position affichée, même au milieu d'une animation : le doigt reprend la réponse là où elle est.
    @State private var shown = Shown()
    @State private var answerHeight: CGFloat = 0
    @State private var questionHeight: CGFloat = 0
    @State private var tagLineHeight: CGFloat = 0
    /// La question dépasse sa place : glisser dessus fait défiler son texte.
    @State private var questionScrolls = false

    @State private var move: Move?
    @State private var drag: CGFloat = 0
    /// « Moyen » fait partir la carte vers le haut.
    @State private var lift: CGFloat = 0
    @State private var flight: Flight?
    /// Le menu « … » n'hérite pas du fondu de la carte : il a le sien.
    @State private var appeared = false
    @GestureState private var touching = false

    private final class Shown { var hidden = 0.0 }

    private struct Move {
        enum Kind { case ignored, swipe, slide }
        let kind: Kind
        let start: Double
        var last: Date
    }

    init(item: SessionItem, role: CardRole, hand: Hand, opened: Bool, review: @escaping (String) -> Void, browse: @escaping (String) -> Void,
         addTag: @escaping () -> Void, edit: @escaping () -> Void, delete: @escaping () -> Void,
         rate: @escaping (Rating) -> Void) {
        (self.item, self.role, self.hand) = (item, role, hand)
        (self.review, self.browse, self.addTag, self.edit, self.delete, self.rate) = (review, browse, addTag, edit, delete, rate)
        _opened = State(initialValue: opened)
        _hidden = State(initialValue: opened ? 0 : nil)
        // La carte du dessous est déjà prête, sans fondu.
        _appeared = State(initialValue: role == .next)
    }

    private var strata: Strata { book.strata(item.card.displayTags) }

    var body: some View {
        GeometryReader { space in
                let slide = AnswerSlide(answer: answerHeight, room: space.size.height - questionHeight)
                card(slide, space.size.height)
                    // D'un seul bloc : pendant un fondu, la réponse ne se voit pas à travers la question.
                    .compositingGroup()
                    .opacity(appeared ? 1 : 0)
                    .padding(.horizontal, Strata.gutter).column()
                    .frame(maxHeight: .infinity, alignment: .top)
                    .contentShape(Rectangle())
                    .launching(role, hand: hand, x: drag, up: lift, middle: min(1, questionHeight / max(1, space.size.height)))
                    .coordinateSpace(.named("card"))
                    .simultaneousGesture(gesture(slide, space.size))
                    .onChange(of: hand.ask) { _, ask in
                        guard role == .front else { return }
                        switch ask?.order {
                        case .toggle: toggle()
                        case .rate(let rating): leave(rating, speed: CardLaunch.tap, space.size)
                        default: break
                        }
                    }
        }
        .onAppear { withAnimation(.smooth) { appeared = true } }
        .onChange(of: role == .front && opened, initial: true) { if role == .front { hand.opened = opened } }
        .onChange(of: role) { _, now in
            switch now {
            case .front:
                hand.opened = opened
                // Rendue par « Annuler » alors qu'elle partait encore.
                if drag != 0 || lift != 0 { withAnimation(reduceMotion ? nil : .spring(duration: 0.5, bounce: 0.3)) { (drag, lift) = (0, 0) } }
            case .next: (opened, hidden, drag, lift) = (false, nil, 0, 0)
            case .gone:
                if let flight { withAnimation(flight.animation) { (drag, lift) = (flight.x, flight.up) } }
            }
        }
        .onChange(of: touching) { _, now in
            // Geste interrompu par le système : la carte revient en place.
            if !now, let move, role == .front {
                if move.kind == .slide { settle(opened ? 0 : nil) }
                self.move = nil
                back()
            }
        }
        .onChange(of: item.card.back) { (opened, hidden) = (false, nil) }
    }

    // MARK: Couches

    private func card(_ slide: AnswerSlide, _ height: CGFloat) -> some View {
        let now = hidden ?? slide.folded
        let room = max(0, height - questionHeight + AnswerSlide.tuck)
        return ZStack(alignment: .top) {
            answer
                .modifier(Slide(hidden: now, shown: shown))
                .frame(height: room, alignment: .top)
                .mask {
                    // La réponse reste entière sous la question ; son ombre, sur les côtés, commence en fondu.
                    ZStack {
                        FadeMask(before: false, after: now < slide.end - 1).padding(.horizontal, 40)
                        FadeMask(before: true, after: now < slide.end - 1)
                    }
                }
                .contentShape(Rectangle().size(width: 2_000, height: min(room, max(0, answerHeight - now))))
                .onTapGesture { toggle() }
                .padding(.top, max(0, questionHeight - AnswerSlide.tuck))
                .opacity(answerHeight > 0 && questionHeight > 0 ? 1 : 0)
            question(height)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { questionHeight = $0 }
                .onTapGesture { toggle() }
        }
    }

    private func question(_ height: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: Space.s) {
                tagLine
                // Dans son propre conteneur, comme les tags : sinon VoiceOver lui donne toute la carte pour zone
                // quand la carte du dessous passe devant.
                ScrollView(.horizontal) {
                    Menu {
                        Button("Modifier", systemImage: "pencil", action: edit)
                        Button("Supprimer", systemImage: "trash", role: .destructive, action: delete)
                    } label: {
                        Image(systemName: "ellipsis").font(.headline).dynamicTypeSize(...DynamicTypeSize.accessibility1)
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                            .opacity(appeared ? 1 : 0)
                    }
                    .accessibilityLabel("Actions de la carte")
                }
                .scrollDisabled(true).scrollIndicators(.hidden).frame(width: 44, height: 44)
            }
            .padding(.leading, 18).padding(.trailing, Space.s)
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named("card")).maxY } action: { tagLineHeight = $0 }
            ViewThatFits(in: .vertical) {
                questionText.onAppear { questionScrolls = false }
                ScrollView { questionText }.faded().onAppear { questionScrolls = true }
            }
            .frame(maxHeight: min(questionLine * 8, max(questionLine * 2, height * 0.62 - 90)))
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 24)
        }
        .padding(.top, 18).padding(.bottom, 22)
        .stratum(0, fill: Strata.top)
    }

    private var questionText: some View {
        Text(item.card.front).font(.title2.bold()).fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder private var tagLine: some View {
        let tags = item.card.displayTags
        if tags.isEmpty {
            Button(action: addTag) {
                Label("Ajouter un tag", systemImage: "plus").font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 14).frame(minHeight: 44)
                    .background(Color.primary.opacity(0.1), in: Capsule())
            }
            .buttonStyle(PressStyle())
            Spacer(minLength: 0)
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    ForEach(Array(tags.enumerated()), id: \.element) { index, name in
                        let style = book.style(name)
                        Menu {
                            Button("Réviser ce tag", systemImage: "rectangle.portrait.on.rectangle.portrait") { review(name) }
                            Button("Voir ses cartes", systemImage: "square.grid.2x2") { browse(name) }
                        } label: {
                            TagBubble(style: style, look: index == 0 ? .main : .plain, fill: style.strata.layer(0), raised: false)
                        }
                        .accessibilityLabel("Tag \(name)")
                    }
                }
            }
            .faded(.horizontal)
        }
    }

    private var answer: some View {
        Text(AnswerText.display(item.card.back)).font(.body).lineSpacing(3)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 24).padding(.top, Space.l).padding(.bottom, 30)
            .overlay(alignment: .bottom) {
                Capsule().fill(.primary.opacity(0.25)).frame(width: 36, height: 5).padding(.bottom, 10)
                    // Repliée, la réponse ne montre qu'un bord vide.
                    .opacity(hidden == nil ? 0 : 1)
            }
            .stratum(1, fill: strata.layer(0))
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { answerHeight = $0 }
            .accessibilityHidden(!opened)
    }

    // MARK: Gestes

    private func gesture(_ slide: AnswerSlide, _ size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: AnswerSlide.tapDistance, coordinateSpace: .named("card"))
            .updating($touching) { _, state, _ in state = true }
            .onChanged { value in
                guard role == .front else { return }
                if move == nil {
                    let kind = kind(value)
                    move = Move(kind: kind, start: kind == .slide ? min(shown.hidden, slide.folded) : 0, last: value.time)
                }
                move?.last = value.time
                switch move?.kind {
                case .swipe:
                    // Réponse fermée : la carte résiste et ne se note pas.
                    drag = value.translation.width * (opened ? 1 : 0.5)
                    hand.pull = drag
                    hand.held = opened
                case .slide: hidden = slide.dragged(from: move?.start ?? 0, by: -value.translation.height)
                default: break
                }
            }
            .onEnded { value in
                guard let move, role == .front else { return }
                self.move = nil
                switch move.kind {
                case .ignored: break
                case .swipe:
                    let still = value.time.timeIntervalSince(move.last) > AnswerSlide.restDelay
                    let speed = still ? 0 : value.velocity.width
                    if opened, let side = CardLaunch.release(at: drag, velocity: speed) {
                        leave(side == .left ? .again : .good, speed: speed, size)
                    } else {
                        back(speed * (opened ? 1 : 0.5))
                    }
                case .slide:
                    let still = value.time.timeIntervalSince(move.last) > AnswerSlide.restDelay
                    let target = slide.release(at: hidden ?? slide.folded, from: move.start, wasOpen: opened,
                                               velocity: still ? 0 : -value.velocity.height / 1_000)
                    if let duration = target.duration {
                        withAnimation(reduceMotion || duration == 0 ? nil : .timingCurve(0.215, 0.61, 0.355, 1, duration: duration)) {
                            hidden = target.hidden
                        }
                    } else {
                        let left = target.hidden - (hidden ?? slide.folded)
                        // La vitesse du doigt, rapportée au chemin qui reste.
                        let speed = still || abs(left) < 1 ? 0 : -value.velocity.height / left
                        settle(target.open ? target.hidden : nil, speed: min(12, max(-12, speed)))
                    }
                }
            }
    }

    /// La ligne de tags et une longue question glissent pour elles-mêmes, sans ouvrir ni noter.
    private func kind(_ value: DragGesture.Value) -> Move.Kind {
        let start = value.startLocation.y
        if start < tagLineHeight { return .ignored }
        if abs(value.translation.width) > abs(value.translation.height) { return .swipe }
        return questionScrolls && start < questionHeight ? .ignored : .slide
    }

    private func settle(_ target: Double?, speed: Double = 0) {
        withAnimation(reduceMotion ? nil : .interpolatingSpring(duration: 0.45, bounce: 0.12, initialVelocity: speed)) {
            hidden = target
            opened = target != nil
        }
    }

    private func toggle() {
        guard role == .front else { return }
        settle(opened ? nil : 0)
    }

    private func back(_ speed: CGFloat = 0) {
        hand.held = false
        withAnimation(reduceMotion ? nil : .thrown(0.5, bounce: 0.3, speed: speed, left: -drag)) {
            drag = 0
            hand.pull = 0
        }
    }

    /// La carte part du côté de sa note, « Moyen » vers le haut. La note est enregistrée tout de suite : la suivante n'attend pas.
    private func leave(_ rating: Rating, speed: CGFloat, _ size: CGSize) {
        guard opened, role == .front else { return }
        hand.held = false
        flight = switch rating {
        case .hard: Flight(up: size.height * 1.2, speed: speed)
        case .again: Flight(.left, from: drag, speed: speed, width: size.width)
        case .good: Flight(.right, from: drag, speed: speed, width: size.width)
        }
        rate(rating)
    }

    /// Décale la réponse et note la position réellement affichée.
    private struct Slide: ViewModifier, Animatable {
        var hidden: Double
        let shown: Shown

        var animatableData: Double {
            get { hidden }
            set { hidden = newValue }
        }

        func body(content: Content) -> some View {
            shown.hidden = hidden
            return content.offset(y: -hidden)
        }
    }
}

/// Boutons sous la carte : « Voir la réponse », ou les trois notes. Ils restent en place d'une carte à l'autre.
struct RatingBar: View {
    let item: SessionItem
    let hand: Hand

    @Environment(\.dynamicTypeSize) private var typeSize
    /// Délais affichés. Ils ne changent pas pendant que les notes redescendent.
    @State private var delays: [Rating: String] = [:]

    var body: some View {
        Group {
            // Très grand texte : les notes prennent trois lignes, et leur place n'est prise qu'une fois la réponse ouverte.
            if typeSize.isAccessibilitySize {
                if hand.opened { ratings } else { see }
            } else {
                // « Relais » : le bouton descend, les notes montent l'une après l'autre.
                ZStack(alignment: .bottom) {
                    see.modifier(Relay(shown: !hand.opened, scale: 0.9, spring: .spring(duration: 0.4, bounce: 0)))
                    ratings
                }
            }
        }
        .frame(minHeight: 62, alignment: .bottom)
        .padding(.horizontal, Strata.gutter).padding(.bottom, Space.s)
        .column()
        .onChange(of: hand.opened, initial: true) { _, opened in
            guard opened else { return }
            let now = Date.now.millis, due = previewDue(item.state, now: now)
            delays = Dictionary(uniqueKeysWithValues: Rating.allCases.map { ($0, delayLabel(from: now, to: due[$0] ?? now)) })
        }
        .sensoryFeedback(.selection, trigger: hand.aimed)
    }

    private var see: some View {
        InkButton(title: "Voir la réponse") { if !hand.opened { hand.send(.toggle) } }.keyboardShortcut(.space, modifiers: [])
    }

    private var ratings: some View {
        // Très grand texte : une note par ligne, sinon les libellés sont coupés.
        let large = typeSize.isAccessibilitySize
        let bar = large ? AnyLayout(VStackLayout(spacing: Space.s)) : AnyLayout(HStackLayout(spacing: 9))
        let label = large ? AnyLayout(HStackLayout(spacing: Space.m)) : AnyLayout(VStackLayout(spacing: 1))
        return bar {
            ForEach(Array(Rating.allCases.enumerated()), id: \.element) { index, rating in
                let side: CardLaunch.Side? = rating == .again ? .left : rating == .good ? .right : nil
                let on = side != nil && hand.aimed == side
                let delay = delays[rating] ?? " "
                Button { hand.send(.rate(rating)) } label: {
                    label {
                        Text(rating.label).font(.headline).lineLimit(1).minimumScaleFactor(0.7)
                        if large { Spacer(minLength: Space.s) }
                        Text(delay).font(.footnote).lineLimit(1)
                    }
                    .foregroundStyle(on ? Strata.onInk : Color.primary)
                    .padding(.horizontal, large ? 24 : Space.xs)
                    .frame(maxWidth: .infinity, minHeight: large ? 52 : 62)
                    .raised(RoundedRectangle(cornerRadius: 24), fill: on ? Strata.ink : Strata.top)
                }
                .buttonStyle(PressStyle())
                .keyboardShortcut(KeyEquivalent(Character(String(rating.rawValue))), modifiers: [])
                .accessibilityLabel("\(rating.label), dans \(delay)")
                .bumped(side.map(hand.lift) ?? 0)
                // Départ quand le bouton a fait 12, 26 puis 40 % de sa descente. Elles repartent ensemble.
                .modifier(Relay(shown: large || hand.opened,
                                spring: .spring(duration: 0.45, bounce: 0.26).delay(hand.opened ? [0.038, 0.063, 0.087][index] : 0)))
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }

    /// Bouton qui monte de derrière la barre du bas, ou y descend. Touchable dès le départ.
    private struct Relay: ViewModifier {
        let shown: Bool
        var scale = 1.0
        let spring: Animation
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        func body(content: Content) -> some View {
            content
                .scaleEffect(shown ? 1 : scale).offset(y: shown || reduceMotion ? 0 : 100)
                .animation(reduceMotion ? nil : spring, value: shown)
                // Derrière la barre, qui est en verre, il ne doit pas se voir.
                .opacity(shown ? 1 : 0)
                .animation(reduceMotion ? nil : shown ? .linear(duration: 0.08) : .easeIn(duration: 0.2), value: shown)
                .allowsHitTesting(shown)
                .accessibilityHidden(!shown)
        }
    }
}
#endif
