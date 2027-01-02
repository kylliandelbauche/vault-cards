import Foundation
import Observation
import SwiftData
import VaultCardsCore
#if os(iOS)
import UIKit
#endif

/// Synchro avec le dossier choisi par l'utilisateur : accès durable par bookmark (Apple, « Providing access to
/// directories »), fichiers lus et écrits hors du fil principal, résultat appliqué à la base locale.
@MainActor
@Observable
final class SyncService {
    private(set) var folderName: String?
    private(set) var lastSync: Date?
    /// Changements pas lus : lignes abîmées, gardées jusqu'à ce que l'utilisateur les ait vues, et fichiers à relire.
    var problems: [String] { skipped + unread }
    private var skipped: [String] { didSet { defaults.set(skipped, forKey: Key.skipped) } }
    private var unread: [String] = []
    private(set) var needsUpdate = false
    private(set) var trouble: Trouble?
    /// Un dossier a été choisi, même s'il est introuvable pour l'instant.
    private(set) var hasFolder: Bool
    var error: String? { trouble?.message }
    var needsAttention: Bool { trouble != nil || needsUpdate || !problems.isEmpty }

    enum Trouble: Error, Equatable {
        /// Dossier supprimé : en choisir un autre.
        case missing
        /// Dossier d'une autre app : en choisir un autre.
        case foreign
        /// Le fournisseur de fichiers ne répond pas : la prochaine synchro réessaie.
        case unreachable
        case refused, storage

        var message: String {
            switch self {
            case .missing: "Dossier introuvable. Tes cartes restent sur cet appareil."
            case .foreign: "Ce dossier sert à une autre app."
            case .unreachable: "Dossier pas accessible pour l'instant."
            case .refused: "Impossible de garder l'accès à ce dossier."
            case .storage: "Synchro impossible. Vérifie l'espace libre de l'appareil."
            }
        }

        var needsFolder: Bool { self == .missing || self == .foreign }
    }
    private(set) var isSyncing = false
    /// Révision que l'utilisateur peut encore annuler. Les journaux sont en ajout seul : elle n'y est écrite qu'après.
    var heldReview: String?
    /// Une synchro demandée pendant une autre : relancée juste après.
    private var again = false
    /// Augmente à chaque choix de dossier : le résultat d'une synchro de l'ancien dossier est ignoré.
    private var choice = 0
    /// Surveillance du dossier (changements des autres appareils), active tant que l'app est au premier plan.
    private var watcher: SyncFolderWatcher?
    private var watching = false
    /// Synchro prévue après un changement signalé : plusieurs fichiers changés d'un coup en donnent une seule.
    private var scheduled: Task<Void, Never>?

    private let defaults: UserDefaults
    private enum Key {
        static let bookmark = "syncBookmark", offsets = "syncOffsets", lastSync = "syncLastDate", skipped = "syncSkipped"
    }

    #if os(macOS)
    private let createOptions: URL.BookmarkCreationOptions = .withSecurityScope
    private let resolveOptions: URL.BookmarkResolutionOptions = .withSecurityScope
    #else
    private let createOptions: URL.BookmarkCreationOptions = .minimalBookmark
    private let resolveOptions: URL.BookmarkResolutionOptions = []
    #endif

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        skipped = defaults.stringArray(forKey: Key.skipped) ?? []
        hasFolder = defaults.data(forKey: Key.bookmark) != nil
        folderName = folderURL()?.lastPathComponent
        let last = defaults.double(forKey: Key.lastSync)
        lastSync = last > 0 ? Date(timeIntervalSince1970: last) : nil
    }

    /// Dossier choisi dans le sélecteur : gardé, puis tout ce que l'appareil connaît y est écrit.
    func choose(_ url: URL, context: ModelContext) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            defaults.set(try url.bookmarkData(options: createOptions, includingResourceValuesForKeys: nil, relativeTo: nil),
                         forKey: Key.bookmark)
        } catch {
            trouble = .refused
            return
        }
        defaults.removeObject(forKey: Key.offsets)
        defaults.removeObject(forKey: Key.lastSync)
        for card in (try? context.fetch(FetchDescriptor<StoredCard>())) ?? [] { card.journaled = false }
        for review in (try? context.fetch(FetchDescriptor<StoredReview>())) ?? [] { review.journaled = false }
        for tag in (try? context.fetch(FetchDescriptor<StoredTag>())) ?? [] { tag.journaled = false }
        try? context.save()
        choice += 1
        hasFolder = true
        folderName = url.lastPathComponent
        lastSync = nil
        skipped = []
        unread = []
        needsUpdate = false
        trouble = nil
        if watching { watch(context) }
        soon(context)
    }

    /// Surveille le dossier choisi : une synchro part dès qu'un autre appareil y écrit. Sur iOS, `unwatch` quand l'app
    /// passe en arrière-plan (un présentateur d'app suspendue peut bloquer le fournisseur de fichiers).
    func watch(_ context: ModelContext) {
        watching = true
        watcher?.stop()
        watcher = nil
        guard let url = folderURL() else { return }
        let notify: @MainActor @Sendable () -> Void = { [weak self] in self?.changed(context) }
        watcher = SyncFolderWatcher(scope: url, root: url.appending(path: SyncFormat.rootFolder), device: Device.id) {
            Task { await notify() }
        }
    }

    /// L'utilisateur a vu les lignes abîmées : elles ne sont plus signalées.
    func forgetSkipped() { skipped = [] }

    func unwatch() {
        watching = false
        watcher?.stop()
        watcher = nil
        scheduled?.cancel()
        scheduled = nil
    }

    private func changed(_ context: ModelContext) {
        guard watching, scheduled == nil else { return }
        scheduled = Task {
            try? await Task.sleep(for: .seconds(2))
            scheduled = nil
            if Task.isCancelled { return }
            await sync(context)
        }
    }

    /// Synchro en arrière-plan, sans attendre le résultat (après un changement local ou au retour dans l'app).
    func soon(_ context: ModelContext) {
        Task { await sync(context) }
    }

    func sync(_ context: ModelContext) async {
        if isSyncing {
            again = true
            return
        }
        isSyncing = true
        repeat {
            again = false
            guard let url = folderURL() else { continue }
            folderName = url.lastPathComponent
            do {
                try await run(url, context)
            } catch {
                trouble = .storage
            }
        } while again
        isSyncing = false
    }

    private func run(_ url: URL, _ context: ModelContext) async throws {
        let me = Device.id, current = choice
        let pendingCards = try context.fetch(FetchDescriptor<StoredCard>(predicate: #Predicate { $0.journaled == false }))
        let pendingReviews = try context.fetch(FetchDescriptor<StoredReview>(predicate: #Predicate { $0.journaled == false }))
            .filter { $0.id != heldReview }
        let pendingTags = try context.fetch(FetchDescriptor<StoredTag>(predicate: #Predicate { $0.journaled == false }))
        let tagSnapshot = Dictionary(pendingTags.map { ($0.key, $0.updatedAt) }, uniquingKeysWith: { a, _ in a })
        let snapshot = Dictionary(pendingCards.map { ($0.id, $0.updatedAt) }, uniquingKeysWith: { a, _ in a })
        let input = SyncInput(device: me, deviceName: Self.deviceName, now: Date.now.millis,
                              pendingCards: pendingCards.map { CardEvent(device: me, at: $0.updatedAt.millis, card: $0.card) },
                              pendingReviews: pendingReviews.compactMap(\.review),
                              pendingTags: pendingTags.map { TagEvent(device: me, at: $0.updatedAt.millis, tag: $0.style) },
                              offsets: defaults.dictionary(forKey: Key.offsets) as? [String: Int] ?? [:])

        let result = await Task.detached(priority: .utility) { () -> Result<SyncOutput, Error> in
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            return Result {
                try Self.check(url)
                let folder = FileSyncFolder(root: url.appending(path: SyncFormat.rootFolder))
                try folder.makeDirectory("")
                return try FolderSync.run(folder, input)
            }
        }.value

        // Dossier changé entre-temps : rien n'est noté comme écrit, la synchro du nouveau dossier suit.
        guard current == choice else { return }
        switch result {
        case .failure(let e):
            trouble = e as? Trouble ?? (e as? SyncError == .foreignFolder ? .foreign : .unreachable)
        case .success(let out):
            if out.wrotePending {
                // Une carte modifiée pendant la synchro garde son changement en attente.
                for card in pendingCards where snapshot[card.id] == card.updatedAt { card.journaled = true }
                for review in pendingReviews { review.journaled = true }
                for tag in pendingTags where tagSnapshot[tag.key] == tag.updatedAt { tag.journaled = true }
            }
            try apply(out, me: me, context)
            // Après un échec, la prochaine synchro doit relire les mêmes lignes, même après redémarrage.
            if context.hasChanges { try context.save() }
            defaults.set(out.offsets, forKey: Key.offsets)
            needsUpdate = out.needsUpdate
            // Au plus 100 : un fichier entièrement abîmé ne remplit pas les réglages.
            if !out.skipped.isEmpty { skipped = Array((skipped + out.skipped.filter { !skipped.contains($0) }).prefix(100)) }
            unread = out.problems.filter { !out.skipped.contains($0) }
            trouble = nil
            let now = Date.now
            lastSync = now
            defaults.set(now.timeIntervalSince1970, forKey: Key.lastSync)
        }
    }

    /// Fusion des changements reçus avec la base locale (même règle que la fusion des journaux : tous convergent).
    private func apply(_ out: SyncOutput, me: String, _ context: ModelContext) throws {
        if !out.incomingCards.isEmpty {
            let all = try context.fetch(FetchDescriptor<StoredCard>())
            var stored = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            for e in out.incomingCards {
                let local = stored[e.card.id]
                let version = local.map { Merge.Versioned(card: $0.card, at: $0.updatedAt.millis, device: $0.updatedBy.isEmpty ? me : $0.updatedBy) }
                guard let v = Merge.apply(e, to: version) else { continue }
                if let local, let version {
                    local.set(v.card)
                    if (v.at, v.device) != (version.at, version.device) {
                        // Le changement reçu remplace celui de l'appareil : plus rien à écrire pour cette carte.
                        local.updatedAt = Date(millis: v.at)
                        local.updatedBy = v.device == me ? "" : v.device
                        local.journaled = true
                    }
                } else {
                    let card = StoredCard(v.card, updatedAt: Date(millis: v.at))
                    card.updatedBy = v.device
                    card.journaled = true
                    context.insert(card)
                    stored[card.id] = card
                }
            }
        }
        if !out.incomingTags.isEmpty {
            let all = try context.fetch(FetchDescriptor<StoredTag>())
            var stored = Dictionary(all.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
            for e in out.incomingTags {
                let tag: StoredTag
                if let local = stored[e.key] {
                    guard e.wins(overAt: local.updatedAt.millis, device: local.updatedBy.isEmpty ? me : local.updatedBy) else { continue }
                    local.set(e.tag)
                    tag = local
                } else {
                    tag = StoredTag(e.tag)
                    context.insert(tag)
                    stored[e.key] = tag
                }
                tag.updatedAt = Date(millis: e.at)
                tag.updatedBy = e.device
                tag.journaled = true
            }
        }
        if !out.incomingReviews.isEmpty {
            let known = Set(try context.fetch(FetchDescriptor<StoredReview>()).map(\.id))
            for r in Merge.reviews(out.incomingReviews) where !known.contains(r.id) {
                let review = StoredReview(r)
                review.journaled = true
                context.insert(review)
            }
        }
    }

    /// Un dossier supprimé ne doit pas être recréé par la synchro, ni suivi dans la corbeille.
    private nonisolated static func check(_ url: URL) throws {
        if url.pathComponents.contains(".Trash") { throw Trouble.missing }
        do {
            _ = try url.checkResourceIsReachable()
        } catch let e as CocoaError where e.code == .fileReadNoSuchFile || e.code == .fileNoSuchFile {
            throw Trouble.missing
        }
    }

    /// Dossier gardé, ou nil. Un bookmark périmé est recréé.
    private func folderURL() -> URL? {
        guard let data = defaults.data(forKey: Key.bookmark) else { return nil }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data, options: resolveOptions, relativeTo: nil,
                                 bookmarkDataIsStale: &stale) else {
            trouble = .missing
            return nil
        }
        if stale {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            if let fresh = try? url.bookmarkData(options: createOptions, includingResourceValuesForKeys: nil, relativeTo: nil) {
                defaults.set(fresh, forKey: Key.bookmark)
            }
        }
        return url
    }

    private static var deviceName: String {
        #if os(iOS)
        return UIDevice.current.model
        #else
        return Host.current().localizedName ?? "Mac"
        #endif
    }
}
