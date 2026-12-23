#if DEBUG
import Foundation
import SwiftData
import VaultCardsCore

/// Exemples fictifs pour les tests d'interface et les captures : lancer l'app avec `-demo` (cartes) ou `-demo-empty`
/// (premier lancement). `-demo-key` montre « Générer » comme si une clé était enregistrée. La base reste en mémoire,
/// sans dossier de synchro ni vraie clé.
enum DemoData {
    static let isEmpty = CommandLine.arguments.contains("-demo-empty")
    static let showsKey = isActive && CommandLine.arguments.contains("-demo-key")
    static let isActive = isEmpty || CommandLine.arguments.contains("-demo")

    /// Réglages à part : le dossier de synchro de l'utilisateur n'est jamais ouvert.
    static func defaults() -> UserDefaults {
        let name = "vaultcards.demo"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @MainActor static func fill(_ context: ModelContext) {
        guard isActive, !isEmpty else { return }
        let day: Millis = 86_400_000
        let now = Date.now.millis
        let cards: [(String, String, [String])] = [
            ("Quelle est la capitale du Japon ?", "Tokyo", ["Géographie"]),
            ("Quelle est la capitale de l'Australie ?", "Canberra", ["Géographie"]),
            ("Quel fleuve traverse Budapest ?", "Le Danube", ["Géographie", "Europe"]),
            ("Que signifie HTTP ?", "HyperText Transfer Protocol", ["Web"]),
            ("À quoi sert un cache ?", "À resservir une réponse déjà calculée sans refaire le travail.", ["Web", "Performance"]),
            ("En quelle année le mur de Berlin est-il tombé ?", "1989", ["Histoire", "Europe"]),
        ]
        for (i, card) in cards.enumerated() {
            let id = "demo-\(i)"
            context.insert(StoredCard(Card(id: id, source: .manual, front: card.0, back: card.1, tags: card.2,
                                           createdAt: now - Millis(i) * 1_000)))
            if i < 3 {
                context.insert(StoredReview(Review(id: "demo-r\(i)", cardId: id, rating: .good, reviewedAt: now - 9 * day)))
            }
        }
        for i in 0..<2 {
            context.insert(StoredCard(Card(id: "demo-d\(i)", source: .inbox, status: .draft,
                                           front: i == 0 ? "Qu'est-ce que la photosynthèse ?" : "Où a lieu la photosynthèse ?",
                                           back: i == 0 ? "La plante fabrique des sucres avec la lumière, l'eau et le CO₂." : "Dans les chloroplastes.",
                                           tags: ["Biologie"], createdAt: now, sourceTitle: "Cours de biologie")))
        }
        try? context.save()
    }
}
#endif
