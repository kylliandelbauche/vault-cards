import Foundation
import SwiftData
import VaultCardsCore

/// Carte enregistrée sur l'appareil. `journaled` : déjà écrite dans le journal de l'appareil (ou reçue d'un autre).
/// `updatedAt` et `updatedBy` : dernier changement `(at, device)` connu, comparé par la fusion ; `updatedBy` vide pour
/// un changement fait sur cet appareil.
@Model
final class StoredCard {
    @Attribute(.unique) var id: String
    var source: String
    var status: String
    var front: String
    var back: String
    var tags: [String]
    var deletedAt: Date?
    var createdAt: Date?
    var updatedAt: Date
    var deck: String?
    var sourcePath: String?
    var sourceTitle: String?
    var journaled: Bool
    var updatedBy: String = ""

    init(_ card: Card, updatedAt: Date = .now) {
        id = card.id
        source = card.source.rawValue
        status = card.status.rawValue
        front = card.front
        back = card.back
        tags = card.tags
        deletedAt = card.deletedAt.map { Date(millis: $0) }
        createdAt = card.createdAt.map { Date(millis: $0) }
        self.updatedAt = updatedAt
        deck = card.deck
        sourcePath = card.sourcePath
        sourceTitle = card.sourceTitle
        journaled = false
    }

    /// Changement fait sur cet appareil : à écrire dans son journal à la prochaine synchro.
    func touch() {
        updatedAt = .now
        updatedBy = ""
        journaled = false
    }

    /// Contenu d'une carte reçue (l'id ne change pas).
    func set(_ card: Card) {
        source = card.source.rawValue
        status = card.status.rawValue
        front = card.front
        back = card.back
        tags = card.tags
        deletedAt = card.deletedAt.map { Date(millis: $0) }
        createdAt = card.createdAt.map { Date(millis: $0) }
        deck = card.deck
        sourcePath = card.sourcePath
        sourceTitle = card.sourceTitle
    }

    var card: Card {
        Card(id: id, source: CardSource(rawValue: source) ?? .manual, status: CardStatus(rawValue: status) ?? .active,
             front: front, back: back, tags: tags, deletedAt: deletedAt?.millis, createdAt: createdAt?.millis,
             deck: deck, sourcePath: sourcePath, sourceTitle: sourceTitle)
    }
}

/// Révision notée sur l'appareil (immuable).
@Model
final class StoredReview {
    @Attribute(.unique) var id: String
    var cardId: String
    var rating: Int
    var reviewedAt: Date
    var free: Bool
    var journaled: Bool

    init(_ review: Review) {
        id = review.id
        cardId = review.cardId
        rating = review.rating.rawValue
        reviewedAt = Date(millis: review.reviewedAt)
        free = review.free
        journaled = false
    }

    var review: Review? {
        Rating(rawValue: rating).map { Review(id: id, cardId: cardId, rating: $0, reviewedAt: reviewedAt.millis, free: free) }
    }
}

/// Icône et couleur d'un tag choisies par l'utilisateur. `key` : `Tags.key(name)`. Même suivi que `StoredCard`.
@Model
final class StoredTag {
    @Attribute(.unique) var key: String
    var name: String
    var icon: String?
    var color: String
    var deletedAt: Date?
    var updatedAt: Date
    var updatedBy: String = ""
    var journaled: Bool

    init(_ tag: TagStyle, updatedAt: Date = .now) {
        key = Tags.key(tag.name)
        name = tag.name
        icon = tag.icon
        color = tag.color
        deletedAt = tag.deletedAt.map { Date(millis: $0) }
        self.updatedAt = updatedAt
        journaled = false
    }

    func set(_ tag: TagStyle) {
        name = tag.name
        icon = tag.icon
        color = tag.color
        deletedAt = tag.deletedAt.map { Date(millis: $0) }
    }

    func touch() {
        updatedAt = .now
        updatedBy = ""
        journaled = false
    }

    var style: TagStyle { TagStyle(name: name, icon: icon, color: color, deletedAt: deletedAt?.millis) }
}

/// Tables de la base locale. En ajouter une est une migration légère, faite par SwiftData à l'ouverture.
enum LocalStore {
    static let schema = Schema([StoredCard.self, StoredReview.self, StoredTag.self])
}

enum Device {
    /// Identifiant de l'appareil (UUID en minuscules), créé au premier lancement.
    static var id: String {
        let key = "deviceID"
        if let id = UserDefaults.standard.string(forKey: key), SyncFormat.isDeviceID(id) { return id }
        let id = UUID().uuidString.lowercased()
        UserDefaults.standard.set(id, forKey: key)
        return id
    }
}

enum CardDraftError: LocalizedError, Equatable {
    case emptyFront, emptyBack, noTag, tooManyTags, badTag(String)

    var errorDescription: String? {
        switch self {
        case .emptyFront: return "La question est vide."
        case .emptyBack: return "La réponse est vide."
        case .noTag: return "Ajoute au moins un tag."
        case .tooManyTags: return "\(Tags.maxPerCard) tags au plus."
        case .badTag(let message): return message.prefix(1).uppercased() + message.dropFirst() + "."
        }
    }
}

/// Tags d'une carte : normalisés, valides, sans doublon (casse ignorée), 1 à 5.
func validateTags(_ names: [String]) throws -> [String] {
    var seen = Set<String>()
    var tags: [String] = []
    for raw in names {
        let name = Tags.normalize(raw)
        if name.isEmpty { continue }
        if let error = Tags.error(name) { throw CardDraftError.badTag(error) }
        if seen.insert(Tags.key(name)).inserted { tags.append(name) }
    }
    if tags.isEmpty { throw CardDraftError.noTag }
    if tags.count > Tags.maxPerCard { throw CardDraftError.tooManyTags }
    return tags
}
