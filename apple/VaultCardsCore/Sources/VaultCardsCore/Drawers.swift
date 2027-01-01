import Foundation

/// Tiroirs d'un tag ouvert, dans l'ordre de l'écran. Chaque carte est dans un seul tiroir.
public enum Drawer: CaseIterable, Hashable, Sendable {
    /// Échéance arrivée ou passée.
    case now
    case week, later
    /// Jamais révisée.
    case fresh
}

/// Cartes vivantes rangées par tiroir : échéance la plus proche d'abord, nouvelles dans l'ordre de révision.
public func drawers(_ cards: [Card], _ reviews: [Review], now: Millis) -> [Drawer: [Card]] {
    let week: Millis = 7 * 86_400_000
    let items = scheduleItems(cards, byCard(reviews))
    let seen = items.filter { $0.state.state != .new }.sorted { ($0.state.due, $0.card.id) < ($1.state.due, $1.card.id) }
    let fresh = items.filter { $0.state.state == .new }.sorted(by: freshOrder)
    return Dictionary(grouping: seen + fresh) { item in
        if item.state.state == .new { return .fresh }
        return item.state.due <= now ? .now : item.state.due <= now + week ? .week : .later
    }.mapValues { $0.map(\.card) }
}
