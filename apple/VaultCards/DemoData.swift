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
            ("Qu'est-ce que l'impératif catégorique chez Kant ?", """
            C'est une obligation morale qui vaut sans condition, pour tout être raisonnable.

            Kant l'énonce ainsi : agis de telle sorte que ta règle d'action puisse devenir une loi valable pour tous.

            Il s'oppose à l'impératif hypothétique, qui dépend d'un but :
            - « si tu veux réussir, travaille » dépend d'une envie ;
            - « ne mens pas » vaut dans tous les cas.

            Pour tester une action, imagine que tout le monde fasse pareil. Si le résultat se contredit, l'action est à écarter.
            """, ["Philosophie", "Bac"]),
            ("Que veut dire « actually » ?", "En fait", ["Cours d'anglais"]),
            ("Quelle est la capitale du Japon ?", "Tokyo", ["Géographie"]),
            ("Quelle est la capitale de l'Australie ?", "Canberra", ["Géographie"]),
            ("Quel fleuve traverse Budapest ?", "Le Danube", ["Géographie", "Europe"]),
            ("Que signifie HTTP ?", "HyperText Transfer Protocol", ["Web"]),
            ("À quoi sert un cache ?", "À resservir une réponse déjà calculée sans refaire le travail.", ["Web", "Performance"]),
            ("En quelle année le mur de Berlin est-il tombé ?", "1989", ["Histoire", "Europe"]),
            ("Qui a peint « La Nuit étoilée » ?", "Vincent van Gogh, en 1889.", []),
            ("""
            Une voiture roule à 90 km/h et freine d'un coup sur une route mouillée. En tenant compte du temps de réaction \
            du conducteur, de l'état des pneus et de la pente, quelles sont les étapes du calcul de la distance totale \
            d'arrêt, dans quel ordre faut-il les faire, quelles unités faut-il convertir avant de commencer, et comment \
            vérifier à la fin que le résultat obtenu est réaliste ?
            """, "Distance de réaction, puis distance de freinage, puis somme.", ["Physique"]),
        ]
        for (i, card) in cards.enumerated() {
            let id = "demo-\(i)"
            context.insert(StoredCard(Card(id: id, source: .manual, front: card.0, back: card.1, tags: card.2,
                                           createdAt: now - Millis(i) * 1_000)))
            if i == 2 || i == 3 {
                context.insert(StoredReview(Review(id: "demo-r\(i)", cardId: id, rating: .good, reviewedAt: now - 9 * day)))
            }
        }
        for i in 0..<2 {
            context.insert(StoredCard(Card(id: "demo-d\(i)", source: .inbox, status: .draft,
                                           front: i == 0 ? "Qu'est-ce que la photosynthèse ?" : "Où a lieu la photosynthèse ?",
                                           back: i == 0 ? "La plante fabrique des sucres avec la lumière, l'eau et le gaz carbonique." : "Dans les chloroplastes.",
                                           tags: ["Biologie"], createdAt: now, sourceTitle: "Cours de biologie")))
        }
        for style in [TagStyle(name: "Philosophie", icon: "building.columns", color: "blue"),
                      TagStyle(name: "Cours d'anglais", icon: "book", color: "pink"),
                      TagStyle(name: "Géographie", icon: "globe.europe.africa", color: "green"),
                      TagStyle(name: "Web", icon: "network", color: "purple"),
                      TagStyle(name: "Histoire", color: "orange"),
                      TagStyle(name: "Physique", icon: "emoji:🚗", color: "#3FB8C4"),
                      TagStyle(name: "Bac", icon: "text:BAC", color: "orange"),
                      TagStyle(name: "Recettes de famille", icon: "fork.knife", color: "gray")] {
            context.insert(StoredTag(style))
        }
        try? context.save()
    }
}
#endif
