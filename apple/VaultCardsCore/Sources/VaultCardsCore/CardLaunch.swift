import Foundation

/// Carte qu'on lance sur le côté, sans interface. `x` : décalage en points, négatif à gauche. Vitesses en points par seconde.
public enum CardLaunch {
    /// Au-delà, la carte part.
    public static let threshold = 90.0
    /// Vitesse de départ quand on touche un bouton.
    public static let tap = 500.0

    public enum Side: Sendable { case left, right }

    /// Côté du départ quand le doigt se lève. nil : la carte revient.
    public static func release(at x: Double, velocity: Double) -> Side? {
        let reached = x + velocity * 0.15
        guard abs(reached) > threshold, reached * x > 0 else { return nil }
        return reached < 0 ? .left : .right
    }

    /// Côté visé, doigt posé.
    public static func aimed(at x: Double) -> Side? { abs(x) <= threshold ? nil : x < 0 ? .left : .right }

    /// Part du trajet faite par la carte du dessous pendant le geste.
    public static func advance(at x: Double) -> Double { 0.55 * min(1, abs(x) / 110) }

    /// Part de la montée du bouton visé, entre 0 et 1.
    public static func lift(at x: Double, toward side: Side) -> Double {
        guard abs(x) > 20, (x < 0) == (side == .left) else { return 0 }
        return min(1, abs(x) / threshold)
    }
}
