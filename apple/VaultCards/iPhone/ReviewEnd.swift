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

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Faux : les couches sont encore sous l'écran.
    @State private var arrived = false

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
        // Sans note donnée, l'écran ne conclut rien : il est là tout de suite.
        let rises = tally.total > 0 && !reduceMotion, here = arrived || !rises
        PinnedPage {
            VStack(alignment: .leading, spacing: Space.xs) {
                Image(systemName: "checkmark").font(.headline).foregroundStyle(.white).frame(width: 44, height: 44)
                    .background(strata.badge, in: RoundedRectangle(cornerRadius: 16)).accessibilityHidden(true)
                    .scaleEffect(here ? 1 : 0.001).animation(.spring(duration: 0.4, bounce: 0.4).delay(0.34), value: here)
                    .padding(.bottom, Space.s)
                Text(title).font(.title.bold()).accessibilityAddTraits(.isHeader)
                Text(detail).font(.subheadline)
            }
            .padding(24)
            .stratum(0, fill: Strata.top)
            .modifier(Rising(depth: 0, here: here))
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
                    .modifier(Rising(depth: index + 1, here: here))
                    .accessibilityElement(children: .combine)
                }
            }
        } footer: {
            Group {
                InkButton(title: "Réviser à nouveau", action: again)
                GlassButton(title: "Choisir des tags", action: choose)
            }
            // Avec la troisième couche.
            .offset(y: here ? 0 : 180).animation(Rising.spring(2), value: here)
        }
        .onAppear { arrived = true }
    }

    /// La carte du haut monte du bas de l'écran ; chaque couche sort ensuite de sous la précédente.
    private struct Rising: ViewModifier {
        let depth: Int
        let here: Bool

        static func spring(_ depth: Int) -> Animation { .spring(duration: 0.5, bounce: 0.25).delay(0.06 + 0.07 * Double(depth)) }

        /// Une couche porte aussi le retard de celles du dessus.
        private func tucked(_ rank: Int) -> CGFloat { here || rank > depth ? 0 : -54 }

        func body(content: Content) -> some View {
            content
                // La coche a son propre ressort : sans groupe, elle ferait le trajet à part.
                .geometryGroup()
                .offset(y: tucked(1)).animation(Self.spring(1), value: here)
                .offset(y: tucked(2)).animation(Self.spring(2), value: here)
                .offset(y: tucked(3)).animation(Self.spring(3), value: here)
                .offset(y: here ? 0 : 560).animation(Self.spring(0), value: here)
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
