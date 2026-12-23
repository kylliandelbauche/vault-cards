import Foundation

/// Champs du formulaire d'une carte. Tous sont obligatoires.
public enum CardField: CaseIterable, Hashable, Sendable {
    case front, back, tags
}

/// Règles du formulaire d'une carte, sans interface : ce qui manque et comment le dire.
public enum CardForm {
    /// Champs encore vides, dans l'ordre de l'écran.
    public static func missing(front: String, back: String, tags: [String]) -> [CardField] {
        CardField.allCases.filter { field in
            switch field {
            case .front: isBlank(front)
            case .back: isBlank(back)
            case .tags: tags.allSatisfy(isBlank)
            }
        }
    }

    /// Message affiché sous le champ.
    public static func message(_ field: CardField) -> String {
        switch field {
        case .front: "Écris la question."
        case .back: "Écris la réponse."
        case .tags: "Ajoute au moins un tag."
        }
    }

    /// Phrase qui explique pourquoi « Enregistrer » est indisponible, ou nil si tout est rempli.
    public static func summary(_ missing: [CardField]) -> String? {
        let names = missing.map { field in
            switch field {
            case .front: "la question"
            case .back: "la réponse"
            case .tags: "un tag"
            }
        }
        guard let last = names.last else { return nil }
        let start = names.dropLast().joined(separator: ", ")
        return "Pour enregistrer, il manque \(start.isEmpty ? last : "\(start) et \(last)")."
    }

    private static func isBlank(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
