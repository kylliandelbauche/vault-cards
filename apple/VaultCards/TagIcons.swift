import Foundation

/// Icônes proposées pour un tag : SF Symbols présents depuis iOS 18, rangés par thème. Les mots servent à la recherche.
enum TagIcons {
    enum Theme: String, CaseIterable, Identifiable {
        case all = "Tous", study = "Études", work = "Travail", leisure = "Loisirs"
        var id: Self { self }
    }

    struct Icon: Identifiable {
        let id: String
        let theme: Theme
        let words: String
        /// Premier mot, lu par VoiceOver.
        var label: String { String(words.split(separator: ",")[0]) }
    }

    static let all: [Icon] = [
        // Études
        ("building.columns", "monument, philosophie, histoire, droit, musée, université"), ("book", "livre, lecture, cours, littérature"),
        ("books.vertical", "bibliothèque, livres, étude"), ("graduationcap", "diplôme, école, examen, université"),
        ("character.bubble", "langue, anglais, vocabulaire, traduction"), ("textformat", "lettres, grammaire, orthographe, français"),
        ("atom", "atome, physique, science"), ("flask", "chimie, expérience, laboratoire, science"),
        ("function", "fonction, maths, algèbre, formule"), ("sum", "somme, maths, statistiques, calcul"),
        ("brain", "cerveau, psychologie, mémoire, neurologie"), ("leaf", "feuille, biologie, plante, nature, écologie"),
        ("globe.europe.africa", "monde, géographie, pays, terre"), ("map", "carte, géographie, plan, voyage"),
        ("clock.arrow.circlepath", "passé, histoire, dates, chronologie"), ("cross.case", "médecine, santé, secours, infirmier"),
        ("heart.text.square", "santé, anatomie, soin"), ("stethoscope", "médecin, médecine, santé"),
        ("scalemass", "balance, poids, mesure"), ("moon.stars", "astronomie, nuit, espace, étoiles"),
        ("fossil.shell", "fossile, géologie, évolution"), ("quote.opening", "citation, philosophie, auteur"),
        ("puzzlepiece", "logique, jeu, réflexion"), ("lightbulb", "idée, ampoule, concept"),
        // Travail
        ("cpu", "processeur, intelligence artificielle, ia, informatique"), ("chevron.left.forwardslash.chevron.right", "code, programmation, web, développement"),
        ("terminal", "terminal, commandes, système, linux"), ("network", "réseau, web, internet, serveur"),
        ("lock.shield", "sécurité, cybersécurité, mot de passe"), ("externaldrive", "stockage, données, base de données"),
        ("cart", "panier, vente, commerce, achat, boutique"), ("chart.bar", "graphique, statistiques, marketing, données"),
        ("chart.line.uptrend.xyaxis", "courbe, croissance, économie, bourse"), ("eurosign.circle", "euro, argent, finance, comptabilité, budget"),
        ("creditcard", "carte bancaire, paiement, banque"), ("briefcase", "travail, métier, entreprise, entretien"),
        ("person.2", "équipe, gens, relations, management"), ("megaphone", "annonce, publicité, communication, marketing"),
        ("envelope", "courrier, mail, message"), ("calendar", "calendrier, dates, planning"),
        ("checklist", "liste, tâches, procédure, projet"), ("doc.text", "document, contrat, administration"),
        ("hammer", "marteau, bricolage, chantier, outil"), ("wrench.and.screwdriver", "outils, mécanique, réparation"),
        ("paintbrush", "pinceau, design, art, peinture"), ("pencil.and.ruler", "dessin, design, architecture"),
        ("gearshape", "engrenage, technique, réglages, industrie"), ("bolt", "éclair, électricité, énergie"),
        // Loisirs
        ("fork.knife", "cuisine, repas, restaurant, recette"), ("flame", "flamme, cuisine, recette, feu"),
        ("cup.and.saucer", "café, thé, boisson"), ("wineglass", "vin, œnologie, boisson"), ("carrot", "légume, nutrition, cuisine, jardin"),
        ("car", "voiture, permis, conduite, code de la route"), ("bicycle", "vélo, sport, cyclisme"), ("airplane", "avion, voyage, vacances"),
        ("tram", "train, transport, tramway"), ("figure.run", "course, sport, entraînement"), ("dumbbell", "haltère, musculation, sport"),
        ("soccerball", "football, ballon, sport"), ("tennis.racket", "tennis, raquette, sport"), ("music.note", "musique, chanson, solfège"),
        ("guitars", "guitare, instrument, musique"), ("pianokeys", "piano, instrument, musique"), ("film", "cinéma, film, série"),
        ("camera", "photo, appareil, image"), ("gamecontroller", "jeu vidéo, manette"), ("dice", "dé, jeu de société, hasard"),
        ("theatermasks", "théâtre, spectacle, culture"), ("paintpalette", "palette, art, couleur, peinture"),
        ("pawprint", "patte, animal, chien, chat"), ("bird", "oiseau, animal, nature"), ("fish", "poisson, mer, aquarium"),
        ("tree", "arbre, forêt, nature, jardin"), ("mountain.2", "montagne, randonnée, nature"), ("house", "maison, famille, logement"),
        ("heart", "cœur, amour, favori, santé"), ("star", "étoile, favori, important"), ("flag", "drapeau, objectif, pays"),
        ("gift", "cadeau, fête, anniversaire"), ("tshirt", "vêtement, mode, couture"), ("bubble.left.and.bubble.right", "conversation, discussion, communication"),
    ].enumerated().map { index, icon in
        Icon(id: icon.0, theme: index < 24 ? .study : index < 48 ? .work : .leisure, words: icon.1)
    }

    static func search(_ query: String, in theme: Theme) -> [Icon] {
        let fold = { (s: String) in s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "fr")) }
        let words = fold(query).split(separator: " ")
        return all.filter { icon in
            (theme == .all || icon.theme == theme) && words.allSatisfy { fold(icon.words).contains($0) }
        }
    }
}
