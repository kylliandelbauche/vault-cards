import Foundation

/// Couleurs proposées pour un tag. Le nom est celui du journal `tags.jsonl`.
public enum TagColor: String, CaseIterable, Sendable {
    case blue, pink, green, orange, purple, gray

    /// Couleur d'un tag jamais réglé : tirée de son nom, donc la même sur tous les appareils. Le gris reste un choix.
    public static func automatic(for name: String) -> TagColor {
        let hash = Tags.key(name).utf8.reduce(UInt32(2_166_136_261)) { ($0 ^ UInt32($1)) &* 16_777_619 }
        let colors: [TagColor] = [.blue, .pink, .green, .orange, .purple]
        return colors[Int(hash % UInt32(colors.count))]
    }
}

/// Apparence d'un tag choisie par l'utilisateur. Les cartes gardent leurs noms de tags : ce réglage ne les modifie pas.
public struct TagStyle: Equatable, Sendable {
    public static let iconMaxLength = 80

    public var name: String
    /// Nom du SF Symbol, ou nil : la première lettre du tag s'affiche.
    public var icon: String?
    /// Valeur du journal, gardée telle quelle : une couleur ajoutée par une version future n'est pas perdue.
    public var color: String
    /// Tag supprimé ou renommé. Une carte qui le porte encore (autre appareil) continue de l'afficher.
    public var deletedAt: Millis?

    public init(name: String, icon: String? = nil, color: String, deletedAt: Millis? = nil) {
        self.name = name
        self.icon = icon
        self.color = color
        self.deletedAt = deletedAt
    }

    public var tagColor: TagColor { TagColor(rawValue: color) ?? .automatic(for: name) }
}

/// Réglage de tag lu ou écrit dans le journal d'un appareil. La clé est `Tags.key(tag.name)`.
public struct TagEvent: Equatable, Sendable {
    public var device: String
    public var at: Millis
    public var tag: TagStyle

    public init(device: String, at: Millis, tag: TagStyle) {
        self.device = device
        self.at = at
        self.tag = tag
    }

    public var key: String { Tags.key(tag.name) }

    /// Dernière écriture gagnante, comme les cartes : le plus grand `(at, device)`.
    public func wins(overAt at: Millis, device: String) -> Bool { (self.at, self.device) > (at, device) }
}

/// Ligne de `tags.jsonl` : réglage complet du tag au moment `at`.
public struct TagLine: Codable, Equatable, Sendable {
    public var v: Int
    public var name: String
    public var at: String
    public var icon: String?
    public var color: String
    public var deleted_at: String?

    public init(tag: TagStyle, at: Millis) {
        v = SyncFormat.version
        name = tag.name
        self.at = ISOTimestamp.format(at)
        icon = tag.icon
        color = tag.color
        deleted_at = tag.deletedAt.map(ISOTimestamp.format)
    }

    enum CodingKeys: String, CodingKey { case v, name, at, icon, color, deleted_at }

    // Les champs optionnels sont écrits `null`, comme dans `cards.jsonl`.
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(v, forKey: .v)
        try c.encode(name, forKey: .name)
        try c.encode(at, forKey: .at)
        try c.encode(icon, forKey: .icon)
        try c.encode(color, forKey: .color)
        try c.encode(deleted_at, forKey: .deleted_at)
    }
}

public extension Tags {
    /// Tags d'une carte après le renommage ou la fusion de `old` vers `new` : même place, sans doublon.
    static func replacing(_ old: String, with new: String, in tags: [String]) -> [String] {
        var seen = Set<String>()
        return tags.map { same($0, old) ? new : $0 }.filter { seen.insert(key($0)).inserted }
    }

    /// Tags d'une carte après la suppression de `name`. Une carte garde toujours un tag : si c'était le seul, elle
    /// reçoit `replacement`. nil : il faut d'abord en choisir un.
    static func removing(_ name: String, replacement: String?, in tags: [String]) -> [String]? {
        let rest = tags.filter { !same($0, name) }
        if !rest.isEmpty || !tags.contains(where: { same($0, name) }) { return rest }
        return replacement.map { [$0] }
    }

    /// Tags choisis placés avant ceux d'une carte proposée, sans doublon, 5 au plus.
    static func adding(_ chosen: [String], to tags: [String]) -> [String] {
        var seen = Set<String>()
        return Array((chosen + tags).filter { seen.insert(key($0)).inserted }.prefix(maxPerCard))
    }

    /// Tags affichés dans « Cartes » : ceux des cartes vivantes, puis ceux créés d'avance, sans carte.
    static func shelf(_ counts: [TagCount], styles: [TagStyle]) -> [TagCount] {
        let known = Set(counts.map { key($0.name) })
        let empty = styles.filter { $0.deletedAt == nil && !known.contains(key($0.name)) }
            .map { TagCount(name: $0.name, total: 0, today: 0) }
        return (counts + empty).sorted {
            if ($0.today > 0) != ($1.today > 0) { return $0.today > 0 }
            return $0.total != $1.total ? $0.total > $1.total : byName($0.name, $1.name)
        }
    }
}
