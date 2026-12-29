#if os(macOS)
import SwiftData
import SwiftUI
import VaultCardsCore

/// Brouillons proposés par l'IA. Un brouillon n'entre en révision qu'une fois accepté.
struct DraftsList: View {
    let drafts: [StoredCard]

    @Environment(\.modelContext) private var context
    @Environment(SyncService.self) private var sync
    @Environment(Notices.self) private var notices
    @State private var editing: StoredCard?

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            ViewThatFits(in: .horizontal) {
                HStack { header }
                VStack(alignment: .leading, spacing: Space.m) { header }
            }
            ForEach(drafts) { draft in
                VStack(alignment: .leading, spacing: Space.m) {
                    VStack(alignment: .leading, spacing: Space.s) {
                        Text(draft.front).font(.headline)
                        Text(draft.back)
                        Text(([draft.sourceTitle].compactMap { $0 } + draft.tags).joined(separator: " · "))
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    Divider()
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: Space.s) { actions(draft) }
                        VStack(alignment: .leading, spacing: Space.s) { actions(draft) }
                    }
                    .buttonStyle(.bordered)
                }
                .cardSurface()
            }
        }
        .sheet(item: $editing) { CardEditor(card: $0) }
    }

    @ViewBuilder private var header: some View {
        Text("Relis chaque carte avant de l'ajouter à tes révisions.").foregroundStyle(.secondary)
        Spacer(minLength: 0)
        Button("Tout accepter") {
            let count = drafts.count
            CardActions.accept(drafts, context, sync)
            notices.show(count > 1 ? "\(count) cartes ajoutées" : "Carte ajoutée")
        }
        .modifier(PrimaryStyle())
    }

    @ViewBuilder private func actions(_ draft: StoredCard) -> some View {
        Button("Accepter", systemImage: "checkmark") {
            CardActions.accept([draft], context, sync)
            notices.show("Carte ajoutée")
        }
        Button("Modifier", systemImage: "pencil") { editing = draft }
        Button("Rejeter", systemImage: "xmark", role: .destructive) {
            CardActions.delete(draft, as: "Brouillon rejeté", context, sync, notices)
        }
    }
}
#endif
