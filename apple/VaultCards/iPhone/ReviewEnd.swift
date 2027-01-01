#if os(iOS)
import SwiftUI
import VaultCardsCore

/// Contenu qui défile et boutons fixés en bas, sous l'en-tête de « Réviser ».
private struct PinnedPage<Content: View, Footer: View>: View {
    @ViewBuilder let content: () -> Content
    @ViewBuilder let footer: () -> Footer

    var body: some View {
        VStack(spacing: Space.m) {
            ScrollView {
                StrataStack(content: content).padding(.horizontal, Strata.gutter).padding(.bottom, Space.xl).column()
            }
            .scrollBounceBehavior(.basedOnSize)
            .faded()
            .overlay(alignment: .bottom) { BottomMessages() }
            VStack(spacing: Space.s, content: footer)
                .padding(.horizontal, Strata.gutter).padding(.bottom, Space.s).column()
        }
    }
}

/// Fin de session.
struct ReviewEnd: View {
    let scope: ReviewScope
    let tally: SessionTally
    let next: Millis?
    /// Cartes à revoir hors des tags choisis.
    let others: Int
    let again: () -> Void
    let choose: () -> Void

    private var title: String {
        if tally.total == 0 { return "Rien à réviser" }
        return scope.isAll ? "C'est tout pour l'instant" : scope.tags.count + (scope.untagged ? 1 : 0) > 1
            ? "C'est tout pour ces tags" : "C'est tout pour ce tag"
    }

    private var detail: String {
        if others > 0 { return "Il reste \(cardCount(others)) dans les autres." }
        return next.map { "Prochaine carte dans \(delayLabel(from: Date.now.millis, to: $0))." } ?? "Aucune carte en attente."
    }

    var body: some View {
        let strata = Strata(TagTint(.green))
        PinnedPage {
            VStack(alignment: .leading, spacing: Space.xs) {
                Image(systemName: "checkmark").font(.headline).foregroundStyle(.white).frame(width: 44, height: 44)
                    .background(strata.badge, in: RoundedRectangle(cornerRadius: 16)).accessibilityHidden(true)
                    .padding(.bottom, Space.s)
                Text(title).font(.title.bold()).accessibilityAddTraits(.isHeader)
                Text(detail).font(.subheadline)
            }
            .padding(24)
            .stratum(0, fill: Strata.top)
            if tally.total > 0 {
                ForEach(Array([(Rating.good, tally.good), (.hard, tally.hard), (.again, tally.again)].enumerated()),
                        id: \.offset) { index, row in
                    HStack {
                        Text(row.0.label)
                        Spacer()
                        Text("\(row.1)").monospacedDigit()
                    }
                    .font(.headline)
                    .padding(.horizontal, 24).padding(.vertical, 14)
                    .stratum(index + 1, fill: strata.layer(index))
                    .accessibilityElement(children: .combine)
                }
            }
        } footer: {
            InkButton(title: "Réviser à nouveau", action: again)
            GlassButton(title: "Choisir des tags", action: choose)
        }
    }
}

/// Premier lancement, sans aucune carte.
struct Welcome: View {
    let create: () -> Void
    /// Retrouver les cartes d'un autre appareil. nil : un dossier est déjà choisi.
    let restore: (() -> Void)?

    private let steps = [("Crée des cartes", "Une question et une réponse. Un tag si tu veux."),
                         ("Révise chaque jour", "Réponds de tête, puis ouvre la réponse."),
                         ("Note ta réponse", "L'app choisit quand te remontrer la carte.")]

    var body: some View {
        PinnedPage {
            Text("Retiens ce que tu apprends").font(.title.bold()).padding(24)
                .stratum(0, fill: Strata.top)
                .accessibilityAddTraits(.isHeader)
            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                VStack(alignment: .leading, spacing: 2) {
                    Text(step.0).font(.headline)
                    Text(step.1).font(.subheadline)
                }
                .padding(.horizontal, 24).padding(.vertical, 18)
                .stratum(index + 1, fill: Strata(TagTint(.blue)).layer(index))
                .accessibilityElement(children: .combine)
            }
        } footer: {
            InkButton(title: "Créer une carte", action: create)
            if let restore { GlassButton(title: "Retrouver mes cartes", action: restore) }
        }
    }
}
#endif
