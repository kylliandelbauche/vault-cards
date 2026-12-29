#if os(macOS)
import SwiftUI

/// Premier lancement : ce que fait l'app en trois étapes, puis l'action à faire maintenant.
struct GettingStarted: View {
    let create: () -> Void
    /// Reprendre les cartes d'un autre appareil. nil si un dossier de synchro est déjà choisi.
    let openSync: (() -> Void)?

    private static let steps = [
        ("Crée des cartes", "Une question, une réponse et un tag pour les classer."),
        ("Révise chaque jour", "Lis la question, réponds de tête, puis affiche la réponse."),
        ("Note ta réponse", "L'app choisit quand te remontrer la carte."),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xl) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("Bienvenue dans Vault Cards").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                Text("Retiens ce que tu apprends en trois étapes.").foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: Space.l) {
                ForEach(Array(Self.steps.enumerated()), id: \.offset) { index, step in
                    HStack(alignment: .top, spacing: Space.m) {
                        Image(systemName: "\(index + 1).circle.fill")
                            .font(.title2).foregroundStyle(.secondary)
                            .accessibilityLabel("Étape \(index + 1)")
                        VStack(alignment: .leading, spacing: Space.xs) {
                            Text(step.0).font(.headline)
                            Text(step.1).foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Space.m) { actions }
                VStack(alignment: .leading, spacing: Space.m) { actions }
            }
            .controlSize(.large)
        }
        .cardSurface(padding: Space.xl)
    }

    @ViewBuilder private var actions: some View {
        Button("Créer une carte", systemImage: "plus", action: create)
            .keyboardShortcut(.defaultAction)
            .modifier(PrimaryStyle())
        if let openSync {
            Button("Retrouver mes cartes", systemImage: "arrow.triangle.2.circlepath", action: openSync)
                .modifier(PrimaryStyle(prominent: false))
        }
    }
}
#endif
