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

    static func accept(_ drafts: [StoredCard], _ context: ModelContext, _ sync: SyncService) {
        for draft in drafts {
            draft.status = CardStatus.active.rawValue
            draft.touch()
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
