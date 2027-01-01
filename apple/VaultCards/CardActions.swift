import SwiftData
import VaultCardsCore

/// Changements d'une carte communs aux écrans : enregistrés, puis envoyés à la synchro.
@MainActor
enum CardActions {
    /// Suppression douce : la carte garde son historique de révisions. « Annuler » la rétablit.
    static func delete(_ card: StoredCard, as text: String, _ context: ModelContext, _ sync: SyncService, _ notices: Notices) {
        setDeleted(card, true, context, sync)
        notices.show(text) { setDeleted(card, false, context, sync) }
    }

    static func discard(_ cards: [StoredCard], _ context: ModelContext, _ sync: SyncService) {
        for card in cards {
            card.deletedAt = .now
            card.touch()
        }
        try? context.save()
        sync.soon(context)
    }

    static func accept(_ drafts: [StoredCard], _ context: ModelContext, _ sync: SyncService) {
        for draft in drafts {
            draft.status = CardStatus.active.rawValue
            draft.touch()
        }
        try? context.save()
        sync.soon(context)
    }

    /// Ajoute des tags à des cartes qui n'en ont pas. « Annuler » les retire.
    static func tag(_ cards: [StoredCard], _ tags: [String], _ context: ModelContext, _ sync: SyncService, _ notices: Notices) {
        set(tags, on: cards, context, sync)
        notices.show(cards.count > 1 ? "\(cards.count) cartes modifiées" : "Carte modifiée") {
            // Une carte modifiée entre-temps garde ce changement.
            set([], on: cards.filter { $0.tags == tags }, context, sync)
        }
    }

    static func set(_ tags: [String], on cards: [StoredCard], _ context: ModelContext, _ sync: SyncService) {
        for card in cards {
            card.tags = tags
            card.touch()
        }
        try? context.save()
        sync.soon(context)
    }

    private static func setDeleted(_ card: StoredCard, _ deleted: Bool, _ context: ModelContext, _ sync: SyncService) {
        card.deletedAt = deleted ? .now : nil
        card.touch()
        try? context.save()
        sync.soon(context)
    }
}
