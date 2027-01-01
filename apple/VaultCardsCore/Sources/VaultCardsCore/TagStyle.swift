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
    /// Nom du SF Symbol, ou `emoji:` / `text:` suivi de ce qui s'affiche. nil : la première lettre du tag. Une version
    /// de l'app qui ne connaît pas ces préfixes affiche aussi la première lettre.
    public var icon: String?
    /// Nom d'un `TagColor` ou « #RRVVBB ». Gardée telle quelle : une valeur d'une version future n'est pas perdue.
    public var color: String
    /// Tag supprimé ou renommé. Une carte qui le porte encore (autre appareil) continue de l'afficher.
    public var deletedAt: Millis?

    public init(name: String, icon: String? = nil, color: String, deletedAt: Millis? = nil) {
        self.name = name
        self.icon = icon
        self.color = color
        self.deletedAt = deletedAt
    }

    public var tint: TagTint {
        if let color = TagColor(rawValue: color) { return TagTint(color) }
        return RGB(hex: color).map(TagTint.init(custom:)) ?? TagTint(.automatic(for: name))
    }

    public var mark: TagMark { TagMark(icon) }
}

/// Ce que montre la pastille d'un tag.
public enum TagMark: Equatable, Sendable {
    public static let textMaxLength = 3

    case letter, symbol(String), emoji(String), text(String)

    init(_ icon: String?) {
        guard let icon, !icon.isEmpty else { self = .letter; return }
        if icon.hasPrefix("emoji:") {
            let value = icon.dropFirst("emoji:".count).prefix(1)
            self = value.isEmpty ? .letter : .emoji(String(value))
        } else if icon.hasPrefix("text:") {
            self = TagMark.typed(String(icon.dropFirst("text:".count)))
        } else {
            self = .symbol(icon)
        }
    }

    /// Texte saisi : 1 à 3 caractères, sinon la première lettre du tag.
    public static func typed(_ value: String) -> TagMark {
        let text = String(value.trimmingCharacters(in: .whitespacesAndNewlines).prefix(textMaxLength))
        return text.isEmpty ? .letter : .text(text)
    }

    /// Valeur de `TagStyle.icon`.
    public var icon: String? {
        switch self {
        case .letter: nil
        case .symbol(let name): name
        case .emoji(let value): "emoji:" + value
        case .text(let value): "text:" + value
        }
    }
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

    /// Tags d'une carte après la suppression de `name` : les remplaçants prennent sa place, sans doublon.
    static func removing(_ name: String, replacements: [String], in tags: [String]) -> [String] {
        var seen = Set<String>()
        return tags.flatMap { same($0, name) ? replacements : [$0] }.filter { seen.insert(key($0)).inserted }
    }

    /// Tags choisis placés avant ceux d'une carte proposée par l'IA, sans doublon, 5 au plus. Aucun choix n'est perdu.
    static func adding(_ chosen: [String], to tags: [String]) -> [String] {
        var seen = Set<String>()
        return Array((chosen + tags).filter { seen.insert(key($0)).inserted }.prefix(max(maxFromAI, chosen.count)))
    }

    /// Tags affichés dans « Cartes » : ceux des cartes vivantes, puis ceux créés d'avance, sans carte.
    static func shelf(_ counts: [TagCount], styles: [TagStyle]) -> [TagCount] {
        let known = Set(counts.map { key($0.name) })
        let empty = styles.filter { $0.deletedAt == nil && !known.contains(key($0.name)) }
            .map { TagCount(name: $0.name, total: 0, today: 0) }
        return (counts + empty).sorted {
            if $0.today != $1.today { return $0.today > $1.today }
            return $0.total != $1.total ? $0.total > $1.total : byName($0.name, $1.name)
        }
    }
}
