#if os(iOS)
import SwiftUI
import VaultCardsCore

/// Place d'une carte dans la pile. Elle garde la même vue de l'une à l'autre : la suivante finit son trajet en devenant
/// celle du dessus, et une carte rendue par « Annuler » revient d'où elle est partie.
enum CardRole { case next, front, gone }

/// Ce que la carte du dessus partage avec les boutons et avec la carte suivante.
@MainActor @Observable final class Hand {
    enum Order { case toggle, rate(Rating), leave(CardLaunch.Side) }
    struct Ask: Equatable {
        let id = UUID()
        let order: Order
        static func == (a: Ask, b: Ask) -> Bool { a.id == b.id }
    }

    /// La réponse est visible : les notes remplacent « Voir la réponse ».
    var opened = false
    /// Décalage de la carte du dessus.
    var pull: CGFloat = 0
    /// Un lâcher noterait la carte : réponse ouverte et doigt posé.
    var held = false
    private(set) var ask: Ask?

    func send(_ order: Order) { ask = Ask(order: order) }

    var aimed: CardLaunch.Side? { held ? CardLaunch.aimed(at: pull) : nil }
    func lift(_ side: CardLaunch.Side) -> Double { held ? CardLaunch.lift(at: pull, toward: side) : 0 }
}

/// Départ d'une carte. Il commence une fois la carte passée au-dessus de la suivante : plus tôt, il serait sans animation.
struct Flight {
    let x: CGFloat
    let up: CGFloat
    let animation: Animation

    /// Vers un côté, avec la vitesse du doigt.
    init(_ side: CardLaunch.Side, from x: CGFloat, speed: CGFloat, width: CGFloat) {
        let end = width * (side == .left ? -1.7 : 1.7), left = end - x
        // Un bouton touché n'a pas de sens : la vitesse va vers la sortie.
        (self.x, up, animation) = (end, 0, .thrown(0.55, bounce: 0, speed: abs(speed) * (left < 0 ? -1 : 1), left: left))
    }

    /// Vers le haut.
    init(up: CGFloat, speed: CGFloat) {
        (x, self.up, animation) = (0, up, .thrown(0.55, bounce: 0, speed: speed, left: up))
    }
}

extension Animation {
    /// Ressort qui part avec la vitesse du doigt. `left` : chemin qui reste, avec son signe.
    static func thrown(_ duration: Double, bounce: Double, speed: CGFloat, left: CGFloat) -> Animation {
        .interpolatingSpring(duration: duration, bounce: bounce, initialVelocity: abs(left) < 1 ? 0 : min(20, max(-20, speed / left)))
    }
}

extension View {
    /// Place et mouvement d'une carte de la pile.
    /// `middle` : milieu de la carte, en part de la hauteur de la vue.
    func launching(_ role: CardRole, hand: Hand, x: CGFloat, up: CGFloat = 0, middle: CGFloat) -> some View {
        modifier(Launching(role: role, hand: hand, x: x, up: up, middle: middle))
    }

    /// Bouton visé par le geste : il monte et grandit.
    func bumped(_ amount: Double) -> some View { modifier(Bumped(amount: amount)) }
}

private struct Launching: ViewModifier {
    let role: CardRole
    let hand: Hand
    let x: CGFloat
    let up: CGFloat
    let middle: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let way = role == .next ? CardLaunch.advance(at: hand.pull) : 1
        content
            .rotationEffect(reduceMotion ? .zero : .degrees(Double(x / 28)), anchor: UnitPoint(x: 0.5, y: middle))
            .offset(x: x, y: -up)
            .scaleEffect(reduceMotion ? 1 : 0.93 + 0.07 * way, anchor: .top)
            .offset(y: reduceMotion ? 0 : 26 * (1 - way))
            .animation(reduceMotion || role != .front ? nil : .spring(duration: 0.45, bounce: 0.28), value: role)
            // Au repos, rien ne dépasse de la carte du dessus.
            .opacity(role == .next && (way < 0.02 || reduceMotion) || role == .gone && reduceMotion ? 0 : 1)
            .animation(nil, value: role)
            .allowsHitTesting(role == .front)
            // Sans conteneur, l'ordre de lecture change quand la carte passe devant.
            .accessibilityElement(children: .contain)
            .accessibilityHidden(role != .front)
    }
}

private struct Bumped: ViewModifier {
    let amount: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .scaleEffect(reduceMotion ? 1 : 1 + 0.07 * amount).offset(y: reduceMotion ? 0 : -8 * amount)
            .animation(.spring(duration: 0.3, bounce: 0.3), value: amount)
    }
}
#endif
