/// Ordre et libellés communs à l'accueil et au menu « + ».
enum NewCardSource: CaseIterable, Identifiable {
    case manual, file, photo, text, voice

    var id: Self { self }

    var title: String {
        switch self {
        case .manual: "À la main"
        case .file: "Fichier"
        case .photo: "Photo"
        case .text: "Texte"
        case .voice: "Vocal"
        }
    }

    var systemImage: String {
        switch self {
        case .manual: "square.and.pencil"
        case .file: "doc.text"
        case .photo: "photo"
        case .text: "text.alignleft"
        case .voice: "mic"
        }
    }

    var accessibilityLabel: String {
        switch self {
        case .manual: "Créer une carte à la main"
        case .file: "Générer des cartes depuis un fichier"
        case .photo: "Générer des cartes depuis une photo"
        case .text: "Saisir un texte pour générer des cartes"
        case .voice: "Dicter un message vocal pour générer des cartes"
        }
    }

    static var ai: [NewCardSource] { allCases.filter { $0 != .manual } }
}
