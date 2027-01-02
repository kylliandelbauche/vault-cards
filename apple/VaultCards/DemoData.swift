#if DEBUG
import Foundation
import SwiftData
import SwiftUI
import VaultCardsCore

/// Exemples fictifs pour les tests d'interface et les captures : lancer l'app avec `-demo` (cartes) ou `-demo-empty`
/// (premier lancement). La base reste en mémoire, sans dossier de synchro ni vraie clé, et rien ne part sur le réseau :
/// les services répondent avec `DemoAI`, sauf avec `-demo-live`. `-demo-key` : clés GPT et Claude fictives. `-demo-apple=ready|disabled|loading|
/// unavailable|incompatible` : état de l'IA d'Apple. `-demo-many` ajoute beaucoup de cartes et de tags, avec des noms et textes longs.
enum DemoData {
    static let isEmpty = CommandLine.arguments.contains("-demo-empty")
    static let showsKey = isActive && CommandLine.arguments.contains("-demo-key")
    static let isMany = CommandLine.arguments.contains("-demo-many")
    static let isActive = isEmpty || isMany || CommandLine.arguments.contains("-demo")

    /// `-demo-live` : cartes fictives, mais vraie clé (Keychain) et vrai service. Pour essayer une IA sans toucher aux vraies cartes.
    static let recorded = isActive && !CommandLine.arguments.contains("-demo-live")

    static let keeps = CommandLine.arguments.contains("-demo-keep")

    /// Réglages à part : le dossier de synchro de l'utilisateur n'est jamais ouvert.
    static let defaults: UserDefaults = {
        let name = "vaultcards.demo"
        let defaults = UserDefaults(suiteName: name)!
        if !keeps { defaults.removePersistentDomain(forName: name) }
        if let state = option("demo-sync") { prepareFolder(state, defaults) }
        return defaults
    }()

    /// `-demo-sync=ok|missing|unreachable|update|damaged` : vrai dossier de synchro, vide et jetable, dans cet état.
    private static func prepareFolder(_ state: String, _ defaults: UserDefaults) {
        let files = FileManager.default, parent = files.temporaryDirectory.appending(path: "demo-sync-\(UUID().uuidString)")
        let folder = parent.appending(path: "Vault Cards"), other = folder.appending(path: "VaultCards/devices/aaaaaaaa-0000-4000-8000-000000000001")
        try? files.createDirectory(at: other, withIntermediateDirectories: true)
        #if os(iOS)
        defaults.set(try? folder.bookmarkData(options: .minimalBookmark), forKey: "syncBookmark")
        #else
        defaults.set(try? folder.bookmarkData(options: .withSecurityScope), forKey: "syncBookmark")
        #endif
        defaults.set(Date.now.addingTimeInterval(-86_400).timeIntervalSince1970, forKey: "syncLastDate")
        switch state {
        case "missing": try? files.removeItem(at: folder)
        case "unreachable": try? files.setAttributes([.posixPermissions: 0], ofItemAtPath: folder.path(percentEncoded: false))
        case "update": try? Data(#"{"format":"vault-cards","version":99}"#.utf8).write(to: folder.appending(path: "VaultCards/format.json"))
        case "damaged": try? Data("ligne abîmée\nautre ligne abîmée\n".utf8).write(to: other.appending(path: "cards.jsonl"))
        default: break
        }
    }

    /// Valeur d'un argument « -nom=valeur ».
    static func option(_ name: String) -> String? {
        CommandLine.arguments.first { $0.hasPrefix("-\(name)=") }.map { String($0.dropFirst(name.count + 2)) }
    }

    private static let lessons = [
        "La photosynthèse a lieu dans les chloroplastes. La plante utilise la lumière, l'eau et le dioxyde de carbone pour fabriquer du glucose. Elle rejette du dioxygène.",
        "Le cœur a quatre cavités : deux oreillettes et deux ventricules. Le ventricule gauche envoie le sang dans l'aorte, vers tout le corps. Le ventricule droit l'envoie vers les poumons.",
    ]

    #if os(iOS)
    /// `-demo-photos=8`, `-demo-files=20` ou `-demo-text=6000` (caractères) : contenu déjà dans « Nouvelle carte ».
    static var content: PendingCreation {
        var content = PendingCreation()
        if let count = option("demo-photos").flatMap(Int.init) {
            content.photos = (0..<count).compactMap { index in
                let size = CGSize(width: 600, height: 800)
                let image = UIGraphicsImageRenderer(size: size).image { context in
                    UIColor(hue: CGFloat(index) / 8, saturation: 0.12, brightness: 0.96, alpha: 1).setFill()
                    context.fill(CGRect(origin: .zero, size: size))
                    ("Cours, page \(index + 1)\n\nQuand les taux montent,\nemprunter coûte plus cher." as NSString)
                        .draw(in: CGRect(x: 50, y: 60, width: 500, height: 700), withAttributes: [.font: UIFont.systemFont(ofSize: 44)])
                }
                return image.jpegData(compressionQuality: 0.8).map { .init(jpeg: $0) }
            }
        }
        if let count = option("demo-files").flatMap(Int.init) {
            content.files = (0..<count).map { .init(name: $0 == 2 ? "un-document-au-nom-vraiment-tres-long-pour-une-ligne.md" : "chapitre-\($0 + 1).md", text: "# Chapitre \($0 + 1)\n\n" + lessons[$0 % lessons.count]) }
        }
        if let count = option("demo-text").flatMap(Int.init) {
            content.text = String(String(repeating: "Quand les taux montent, emprunter coûte plus cher. Les ménages achètent moins.\n", count: count / 78 + 1).prefix(count))
        }
        return content
    }
    #endif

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
        if isMany { fillMany(context, now: now) }
        try? context.save()
    }

    /// 120 cartes dans un tag, 60 tags, 30 cartes sans tag, une carte à 9 tags et des noms de 40 caractères.
    @MainActor private static func fillMany(_ context: ModelContext, now: Millis) {
        let day: Millis = 86_400_000
        let long = "Histoire des institutions politiques bel"
        func add(_ id: String, _ front: String, _ back: String, _ tags: [String], age: Int) {
            context.insert(StoredCard(Card(id: id, source: .manual, front: front, back: back, tags: tags,
                                           createdAt: now - day - Millis(age) * 1_000)))
        }
        for i in 0..<120 {
            add("many-\(i)", "Question \(i + 1) d'anatomie", "Réponse \(i + 1)", ["Anatomie"], age: i)
            if i < 60 {
                context.insert(StoredReview(Review(id: "many-r\(i)", cardId: "many-\(i)", rating: i % 3 == 0 ? .hard : .good,
                                                   reviewedAt: now - Millis(i % 12) * day)))
            }
        }
        for i in 0..<60 { add("many-t\(i)", "Question du thème \(i + 1)", "Réponse", ["Thème \(i + 1)"], age: 200 + i) }
        for i in 0..<30 { add("many-u\(i)", "Question sans tag \(i + 1)", "Réponse", [], age: 300 + i) }
        add("many-long", "Quelles sont les trois régions du pays ?", "Flandre, Wallonie, Bruxelles.", [long, "Bac"], age: 400)
        add("many-tags", "Une carte avec beaucoup de tags", "Réponse", (1...8).map { "Thème \($0)" } + [long], age: 401)
        add("many-word", "https://exemple.test/" + String(repeating: "chemin", count: 20), String(repeating: "mot", count: 60), ["Web"], age: 402)
        add("many-text", "Explique la Révolution française", String(repeating: "Un paragraphe assez long pour remplir plusieurs lignes de la réponse.\n\n", count: 40),
            ["Histoire"], age: 403)
    }
}
#endif
