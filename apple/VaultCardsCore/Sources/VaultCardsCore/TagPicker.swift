import Foundation

/// Un tag et son nombre de cartes vivantes (`TagChoice` de src/lib/tags.ts).
public struct TagChoice: Equatable, Sendable {
    public var name: String
    public var cards: Int

    public init(name: String, cards: Int) {
        self.name = name
        self.cards = cards
    }
}

public extension Tags {
    /// Liste de « Ajouter des tags » : chaque tag des cartes vivantes et son nombre de cartes, A–Z (`tagChoices`).
    static func choices(_ cards: [Card]) -> [TagChoice] {
        var counts: [String: Int] = [:]
        for card in cards where card.isLive {
            for k in Set(card.tags.map(key)) { counts[k, default: 0] += 1 }
        }
        return knownNames(cards).map { TagChoice(name: $0, cards: counts[key($0)] ?? 0) }
    }

    /// Lettre d'index : première lettre sans accent, « # » si ce n'est pas une lettre A–Z (`indexLetter`).
    static func indexLetter(_ name: String) -> String {
        let first = name.folding(options: .diacriticInsensitive, locale: nil).prefix(1).uppercased()
        return first.count == 1 && ("A"..."Z").contains(first) ? first : "#"
    }
}

/// Choix des tags d'une carte : rien n'est écrit ici, la liste revient au formulaire.
public struct TagSelection: Equatable, Sendable {
    private var initial: [String]
    /// Tags cochés, dans l'ordre où ils l'ont été.
    public private(set) var selected: [String]
    /// Tags créés pendant ce choix, en haut de la liste.
    private var created: [String] = []

    public init(_ selected: [String]) { (initial, self.selected) = (selected, selected) }

    public func contains(_ name: String) -> Bool { selected.contains { Tags.same($0, name) } }

    /// Tags de la carte, le principal d'abord. Le premier tag garde sa place quand on en ajoute. Si la carte n'en avait
    /// aucun et que plusieurs sont cochés d'un coup, l'ordre alphabétique décide.
    public var ordered: [String] {
        let kept = selected.filter { name in initial.contains { Tags.same($0, name) } }
        return kept.isEmpty ? selected.sorted(by: Tags.byName) : selected
    }

    public mutating func toggle(_ name: String) {
        if contains(name) {
            selected.removeAll { Tags.same($0, name) }
        } else {
            selected.append(name)
        }
    }

    /// Coche un nouveau tag ; rend un message si son nom est refusé.
    public mutating func create(_ query: String) -> String? {
        let name = Tags.normalize(query)
        if let problem = Tags.error(name) { return problem.prefix(1).uppercased() + problem.dropFirst() + "." }
        if !contains(name) { selected.append(name) }
        if !created.contains(where: { Tags.same($0, name) }) { created.insert(name, at: 0) }
        return nil
    }

    /// Un tag renommé, fusionné ou supprimé depuis la liste : ce qui le remplace reste coché.
    public mutating func replace(_ old: String, with names: [String]) {
        initial = Tags.removing(old, replacements: names, in: initial)
        selected = Tags.removing(old, replacements: names, in: selected)
        created = Tags.removing(old, replacements: names, in: created)
    }

    /// Lignes de la liste : tags créés à l'instant, puis A–Z, filtrés par la recherche.
    public func rows(_ choices: [TagChoice], query: String) -> [TagChoice] {
        var list = choices
        for name in selected + created where !list.contains(where: { Tags.same($0.name, name) }) {
            list.append(TagChoice(name: name, cards: 0))
        }
        let rank = { (tag: TagChoice) in created.firstIndex { Tags.same($0, tag.name) } ?? created.count }
        return list.filter { Tags.matches($0.name, query) }.sorted {
            rank($0) != rank($1) ? rank($0) < rank($1) : Tags.byName($0.name, $1.name)
        }
    }

    /// « Créer « … » » est proposé : recherche non vide et aucun tag de même nom.
    public func canCreate(_ choices: [TagChoice], query: String) -> Bool {
        let q = Tags.key(query)
        return !q.isEmpty && !rows(choices, query: "").contains { Tags.key($0.name) == q }
    }
}

public extension Tags {
    /// Idées montrées quand l'app n'a encore aucun tag. Une idée ne devient un tag que si on la choisit.
    static let ideas = ["Langues", "Sciences", "Développement personnel"]

    /// Le nom contient le texte cherché, sans accents ni casse. Une recherche vide garde tout.
    static func matches(_ name: String, _ query: String) -> Bool {
        let q = MyCards.fold(normalize(query))
        return q.isEmpty || MyCards.fold(name).contains(q)
    }

    /// Un tag touché dans le formulaire : ajouté s'il manque, sinon il devient le principal.
    static func touching(_ name: String, in tags: [String]) -> [String] {
        guard let index = tags.firstIndex(where: { same($0, name) }), index > 0 else {
            return tags.contains { same($0, name) } ? tags : tags + [name]
        }
        var next = tags
        next.insert(next.remove(at: index), at: 0)
        return next
    }

    /// Tags des cartes vivantes, celui de la carte la plus récente d'abord.
    static func recent(_ cards: [Card]) -> [String] {
        var seen = Set<String>()
        return cards.filter(\.isLive).sorted { ($0.createdAt ?? 0, $0.id) > ($1.createdAt ?? 0, $1.id) }
            .flatMap(\.displayTags).filter { seen.insert(key($0)).inserted }
    }
}
