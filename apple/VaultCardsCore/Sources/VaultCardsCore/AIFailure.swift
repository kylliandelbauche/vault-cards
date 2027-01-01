import Foundation

/// Pourquoi l'IA n'a pas créé de cartes. Les mêmes messages pour tous les services, jamais le texte brut reçu.
public enum AIFailure: String, LocalizedError, Codable, Equatable, CaseIterable, Sendable {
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

    /// Ce que propose un bouton de la carte d'erreur.
    public enum Fix: Equatable, Sendable {
        case changeAI, retry, editKey, later, changeModel, edit, seeCards, changePhoto, resume

        public var title: String {
            switch self {
            case .changeAI: "Changer d'IA"
            case .retry: "Réessayer"
            case .editKey: "Modifier la clé"
            case .later: "Plus tard"
            case .changeModel: "Changer de modèle"
            case .edit: "Modifier"
            case .seeCards: "Voir les cartes"
            case .changePhoto: "Changer la photo"
            case .resume: "Reprendre"
            }
        }
    }

    /// Carte d'erreur : le bouton de droite règle le problème.
    public struct Message: Equatable, Sendable {
        public let title: String
        public let detail: String
        public let left: Fix
        public let right: Fix
        /// Un arrêt n'est pas une erreur : son titre reste noir.
        public var isError = true
    }

    /// L'app a été fermée, ou le système l'a arrêtée, pendant une création.
    public static func stopped(text: Bool) -> Message {
        Message(title: "Création arrêtée", detail: "L'app a été fermée. \(text ? "Ton texte" : "Ton contenu") est gardé.",
                left: .later, right: .resume, isError: false)
    }

    public var message: Message {
        switch self {
        case .emptyDocument: Message(title: "Ce document est vide", detail: "Choisis-en un autre.", left: .changeAI, right: .edit)
        case .offline: Message(title: "Pas de connexion", detail: "Vérifie ton réseau.", left: .changeAI, right: .retry)
        case .badKey: Message(title: "Clé refusée", detail: "Elle est fausse ou n'est plus active.", left: .changeAI, right: .editKey)
        case .noCredit:
            Message(title: "Crédit ou plafond atteint", detail: "Réessayer ne servirait à rien.", left: .later, right: .changeAI)
        case .busy: Message(title: "Service occupé", detail: "Attends un peu avant de réessayer.", left: .changeAI, right: .retry)
        case .modelUnavailable: Message(title: "Modèle indisponible", detail: "Choisis-en un autre.", left: .later, right: .changeModel)
        case .tooLong:
            Message(title: "Contenu trop long", detail: "Raccourcis-le, ou fais-le en deux fois.", left: .changeAI, right: .edit)
        case .unreadablePhoto: Message(title: "Photo illisible", detail: "Ton contenu est gardé.", left: .changeAI, right: .changePhoto)
        case .noNewCard:
            Message(title: "Aucune nouvelle carte à créer", detail: "Ajoute du contenu à retenir.", left: .changeAI, right: .edit)
        case .refused:
            Message(title: "Demande refusée par l'IA", detail: "Elle n'a pas voulu traiter ce contenu.", left: .changeAI, right: .edit)
        case .impossible: Message(title: "Création impossible", detail: "Ton contenu est gardé.", left: .changeAI, right: .retry)
        }
    }

    /// Des photos sont illisibles, les autres ont donné des cartes.
    public static func unreadable(_ count: Int, of total: Int) -> Message {
        let others = total - count
        guard others > 0 else { return AIFailure.unreadablePhoto.message }
        return Message(title: count > 1 ? "\(count) photos illisibles" : "1 photo illisible",
                       detail: others > 1 ? "Les \(others) autres ont donné des cartes." : "L'autre a donné des cartes.",
                       left: .seeCards, right: .changePhoto)
    }

    public var errorDescription: String? { "\(message.title). \(message.detail)" }

    /// Erreur du réseau, avant toute réponse du service.
    public init(_ error: URLError) {
        self = error.code == .timedOut ? .busy : .offline
    }
}
