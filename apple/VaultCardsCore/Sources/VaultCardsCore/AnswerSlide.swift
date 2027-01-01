import Foundation

/// Geste qui ouvre, fait défiler et replie la réponse sous la question, sans interface.
/// `hidden` : hauteur de réponse cachée sous la question. 0, le début est visible ; `end`, la fin ; `folded`, repliée.
/// Vitesses en points par milliseconde, positives quand la réponse remonte sous la question.
public struct AnswerSlide: Equatable, Sendable {
    /// Ce qui dépasse sous la question quand la réponse est repliée.
    public static let peek = 11.0
    /// La réponse commence cachée sous la question, là où celle-ci a encore toute sa largeur : sinon les bords dépassent.
    public static let tuck = 36.0
    /// Au-delà, le doigt glisse ; en deçà, il touche.
    public static let tapDistance = 6.0
    /// Doigt immobile plus longtemps : aucun élan.
    public static let restDelay = 0.08
    /// Durée d'une ouverture ou d'un repli, en secondes.
    public static let settle = 0.32

    private static let openDistance = 40.0, flick = 0.4, foldShare = 0.3, endMargin = 24.0, momentum = 260.0

    public let folded: Double
    public let end: Double

    /// `answer` : hauteur de la réponse, partie glissée sous la question comprise. `room` : place sous la question.
    public init(answer: Double, room: Double) {
        folded = max(0, answer - Self.tuck - Self.peek)
        end = min(folded, max(0, answer - Self.tuck - max(0, room - 20)))
    }

    public struct Target: Equatable, Sendable {
        public var hidden: Double
        public var open: Bool
        public var duration: Double
    }

    /// Position pendant le geste, bornée entre ouverte et repliée.
    public func dragged(from start: Double, by up: Double) -> Double { min(folded, max(0, start + up)) }

    /// Où la réponse s'arrête quand le doigt se lève.
    public func release(at hidden: Double, from start: Double, wasOpen: Bool, velocity: Double) -> Target {
        let open = Target(hidden: 0, open: true, duration: Self.settle)
        let fold = Target(hidden: folded, open: false, duration: Self.settle)
        guard wasOpen else { return start - hidden > Self.openDistance || velocity < -Self.flick ? open : fold }
        if hidden > end {
            let flicked = velocity > Self.flick && start >= end - Self.endMargin
            // Un élan venu du milieu du texte s'arrête à la fin : replier demande un second geste.
            let pulled = velocity <= Self.flick && hidden - end > Self.foldShare * (folded - end)
            return flicked || pulled ? fold : Target(hidden: end, open: true, duration: Self.settle)
        }
        guard velocity != 0 else { return Target(hidden: hidden, open: true, duration: 0) }
        return Target(hidden: min(end, max(0, hidden + velocity * Self.momentum)), open: true,
                      duration: min(0.9, 0.24 + abs(velocity) * Self.momentum / 1_000))
    }
}
