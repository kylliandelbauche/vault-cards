import Foundation

/// Pourquoi l'IA n'a pas créé de cartes. Les mêmes messages pour tous les services, jamais le texte brut reçu.
public enum AIFailure: LocalizedError, Equatable, CaseIterable, Sendable {
    /// Le document choisi est vide : rien n'est envoyé.
    case emptyDocument
    case offline
    case badKey
    /// Crédit épuisé ou plafond de dépense atteint.
    case noCredit
    case busy
    case modelUnavailable
    /// Contenu trop long pour le service, ou réponse coupée.
    case tooLong
    case unreadablePhoto
    case noNewCard
    case refused
    case impossible

    public var errorDescription: String? {
        switch self {
        case .emptyDocument: "Ce document est vide."
        case .offline: "Pas de connexion. Vérifie ta connexion, puis réessaie."
        case .badKey: "Ta clé est refusée. Vérifie-la dans Réglages."
        case .noCredit: "Ton crédit est épuisé ou ton plafond est atteint. Vérifie ton compte chez ce service."
        case .busy: "Le service est occupé. Réessaie dans quelques minutes."
        case .modelUnavailable: "Ce modèle n'est pas disponible avec ta clé. Choisis-en un autre."
        case .tooLong: "Le contenu est trop long. Envoie-le en plusieurs fois."
        case .unreadablePhoto: "Photo illisible. Reprends-la de plus près, avec plus de lumière."
        case .noNewCard: "Aucune nouvelle carte à créer avec ce contenu."
        case .refused: "L'IA a refusé cette demande. Essaie avec un autre contenu."
        case .impossible: "La création n'a pas marché. Réessaie."
        }
    }

    /// Erreur du réseau, avant toute réponse du service.
    init(_ error: URLError) {
        self = error.code == .timedOut ? .busy : .offline
    }
}
