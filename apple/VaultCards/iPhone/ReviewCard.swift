#if os(iOS)
import SwiftUI
import VaultCardsCore

/// La question reste en place ; la réponse glisse dessous. Tirer vers le bas ou toucher l'ouvre, glisser vers le haut la
/// fait défiler puis la replie. Ouverte, la carte se note avec les trois boutons, ou en glissant à gauche ou à droite.
struct ReviewCard: View {
    let item: SessionItem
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
    /// Le menu « … » n'hérite pas du fondu de la carte : il a le sien.
    @State private var appeared = false
    @State private var leaving = false
    @GestureState private var touching = false

    private final class Shown { var hidden = 0.0 }

    private struct Move {
        enum Kind { case ignored, swipe, slide }
        let kind: Kind
        let start: Double
        var last: Date
    }

    init(item: SessionItem, opened: Bool, review: @escaping (String) -> Void, browse: @escaping (String) -> Void,
         addTag: @escaping () -> Void, edit: @escaping () -> Void, delete: @escaping () -> Void,
         rate: @escaping (Rating) -> Void) {
        self.item = item
        (self.review, self.browse, self.addTag, self.edit, self.delete, self.rate) = (review, browse, addTag, edit, delete, rate)
        _opened = State(initialValue: opened)
        _hidden = State(initialValue: opened ? 0 : nil)
    }

    private var strata: Strata { book.strata(item.card.displayTags) }

    /// Note visée par le geste.
    private var aimed: Rating? { drag < -80 ? .again : drag > 80 ? .good : nil }

    var body: some View {
        VStack(spacing: Space.m) {
            GeometryReader { space in
                let slide = AnswerSlide(answer: answerHeight, room: space.size.height - questionHeight)
                card(slide, space.size.height)
                    // D'un seul bloc : pendant un fondu, la réponse ne se voit pas à travers la question.
                    .compositingGroup()
                    .padding(.horizontal, Strata.gutter).column()
                    .frame(maxHeight: .infinity, alignment: .top)
                    .contentShape(Rectangle())
                    .offset(x: drag, y: -lift)
                    .rotationEffect(reduceMotion ? .zero : .degrees(Double(drag / 28)), anchor: .bottom)
                    .coordinateSpace(.named("card"))
                    .simultaneousGesture(gesture(slide))
            }
            .overlay(alignment: .bottom) { NoticeBubble() }
            // Au-dessus des boutons : une carte notée passe devant l'en-tête, pas derrière.
            bar.zIndex(1)
        }
        .onAppear { withAnimation(.smooth) { appeared = true } }
        .onChange(of: touching) { _, now in
            // Geste interrompu par le système : la carte revient en place.
            if !now, let move, !leaving {
                if move.kind == .slide { settle(opened ? 0 : nil, AnswerSlide.settle) }
                self.move = nil
                withAnimation(.bouncy) { drag = 0 }
            }
        }
        .onChange(of: item.card.back) { (opened, hidden) = (false, nil) }
        .sensoryFeedback(.selection, trigger: aimed)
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

    private func gesture(_ slide: AnswerSlide) -> some Gesture {
        DragGesture(minimumDistance: AnswerSlide.tapDistance, coordinateSpace: .named("card"))
            .updating($touching) { _, state, _ in state = true }
            .onChanged { value in
                guard !leaving else { return }
                if move == nil {
                    let kind = kind(value)
                    move = Move(kind: kind, start: kind == .slide ? min(shown.hidden, slide.folded) : 0, last: value.time)
                }
                move?.last = value.time
                switch move?.kind {
                case .swipe: drag = value.translation.width
                case .slide: hidden = slide.dragged(from: move?.start ?? 0, by: -value.translation.height)
                default: break
                }
            }
            .onEnded { value in
                guard let move, !leaving else { return }
                self.move = nil
                switch move.kind {
                case .ignored: break
                case .swipe:
                    if let aimed { leave(aimed) } else { withAnimation(.bouncy) { drag = 0 } }
                case .slide:
                    let still = value.time.timeIntervalSince(move.last) > AnswerSlide.restDelay
                    let target = slide.release(at: hidden ?? slide.folded, from: move.start, wasOpen: opened,
                                               velocity: still ? 0 : -value.velocity.height / 1_000)
                    settle(target.open ? target.hidden : nil, target.duration)
                }
            }
    }

    /// La ligne de tags et une longue question glissent pour elles-mêmes, sans ouvrir ni noter.
    private func kind(_ value: DragGesture.Value) -> Move.Kind {
        let start = value.startLocation.y
        if start < tagLineHeight { return .ignored }
        if abs(value.translation.width) > abs(value.translation.height) { return opened ? .swipe : .ignored }
        return questionScrolls && start < questionHeight ? .ignored : .slide
    }

    private func settle(_ target: Double?, _ duration: Double) {
        withAnimation(reduceMotion || duration == 0 ? nil : .timingCurve(0.215, 0.61, 0.355, 1, duration: duration)) {
            hidden = target
            opened = target != nil
        }
    }

    private func toggle() {
        guard !leaving else { return }
        settle(opened ? nil : 0, AnswerSlide.settle)
    }

    /// La carte part dans le sens de sa note, puis la note est enregistrée.
    private func leave(_ rating: Rating) {
        guard opened, !leaving else { return }
        leaving = true
        guard !reduceMotion else { return rate(rating) }
        withAnimation(.easeIn(duration: rating == .hard ? 0.24 : 0.18)) {
            switch rating {
            case .again: drag = -700
            // Juste au-delà du haut de l'écran : plus loin, l'écran resterait vide.
            case .hard: lift = min(questionHeight + answerHeight, 900) + 130
            case .good: drag = 700
            }
        } completion: { rate(rating) }
    }

    // MARK: Notes

    private var bar: some View {
        Group {
            if opened { ratings } else {
                InkButton(title: "Voir la réponse", action: toggle).keyboardShortcut(.space, modifiers: [])
            }
        }
        .frame(minHeight: 62, alignment: .bottom)
        .padding(.horizontal, Strata.gutter).padding(.bottom, Space.s)
        .column()
        .disabled(leaving)
    }

    private var ratings: some View {
        let now = Date.now.millis
        let due = previewDue(item.state, now: now)
        // Très grand texte : une note par ligne, sinon les libellés sont coupés.
        let large = typeSize.isAccessibilitySize
        let bar = large ? AnyLayout(VStackLayout(spacing: Space.s)) : AnyLayout(HStackLayout(spacing: 9))
        let label = large ? AnyLayout(HStackLayout(spacing: Space.m)) : AnyLayout(VStackLayout(spacing: 1))
        return bar {
            ForEach(Rating.allCases, id: \.self) { rating in
                let on = aimed == rating
                let delay = delayLabel(from: now, to: due[rating] ?? now)
                Button { leave(rating) } label: {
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
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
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
#endif
