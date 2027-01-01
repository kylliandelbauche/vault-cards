import SwiftData
import SwiftUI
import VaultCardsCore

/// Apparence des tags, lue une fois par la racine de l'app et transmise aux écrans.
struct TagBook: Equatable {
    private var byKey: [String: TagStyle] = [:]

    init(_ styles: [TagStyle] = []) {
        byKey = Dictionary(styles.map { (Tags.key($0.name), $0) }, uniquingKeysWith: { a, _ in a })
    }

    var styles: [TagStyle] { Array(byKey.values) }

    /// Tags réglés et non supprimés, même sans carte.
    var known: [String] { byKey.values.filter { $0.deletedAt == nil }.map(\.name) }

    /// Un tag jamais réglé a une couleur stable tirée de son nom, et sa première lettre pour icône.
    func style(_ name: String) -> TagStyle {
        byKey[Tags.key(name)] ?? TagStyle(name: name, color: TagColor.automatic(for: name).rawValue)
    }
}

extension EnvironmentValues {
    @Entry var tagBook = TagBook()
}

/// Un tag vient d'être renommé, fusionné ou supprimé, ou ce changement est annulé. Les écrans ouverts sur lui suivent.
struct TagChange {
    let old: String
    /// Tags qui prennent sa place.
    let names: [String]
    var undone = false

    static let notification = Notification.Name("TagChange")

    @MainActor func post() { NotificationCenter.default.post(name: Self.notification, object: self) }
}

/// Changements d'un tag. Son apparence est un réglage à part ; seuls un renommage, une fusion ou une suppression
/// touchent les cartes, et ils se défont avec « Annuler ».
@MainActor
enum TagActions {
    /// Crée le tag ou enregistre son apparence.
    static func save(_ style: TagStyle, _ context: ModelContext, _ sync: SyncService) {
        put(style, context)
        finish(context, sync)
    }

    /// Renomme le tag dans ses cartes, ou le fusionne avec `target.name` s'il existe déjà.
    static func replace(_ old: TagStyle, with target: TagStyle, notice: String, _ context: ModelContext,
                        _ sync: SyncService, _ notices: Notices) {
        change(old, target, [target.name], notice, context, sync, notices) { Tags.replacing(old.name, with: target.name, in: $0) }
    }

    /// Supprime le tag. Ses cartes sont gardées et reçoivent `replacements`, sans doublon.
    static func delete(_ style: TagStyle, replacements: [String], _ context: ModelContext, _ sync: SyncService,
                       _ notices: Notices) {
        change(style, nil, replacements, "Tag supprimé", context, sync, notices) {
            Tags.removing(style.name, replacements: replacements, in: $0)
        }
    }

    private static func change(_ old: TagStyle, _ new: TagStyle?, _ names: [String], _ notice: String, _ context: ModelContext,
                               _ sync: SyncService, _ notices: Notices, _ tags: ([String]) -> [String]) {
        let before = stored(old.name, context)?.style
        let target = new.flatMap { stored($0.name, context)?.style }
        var changed: [(StoredCard, [String], [String])] = []
        for card in (try? context.fetch(FetchDescriptor<StoredCard>())) ?? [] where card.deletedAt == nil {
            let next = tags(card.tags)
            guard next != card.tags else { continue }
            changed.append((card, card.tags, next))
            card.tags = next
            card.touch()
        }
        if new.map({ !Tags.same($0.name, old.name) }) ?? true {
            var gone = before ?? old
            gone.deletedAt = Date.now.millis
            put(gone, context)
        }
        if let new { put(new, context) }
        finish(context, sync)
        TagChange(old: old.name, names: names).post()
        notices.show(notice) {
            // Une carte modifiée entre-temps garde ce changement.
            for (card, tags, next) in changed where card.tags == next {
                card.tags = tags
                card.touch()
            }
            var restored = before ?? old
            restored.deletedAt = before?.deletedAt
            if let new, !Tags.same(new.name, old.name) {
                var undone = target ?? new
                if target == nil { undone.deletedAt = Date.now.millis }
                put(undone, context)
            }
            put(restored, context)
            finish(context, sync)
            TagChange(old: old.name, names: names, undone: true).post()
        }
    }

    private static func stored(_ name: String, _ context: ModelContext) -> StoredTag? {
        let key = Tags.key(name)
        return try? context.fetch(FetchDescriptor<StoredTag>(predicate: #Predicate { $0.key == key })).first
    }

    private static func put(_ style: TagStyle, _ context: ModelContext) {
        if let tag = stored(style.name, context) {
            guard tag.style != style else { return }
            tag.set(style)
            tag.touch()
        } else {
            context.insert(StoredTag(style))
        }
    }

    private static func finish(_ context: ModelContext, _ sync: SyncService) {
        try? context.save()
        sync.soon(context)
    }
}
